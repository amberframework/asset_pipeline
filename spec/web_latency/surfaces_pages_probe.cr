# The web lane for the surfaces wave's catalog pages (BUILD_PLAN C5): on each
# page under docs/web-design-system/catalog/effects/ that the wave writes,
# the renderer main thread's time per refresh interval while the page
# appears and scrolls, its stretches of work longer than one measured
# refresh interval (web_frame_gate.cr), long animation frames, each appear
# fade's measured length against its motion token (and the 100 ms
# cross-fade under Reduce Motion), and the page's static looks (patterns,
# corner shape, avatar crop) actually drawn.
#
# Built and run by spec/web_latency/run_surfaces_pages_lane.rb, which pins
# and verifies Chrome for Testing; gates are in surfaces_thresholds.yml.

require "http/server"
require "json"
require "option_parser"
require "../../scripts/cdp_probes/devtools"
require "./web_frame_gate"

module SurfacesPagesProbe
  REPO_ROOT  = File.expand_path("../..", __DIR__)
  PAGES_PATH = "/docs/web-design-system/catalog/effects"
  # The folders the server reads: the pages, and the portrait they show.
  LIST_OF_SERVED_PREFIXES = ["/docs/web-design-system/catalog/effects/", "/spec/fixtures/images/", "/public/js/"]
  LIST_OF_PAGES           = {"08-61-frosted-material", "14-57-squircle-corners", "43-background-patterns", "45-face-crop-avatar"}
  # The element on each page whose appear fade is timed; nil when the page
  # has no motion.
  LIST_OF_FADING_ELEMENTS = {
    "08-61-frosted-material" => %([data-ap-effect~="frosted-material"]),
    "45-face-crop-avatar"    => "[data-ap-avatar-photo]",
  }
  TRACE_CATEGORIES = ["toplevel", "devtools.timeline", "disabled-by-default-devtools.timeline"]
  CONTENT_TYPES    = {".html" => "text/html; charset=utf-8", ".js" => "text/javascript; charset=utf-8", ".jpg" => "image/jpeg", ".json" => "application/json"}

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

  # A fade the page timed: its declared and its measured length.
  struct FadeTiming
    include JSON::Serializable
    getter declared_ms : Float64 = -1.0
    getter measured_ms : Float64 = -1.0
    getter timing_function : String = ""
  end

  # The reply to a `Runtime.evaluate` that times a fade: the fade, or null
  # when the element was missing or never faded.
  struct FadeAnswer
    include JSON::Serializable

    struct RemoteObject
      include JSON::Serializable
      getter value : FadeTiming? = nil
    end

    struct EvaluateResult
      include JSON::Serializable
      getter result : RemoteObject = RemoteObject.from_json(%({}))
    end

    getter result : EvaluateResult = EvaluateResult.from_json(%({}))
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

  # What one page measured, with and without Reduce Motion.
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
    property fade_error_ms : Float64 = -1.0
    property reduced_fade_error_ms : Float64 = -1.0
    property fade : FadeTiming? = nil
    property reduced_fade : FadeTiming? = nil
    property checks_by_name : Hash(String, Bool) = {} of String => Bool

    def initialize
    end
  end

  class LaneResult
    include JSON::Serializable

    property duration_fast_ms : Float64 = -1.0
    property duration_reduced_motion_ms : Float64 = -1.0
    property pages_by_name : Hash(String, PageResult) = {} of String => PageResult
    # The worst page for each gate, so thresholds.yml reads one number.
    property worst_main_thread_p95_ms : Float64 = -1.0
    property worst_frames_over_refresh : Int32 = -1
    property worst_long_animation_frames : Int32 = -1
    property worst_fade_error_ms : Float64 = -1.0
    property worst_reduced_fade_error_ms : Float64 = -1.0
    # The refresh interval of the display under test (requestAnimationFrame
    # median): the deadline of the dropped-frame rule, the length of each
    # main-thread bin, and the frame the fade errors are counted in
    # (transition events land on frame boundaries, so one frame of error is
    # built in).
    property refresh_interval_ms : Float64 = -1.0
    property worst_fade_error_frames : Float64 = -1.0
    property worst_reduced_fade_error_frames : Float64 = -1.0
    property fades_measured : Int32 = 0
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

  # Times one fade: a fresh copy of *selector*'s element is put in the page
  # and transitionrun/transitionend give the measured length. The frosted
  # panel fades in when it appears (@starting-style); an avatar photo fades
  # in when it has loaded, so its copy gets a URL the browser has not cached
  # and the runtime (ap-controls.js) holds it transparent until it loads.
  FADE_SCRIPT = <<-JS
    (selector) => new Promise((resolve) => {
      const original = document.querySelector(selector);
      if (!original) { resolve(null); return; }
      const copy = original.cloneNode(true);
      if (copy.matches("img[data-ap-avatar-photo]")) {
        const url = new URL(copy.getAttribute("src"), document.baseURI);
        url.searchParams.set("fade", String(Math.random()));
        copy.src = url.href;
      }
      let started = 0;
      copy.addEventListener("transitionrun", (event) => { if (event.propertyName === "opacity") started = performance.now(); });
      copy.addEventListener("transitionend", (event) => {
        if (event.propertyName !== "opacity") return;
        const style = getComputedStyle(copy);
        resolve({ declared_ms: parseFloat(style.transitionDuration) * 1000, measured_ms: performance.now() - started,
                  timing_function: style.transitionTimingFunction });
        copy.remove();
      });
      original.parentNode.appendChild(copy);
      setTimeout(() => { copy.remove(); resolve(null); }, 3000);
    })
    JS

  CHECKS_SCRIPT = <<-JS
    (() => {
      const checks = {};
      const page = document.querySelector("main.catalog").id;
      if (page === "effect-08-frosted-material") {
        const panel = document.querySelector('[data-ap-effect~="frosted-material"]');
        const filter = getComputedStyle(panel).backdropFilter;
        checks["frosted: the backdrop is blurred, saturated and lifted"] = /blur\\(/.test(filter) && /saturate\\(/.test(filter) && /brightness\\(/.test(filter);
        checks["frosted: the 1 px edge is drawn"] = getComputedStyle(panel).borderTopWidth === "1px";
      }
      if (page === "effect-14-squircle-corners") {
        const tiles = [...document.querySelectorAll('[style*="corner-shape"]')];
        checks["corners: the browser draws corner-shape"] = CSS.supports("corner-shape", "squircle");
        // The computed value names each keyword by its superellipse:
        // squircle is superellipse(2), round is superellipse(1).
        checks["corners: a squircle and a round tile are drawn"] = tiles.some((t) => getComputedStyle(t).cornerShape === "superellipse(2)") && tiles.some((t) => getComputedStyle(t).cornerShape === "superellipse(1)");
      }
      if (page === "effect-43-background-patterns") {
        for (const name of ["grid", "dots", "stripes", "checkerboard"]) {
          const element = document.querySelector(`.ap-bg-${name}`);
          checks[`patterns: ap-bg-${name} draws a gradient`] = !!element && /gradient\\(/.test(getComputedStyle(element).backgroundImage);
          const effect = document.querySelector(`[data-ap-effect~="pattern-${name}"]`);
          checks[`patterns: the pattern-${name} effect draws a gradient`] = !!effect && /gradient\\(/.test(getComputedStyle(effect).backgroundImage);
        }
      }
      if (page === "effect-45-face-crop-avatar") {
        const face = document.querySelector('[data-ap-avatar-crop="face"]');
        checks["avatar: the face crop moves the photo left and scales it up"] = !!face && parseFloat(getComputedStyle(face).left) < 0 && face.getBoundingClientRect().width > face.parentElement.getBoundingClientRect().width;
        checks["avatar: the photo loaded"] = !!face && face.complete && face.naturalWidth > 0;
      }
      return checks;
    })()
    JS

  class MeasureSurfacesPages
    @result = LaneResult.new

    def initialize(@devtools : CDPProbes::DevTools, @base_url : String)
    end

    def perform : LaneResult
      @devtools.call("Page.enable")
      @devtools.call("Runtime.enable")
      @devtools.call("Emulation.setDeviceMetricsOverride", {width: 1600, height: 1000, deviceScaleFactor: 1, mobile: false}.to_json)
      # The tokens and the refresh interval, before the first trace needs
      # the interval.
      open_page(LIST_OF_PAGES.first, reduced_motion: false)
      @result.duration_fast_ms = token_ms("--ap-motion-duration-fast")
      @result.duration_reduced_motion_ms = token_ms("--ap-motion-duration-reduced-motion")
      @result.refresh_interval_ms = measure_refresh_interval
      LIST_OF_PAGES.each { |page| @result.pages_by_name[page] = measure(page) }
      summarize
      @result
    end

    private def measure(page : String) : PageResult
      result = PageResult.new
      load(page, reduced_motion: false, traced: true, result: result)
      result.checks_by_name = evaluate_as(Hash(String, Bool), CHECKS_SCRIPT)
      if selector = LIST_OF_FADING_ELEMENTS[page]?
        fade = median_fade(selector)
        result.fade = fade
        result.fade_error_ms = fade ? (fade.measured_ms - @result.duration_fast_ms).abs.round(2) : 1_000_000.0
        result.checks_by_name["#{page}: the fade declares duration-fast on ease-out"] = !fade.nil? && fade.declared_ms == @result.duration_fast_ms && fade.timing_function.includes?("cubic-bezier(0, 0, 0.58, 1)")
        load(page, reduced_motion: true, traced: false, result: result)
        reduced = median_fade(selector)
        result.reduced_fade = reduced
        result.reduced_fade_error_ms = reduced ? (reduced.measured_ms - @result.duration_reduced_motion_ms).abs.round(2) : 1_000_000.0
        result.checks_by_name["#{page}: Reduce Motion makes the fade the linear cross-fade"] = !reduced.nil? && reduced.declared_ms == @result.duration_reduced_motion_ms && reduced.timing_function == "linear"
      end
      result
    end

    # Navigates to *page* and waits for it to finish loading.
    private def open_page(page : String, reduced_motion : Bool) : Nil
      @devtools.set_emulated_media([{name: "prefers-reduced-motion", value: reduced_motion ? "reduce" : "no-preference"}])
      @devtools.call("Page.navigate", {url: "#{@base_url}#{PAGES_PATH}/#{page}.html"}.to_json)
      100.times do
        break if evaluate_as(Bool?, "document.readyState === 'complete'") == true
        sleep(50.milliseconds)
      end
    end

    private def load(page : String, reduced_motion : Bool, traced : Bool, result : PageResult) : Nil
      open_page(page, reduced_motion)
      evaluate(%(globalThis.__loaf = []; new PerformanceObserver((list) => { for (const e of list.getEntries()) __loaf.push(e.startTime); }).observe({ type: "long-animation-frame", buffered: true }); true))
      sleep(300.milliseconds)
      # Long animation frames are counted from the same moment.
      # Traced: the page's fades run again (a fresh copy of each fading
      # element), then the page scrolls to the bottom and back. Loading the
      # document itself is not the effect's cost, so it is not traced.
      start_trace if traced
      evaluate(%(globalThis.__traceStart = performance.now(); true))
      if selector = LIST_OF_FADING_ELEMENTS[page]?
        time_fade(selector)
      end
      evaluate(%(window.scrollTo({ top: document.body.scrollHeight, behavior: "smooth" }); true))
      sleep(900.milliseconds)
      evaluate(%(window.scrollTo({ top: 0, behavior: "smooth" }); true))
      sleep(900.milliseconds)
      return unless traced
      cost = stop_trace(refresh_interval_ms)
      result.frames = cost.frames
      result.main_thread_p95_ms = cost.p95_ms
      result.main_thread_max_ms = cost.max_ms
      result.frames_over_refresh = cost.frames_over_refresh
      result.longest_work_ms = cost.longest_work_ms
      result.long_animation_frames = evaluate_as(Int32, "__loaf.filter((start) => start >= __traceStart).length")
    end

    # The median of five timed fades: transition events land on frame
    # boundaries, so one sample can be a frame off either way.
    private def median_fade(selector : String) : FadeTiming?
      list_of_fades = Array(FadeTiming).new
      5.times do
        if fade = time_fade(selector)
          list_of_fades << fade
        end
      end
      return nil if list_of_fades.empty?
      list_of_fades.sort_by!(&.measured_ms)[list_of_fades.size // 2]
    end

    private def time_fade(selector : String) : FadeTiming?
      raw = @devtools.call("Runtime.evaluate", {expression: "(#{FADE_SCRIPT})(#{selector.to_json})", awaitPromise: true, returnByValue: true}.to_json)
      answer = FadeAnswer.from_json(raw.to_json)
      answer.result.result.value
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

    private def token_ms(name : String) : Float64
      text = evaluate_as(String, %(getComputedStyle(document.documentElement).getPropertyValue(#{name.to_json}).trim()))
      text.ends_with?("ms") ? text.rchop("ms").to_f : text.rchop("s").to_f * 1000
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
      @result.worst_main_thread_p95_ms = pages.max_of(&.main_thread_p95_ms)
      @result.worst_frames_over_refresh = pages.max_of(&.frames_over_refresh)
      @result.worst_long_animation_frames = pages.max_of(&.long_animation_frames)
      timed = pages.select(&.fade)
      @result.fades_measured = timed.size
      @result.worst_fade_error_ms = timed.max_of?(&.fade_error_ms) || 1_000_000.0
      @result.worst_reduced_fade_error_ms = timed.max_of?(&.reduced_fade_error_ms) || 1_000_000.0
      interval = refresh_interval_ms
      @result.worst_fade_error_frames = (@result.worst_fade_error_ms / interval).round(3)
      @result.worst_reduced_fade_error_frames = (@result.worst_reduced_fade_error_ms / interval).round(3)
      @result.pages_by_name.each do |page, result|
        result.checks_by_name.each { |name, passed| @result.checks_by_name[name.starts_with?(page) ? name : "#{page}: #{name}"] = passed }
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
    browser = Browser.new(chrome, File.tempname("surfaces-lane-chrome"))
    begin
      result = MeasureSurfacesPages.new(browser.devtools, "http://127.0.0.1:#{server.port}").perform
      Dir.mkdir_p(File.dirname(out_path))
      File.write(out_path, result.to_pretty_json)
    ensure
      browser.close
      server.close
    end
  end
end

SurfacesPagesProbe.main(ARGV)
