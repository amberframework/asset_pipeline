# The web latency probe: drives the control lifecycle catalog page in a
# pinned headless Chrome over the repo's own CDP harness
# (scripts/cdp_probes/devtools.cr) and writes what it measured as JSON.
#
# It is run by spec/web_latency/run_web_latency_lane.rb, which pins and
# verifies Chrome for Testing, then compares this file's output with
# spec/web_latency/thresholds.yml. Run it alone with:
#
#   crystal-alpha run spec/web_latency/web_latency_probe.cr -- \
#     --chrome PATH --out build/web-latency/result.json
#   crystal-alpha run spec/web_latency/web_latency_probe.cr -- --serve
#     (serves the catalog page and its actions for a person to try)
#
# What it reads: the module's own `ap:*` events and debug records
# (`<html data-ap-debug>`), Event Timing entries, `long-animation-frame`
# entries, and a Chrome trace of the renderer's main thread.

require "http/server"
require "option_parser"
require "../../scripts/cdp_probes/devtools"

module WebLatencyProbe
  REPO_ROOT    = File.expand_path("../..", __DIR__)
  CATALOG_PATH = "/docs/web-design-system/catalog/control-lifecycle.html"
  ACTION_PATH  = %r{\A/docs/web-design-system/catalog/actions/(success|failure)\z}

  # The only folders the server reads, so the page can load its tokens and
  # module but nothing else in the repo.
  LIST_OF_SERVED_PREFIXES = ["/docs/web-design-system/catalog/", "/public/js/", "/src/ui/design_tokens/dist/"]

  # One frame at 60 Hz, the bin the per-frame main-thread time is summed in.
  FRAME_MICROSECONDS = 16_667.0

  CONTENT_TYPES = {".html" => "text/html; charset=utf-8", ".js" => "text/javascript; charset=utf-8", ".css" => "text/css; charset=utf-8"}

  # The `args` of a trace event; only `thread_name` metadata is read.
  struct TraceArguments
    include JSON::Serializable

    @[JSON::Field(key: "name")]
    getter thread_name : String? = nil
  end

  # A Chrome trace event, as the Tracing domain reports it.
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

    # Returns the thread name of a `thread_name` metadata event.
    def thread_name : String?
      args.try(&.thread_name)
    end
  end

  # Serves the catalog page, its tokens and module, and the fake actions.
  class CatalogServer
    getter port : Int32

    def initialize
      @server = HTTP::Server.new { |context| handle(context) }
      address = @server.bind_tcp("127.0.0.1", 0)
      @port = address.port
    end

    def start : Nil
      spawn { @server.listen }
    end

    def listen : Nil
      @server.listen
    end

    def close : Nil
      @server.close
    end

    private def handle(context : HTTP::Server::Context) : Nil
      path = context.request.path
      if match = ACTION_PATH.match(path)
        answer_action(context, match[1])
      elsif LIST_OF_SERVED_PREFIXES.any? { |prefix| path.starts_with?(prefix) } && !path.includes?("..")
        serve_file(context, path)
      else
        context.response.status = :not_found
      end
    end

    # Answers like an app's action endpoint, after `delay` milliseconds.
    private def answer_action(context : HTTP::Server::Context, outcome : String) : Nil
      params = context.request.query_params
      delay = params["delay"]?.try(&.to_i?) || 0
      sleep(delay.milliseconds) if delay > 0
      context.response.content_type = "application/json"
      {outcome: outcome, message: params["message"]? || ""}.to_json(context.response)
    end

    private def serve_file(context : HTTP::Server::Context, path : String) : Nil
      file = File.join(REPO_ROOT, path)
      unless File.file?(file)
        context.response.status = :not_found
        return
      end
      context.response.content_type = CONTENT_TYPES.fetch(File.extname(file), "application/octet-stream")
      context.response.headers["Cache-Control"] = "no-store"
      File.open(file) { |io| IO.copy(io, context.response) }
    end
  end

  # Starts a headless Chrome on a free port and returns the page target.
  class Browser
    getter devtools : CDPProbes::DevTools

    def initialize(chrome : String, @profile_dir : String)
      port = 9300 + Random.rand(600)
      @process = Process.new(chrome, [
        "--headless", "--remote-debugging-port=#{port}", "--user-data-dir=#{@profile_dir}",
        "--no-first-run", "--disable-background-networking", "--disable-extensions",
        "--window-size=1280,900", "about:blank",
      ], output: Process::Redirect::Close, error: Process::Redirect::Close)
      client = HTTP::Client.new("127.0.0.1", port)
      @devtools = connect(client)
    end

    private def connect(client : HTTP::Client) : CDPProbes::DevTools
      200.times do
        begin
          response = client.exec("PUT", "/json/new?about:blank")
          if response.status.success?
            url = JSON.parse(response.body)["webSocketDebuggerUrl"].as_s
            return CDPProbes::DevTools.new(url)
          end
        rescue IO::Error | Socket::Error
          # Chrome is still starting.
        end
        sleep(100.milliseconds)
      end
      raise "Chrome DevTools never became ready"
    end

    def close : Nil
      @devtools.close
      @process.terminate rescue nil
      @process.wait rescue nil
      FileUtils.rm_rf(@profile_dir)
    end
  end

  # Drives the page and collects every measurement.
  class Run
    @devtools : CDPProbes::DevTools
    @result = {} of String => JSON::Any

    def initialize(@devtools : CDPProbes::DevTools, @base_url : String)
    end

    def perform : Hash(String, JSON::Any)
      @devtools.call("Page.enable")
      @devtools.call("Runtime.enable")
      @devtools.call("Emulation.setDeviceMetricsOverride", %({"width":1280,"height":900,"deviceScaleFactor":1,"mobile":false}))
      load_page(reduced_motion: false)
      measure_motion_tokens("motion_tokens")
      measure_input_first_paint
      measure_lifecycle_timing
      check_states
      check_effect_registry
      check_debug_checker
      measure_transition_duration
      measure_inp
      load_page(reduced_motion: true)
      measure_motion_tokens("reduced_motion_tokens")
      measure_reduced_motion_lifecycle
      @result
    end

    private def record(key : String, value) : Nil
      @result[key] = JSON.parse(value.to_json)
    end

    private def evaluate(expression : String) : JSON::Any?
      @devtools.evaluate(expression)
    end

    private def load_page(reduced_motion : Bool) : Nil
      @devtools.set_emulated_media([{name: "prefers-reduced-motion", value: reduced_motion ? "reduce" : "no-preference"}])
      @devtools.call("Page.navigate", %({"url":#{"#{@base_url}#{CATALOG_PATH}".to_json}}))
      200.times do
        break if evaluate("document.readyState === 'complete' && typeof globalThis.APControls === 'object'").try(&.as_bool?)
        sleep(50.milliseconds)
      end
      raise "the catalog page never loaded ap-controls.js" unless evaluate("typeof globalThis.APControls === 'object'").try(&.as_bool?)
      evaluate(PAGE_INSTRUMENTS)
      sleep(300.milliseconds)
    end

    # Page-side instruments: the ap:* event log and buffered Event Timing.
    PAGE_INSTRUMENTS = <<-JS
      (() => {
        const lane = globalThis.__lane = { apEvents: [], eventEntries: [], loaf: [], inputPaints: [] };
        // Next paint after a hover, press or focus input, timed from the
        // input event's own timestamp, the same way the module times busy
        // and results: the rAF callback runs before the frame paints, the
        // message task after it.
        const afterNextPaint = (done) => requestAnimationFrame(() => {
          const channel = new MessageChannel();
          channel.port1.onmessage = () => done(performance.now());
          channel.port2.postMessage(null);
        });
        for (const type of ["pointerover", "pointerdown", "pointerup", "keydown"]) {
          addEventListener(type, (event) => {
            const onTarget = event.target instanceof Element && event.target.closest("#plain-button");
            if (!onTarget && type !== "keydown") return;
            const stamp = event.timeStamp;
            afterNextPaint((paintedAt) => lane.inputPaints.push({ type, latency: paintedAt - stamp }));
          }, true);
        }
        for (const name of ["pending", "busy", "progress", "success", "error", "revert", "rest", "budget-exceeded"]) {
          document.addEventListener(`ap:${name}`, (event) => {
            lane.apEvents.push({ type: name, id: event.target.id, ...event.detail });
          }, true);
        }
        new PerformanceObserver((list) => {
          for (const e of list.getEntries()) {
            lane.eventEntries.push({ name: e.name, startTime: e.startTime, duration: e.duration,
              processingStart: e.processingStart, processingEnd: e.processingEnd,
              interactionId: e.interactionId || 0, target: e.target?.id || "" });
          }
        }).observe({ type: "event", durationThreshold: 16, buffered: true });
        new PerformanceObserver((list) => {
          for (const e of list.getEntries()) lane.loaf.push({ startTime: e.startTime, duration: e.duration, blockingDuration: e.blockingDuration });
        }).observe({ type: "long-animation-frame", buffered: true });
        return true;
      })()
      JS

    private def center_of(selector : String) : Tuple(Float64, Float64)
      point = evaluate(%((() => { const r = document.querySelector(#{selector.to_json}).getBoundingClientRect(); return [r.left + r.width / 2, r.top + r.height / 2]; })()))
      raise "no element #{selector}" unless point
      {point[0].as_f, point[1].as_f}
    end

    private def scroll_into_view(selector : String) : Nil
      evaluate(%(document.querySelector(#{selector.to_json}).scrollIntoView({block: "center"})))
      sleep(100.milliseconds)
    end

    private def mouse(type : String, x : Float64, y : Float64) : Nil
      button = type == "mouseMoved" ? "none" : "left"
      @devtools.call("Input.dispatchMouseEvent", %({"type":#{type.to_json},"x":#{x},"y":#{y},"button":#{button.to_json},"clickCount":1}))
    end

    private def tap(selector : String) : Nil
      x, y = center_of(selector)
      mouse("mouseMoved", x, y)
      mouse("mousePressed", x, y)
      mouse("mouseReleased", x, y)
    end

    private def wait_for_rest(selector : String, timeout : Time::Span = 5.seconds) : Nil
      deadline = Time.instant + timeout
      until evaluate(%(document.querySelector(#{selector.to_json}).getAttribute("data-ap-state") === null)).try(&.as_bool?)
        raise "#{selector} never came back to rest" if Time.instant > deadline
        sleep(50.milliseconds)
      end
    end

    private def clear_lane : Nil
      evaluate("__lane.apEvents.length = 0; __lane.eventEntries.length = 0; __lane.loaf.length = 0; __lane.inputPaints.length = 0; APControls.debug.records.length = 0; true")
    end

    private def records_for(id : String) : Array(JSON::Any)
      evaluate(%(APControls.debug.records.filter((r) => r.control === #{id.to_json}))).try(&.as_a) || [] of JSON::Any
    end

    private def ap_events_for(id : String) : Array(JSON::Any)
      evaluate(%(__lane.apEvents.filter((e) => e.id === #{id.to_json}))).try(&.as_a) || [] of JSON::Any
    end

    private def measure_motion_tokens(key : String) : Nil
      record(key, evaluate("APControls.motion()"))
    end

    # Hover, press and focus: the toolkit draws them, so the next paint
    # after the input's own timestamp is the measure (Event Timing).
    private def measure_input_first_paint : Nil
      clear_lane
      scroll_into_view("#plain-button")
      x, y = center_of("#plain-button")
      # Warm up: the first input after a load waits on the first frame.
      mouse("mouseMoved", x, y)
      mouse("mouseMoved", 5.0, 5.0)
      sleep(300.milliseconds)
      clear_lane
      30.times do
        mouse("mouseMoved", 5.0, 5.0)
        sleep(40.milliseconds)
        mouse("mouseMoved", x, y)
        sleep(40.milliseconds)
        mouse("mousePressed", x, y)
        sleep(40.milliseconds)
        mouse("mouseReleased", x, y)
        sleep(40.milliseconds)
      end
      10.times do
        @devtools.press_key("Tab", "Tab", 9)
        sleep(40.milliseconds)
      end
      sleep(300.milliseconds)
      paints = evaluate("__lane.inputPaints").try(&.as_a) || [] of JSON::Any
      latencies = paints.map(&.["latency"].as_f).sort!
      record("input_first_paint_max_ms", latencies.last? || -1.0)
      record("input_first_paint_p95_ms", latencies.empty? ? -1.0 : latencies[((latencies.size - 1) * 0.95).round.to_i])
      record("input_first_paint_samples", latencies.size)
      # Event Timing as Chrome reports it. Headless Chrome has no display, so
      # its presentation times are not a screen's; the lane reports them and
      # gates on the next-paint numbers above.
      entries = evaluate("__lane.eventEntries").try(&.as_a) || [] of JSON::Any
      relevant = entries.select { |entry| %w[pointerover pointerdown pointerup click keydown].includes?(entry["name"].as_s) }
      record("event_timing_max_ms", relevant.max_of?(&.["duration"].as_f) || 0.0)
      record("event_timing_processing_max_ms", relevant.max_of? { |entry| entry["processingEnd"].as_f - entry["startTime"].as_f } || 0.0)
    end

    # Busy, results and holds, timed from the module's debug records while
    # a trace records the renderer's main thread.
    private def measure_lifecycle_timing : Nil
      clear_lane
      start_trace
      busy_first_paint = [] of Float64
      busy_delay_error = [] of Float64
      result_first_paint = [] of Float64
      hold_success_error = [] of Float64
      busy_hold = [] of Float64
      dropped_taps = 0

      {"#quick-save", "#slow-publish", "#short-busy", "#failing-send"}.each do |selector|
        scroll_into_view(selector)
        4.times do
          tap(selector)
          sleep(200.milliseconds)
          tap(selector) # dropped while pending or busy, kept once it is done
          wait_for_rest(selector) unless selector == "#failing-send"
          sleep(200.milliseconds)
        end
      end
      sleep(300.milliseconds)
      main_thread = stop_trace

      {"quick-save", "slow-publish", "short-busy"}.each do |id|
        rows = records_for(id)
        rows.each_with_index do |row, index|
          to = row["to"].as_s
          if to == "busy"
            busy_first_paint << row["firstPaintAt"].as_f - row["triggerAt"].as_f
            pending = rows[0...index].reverse.find { |candidate| candidate["to"].as_s == "pending" }
            busy_delay_error << ((row["at"].as_f - pending["at"].as_f) - motion_token("delayBusy")).abs if pending
          elsif to == "success"
            result_first_paint << row["firstPaintAt"].as_f - row["resultDueAt"].as_f
            busy = rows[0...index].reverse.find { |candidate| candidate["to"].as_s == "busy" }
            busy_hold << row["at"].as_f - busy["at"].as_f if busy && row["triggerAt"] == busy["triggerAt"]
          elsif to == "rest"
            success = rows[0...index].reverse.find { |candidate| candidate["to"].as_s == "success" }
            # Only a rest the hold timer reached; a new tap ends success early.
            hold_success_error << ((row["at"].as_f - success["at"].as_f) - motion_token("holdSuccess")).abs if success && row["triggerAt"] == success["triggerAt"]
          end
        end
        pendings = ap_events_for(id).count { |event| event["type"].as_s == "pending" }
        dropped_taps += 1 if id != "quick-save" && pendings != 4
      end
      records_for("failing-send").each do |row|
        result_first_paint << row["firstPaintAt"].as_f - row["resultDueAt"].as_f if row["to"].as_s == "error"
      end

      record("busy_first_paint_ms", busy_first_paint)
      record("busy_first_paint_max_ms", busy_first_paint.max? || -1.0)
      record("result_first_paint_ms", result_first_paint)
      record("result_first_paint_max_ms", result_first_paint.max? || -1.0)
      record("busy_min_hold_ms", busy_hold.min? || -1.0)
      record("busy_hold_samples", busy_hold.size)
      record("motion_duration_error_ms", {delay_busy: busy_delay_error.max? || -1.0, hold_success: hold_success_error.max? || -1.0})
      record("controls_with_undropped_taps", dropped_taps)
      record("main_thread", main_thread)
      loaf = evaluate("__lane.loaf").try(&.as_a) || [] of JSON::Any
      record("long_animation_frames", loaf.size)
    end

    private def motion_token(name : String) : Float64
      evaluate("APControls.motion().#{name}").try(&.as_f?) || raise "motion token #{name} is missing"
    end

    private def start_trace : Nil
      @devtools.take_events("Tracing.dataCollected")
      @devtools.call("Tracing.start", %({"transferMode":"ReportEvents","traceConfig":{"includedCategories":["toplevel","devtools.timeline","disabled-by-default-devtools.timeline"]}}))
    end

    # Sums the renderer main thread's top-level task time in each 16.7 ms
    # frame bin of the traced window.
    private def stop_trace : NamedTuple(frames: Int32, p95_ms: Float64, max_ms: Float64, frames_over_16ms: Int32)
      @devtools.call("Tracing.end")
      @devtools.wait_for_event("Tracing.tracingComplete", 60.seconds)
      events = @devtools.take_events("Tracing.dataCollected").flat_map do |message|
        message["params"]["value"].as_a.map { |value| TraceEvent.from_json(value.to_json) }
      end
      main = events.find { |event| event.phase == "M" && event.event_name == "thread_name" && event.thread_name == "CrRendererMain" }
      raise "the trace has no renderer main thread" unless main
      tasks = events.select { |event| event.pid == main.pid && event.tid == main.tid && event.phase == "X" && event.event_name == "RunTask" }
      raise "the trace has no main-thread tasks" if tasks.empty?
      first = tasks.min_of(&.timestamp_us)
      last = tasks.max_of { |task| task.timestamp_us + task.duration_us }
      bins = Array.new(((last - first) / FRAME_MICROSECONDS).ceil.to_i + 1, 0.0)
      tasks.each do |task|
        start = task.timestamp_us
        finish = task.timestamp_us + task.duration_us
        index = ((start - first) / FRAME_MICROSECONDS).to_i
        while start < finish && index < bins.size
          bin_end = first + (index + 1) * FRAME_MICROSECONDS
          slice = Math.min(finish, bin_end) - start
          bins[index] += slice
          start = bin_end
          index += 1
        end
      end
      sorted = bins.map { |microseconds| microseconds / 1000.0 }.sort!
      p95 = sorted[((sorted.size - 1) * 0.95).round.to_i]
      {frames: sorted.size, p95_ms: p95.round(3), max_ms: sorted.last.round(3), frames_over_16ms: sorted.count { |ms| ms > 16.0 }}
    end

    private def state_of(selector : String) : String
      evaluate(%(document.querySelector(#{selector.to_json}).getAttribute("data-ap-state") || "rest")).try(&.as_s) || "missing"
    end

    private def attribute(selector : String, name : String) : String?
      evaluate(%(document.querySelector(#{selector.to_json}).getAttribute(#{name.to_json}))).try(&.as_s?)
    end

    # One check per lifecycle state the module drives.
    private def check_states : Nil
      checks = {} of String => Bool
      clear_lane

      scroll_into_view("#slow-publish")
      tap("#slow-publish")
      sleep(30.milliseconds)
      checks["pending: data-ap-state is pending right after the tap"] = state_of("#slow-publish") == "pending"
      sleep(200.milliseconds)
      checks["busy: data-ap-state and aria-busy while the work runs"] = state_of("#slow-publish") == "busy" && attribute("#slow-publish", "aria-busy") == "true"
      sleep(500.milliseconds)
      checks["success: data-ap-state is success and aria-busy is gone"] = state_of("#slow-publish") == "success" && attribute("#slow-publish", "aria-busy").nil?
      wait_for_rest("#slow-publish")
      checks["rest: data-ap-state is removed after hold-success"] = state_of("#slow-publish") == "rest"
      sequence = ap_events_for("slow-publish").map(&.["type"].as_s)
      checks["events: ap:pending, ap:busy, ap:success, ap:rest in order"] = sequence == %w[pending busy success rest]
      details = ap_events_for("slow-publish").all? { |event| event["from"]? && event["to"]? && event["at"]? && event["elapsed"]? }
      checks["events: every detail carries from, to, at and elapsed"] = details

      scroll_into_view("#failing-send")
      tap("#failing-send")
      sleep(400.milliseconds)
      described = attribute("#failing-send", "aria-describedby") || ""
      message = evaluate(%((() => { const m = document.getElementById(#{described.split.first?.to_s.to_json}); return m ? [m.textContent, m.getAttribute("role"), m.hidden] : null; })()))
      checks["error: data-ap-state error, aria-invalid, message linked by aria-describedby"] = state_of("#failing-send") == "error" && attribute("#failing-send", "aria-invalid") == "true" &&
                                                                                               !message.nil? && message[0].as_s == "The server refused the draft." && message[1].as_s == "alert" && message[2].as_bool == false
      x, y = center_of("#failing-send")
      mouse("mousePressed", x, y)
      checks["error to rest: the next press clears the error"] = state_of("#failing-send") != "error" && attribute("#failing-send", "aria-invalid").nil?
      mouse("mouseReleased", x, y)
      sleep(400.milliseconds)

      scroll_into_view("#revert-checkbox")
      tap("#revert-checkbox")
      sleep(20.milliseconds)
      checks["optimistic: the checkbox ticks at once"] = evaluate(%(document.querySelector("#revert-checkbox").checked)).try(&.as_bool?) == true
      sleep(400.milliseconds)
      checks["revert: the checkbox unticks, ap:revert fires, error shows"] = evaluate(%(document.querySelector("#revert-checkbox").checked)).try(&.as_bool?) == false &&
                                                                             ap_events_for("revert-checkbox").any? { |event| event["type"].as_s == "revert" } && state_of("#revert-checkbox") == "error"

      scroll_into_view("#wifi-toggle")
      tap("#wifi-toggle")
      sleep(500.milliseconds)
      checks["toggle success: the switch keeps its new value"] = evaluate(%(document.querySelector("#wifi-toggle").checked)).try(&.as_bool?) == true && state_of("#wifi-toggle") == "success"

      evaluate(%((() => { const s = document.querySelector("#plan-select"); s.value = "team"; s.dispatchEvent(new Event("change", { bubbles: true })); })()))
      sleep(300.milliseconds)
      checks["select revert: the shown value goes back to the old one"] = evaluate(%(document.querySelector("#plan-select").value)).try(&.as_s?) == "starter" && state_of("#plan-select") == "error"

      evaluate(%((() => { const s = document.querySelector("#volume-slider"); s.value = "7"; s.dispatchEvent(new Event("change", { bubbles: true })); })()))
      sleep(10.milliseconds)
      held = evaluate(%(document.querySelector("#volume-slider").value)).try(&.as_s?)
      sleep(300.milliseconds)
      checks["not optimistic: the slider keeps its old value until the server agrees"] = held == "4" && evaluate(%(document.querySelector("#volume-slider").value)).try(&.as_s?) == "7"

      evaluate(%((() => { const f = document.querySelector("#handle-field"); f.value = "taken"; f.dispatchEvent(new Event("change", { bubbles: true })); })()))
      sleep(300.milliseconds)
      in_error = state_of("#handle-field") == "error"
      evaluate(%(document.querySelector("#handle-field").dispatchEvent(new Event("input", { bubbles: true }))))
      checks["text field: an error clears on the next keystroke"] = in_error && state_of("#handle-field") == "rest"

      checks["design-system.js behaviors load with the module"] = evaluate("typeof globalThis.AssetPipelineDesignSystem === 'object'").try(&.as_bool?) == true
      record("states", checks)
    end

    private def check_effect_registry : Nil
      result = evaluate(<<-JS)
        (async () => {
          const log = [];
          const settle = () => new Promise((resolve) => setTimeout(resolve, 20));
          APControls.registerEffect("lane-probe", {
            attach(el, context) { log.push(["attach", el.id || el.className, typeof context.motion.durationFast]); },
            detach(el) { log.push(["detach", el.id || el.className]); },
          });
          const probe = document.querySelector("#duration-probe");
          probe.setAttribute("data-ap-effect", "other");
          await settle();
          probe.setAttribute("data-ap-effect", "lane-probe other");
          await settle();
          const extra = document.createElement("div");
          extra.className = "lane-extra";
          extra.setAttribute("data-ap-effect", "lane-probe");
          document.body.append(extra);
          await settle();
          extra.remove();
          await settle();
          let duplicate = false;
          try { APControls.registerEffect("lane-probe", { attach() {} }); } catch { duplicate = true; }
          return { log, duplicate };
        })()
        JS
      raise "the effect registry check returned nothing" unless result
      log = result["log"].as_a.map { |entry| entry.as_a.map(&.to_s).join(" ") }
      record("effect_registry", {
        "attach runs for an element already on the page"  => log[0]? == "attach duration-probe number",
        "detach runs when the name leaves data-ap-effect" => log[1]? == "detach duration-probe",
        "attach runs again when the name comes back"      => log[2]? == "attach duration-probe number",
        "attach runs for an element added later"          => log[3]? == "attach lane-extra number",
        "detach runs when the element is removed"         => log[4]? == "detach lane-extra",
        "a second registration of one name throws"        => result["duplicate"].as_bool,
      })
    end

    # A click listener that holds the main thread past the pending budget must
    # produce one [experience] report and an ap:budget-exceeded event.
    private def check_debug_checker : Nil
      clear_lane
      evaluate(%(addEventListener("click", () => { const until = performance.now() + 40; while (performance.now() < until) {} }, { capture: true, once: true }); true))
      scroll_into_view("#quick-save")
      tap("#quick-save")
      sleep(500.milliseconds)
      exceeded = ap_events_for("quick-save").count { |event| event["type"].as_s == "budget-exceeded" }
      record("debug_checker_reports_breach", exceeded >= 1)
      wait_for_rest("#quick-save")
    end

    # The probe's background change runs on `duration-fast`; its measured
    # length must match the token within one frame.
    private def measure_transition_duration : Nil
      result = evaluate(<<-JS)
        (async () => {
          const probe = document.querySelector("#duration-probe");
          const samples = [];
          for (let i = 0; i < 5; i += 1) {
            const elapsed = await new Promise((resolve) => {
              let started = null;
              probe.addEventListener("transitionrun", (e) => { started = e.timeStamp; }, { once: true });
              probe.addEventListener("transitionend", (e) => resolve(e.timeStamp - started), { once: true });
              probe.toggleAttribute("data-on");
            });
            samples.push(elapsed);
            await new Promise((resolve) => setTimeout(resolve, 50));
          }
          return { samples, token: APControls.motion().durationFast };
        })()
        JS
      raise "the transition check returned nothing" unless result
      token = result["token"].as_f
      errors = result["samples"].as_a.map { |sample| (sample.as_f - token).abs }
      record("transition_duration_error_ms", errors.max)
    end

    private def measure_inp : Nil
      entries = evaluate("__lane.eventEntries.filter((e) => e.interactionId > 0)").try(&.as_a) || [] of JSON::Any
      worst = entries.group_by(&.["interactionId"].as_i64).values.max_of? { |group| group.max_of(&.["duration"].as_f) }
      record("inp_ms", worst || 0.0)
    end

    # With Reduce Motion on, deadlines and holds stay; the lifecycle still
    # runs and meets them.
    private def measure_reduced_motion_lifecycle : Nil
      clear_lane
      scroll_into_view("#slow-publish")
      tap("#slow-publish")
      wait_for_rest("#slow-publish")
      sequence = ap_events_for("slow-publish").map(&.["type"].as_s)
      rows = records_for("slow-publish")
      busy = rows.find { |row| row["to"].as_s == "busy" }
      record("reduced_motion_sequence", sequence)
      record("reduced_motion_busy_first_paint_ms", busy ? busy["firstPaintAt"].as_f - busy["triggerAt"].as_f : -1.0)
    end
  end

  def self.main(argv : Array(String)) : Nil
    chrome = ENV["CHROME_BIN"]? || ""
    out_path = ""
    serve = false
    OptionParser.parse(argv) do |parser|
      parser.on("--chrome PATH", "Chrome for Testing binary") { |value| chrome = value }
      parser.on("--out PATH", "where to write the JSON result") { |value| out_path = value }
      parser.on("--serve", "serve the catalog page and wait") { serve = true }
    end

    server = CatalogServer.new
    if serve
      STDOUT.puts "serving http://127.0.0.1:#{server.port}#{CATALOG_PATH}"
      server.listen
      return
    end
    raise "pass --chrome (the verified Chrome for Testing binary)" if chrome.empty?
    raise "pass --out" if out_path.empty?

    server.start
    browser = Browser.new(chrome, File.tempname("web-latency-chrome"))
    begin
      result = Run.new(browser.devtools, "http://127.0.0.1:#{server.port}").perform
      Dir.mkdir_p(File.dirname(out_path))
      File.write(out_path, result.to_pretty_json)
    ensure
      browser.close
      server.close
    end
  end
end

WebLatencyProbe.main(ARGV)
