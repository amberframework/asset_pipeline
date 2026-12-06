# Builds the catalog pages of the value roll and stroke draw effects
# (BUILD_PLAN C3): the stepper's value roll, the drawn check mark (survey
# row 51) and the rolling number (rows 09 and 32). One page each under
# docs/web-design-system/catalog/effects/, with live demos rendered by
# `UI::Web::Renderer`, the timing tokens, the Reduce Motion form, the native
# and Linux forms, and the gate numbers the lanes measured
# (value-motion-measured.json beside the pages).
#
# Regenerate with `crystal-alpha run scripts/regenerate_value_motion_catalog.cr`;
# spec/web/ui/effects/value_motion_catalog_spec.cr fails when a committed
# page drifts.

require "html"
require "json"
require "../src/ui"

module ValueMotionCatalog
  OUTPUT_DIRECTORY = File.expand_path("../docs/web-design-system/catalog/effects", __DIR__)
  MEASURED_PATH    = File.join(OUTPUT_DIRECTORY, "value-motion-measured.json")

  # One measured gate, as the lanes reported it.
  struct MeasuredGate
    include JSON::Serializable

    getter gate : String = ""
    getter limit : String = ""
    getter web : String = ""
    getter macos : String = ""
  end

  # The gate numbers of one page, keyed by page slug in the measured file.
  struct MeasuredPage
    include JSON::Serializable

    getter measured_on : String = ""
    getter list_of_gates : Array(MeasuredGate) = [] of MeasuredGate
  end

  # The measured file: where and when the numbers were taken, and each page's gates.
  struct MeasuredFile
    include JSON::Serializable

    getter source : String = ""
    getter pages : Hash(String, MeasuredPage) = {} of String => MeasuredPage

    def self.load : MeasuredFile
      return from_json(%({})) unless File.exists?(MEASURED_PATH)
      from_json(File.read(MEASURED_PATH))
    end
  end

  # One live demo on a page.
  record Demo, title : String, note : String, html : String

  # One row of a page's timing table.
  record TimingRow, what : String, token : String, value : String

  # Everything one page shows.
  record Entry,
    slug : String,
    survey_rows : String,
    title : String,
    lede : String,
    list_of_demos : Array(Demo),
    list_of_timing_rows : Array(TimingRow),
    states : String,
    reduced_motion : String,
    native : String,
    linux : UI::Effect::LinuxFallback,
    web_only : String,
    script : String

  def self.render(view : UI::View) : String
    UI::Web::Renderer.new.render(view)
  end

  def self.motion : UI::Motion
    UI::Motion.default
  end

  def self.ms(span : Time::Span) : String
    "#{span.total_milliseconds.round.to_i} ms"
  end

  def self.stepper(value : Float64, maximum : Float64, element_id : String, label : String,
                   direction : UI::Effects::DigitRoll::Direction = UI::Effects::DigitRoll::Direction::FollowChange,
                   step : Float64 = 1.0, wraps : Bool = false) : String
    view = UI::Stepper.new(0.0, maximum, value)
    view.id = element_id
    view.label = label
    view.step_value = step
    view.wraps = wraps
    view.roll_direction = direction
    render(view)
  end

  def self.checkbox(label : String, is_checked : Bool, element_id : String) : String
    view = UI::Checkbox.new(label, is_checked)
    view.id = element_id
    render(view)
  end

  def self.price(text : String, element_id : String, font_size : Float64) : String
    label = UI::Label.new(text).with_effect(UI::Effects::DigitRoll.new)
    label.id = element_id
    label.font = UI::Font.new(size: font_size, weight: :bold)
    render(label)
  end

  def self.list_of_entries : Array(Entry)
    roll = UI::Effects::DigitRoll.new
    snappy = motion.spring_snappy
    smooth = motion.spring_smooth

    steppers = String.build do |io|
      io << %(<div style="display: flex; flex-direction: column; gap: 18px; align-items: flex-start">)
      io << stepper(9.0, 99.0, "stepper-follow", "Guests")
      io << stepper(9.0, 99.0, "stepper-up", "Always up", :up)
      io << stepper(9.0, 99.0, "stepper-down", "Always down", :down)
      io << %(</div>)
    end
    special = String.build do |io|
      io << %(<div style="display: flex; flex-direction: column; gap: 18px; align-items: flex-start">)
      io << stepper(2.5, 10.0, "stepper-half", "Hours", step: 0.5)
      io << stepper(9.0, 12.0, "stepper-wrap", "Month (wraps)", wraps: true)
      io << %(</div>)
    end

    checks = String.build do |io|
      io << %(<div style="display: flex; flex-direction: column; gap: 6px; align-items: flex-start">)
      io << checkbox("Email me updates", true, "check-email")
      io << checkbox("Share with the team", false, "check-share")
      io << %(<p id="check-share-message" role="alert" hidden style="margin: 0 0 0 26px; color: var(--ap-color-danger)">Could not reach the server. The box is back as it was; try again.</p>)
      disabled = UI::Toggle.new("Locked by your admin", true)
      disabled.style = UI::ToggleStyle::Checkbox
      disabled.disabled = true
      io << render(disabled)
      io << %(</div>)
    end

    prices = String.build do |io|
      io << %(<div style="display: flex; flex-direction: column; gap: 16px; align-items: flex-start">)
      io << %(<div role="radiogroup" aria-label="Billing period" data-price-period style="display: inline-flex; border: 1px solid var(--ap-color-border-default); border-radius: var(--ap-radius-pill); overflow: hidden">)
      io << %(<button type="button" role="radio" aria-checked="true" data-period="monthly" style="font: inherit; border: 0; min-height: 44px; padding: 0 18px; cursor: pointer; background: var(--ap-color-brand-primary); color: var(--ap-color-text-inverse)">Monthly</button>)
      io << %(<button type="button" role="radio" aria-checked="false" data-period="yearly" style="font: inherit; border: 0; min-height: 44px; padding: 0 18px; cursor: pointer; background: transparent; color: var(--ap-color-text-primary)">Yearly (save 20%)</button>)
      io << %(</div>)
      io << %(<div style="display: flex; gap: 32px; align-items: baseline">)
      io << %(<div><div style="color: var(--ap-color-text-secondary)">Starter, per month</div>) << price("$45", "price-starter", 40.0) << %(</div>)
      io << %(<div><div style="color: var(--ap-color-text-secondary)">Team, per month</div>) << price("$129", "price-team", 40.0) << %(</div>)
      io << %(</div></div>)
    end
    counter = String.build do |io|
      io << %(<div style="display: flex; gap: 16px; align-items: center">)
      io << price("1,998", "counter", 32.0)
      io << %(<button type="button" data-count="1" style="font: inherit; min-height: 44px; padding: 0 16px; cursor: pointer">Add one</button>)
      io << %(<button type="button" data-count="-1" style="font: inherit; min-height: 44px; padding: 0 16px; cursor: pointer">Take one away</button>)
      io << %(</div>)
    end

    [
      Entry.new(
        slug: "stepper-roll", survey_rows: "none (catalog item)", title: "Stepper value roll",
        lede: "The stepper's value rolls like the wheels of a combination lock. Plus rolls the digits up and minus rolls them down, and the new digit leans in from the side of the button you pressed. Only the digits that change move.",
        list_of_demos: [
          Demo.new("Roll direction", "Follow the button (the default), always up, always down: <code>roll_direction</code>.", steppers),
          Demo.new("Decimals and wrapping", "A 0.5 step shows one decimal; a wrapping stepper rolls on from 12 to 0, the way the button points.", special),
        ],
        list_of_timing_rows: [
          TimingRow.new("Each changed digit", "spring-snappy", "response #{snappy.response_seconds} s, damping fraction #{snappy.damping_fraction}: 90 % of the roll at #{(snappy.seconds_to_reach(0.9) * 1000).round.to_i} ms, settled at #{snappy.settle_ms} ms"),
          TimingRow.new("Press on a button", "duration-fast", "#{ms(motion.duration_fast)} color, from the first frame"),
        ],
        states: "Rest, hover and press on each button as any button. The value rolls on each step; a button at the limit is disabled (unless the stepper wraps).",
        reduced_motion: "The changed digits cross-fade over 100 ms; nothing moves.",
        native: "macOS: an NSStepper with the value beside it; each digit is a shape layer drawn from the font's outline, moved by a CASpringAnimation on spring-snappy and clipped to the line. iOS: SwiftUI's Stepper with the value rolling through contentTransition(.numericText), counting down when it decreases.",
        linux: roll.linux_fallback,
        web_only: "None. The web rolls each digit with transform and opacity, so the compositor runs it.",
        script: ""),
      Entry.new(
        slug: "51-drawn-check-mark", survey_rows: "51", title: "Drawn check mark",
        lede: "The checkbox's check mark draws itself like a pen stroke when you check it, and undraws when you clear it. After a failed action the mark undraws slowly enough to see, and the box takes the error color.",
        list_of_demos: [
          Demo.new("Check and clear", "The second box's action fails, so its mark goes back. The third is disabled.", checks),
        ],
        list_of_timing_rows: [
          TimingRow.new("Draw in", "spring-smooth in duration-base", "the spring's curve (settled at #{smooth.settle_ms} ms) fitted into the #{ms(motion.duration_base)} success window"),
          TimingRow.new("Undraw after a failure", "ease-out over duration-slow", "#{ms(motion.duration_slow)}, still moving at 300 ms (90 % of the way at 311 ms)"),
          TimingRow.new("Box fill and border", "duration-fast, ease-out", ms(motion.duration_fast)),
          TimingRow.new("Press", "spring-interactive", "scale to 0.95, color in the first frame"),
        ],
        states: "Hover darkens the border. Press darkens the fill and scales the box to 0.95. Checked: accent fill and border, the mark draws in. Focus: the focus ring around the box. Disabled: half opacity. Error: the mark undraws and the border turns red.",
        reduced_motion: "The mark cross-fades in and out over 100 ms instead of drawing.",
        native: "macOS: still an NSButton checkbox (click, Space, focus ring and VoiceOver are AppKit's), with the box drawn in layers over a clear box image and the mark a CAShapeLayer whose strokeEnd moves on a keyframe animation of the same spring curve. iOS: the system switch, as SwiftUI's checkbox style falls back to it.",
        linux: UI::Effect::LinuxFallback.new(
          static_look: "the checkbox's own mark, shown at once",
          gtk_technique: "GskPathMeasure draws part of the path in the snapshot, driven by an AdwTimedAnimation"),
        web_only: "None.",
        script: CHECK_FAILURE_SCRIPT),
      Entry.new(
        slug: "09-32-rolling-price", survey_rows: "09 and 32", title: "Rolling price",
        lede: "A price, count or balance rolls to its new value like an odometer: switch the billing period and each digit that changes rolls, up when the number grows and down when it shrinks. The text stays real, so screen readers read the price.",
        list_of_demos: [
          Demo.new("Monthly and yearly", "<code>UI::Label.new(\"$45\").with_effect(UI::Effects::DigitRoll.new)</code>; set the label's text and it rolls.", prices),
          Demo.new("A counter", "Matched from the right: 1,999 to 2,000 rolls four wheels; the comma stays.", counter),
        ],
        list_of_timing_rows: [
          TimingRow.new("Each changed character", "spring-snappy", "90 % of the roll at #{(snappy.seconds_to_reach(0.9) * 1000).round.to_i} ms, settled at #{snappy.settle_ms} ms"),
        ],
        states: "No states of its own: it rolls when its label's text changes.",
        reduced_motion: "The changed characters cross-fade over 100 ms; nothing moves.",
        native: "macOS: the AppKit label keeps its text (for VoiceOver and layout) in a clear color, and the roll draws each character as a shape layer from the font's outline, moved by a CASpringAnimation. iOS: the label keeps its static look (its text changes at once).",
        linux: roll.linux_fallback,
        web_only: "The signature pricing card (the springy overshoot and the card look) is a premium effect (P2); this core roll is the mechanism it builds on.",
        script: PRICE_SCRIPT),
    ]
  end

  CHECK_FAILURE_SCRIPT = <<-JS
    <script type="module">
      // The "Share with the team" box runs an action that fails, as the web
      // runtime does it: pending, busy at 80 ms, then the old value back
      // with the error state (the mark undraws over the revert window).
      // `data-fail-after` on the input sets when it fails (700 ms here; the
      // latency lane fails it 40 ms in, while the mark is still drawing).
      const box = document.querySelector("#check-share input");
      const message = document.getElementById("check-share-message");
      box.addEventListener("change", () => {
        message.hidden = true;
        box.removeAttribute("data-ap-state");
        if (!box.checked) return;
        box.setAttribute("data-ap-state", "pending");
        setTimeout(() => box.getAttribute("data-ap-state") === "pending" && box.setAttribute("data-ap-state", "busy"), 80);
        setTimeout(() => {
          box.checked = false;
          box.setAttribute("data-ap-state", "error");
          message.hidden = false;
        }, Number(box.dataset.failAfter || 700));
      });
    </script>
    JS

  PRICE_SCRIPT = <<-JS
    <script type="module">
      // The billing switch sets each price label's text; the digit roll
      // (ap-controls.js) rolls the characters that changed.
      const prices = { monthly: { starter: "$45", team: "$129" }, yearly: { starter: "$36", team: "$99" } };
      for (const button of document.querySelectorAll("[data-price-period] [data-period]")) {
        button.addEventListener("click", () => {
          for (const other of document.querySelectorAll("[data-price-period] [data-period]")) {
            const chosen = other === button;
            other.setAttribute("aria-checked", String(chosen));
            other.style.background = chosen ? "var(--ap-color-brand-primary)" : "transparent";
            other.style.color = chosen ? "var(--ap-color-text-inverse)" : "var(--ap-color-text-primary)";
          }
          const period = prices[button.dataset.period];
          document.getElementById("price-starter").textContent = period.starter;
          document.getElementById("price-team").textContent = period.team;
        });
      }
      let count = 1998;
      for (const button of document.querySelectorAll("[data-count]")) {
        button.addEventListener("click", () => {
          count += Number(button.dataset.count);
          document.getElementById("counter").textContent = count.toLocaleString("en-US");
        });
      }
    </script>
    JS

  STYLE = <<-CSS
    :root { font-family: var(--ap-font-sans); color: var(--ap-color-text-primary); background: var(--ap-color-surface-canvas); }
    body { margin: 0; background: var(--ap-color-surface-canvas); }
    main { width: min(100%, 75vw); margin: 0 auto; padding: var(--ap-space-8) 0 var(--ap-space-16); }
    @media (max-width: 720px) { main { width: auto; padding: var(--ap-space-6) var(--ap-space-4); } }
    h1 { font-size: var(--ap-type-headline-size); margin: 0 0 var(--ap-space-2); }
    h2 { font-size: var(--ap-type-title-size); margin: 0; }
    .lede, .prose { color: var(--ap-color-text-secondary); max-width: 70ch; }
    .lede { margin: 0 0 var(--ap-space-8); }
    nav.effects { display: flex; flex-wrap: wrap; gap: var(--ap-space-2) var(--ap-space-4); margin: 0 0 var(--ap-space-6); font-size: var(--ap-type-caption-size); }
    .demos { display: grid; grid-template-columns: repeat(auto-fill, minmax(min(100%, 30rem), 1fr)); gap: var(--ap-space-6); margin-bottom: var(--ap-space-8); }
    .demo { background: var(--ap-color-surface-panel); border: 1px solid var(--ap-color-border-subtle); border-radius: var(--ap-radius-card); padding: var(--ap-space-6); display: flex; flex-direction: column; gap: var(--ap-space-4); min-height: 12rem; }
    .demo > p { margin: 0; color: var(--ap-color-text-secondary); }
    .stage { flex: 1; display: flex; align-items: center; justify-content: flex-start; padding: var(--ap-space-6) var(--ap-space-2); overflow: hidden; }
    table { border-collapse: collapse; width: 100%; margin: 0 0 var(--ap-space-8); }
    th, td { text-align: left; padding: var(--ap-space-2) var(--ap-space-3); border-bottom: 1px solid var(--ap-color-border-subtle); vertical-align: top; }
    th { font-weight: 600; color: var(--ap-color-text-secondary); width: 14rem; }
    code { font-family: var(--ap-font-mono); font-size: 0.92em; }
  CSS

  def self.escape(text : String) : String
    HTML.escape(text)
  end

  def self.page(entry : Entry, entries : Array(Entry), measured : MeasuredFile) : String
    String.build do |io|
      io << "<!doctype html>\n<html lang=\"en\">\n<head>\n<meta charset=\"utf-8\">\n"
      io << "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">\n"
      io << "<title>" << escape(entry.title) << "</title>\n"
      io << "<!-- GENERATED by scripts/regenerate_value_motion_catalog.cr. Do not edit by hand. -->\n"
      io << "<link rel=\"stylesheet\" href=\"../../../../src/ui/design_tokens/dist/web_tokens.css\">\n"
      io << "<link rel=\"stylesheet\" href=\"../../../../public/css/ap-controls.css\">\n"
      io << "<style>\n" << STYLE << "\n</style>\n</head>\n<body>\n<main>\n"
      io << "<nav class=\"effects\" aria-label=\"Value motion effects\">"
      entries.each do |other|
        if other.slug == entry.slug
          io << "<strong>" << escape(other.title) << "</strong>"
        else
          io << "<a href=\"" << other.slug << ".html\">" << escape(other.title) << "</a>"
        end
      end
      io << "</nav>\n"
      io << "<h1>" << escape(entry.title) << "</h1>\n"
      io << "<p class=\"lede\">" << escape(entry.lede) << " Survey rows: " << escape(entry.survey_rows) << ".</p>\n"
      io << "<div class=\"demos\">\n"
      entry.list_of_demos.each do |demo|
        io << "<section class=\"demo\"><h2>" << escape(demo.title) << "</h2><p>" << demo.note << "</p>"
        io << "<div class=\"stage\">" << demo.html << "</div></section>\n"
      end
      io << "</div>\n"
      io << "<h2>Timing</h2>\n<table><tbody>\n"
      entry.list_of_timing_rows.each do |row|
        io << "<tr><th>" << escape(row.what) << "</th><td><code>" << escape(row.token) << "</code></td><td>" << escape(row.value) << "</td></tr>\n"
      end
      io << "</tbody></table>\n"
      io << "<h2>Behavior</h2>\n<table><tbody>\n"
      rows = [
        {"States", entry.states},
        {"Reduce Motion", entry.reduced_motion},
        {"Where it runs", "Render server (Core Animation) and the compositor: no main-thread work per frame."},
        {"macOS and iOS", entry.native},
        {"Linux (native)", "Static look: #{entry.linux.static_look}. Once a GTK renderer exists: #{entry.linux.gtk_technique}."},
        {"Android and watchOS", "The static look."},
        {"Web only", entry.web_only},
      ]
      rows.each { |label, text| io << "<tr><th>" << escape(label) << "</th><td>" << escape(text) << "</td></tr>\n" }
      io << "</tbody></table>\n"
      io << "<h2>Gate numbers</h2>\n"
      if measured_page = measured.pages[entry.slug]?
        io << "<p class=\"prose\">Measured " << escape(measured_page.measured_on) << ".</p>\n"
        io << "<table><thead><tr><th>Gate</th><th>Limit</th><th>Web</th><th>macOS</th></tr></thead><tbody>\n"
        measured_page.list_of_gates.each do |gate|
          io << "<tr><td>" << escape(gate.gate) << "</td><td>" << escape(gate.limit) << "</td><td>" << escape(gate.web) << "</td><td>" << escape(gate.macos) << "</td></tr>\n"
        end
        io << "</tbody></table>\n"
      else
        io << "<p class=\"prose\">Not measured yet.</p>\n"
      end
      io << "</main>\n"
      io << entry.script << "\n" unless entry.script.empty?
      io << "<script type=\"module\" src=\"../../../../public/js/ap-controls.js\"></script>\n</body>\n</html>\n"
    end
  end

  # Every page, by file name.
  def self.pages : Hash(String, String)
    entries = list_of_entries
    measured = MeasuredFile.load
    entries.to_h { |entry| {"#{entry.slug}.html", page(entry, entries, measured)} }
  end
end
