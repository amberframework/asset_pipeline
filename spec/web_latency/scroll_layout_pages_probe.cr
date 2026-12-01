# The web lane for the scroll and grid layout wave (BUILD_PLAN C7): on each
# of the wave's pages under docs/web-design-system/catalog/effects/, the
# renderer main thread's time per refresh interval while every scroller on
# the page scrolls down and back, its stretches of work longer than one
# measured refresh interval (web_frame_gate.cr), long animation frames, and
# the layouts the pages promise: masonry cards packed with no overlap, the
# collapsing header's height, title scale and tint at known offsets, scroll
# snap resting on its points (mandatory) or where it stopped (proximity),
# the padded snap point, and the round() and mod() math.
#
# Built and run by spec/web_latency/run_scroll_layout_pages_lane.rb, which
# pins and verifies Chrome for Testing; gates are in
# scroll_layout_thresholds.yml.

require "http/server"
require "json"
require "option_parser"
require "../../scripts/cdp_probes/devtools"
require "./web_frame_gate"

module ScrollLayoutPagesProbe
  REPO_ROOT  = File.expand_path("../..", __DIR__)
  PAGES_PATH = "/docs/web-design-system/catalog/effects"
  # The folders the server reads: the pages, and the portrait they show.
  LIST_OF_SERVED_PREFIXES = ["/docs/web-design-system/catalog/effects/", "/public/js/"]
  LIST_OF_PAGES           = {"03-masonry-grid", "25-collapsing-header", "39-scroll-snap", "54-css-math", "69-scroll-padding"}
  TRACE_CATEGORIES        = ["toplevel", "devtools.timeline", "disabled-by-default-devtools.timeline"]
  CONTENT_TYPES           = {".html" => "text/html; charset=utf-8", ".js" => "text/javascript; charset=utf-8", ".jpg" => "image/jpeg", ".json" => "application/json"}

  struct TraceArguments
    include JSON::Serializable
    @[JSON::Field(key: "name")]
    getter thread_name : String? = nil
  end

  struct TraceEvent
    include JSON::Serializable
    @[JSON::Field(key: "name")]
    getter event_name : String = ""
    @[JSON::Field(key: "ph")]
    getter phase : String = ""
    @[JSON::Field(key: "ts")]
    getter timestamp_us : Float64 = 0.0
    @[JSON::Field(key: "dur")]
    getter duration_us : Float64 = 0.0
    getter pid : Int64 = 0
    getter tid : Int64 = 0
    getter args : TraceArguments? = nil
  end

  struct TracingChunk
    include JSON::Serializable

    struct Params
      include JSON::Serializable
      getter value : Array(TraceEvent) = [] of TraceEvent
    end

    getter params : Params = Params.from_json(%({}))
  end

  # The reply to the frame-interval `Runtime.evaluate`.
  struct IntervalAnswer
    include JSON::Serializable

    struct RemoteObject
      include JSON::Serializable
      getter value : Float64 = -1.0
    end

    struct EvaluateResult
      include JSON::Serializable
      getter result : RemoteObject = RemoteObject.from_json(%({}))
    end

    getter result : EvaluateResult = EvaluateResult.from_json(%({}))
  end

  # The reply to the checks `Runtime.evaluate`.
  struct ChecksAnswer
    include JSON::Serializable

    struct RemoteObject
      include JSON::Serializable
      getter value : Hash(String, Bool) = {} of String => Bool
    end

    struct EvaluateResult
      include JSON::Serializable
      getter result : RemoteObject = RemoteObject.from_json(%({}))
    end

    getter result : EvaluateResult = EvaluateResult.from_json(%({}))
  end

  # The reply to `Page.addScriptToEvaluateOnNewDocument`.
  struct ScriptAnswer
    include JSON::Serializable

    struct Result
      include JSON::Serializable
      getter identifier : String = ""
    end

    getter result : Result = Result.from_json(%({}))
  end

  # What one page measured.
  class PageResult
    include JSON::Serializable

    property frames : Int32 = 0
    property main_thread_p95_ms : Float64 = -1.0
    # The busiest refresh interval, recorded, not gated.
    property main_thread_max_ms : Float64 = -1.0
    # Stretches of main-thread work longer than one refresh interval, and
    # the longest stretch.
    property frames_over_refresh : Int32 = -1
    property longest_work_ms : Float64 = -1.0
    property long_animation_frames : Int32 = -1
    # The collapsing header page only: the same scroll traced with the
    # runtime's scroll fallback driving the header (-1 elsewhere).
    property fallback_main_thread_p95_ms : Float64 = -1.0
    property fallback_frames_over_refresh : Int32 = -1
    property checks_by_name : Hash(String, Bool) = {} of String => Bool

    def initialize
    end
  end

  class LaneResult
    include JSON::Serializable

    property pages_by_name : Hash(String, PageResult) = {} of String => PageResult
    # The worst page for each gate, so the thresholds read one number.
    property worst_main_thread_p95_ms : Float64 = -1.0
    property worst_frames_over_refresh : Int32 = -1
    property worst_long_animation_frames : Int32 = -1
    # The refresh interval of the display under test (requestAnimationFrame
    # median): the deadline of the dropped-frame rule and the length of each
    # main-thread bin.
    property refresh_interval_ms : Float64 = -1.0
    # Whether this Chrome runs scroll-driven animations, grid masonry and
    # the CSS math functions (recorded: each decides which path a page took).
    property supports_by_feature : Hash(String, Bool) = {} of String => Bool
    property checks_by_name : Hash(String, Bool) = {} of String => Bool

    def initialize
    end
  end

  class PagesServer
    getter port : Int32

    def initialize
      @server = HTTP::Server.new { |context| handle(context) }
      @port = @server.bind_tcp("127.0.0.1", 0).port
    end

    def start : Nil
      spawn { @server.listen }
    end

    def close : Nil
      @server.close
    end

    private def handle(context : HTTP::Server::Context) : Nil
      path = context.request.path
      file = File.join(REPO_ROOT, path)
      if LIST_OF_SERVED_PREFIXES.any? { |prefix| path.starts_with?(prefix) } && !path.includes?("..") && File.file?(file)
        context.response.content_type = CONTENT_TYPES[File.extname(file)]? || "application/octet-stream"
        context.response.print(File.read(file))
      else
        context.response.status = :not_found
      end
    end
  end

  struct PageTarget
    include JSON::Serializable
    @[JSON::Field(key: "webSocketDebuggerUrl")]
    getter web_socket_debugger_url : String
  end

  class Browser
    getter devtools : CDPProbes::DevTools

    def initialize(chrome : String, @profile_dir : String)
      Dir.mkdir_p(@profile_dir)
      @process = Process.new(chrome, [
        "--headless", "--remote-debugging-port=0", "--user-data-dir=#{@profile_dir}",
        "--no-first-run", "--disable-background-networking", "--disable-extensions",
        "--window-size=1600,1000", "about:blank",
      ], output: Process::Redirect::Close, error: Process::Redirect::Close)
      @devtools = connect(HTTP::Client.new("127.0.0.1", devtools_port))
    end

    private def devtools_port : Int32
      port_file = File.join(@profile_dir, "DevToolsActivePort")
      200.times do
        raise "Chrome exited before it wrote #{port_file}" if @process.terminated?
        if File.exists?(port_file)
          if port = File.read_lines(port_file).first?.try(&.to_i?)
            return port
          end
        end
        sleep(100.milliseconds)
      end
      raise "Chrome never wrote #{port_file}"
    end

    private def connect(client : HTTP::Client) : CDPProbes::DevTools
      200.times do
        begin
          response = client.exec("PUT", "/json/new?about:blank")
          return CDPProbes::DevTools.new(PageTarget.from_json(response.body).web_socket_debugger_url) if response.status.success?
        rescue IO::Error | Socket::Error
          # DevTools is still starting.
        end
        sleep(100.milliseconds)
      end
      raise "Chrome DevTools never became ready"
    end

    def close : Nil
      @devtools.close
      @process.terminate unless @process.terminated?
      @process.wait
      FileUtils.rm_rf(@profile_dir)
    end
  end

  SUPPORTS_SCRIPT = <<-JS
    ({
      "animation-timeline: scroll()": CSS.supports("animation-timeline: scroll()"),
      "grid-template-rows: masonry": CSS.supports("grid-template-rows: masonry"),
      "display: grid-lanes": CSS.supports("display: grid-lanes"),
      "round()": CSS.supports("width: round(1px, 1px)"),
      "mod()": CSS.supports("width: mod(1px, 1px)"),
    })
    JS

  # Scrolls every scroller on the page down and back, smoothly, so the
  # traced window holds the layouts running. Resolves after both legs.
  SCROLL_SCRIPT = <<-JS
    (async () => {
      const scrollers = [...document.querySelectorAll("[data-ap-collapsing-scroller], [data-ap-snap-align]")];
      const wait = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
      for (const leg of ["forward", "back"]) {
        for (const el of scrollers) {
          const sideways = getComputedStyle(el).overflowX === "auto";
          const far = sideways ? el.scrollWidth : el.scrollHeight;
          el.scrollTo({ [sideways ? "left" : "top"]: leg === "forward" ? far : 0, behavior: "smooth" });
        }
        window.scrollTo({ top: leg === "forward" ? document.body.scrollHeight : 0, behavior: "smooth" });
        await wait(1200);
      }
      return scrollers.length;
    })()
    JS

  # Waits two frames and then long enough for a snap after a scripted
  # scroll to finish, so the position read next is where it rests.
  SETTLE = "await new Promise((r) => requestAnimationFrame(() => requestAnimationFrame(r))); await new Promise((r) => setTimeout(r, 700));"

  # Reports scroll timelines unsupported to the page's scripts, so the
  # runtime's scroll fallback runs.
  FALLBACK_SCRIPT = <<-JS
  (() => {
    const supports = CSS.supports.bind(CSS);
    CSS.supports = (...args) => (args.join(":").includes("animation-timeline") ? false : supports(...args));
  })();
  JS

  CHECKS_SCRIPT = <<-JS
    (async () => {
      const checks = {};
      const page = document.querySelector("main.catalog").id;
      const near = (a, b, tolerance) => Math.abs(a - b) <= tolerance;
      if (page === "effect-03-masonry") {
        const grid = document.querySelector('[data-ap-packing="masonry"]');
        const cards = [...document.querySelectorAll('[data-testid^="masonry-card-"]')].map((c) => c.getBoundingClientRect());
        checks["masonry: all nine cards are drawn"] = cards.length === 9;
        let overlap = false;
        for (let i = 0; i < cards.length; i++) for (let j = i + 1; j < cards.length; j++) {
          const a = cards[i], b = cards[j];
          if (a.left < b.right - 0.5 && b.left < a.right - 0.5 && a.top < b.bottom - 0.5 && b.top < a.bottom - 0.5) overlap = true;
        }
        checks["masonry: no two cards overlap"] = !overlap;
        // Rows lined up to their tallest card need 120 + 136 + 100 plus two
        // 12 px gaps (380 px); packed columns need less.
        checks["masonry: the cards pack shorter than lined-up rows"] = grid.getBoundingClientRect().height < 379;
        checks["masonry: the cards sit in three columns"] = new Set(cards.map((c) => Math.round(c.left))).size === 3;
      }
      if (page === "effect-25-collapsing-header") {
        const scroller = document.querySelector("[data-ap-collapsing-scroller]");
        const header = scroller.querySelector("[data-ap-collapsing-header]");
        const title = header.querySelector("[data-ap-header-title]");
        scroller.scrollTop = 0; #{SETTLE}
        const fullTitle = title.getBoundingClientRect().height;
        const visible = () => header.getBoundingClientRect().bottom - scroller.getBoundingClientRect().top;
        const tint = () => parseFloat(getComputedStyle(header, "::before").opacity);
        checks["header: expanded, 152 px of bar at rest"] = near(visible(), 152, 1);
        checks["header: no tint at rest"] = tint() < 0.02;
        scroller.scrollTop = 44; #{SETTLE}
        checks["header: half collapsed at 44 px, 108 px of bar"] = near(visible(), 108, 1);
        checks["header: the title is scaled to 0.84 at 44 px"] = near(title.getBoundingClientRect().height / fullTitle, 1 - 0.5 * (1 - 0.6875), 0.02);
        checks["header: the tint is half in at 44 px"] = near(tint(), 0.5, 0.05);
        scroller.scrollTop = 300; #{SETTLE}
        checks["header: compact, 64 px of bar past 88 px"] = near(visible(), 64, 1);
        checks["header: the title is scaled to 22/32 when compact"] = near(title.getBoundingClientRect().height / fullTitle, 0.6875, 0.02);
        checks["header: fully tinted when compact"] = tint() > 0.98;
        scroller.scrollTop = 0; #{SETTLE}
        checks["header: scrolling back expands it again"] = near(visible(), 152, 1);
      }
      if (page === "effect-39-scroll-snap") {
        const mandatory = document.querySelector('[data-testid="snap-mandatory"]');
        const proximity = document.querySelector('[data-testid="snap-proximity"]');
        mandatory.scrollTop = 150; #{SETTLE}
        checks["snap: mandatory rests on the next section (240) from 150"] = near(mandatory.scrollTop, 240, 1);
        mandatory.scrollTop = 0; #{SETTLE}
        proximity.scrollTop = 120; #{SETTLE}
        checks["snap: proximity rests where it stopped, halfway between sections"] = near(proximity.scrollTop, 120, 1);
        proximity.scrollTop = 0; #{SETTLE}
      }
      if (page === "effect-69-scroll-padding") {
        const carousel = document.querySelector('[data-testid="scroll-padding-carousel"]');
        carousel.scrollLeft = 300; #{SETTLE}
        checks["padding: the carousel rests 10 px short of panel two (370)"] = near(carousel.scrollLeft, 370, 1);
        const second = carousel.firstElementChild.children[1].getBoundingClientRect();
        checks["padding: panel two starts 10 px in from the edge"] = near(second.left - carousel.getBoundingClientRect().left, 10, 1);
        carousel.scrollLeft = 0; #{SETTLE}
      }
      if (page === "effect-54-css-math") {
        const tiles = [...document.querySelectorAll(".ap-cycle-hue")];
        const colors = tiles.map((t) => getComputedStyle(t).backgroundColor);
        checks["math: twelve utility tiles are drawn"] = tiles.length === 12;
        checks["math: mod() repeats the six hues (tile 7 matches tile 1)"] = colors[6] === colors[0] && colors[11] === colors[5];
        checks["math: the six hues differ"] = new Set(colors.slice(0, 6)).size === 6;
        const fluid = document.querySelector("[data-fluid-demo]");
        const padding = parseFloat(getComputedStyle(fluid).paddingTop);
        checks["math: round() snaps the fluid padding to 2 px"] = near(padding / 2, Math.round(padding / 2), 0.001);
        checks["math: the fluid padding is 1rem + 3vw, rounded"] = near(padding, 16 + 0.03 * document.documentElement.clientWidth, 1);
        const computed = [...document.querySelectorAll('[data-testid^="math-tile-"]')].map((t) => getComputedStyle(t).backgroundColor);
        checks["math: the Crystal-computed tiles match the CSS hues"] = computed.length === 12 && computed.every((c, i) => c === colors[i]);
      }
      return checks;
    })()
    JS

  class MeasureScrollLayoutPages
    @result = LaneResult.new

    def initialize(@devtools : CDPProbes::DevTools, @base_url : String)
    end

    def perform : LaneResult
      @devtools.call("Page.enable")
      @devtools.call("Runtime.enable")
      @devtools.call("Emulation.setDeviceMetricsOverride", {width: 1600, height: 1000, deviceScaleFactor: 1, mobile: false}.to_json)
      open_page(LIST_OF_PAGES.first)
      @result.refresh_interval_ms = measure_refresh_interval
      @result.supports_by_feature = evaluate_as(Hash(String, Bool), SUPPORTS_SCRIPT)
      LIST_OF_PAGES.each { |page| @result.pages_by_name[page] = measure(page) }
      summarize
      @result
    end

    private def measure(page : String) : PageResult
      result = PageResult.new
      open_page(page)
      evaluate(%(globalThis.__loaf = []; new PerformanceObserver((list) => { for (const e of list.getEntries()) __loaf.push(e.startTime); }).observe({ type: "long-animation-frame", buffered: true }); true))
      sleep(300.milliseconds)
      # Loading the document is not the layout's cost, so it is not traced;
      # the scrolling is.
      start_trace
      evaluate(%(globalThis.__traceStart = performance.now(); true))
      evaluate_promise(SCROLL_SCRIPT)
      cost = stop_trace(refresh_interval_ms)
      result.frames = cost.frames
      result.main_thread_p95_ms = cost.p95_ms
      result.main_thread_max_ms = cost.max_ms
      result.frames_over_refresh = cost.frames_over_refresh
      result.longest_work_ms = cost.longest_work_ms
      result.long_animation_frames = evaluate_as(Int32, "__loaf.filter((start) => start >= __traceStart).length")
      result.checks_by_name = checks
      measure_scroll_fallback(result) if page == "25-collapsing-header"
      result
    end

    # The collapsing header where a browser has no scroll timelines: the
    # page loads with `animation-timeline` reported unsupported (so
    # ap-controls.js takes its fallback) and the timeline animations
    # switched off, and the same checks must pass from the progress the
    # runtime writes.
    private def measure_scroll_fallback(result : PageResult) : Nil
      raw = @devtools.call("Page.addScriptToEvaluateOnNewDocument", {source: FALLBACK_SCRIPT}.to_json)
      identifier = ScriptAnswer.from_json(raw.to_json).result.identifier
      begin
        open_page("25-collapsing-header")
        evaluate(%(document.head.insertAdjacentHTML("beforeend", "<style>[data-ap-collapsing-header]::before, [data-ap-header-title] { animation: none !important; }</style>"); true))
        sleep(300.milliseconds)
        # The fallback's own per-frame cost: the runtime's scroll listener
        # writes the progress on the main thread while the page scrolls.
        start_trace
        evaluate_promise(SCROLL_SCRIPT)
        cost = stop_trace(refresh_interval_ms)
        result.fallback_main_thread_p95_ms = cost.p95_ms
        result.fallback_frames_over_refresh = cost.frames_over_refresh
        checks.each { |name, passed| result.checks_by_name["fallback: #{name}"] = passed }
      ensure
        @devtools.call("Page.removeScriptToEvaluateOnNewDocument", {identifier: identifier}.to_json)
      end
    end

    private def checks : Hash(String, Bool)
      raw = @devtools.call("Runtime.evaluate", {expression: CHECKS_SCRIPT, awaitPromise: true, returnByValue: true}.to_json)
      ChecksAnswer.from_json(raw.to_json).result.result.value
    end

    private def evaluate_promise(expression : String) : Nil
      @devtools.call("Runtime.evaluate", {expression: expression, awaitPromise: true, returnByValue: true}.to_json)
    end

    # Navigates to *page* and waits for it to finish loading.
    private def open_page(page : String) : Nil
      @devtools.call("Page.navigate", {url: "#{@base_url}#{PAGES_PATH}/#{page}.html"}.to_json)
      100.times do
        break if evaluate_as(Bool?, "document.readyState === 'complete'") == true
        sleep(50.milliseconds)
      end
    end

    # The refresh interval of the display under test: the median gap between
    # WebFrameGate::REFRESH_SAMPLES requestAnimationFrame callbacks, never
    # assumed. 16.67 ms at 60 Hz, 8.33 ms at 120 Hz.
    private def measure_refresh_interval : Float64
      raw = @devtools.call("Runtime.evaluate", {expression: WebFrameGate::REFRESH_INTERVAL_SCRIPT, awaitPromise: true, returnByValue: true}.to_json)
      WebFrameGate.checked_refresh_interval(IntervalAnswer.from_json(raw.to_json).result.result.value)
    end

    # The refresh interval perform measured first; every measure that
    # counts frames uses it.
    private def refresh_interval_ms : Float64
      interval = @result.refresh_interval_ms
      raise WebFrameGate::NoRefreshIntervalError.new("the refresh interval was not measured") unless interval > 0
      interval
    end

    private def evaluate(expression : String) : Nil
      @devtools.evaluate(expression)
    end

    private def evaluate_as(type : T.class, expression : String) : T forall T
      raw = @devtools.evaluate(expression)
      type.from_json(raw.nil? ? "null" : raw.to_json)
    end

    private def start_trace : Nil
      @devtools.take_events("Tracing.dataCollected")
      @devtools.call("Tracing.start", {transferMode: "ReportEvents", traceConfig: {includedCategories: TRACE_CATEGORIES}}.to_json)
    end

    # Sums the renderer main thread's top-level task time in each bin of the
    # traced window one refresh interval (*interval_ms*) long, and counts the
    # stretches of work longer than the interval (the same method as the
    # control lane, web_frame_gate.cr).
    private def stop_trace(interval_ms : Float64) : WebFrameGate::MainThreadCost
      @devtools.call("Tracing.end")
      @devtools.wait_for_event("Tracing.tracingComplete", 60.seconds)
      events = @devtools.take_events("Tracing.dataCollected").flat_map { |message| TracingChunk.from_json(message.to_json).params.value }
      main = events.find { |event| event.phase == "M" && event.event_name == "thread_name" && event.args.try(&.thread_name) == "CrRendererMain" }
      raise "the trace has no renderer main thread" unless main
      tasks = events.select { |event| event.pid == main.pid && event.tid == main.tid && event.phase == "X" && event.event_name == "RunTask" }
      raise "the trace has no main-thread tasks" if tasks.empty?
      list_of_spans = tasks.map { |task| {task.timestamp_us, task.timestamp_us + task.duration_us} }
      first = list_of_spans.min_of(&.[0])
      last = list_of_spans.max_of(&.[1])
      list_of_bin_ms = WebFrameGate.work_per_interval_ms(list_of_spans, first, last, interval_ms, trailing_bins: 1)
      WebFrameGate::MainThreadCost.from_work(list_of_bin_ms, WebFrameGate.work_stretch_lengths_ms(list_of_spans), interval_ms)
    end

    private def summarize : Nil
      pages = @result.pages_by_name.values
      @result.worst_main_thread_p95_ms = pages.max_of { |page| {page.main_thread_p95_ms, page.fallback_main_thread_p95_ms}.max }
      @result.worst_frames_over_refresh = pages.max_of { |page| {page.frames_over_refresh, page.fallback_frames_over_refresh}.max }
      @result.worst_long_animation_frames = pages.max_of(&.long_animation_frames)
      @result.pages_by_name.each do |page, result|
        result.checks_by_name.each { |name, passed| @result.checks_by_name["#{page}: #{name}"] = passed }
      end
    end
  end

  def self.main(argv : Array(String)) : Nil
    chrome = ""
    out_path = ""
    OptionParser.parse(argv) do |parser|
      parser.on("--chrome PATH", "Chrome for Testing binary") { |value| chrome = value }
      parser.on("--out PATH", "where to write the JSON result") { |value| out_path = value }
    end
    raise "pass --chrome (the verified Chrome for Testing binary)" if chrome.empty?
    raise "pass --out" if out_path.empty?
    server = PagesServer.new
    server.start
    browser = Browser.new(chrome, File.tempname("scroll-layout-lane-chrome"))
    begin
      result = MeasureScrollLayoutPages.new(browser.devtools, "http://127.0.0.1:#{server.port}").perform
      Dir.mkdir_p(File.dirname(out_path))
      File.write(out_path, result.to_pretty_json)
    ensure
      browser.close
      server.close
    end
  end
end

ScrollLayoutPagesProbe.main(ARGV)
