# Drives the live Pet Tracker web host through the whole story in headless
# Chrome at a desktop and a phone size, checks each step's visible result,
# and saves a screenshot of each step.
#
#   crystal-alpha run spec/pet_tracker/pet_tracker_web_check.cr -- \
#     --server PATH_TO_BUILT_web_server --out pet-results/web-live
require "option_parser"
require "../../scripts/cdp_probes/devtools"

module PetTrackerWebCheck
  class StepFailed < Exception
  end

  record Viewport, name : String, width : Int32, height : Int32, mobile : Bool, layout : String

  # The part of a saved record the check reads.
  struct SavedPet
    include JSON::Serializable

    getter name : String = ""
    getter species : String = ""
    getter notes : String = ""
    getter? adopted : Bool = false
  end

  VIEWPORTS = [Viewport.new("desktop", 1440, 900, false, "wide"), Viewport.new("phone", 390, 844, true, "compact")]

  # One running server with its own records directory.
  class Server
    getter port : Int32
    getter data_directory : String
    @log : File
    @process : Process

    def initialize(binary : String, @port : Int32, @data_directory : String)
      @log = File.open(File.join(@data_directory, "server.log"), "w")
      @process = Process.new(binary, ["--port", @port.to_s, "--data", @data_directory], output: @log, error: @log)
      client = HTTP::Client.new("127.0.0.1", @port)
      100.times do
        begin
          return if client.get("/").status.success?
        rescue Socket::ConnectError
        end
        sleep 0.1.seconds
      end
      raise StepFailed.new("server did not answer on port #{@port}")
    end

    def stop : Nil
      @process.terminate rescue nil
      @process.wait rescue nil
      @log.close
    end
  end

  # One headless Chrome with one page.
  class Browser
    getter devtools : CDPProbes::DevTools

    @port : Int32

    def initialize(viewport : Viewport, profile : String)
      chrome = CDPProbes::CHROME_CANDIDATES.find { |path| File::Info.executable?(path) }
      raise StepFailed.new("No Chrome binary found. Set CHROME_BIN.") unless chrome
      @port = 9300 + Random.rand(600)
      @process = Process.new(chrome, ["--headless=new", "--remote-debugging-port=#{@port}", "--user-data-dir=#{profile}",
                                      "--no-first-run", "--disable-background-networking", "--disable-gpu",
                                      "--hide-scrollbars", "about:blank"],
        output: Process::Redirect::Close, error: Process::Redirect::Close)
      @client = HTTP::Client.new("127.0.0.1", @port)
      200.times do
        break if (@client.get("/json/version").status.success? rescue false)
        sleep 0.1.seconds
      end
      target = JSON.parse(@client.exec("PUT", "/json/new?about:blank").body)
      @devtools = CDPProbes::DevTools.new(target["webSocketDebuggerUrl"].as_s)
      @devtools.call("Page.enable")
      @devtools.call("Runtime.enable")
      @devtools.call("Emulation.setDeviceMetricsOverride",
        %({"width":#{viewport.width},"height":#{viewport.height},"deviceScaleFactor":2,"mobile":#{viewport.mobile}}))
      @devtools.set_emulated_media([{name: "prefers-color-scheme", value: "light"}])
    end

    def close : Nil
      @devtools.close rescue nil
      @process.terminate rescue nil
      @process.wait rescue nil
    end
  end

  # The phone list: content inside the 16 px side margin, a tab bar pinned
  # to the bottom, and 44 px header buttons aligned to the margin.
  COMPACT_FRAME = <<-JS.gsub('\n', ' ')
    (() => { const bar = document.querySelector('[role="tablist"]'); const box = bar.getBoundingClientRect();
    const search = byId("search").getBoundingClientRect(); const add = byId("add").getBoundingClientRect(); const theme = byId("theme").getBoundingClientRect();
    return getComputedStyle(bar).position === "fixed" && Math.abs(box.bottom - innerHeight) < 1 && box.width >= innerWidth - 1
      && search.left >= 15.5 && innerWidth - search.right >= 15.5 && add.width >= 44 && add.height >= 44 && theme.width >= 44
      && Math.abs(innerWidth - add.right - 16) < 1 && bar.querySelectorAll("svg").length === 3; })()
    JS

  # The desktop list: the header's border runs the full width and the
  # totals sit directly under the cards.
  WIDE_FRAME = <<-JS.gsub('\n', ' ')
    (() => { const header = document.querySelector(".am-split-view__sidebar").getBoundingClientRect();
    const cards = byId("cards").getBoundingClientRect(); const totals = byId("total:0").getBoundingClientRect();
    return header.right >= innerWidth - 0.5 && totals.top - cards.bottom > 0 && totals.top - cards.bottom <= 40; })()
    JS

  # The phone record: its save button stays in view above the tab bar.
  SAVE_ABOVE_TAB_BAR = <<-JS.gsub('\n', ' ')
    (() => { const save = byId("save").getBoundingClientRect(); const bar = document.querySelector('[role="tablist"]').getBoundingClientRect();
    return save.top >= 0 && save.bottom <= bar.top + 0.5 && bar.top - save.bottom < 40; })()
    JS

  # Exactly one visible "Group size" label on the form.
  GROUP_SIZE_ONCE = <<-JS.gsub('\n', ' ')
    ([...document.querySelectorAll("span")].filter((span) => span.childElementCount <= 1 && span.textContent.trim() === "Group size"
      && span.getBoundingClientRect().width > 1).length === 1)
    JS

  # The editable element of the notes field, and the note the story types.
  NOTES = %(byId("notes").querySelector("[contenteditable]"))
  NOTE  = "Bonded pair"

  # The story, step by step, on one viewport.
  class WalkThroughStory
    getter list_of_results = [] of String

    def initialize(@browser : Browser, @viewport : Viewport, @base_url : String, @out_directory : String)
    end

    private def devtools : CDPProbes::DevTools
      @browser.devtools
    end

    def perform : Nil
      devtools.call("Page.navigate", %({"url":#{@base_url.to_json}}))
      wait_for("the first page", %(document.readyState === "complete" && !!byId("signin")))
      js(%(window.__petTrackerPage = "kept"))
      # The server painted this size's layout first; no patch corrected it.
      step("01-signin", "the demo sign-in shows in the #{@viewport.layout} layout from the first paint",
        %(byId("email").value === "nora@fosternetwork.org" && document.documentElement.dataset.ptLayout === #{@viewport.layout.to_json} && !document.documentElement.dataset.ptRevision))

      click("#signin")
      wait_for("the loading page", %(document.documentElement.dataset.ptPage === "loading" || document.documentElement.dataset.ptPage === "list"))
      step("02-list", "the list shows Mochi and Rocky#{@viewport.mobile ? ", inside the side margin, under a pinned tab bar" : ", with the header full width and the totals under the cards"}",
        %(page() === "list" && !!byId("open:1") && !!byId("open:2") && text().includes("Mochi") && text().includes("Rocky") && #{@viewport.mobile ? COMPACT_FRAME : WIDE_FRAME}))

      click_card("open:1")
      step("03-mochi", "Mochi's record opens#{@viewport.mobile ? ", with Save changes pinned above the tab bar" : ""}",
        %(page() === "edit" && byId("name").value === "Mochi" && #{@viewport.mobile ? SAVE_ABOVE_TAB_BAR : "true"}))

      click("#back")
      step("04-back", "back returns to the list", %(page() === "list" && !!byId("open:1")))

      click("#add")
      wait_for("the add form", %(page() === "add" && !!byId("name")))
      click("#save")
      step("05-validation", "an empty name is refused with an error, and Group size is labeled once", %(page() === "add" && text().includes("Name is required.") && #{GROUP_SIZE_ONCE}))

      click("#name")
      devtools.call("Input.insertText", %({"text":"Pip"}))
      wait_for("the typed name", %(!('ptBusy' in document.documentElement.dataset) && byId("name").value === "Pip" && !text().includes("Name is required.")))
      click(%(#species [role="button"]:nth-of-type(3)))
      wait_for("the Rabbit species", %(document.querySelectorAll('#species [role="button"]')[2].getAttribute("aria-pressed") === "true"))
      # The placeholder describes the empty field. Typing replaces it.
      check("the empty notes field shows its placeholder and holds no text",
        %(#{NOTES}.getAttribute("aria-placeholder") === "Add care notes" && #{NOTES}.textContent === ""))
      click("#notes [contenteditable]")
      devtools.call("Input.insertText", %({"text":#{NOTE.to_json}}))
      wait_for("the typed note", %(#{NOTES}.innerText.trim() === #{NOTE.to_json}))
      click("#save")
      step("06-saved", "Pip the rabbit is saved into the list", %(page() === "list" && !!byId("open:3") && byId("open:3").textContent.includes("Pip") && byId("open:3").textContent.includes("Rabbit") && byId("open:3").innerHTML.includes("rabbit.svg")))

      click(%([id="toggle:3"]))
      step("07-adopted", "Pip's status changes to Adopted", %(byId("toggle:3").getAttribute("aria-label") === "Adopted" && byId("toggle:3").dataset.apRole === "PositiveStatus"))

      js(%(document.querySelectorAll('#filter [role="button"]')[2].scrollIntoView({block: "center"})))
      click(%(#filter [role="button"]:nth-of-type(3)))
      step("08-filter", "the Adopted filter shows only Rocky and Pip", %(!byId("open:1") && !!byId("open:2") && !!byId("open:3")))

      click("#theme")
      step("09-ember", "the theme switches to Ember", %(document.documentElement.dataset.apTheme === "dark" && getComputedStyle(document.body).backgroundColor !== "rgb(255, 255, 255)" && getComputedStyle(document.documentElement).getPropertyValue("--ap-ui-card").trim() === "#231c18"))

      check("the page was patched in place, never reloaded", %(window.__petTrackerPage === "kept"))
    end

    private def step(name : String, claim : String, expression : String) : Nil
      wait_for(claim, expression)
      path = File.join(@out_directory, "#{@viewport.name}-#{name}.png")
      sleep 0.45.seconds # let the step's motion finish before the capture
      File.write(path, devtools.screenshot_png)
      @list_of_results << "PASS #{@viewport.name} #{name}: #{claim} (#{path})"
    end

    private def check(claim : String, expression : String) : Nil
      raise StepFailed.new("#{@viewport.name}: #{claim}") unless js(prelude + expression).try(&.as_bool?)
      @list_of_results << "PASS #{@viewport.name}: #{claim}"
    end

    private def wait_for(claim : String, expression : String) : Nil
      deadline = Time.instant + 10.seconds
      until js(prelude + "(" + expression + ") && !('ptBusy' in document.documentElement.dataset)").try(&.as_bool?)
        raise StepFailed.new("#{@viewport.name}: timed out waiting for #{claim}") if Time.instant > deadline
        sleep 0.05.seconds
      end
    end

    private def prelude : String
      %(const byId = (id) => document.getElementById(id); const page = () => document.documentElement.dataset.ptPage; const text = () => document.body.innerText; )
    end

    private def js(expression : String) : JSON::Any?
      devtools.evaluate("(() => { #{as_function_body(expression)} })()")
    end

    # Keeps the helper declarations and returns the final expression.
    private def as_function_body(expression : String) : String
      if expression.starts_with?(prelude)
        prelude + "return (" + expression.lchop(prelude) + ");"
      else
        "return (" + expression + ");"
      end
    end

    private def click(selector : String) : Nil
      center = devtools.evaluate(%{(() => { const element = document.querySelector(#{selector.to_json}); if (!element) return null; element.scrollIntoView({block: "center"}); const box = element.getBoundingClientRect(); return [box.left + box.width / 2, box.top + box.height / 2]; })()})
      list_of_points = center.try(&.as_a?)
      raise StepFailed.new("#{@viewport.name}: no element for #{selector}") unless list_of_points
      devtools.click_at(list_of_points[0].as_f? || list_of_points[0].as_i.to_f, list_of_points[1].as_f? || list_of_points[1].as_i.to_f)
    end

    # Presses a card away from its buttons: the top left, inside its padding.
    private def click_card(id : String) : Nil
      point = devtools.evaluate(%{(() => { const element = document.getElementById(#{id.to_json}); element.scrollIntoView({block: "center"}); const box = element.getBoundingClientRect(); return [box.left + 8, box.top + 8]; })()})
      list_of_points = point.try(&.as_a?)
      raise StepFailed.new("#{@viewport.name}: no card #{id}") unless list_of_points
      devtools.click_at(list_of_points[0].as_f? || list_of_points[0].as_i.to_f, list_of_points[1].as_f? || list_of_points[1].as_i.to_f)
    end
  end
end

server_binary = ""
out_directory = "pet-results/web-live"
scratch_directory = File.join(Dir.tempdir, "pet-web-check")
OptionParser.parse(ARGV) do |parser|
  parser.on("--server PATH", "Built samples/pet_tracker/web_server.cr") { |text| server_binary = text }
  parser.on("--out DIRECTORY", "Where the screenshots go") { |text| out_directory = text }
  parser.on("--scratch DIRECTORY", "Records and browser profiles") { |text| scratch_directory = text }
end
abort "--server is required" if server_binary.empty?
Dir.mkdir_p(out_directory)

list_of_results = [] of String
failure = nil
PetTrackerWebCheck::VIEWPORTS.each_with_index do |viewport, index|
  run_directory = File.join(scratch_directory, "#{viewport.name}-#{Time.utc.to_unix_ms}")
  Dir.mkdir_p(File.join(run_directory, "profile"))
  port = 4300 + index * 10 + Random.rand(9)
  server = PetTrackerWebCheck::Server.new(server_binary, port, run_directory)
  browser = PetTrackerWebCheck::Browser.new(viewport, File.join(run_directory, "profile"))
  begin
    story = PetTrackerWebCheck::WalkThroughStory.new(browser, viewport, "http://127.0.0.1:#{port}/", out_directory)
    begin
      story.perform
    ensure
      list_of_results.concat(story.list_of_results)
    end
    records = File.read(File.join(run_directory, "records.json"))
    saved_pip = Array(PetTrackerWebCheck::SavedPet).from_json(records).find { |pet| pet.name == "Pip" }
    if saved_pip && saved_pip.adopted? && saved_pip.species == "Rabbit" && saved_pip.notes == PetTrackerWebCheck::NOTE
      list_of_results << "PASS #{viewport.name}: records.json holds Pip the rabbit, adopted, with the typed note alone"
    else
      raise PetTrackerWebCheck::StepFailed.new("#{viewport.name}: records.json lacks an adopted rabbit named Pip with the note #{PetTrackerWebCheck::NOTE.inspect}: #{records}")
    end
  rescue error : PetTrackerWebCheck::StepFailed
    failure = error.message
    shot = File.join(out_directory, "#{viewport.name}-failure.png")
    File.write(shot, browser.devtools.screenshot_png) rescue nil
  ensure
    browser.close
    server.stop
  end
  break if failure
end

list_of_results.each { |line| STDOUT.puts line }
if message = failure
  STDOUT.puts "FAIL #{message}"
  exit 1
end
STDOUT.puts "Pet Tracker live web check passed: #{list_of_results.size} checks at #{PetTrackerWebCheck::VIEWPORTS.size} sizes"
