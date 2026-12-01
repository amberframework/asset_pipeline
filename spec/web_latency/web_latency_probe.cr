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
  # Asks the server for the catalog page without its hover, press and focus
  # rules, the page the input gate must fail on.
  UNSTYLED_QUERY            = "unstyled-inputs"
  LIST_OF_INPUT_STYLE_RULES = [
    ".control:hover { background: var(--ap-color-surface-sunken); }",
    ".control:active { transform: scale(0.97); transition-duration: 0ms; }",
    ".control:focus-visible { outline: 2px solid var(--ap-color-border-focus); outline-offset: 2px; }",
  ]
  ACTION_PATH = %r{\A/docs/web-design-system/catalog/actions/(success|failure)\z}

  # The only folders the server reads, so the page can load its tokens and
  # module but nothing else in the repo.
  LIST_OF_SERVED_PREFIXES = ["/docs/web-design-system/catalog/", "/public/js/", "/public/css/", "/src/ui/design_tokens/dist/"]

  # The dropped-frame rule: main-thread tasks less than this far apart are
  # one stretch of work, since a gap that short leaves no time to produce a
  # frame. A stretch longer than one refresh interval drops a frame.
  STRETCH_GAP_MICROSECONDS = 1_000.0
  # The requestAnimationFrame gaps whose median is the refresh interval.
  REFRESH_SAMPLES = 120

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

  # The page values the probe reads. `CDPProbes::DevTools#evaluate` hands
  # back raw JSON; `Run#evaluate_as` turns it into one of these at once.
  module PageValues
    # One transition from `APControls.debug.records`.
    struct DebugRecord
      include JSON::Serializable

      getter control : String = ""
      getter to : String = ""
      getter at : Float64 = 0.0
      @[JSON::Field(key: "triggerAt")]
      getter trigger_at : Float64? = nil
      @[JSON::Field(key: "resultDueAt")]
      getter result_due_at : Float64? = nil
      @[JSON::Field(key: "firstPaintAt")]
      getter first_paint_at : Float64? = nil

      # Returns the time from the trigger to the first paint.
      def trigger_to_paint_ms : Float64?
        trigger = trigger_at
        painted = first_paint_at
        painted - trigger if trigger && painted
      end

      # Returns the time from when the result was due to the first paint.
      def result_to_paint_ms : Float64?
        due = result_due_at
        painted = first_paint_at
        painted - due if due && painted
      end
    end

    # One `ap:*` event the page instruments logged.
    struct ControlEvent
      include JSON::Serializable

      @[JSON::Field(key: "type")]
      getter event_type : String = ""
      getter id : String = ""
      getter from : String? = nil
      getter to : String? = nil
      getter at : Float64? = nil
      getter elapsed : Float64? = nil

      # Returns true when the detail carries from, to, at and elapsed.
      def has_a_full_detail? : Bool
        !(from.nil? || to.nil? || at.nil? || elapsed.nil?)
      end
    end

    # One Event Timing entry.
    struct EventEntry
      include JSON::Serializable

      @[JSON::Field(key: "name")]
      getter event_name : String = ""
      @[JSON::Field(key: "startTime")]
      getter start_time : Float64 = 0.0
      getter duration : Float64 = 0.0
      @[JSON::Field(key: "processingEnd")]
      getter processing_end : Float64 = 0.0
      @[JSON::Field(key: "interactionId")]
      getter interaction_id : Int64 = 0
    end

    # One next-paint sample after a hover, press or focus input.
    struct InputPaint
      include JSON::Serializable

      # From the input to the start of the frame that carries the change.
      getter frame : Float64 = 0.0
      # From the input to the end of that frame's paint.
      getter latency : Float64 = 0.0
      # Whether that frame showed the catalog's change for the input.
      getter changed : Bool = false
      # Whether the sample is compared (press out is timed only).
      getter checked : Bool = false
      @[JSON::Field(key: "type")]
      getter input_type : String = ""
      # Where focus was, and the look, in that frame (diagnostics).
      getter focus : String = ""
      getter look : String = ""
    end

    # The error message the module linked to a control.
    struct MessageView
      include JSON::Serializable

      getter text : String = ""
      getter role : String? = nil
      getter hidden : Bool = true
    end

    # What the effect registry check saw.
    struct EffectRegistryLog
      include JSON::Serializable

      getter log : Array(Array(String)) = [] of Array(String)
      getter duplicate : Bool = false
    end

    # Measured lengths of the token-timed transition.
    struct TransitionSamples
      include JSON::Serializable

      getter samples : Array(Float64) = [] of Float64
      getter token : Float64 = 0.0
    end
  end

  # The params of a `Tracing.dataCollected` event.
  struct TracingChunk
    include JSON::Serializable

    struct Params
      include JSON::Serializable

      getter value : Array(TraceEvent) = [] of TraceEvent
    end

    getter params : Params = Params.from_json(%({}))
  end

  # The main thread's cost per refresh interval over a traced window, and
  # its stretches of work longer than one refresh interval.
  struct MainThreadCost
    include JSON::Serializable

    getter frames : Int32 = 0
    getter p95_ms : Float64 = -1.0
    getter max_ms : Float64 = -1.0
    getter refresh_interval_ms : Float64 = -1.0
    getter frames_over_refresh : Int32 = 0
    getter longest_work_ms : Float64 = -1.0

    def initialize(@frames : Int32, @p95_ms : Float64, @max_ms : Float64, @refresh_interval_ms : Float64,
                   @frames_over_refresh : Int32, @longest_work_ms : Float64)
    end
  end

  # How far the lifecycle timers ran from their tokens.
  struct MotionErrors
    include JSON::Serializable

    getter delay_busy : Float64 = -1.0
    getter hold_success : Float64 = -1.0

    def initialize(@delay_busy : Float64, @hold_success : Float64)
    end
  end

  # Everything one probe run measured; written as the run's result.json and
  # read by run_web_latency_lane.rb against thresholds.yml.
  class LaneResult
    include JSON::Serializable

    property motion_tokens : Hash(String, Float64) = {} of String => Float64
    property reduced_motion_tokens : Hash(String, Float64) = {} of String => Float64
    property refresh_interval_ms : Float64 = -1.0
    property input_changed_in_next_frame_percent : Float64 = -1.0
    property list_of_unchanged_inputs : Array(String) = [] of String
    property input_frames_skipped : Int32 = -1
    property list_of_skipped_inputs : Array(String) = [] of String
    property input_next_frame_p95_ms : Float64 = -1.0
    property input_next_frame_max_ms : Float64 = -1.0
    property input_first_paint_p95_ms : Float64 = -1.0
    property input_first_paint_max_ms : Float64 = -1.0
    property input_first_paint_samples : Int32 = 0
    property input_samples_on_unstyled_page : Int32 = 0
    property input_changed_on_unstyled_page : Int32 = -1
    property event_timing_max_ms : Float64 = -1.0
    property event_timing_processing_max_ms : Float64 = -1.0
    property list_of_busy_first_paint_ms : Array(Float64) = [] of Float64
    property busy_first_paint_max_ms : Float64 = -1.0
    property list_of_result_first_paint_ms : Array(Float64) = [] of Float64
    property result_first_paint_max_ms : Float64 = -1.0
    property busy_min_hold_ms : Float64 = -1.0
    property busy_hold_samples : Int32 = 0
    property motion_duration_error_ms : MotionErrors = MotionErrors.new(-1.0, -1.0)
    property controls_with_undropped_taps : Int32 = -1
    property main_thread : MainThreadCost = MainThreadCost.new(0, -1.0, -1.0, -1.0, -1, -1.0)
    property long_animation_frames : Int32 = -1
    property states : Hash(String, Bool) = {} of String => Bool
    property effect_registry : Hash(String, Bool) = {} of String => Bool
    property debug_checker_reports_breach : Bool = false
    property transition_duration_error_ms : Float64 = -1.0
    property transition_duration_error_frames : Float64 = -1.0
    property list_of_transition_samples_ms : Array(Float64) = [] of Float64
    property inp_ms : Float64 = -1.0
    property inp_interactions : Int32 = 0
    property list_of_reduced_motion_events : Array(String) = [] of String
    property reduced_motion_busy_first_paint_ms : Float64 = -1.0

    def initialize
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
      if path == CATALOG_PATH && context.request.query == UNSTYLED_QUERY
        context.response.print(unstyled_catalog(File.read(file)))
      else
        File.open(file) { |io| IO.copy(io, context.response) }
      end
    end

    # The catalog page with its hover, press and focus rules taken out.
    private def unstyled_catalog(page : String) : String
      LIST_OF_INPUT_STYLE_RULES.reduce(page) do |text, rule|
        raise "the catalog page no longer holds #{rule}; update LIST_OF_INPUT_STYLE_RULES" unless text.includes?(rule)
        text.sub(rule, "")
      end
    end
  end

  # The answer to DevTools `PUT /json/new`.
  struct PageTarget
    include JSON::Serializable

    @[JSON::Field(key: "webSocketDebuggerUrl")]
    getter web_socket_debugger_url : String
  end

  # Chrome exited, or never answered, before the lane could connect.
  class BrowserStartError < Exception
  end

  # Starts a headless Chrome and returns the page target. Chrome picks a
  # free DevTools port itself (`--remote-debugging-port=0`) and writes it to
  # `DevToolsActivePort` in its profile folder.
  class Browser
    getter devtools : CDPProbes::DevTools

    def initialize(chrome : String, @profile_dir : String)
      Dir.mkdir_p(@profile_dir)
      @process = Process.new(chrome, [
        "--headless", "--remote-debugging-port=0", "--user-data-dir=#{@profile_dir}",
        "--no-first-run", "--disable-background-networking", "--disable-extensions",
        "--window-size=1280,900", "about:blank",
      ], output: Process::Redirect::Close, error: Process::Redirect::Close)
      @devtools = connect(HTTP::Client.new("127.0.0.1", devtools_port))
    end

    private def devtools_port : Int32
      port_file = File.join(@profile_dir, "DevToolsActivePort")
      200.times do
        raise BrowserStartError.new("Chrome exited before it wrote #{port_file}") if @process.terminated?
        if File.exists?(port_file)
          if port = File.read_lines(port_file).first?.try(&.to_i?)
            return port
          end
        end
        sleep(100.milliseconds)
      end
      raise BrowserStartError.new("Chrome never wrote #{port_file}")
    end

    private def connect(client : HTTP::Client) : CDPProbes::DevTools
      200.times do
        begin
          response = client.exec("PUT", "/json/new?about:blank")
          if response.status.success?
            target = PageTarget.from_json(response.body)
            return CDPProbes::DevTools.new(target.web_socket_debugger_url)
          end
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

  # Drives the page and collects every measurement.
  class Run
    @devtools : CDPProbes::DevTools
    @result = LaneResult.new

    def initialize(@devtools : CDPProbes::DevTools, @base_url : String)
    end

    def perform : LaneResult
      @devtools.call("Page.enable")
      @devtools.call("Runtime.enable")
      @devtools.call("Emulation.setDeviceMetricsOverride", {width: 1280, height: 900, deviceScaleFactor: 1, mobile: false}.to_json)
      load_page(reduced_motion: false)
      @result.motion_tokens = motion_tokens
      measure_input_first_paint
      measure_lifecycle_timing
      check_states
      check_effect_registry
      check_debug_checker
      measure_transition_duration
      measure_inp
      load_page(reduced_motion: true)
      @result.reduced_motion_tokens = motion_tokens
      measure_reduced_motion_lifecycle
      check_input_gate_on_unstyled_page
      measure_effect_pages
      @result
    end

    # Runs *expression* in the page for its side effect.
    private def evaluate(expression : String) : Nil
      @devtools.evaluate(expression)
    end

    # Runs *expression* in the page and reads its value as *type*.
    private def evaluate_as(type : T.class, expression : String) : T forall T
      raw = @devtools.evaluate(expression)
      type.from_json(raw.nil? ? "null" : raw.to_json)
    end

    private def evaluate_bool(expression : String) : Bool
      evaluate_as(Bool?, expression) == true
    end

    private def load_page(reduced_motion : Bool, query : String? = nil) : Nil
      @devtools.set_emulated_media([{name: "prefers-reduced-motion", value: reduced_motion ? "reduce" : "no-preference"}])
      url = query ? "#{@base_url}#{CATALOG_PATH}?#{query}" : "#{@base_url}#{CATALOG_PATH}"
      @devtools.call("Page.navigate", {url: url}.to_json)
      200.times do
        break if evaluate_bool("document.readyState === 'complete' && typeof globalThis.APControls === 'object'")
        sleep(50.milliseconds)
      end
      raise "the catalog page never loaded ap-controls.js" unless evaluate_bool("typeof globalThis.APControls === 'object'")
      evaluate(PAGE_INSTRUMENTS)
      sleep(300.milliseconds)
    end

    # Page-side instruments: the ap:* event log and buffered Event Timing.
    PAGE_INSTRUMENTS = <<-JS
      (() => {
        const lane = globalThis.__lane = { apEvents: [], eventEntries: [], interactions: [], loaf: [], inputPaints: [], excluded: [] };
        // The plain button's look: the properties hover, press and focus
        // change, plus the CSS transitions running on the button.
        const LOOK_PROPERTIES = ["background-color", "transform", "outline-style", "outline-color", "outline-width"];
        lane.lookOf = (el) => {
          const style = getComputedStyle(el);
          const transitions = el.getAnimations()
            .filter((a) => a instanceof CSSTransition && a.playState === "running")
            .map((a) => a.transitionProperty);
          return { values: LOOK_PROPERTIES.map((name) => style.getPropertyValue(name)), transitions };
        };
        // The catalog's focus ring color, resolved the way the button's is.
        lane.focusRingColor = (() => {
          const swatch = document.createElement("span");
          swatch.style.outlineColor = "var(--ap-color-border-focus)";
          document.body.append(swatch);
          const color = getComputedStyle(swatch).outlineColor;
          swatch.remove();
          return color;
        })();
        // Each input must make the catalog's own change, against the
        // settled look taken just before it: hover starts the background
        // change, press the transform, focus draws the 2px solid ring in
        // --ap-color-border-focus. The probe waits for every transition on
        // the button to end before each input, so a transition seen in the
        // frame began with that input.
        const EXPECTED_PROPERTY = { pointerover: 0, pointerdown: 1 };
        lane.expectedChange = (type, before, now) => {
          if (type === "keydown") {
            return now.values[2] === "solid" && now.values[4] === "2px" && now.values[3] === lane.focusRingColor && before.values[2] !== "solid";
          }
          const index = EXPECTED_PROPERTY[type];
          const name = LOOK_PROPERTIES[index];
          return now.values[index] !== before.values[index] || (now.transitions.includes(name) && !before.transitions.includes(name));
        };
        // After a hover, press or focus input, two times from the input
        // event's own timestamp: when the frame that carries the change
        // begins (the rAF callback's time), and when that frame has painted
        // (a message task after the rAF callback), the same way the module
        // times busy and results.
        const afterNextPaint = (done) => requestAnimationFrame((frameStart) => {
          const channel = new MessageChannel();
          channel.port1.onmessage = () => done(frameStart, performance.now());
          channel.port2.postMessage(null);
        });
        // Hover in, press in and focus in, each compared with the settled
        // look the probe takes just before the input; press out is timed only.
        for (const type of ["pointerover", "pointerdown", "pointerup", "keydown"]) {
          addEventListener(type, (event) => {
            const button = document.getElementById("plain-button");
            const onTarget = event.target instanceof Element && event.target.closest("#plain-button");
            if (!onTarget && type !== "keydown") return;
            const stamp = event.timeStamp;
            requestAnimationFrame((frameStart) => {
              const checked = type !== "pointerup" && lane.beforeLook;
              const changed = checked ? lane.expectedChange(type, lane.beforeLook, lane.lookOf(button)) : true;
              const focused = type !== "keydown" || document.activeElement === button;
              const channel = new MessageChannel();
              channel.port1.onmessage = () => lane.inputPaints.push({ type, frame: frameStart - stamp, latency: performance.now() - stamp, changed: changed && focused, checked: Boolean(checked), focus: document.activeElement?.id || document.activeElement?.tagName || "", look: JSON.stringify(lane.lookOf(button)) });
              channel.port2.postMessage(null);
            });
          }, true);
        }
        for (const name of ["pending", "busy", "progress", "success", "error", "revert", "rest", "budget-exceeded"]) {
          document.addEventListener(`ap:${name}`, (event) => {
            lane.apEvents.push({ type: name, id: event.target.id, ...event.detail });
          }, true);
        }
        new PerformanceObserver((list) => {
          for (const e of list.getEntries()) {
            const entry = { name: e.name, startTime: e.startTime, duration: e.duration,
              processingStart: e.processingStart, processingEnd: e.processingEnd,
              interactionId: e.interactionId || 0, target: e.target?.id || "" };
            lane.eventEntries.push(entry);
            // Interactions for INP; never cleared between steps.
            if (entry.interactionId > 0) lane.interactions.push(entry);
          }
        }).observe({ type: "event", durationThreshold: 16, buffered: true });
        new PerformanceObserver((list) => {
          for (const e of list.getEntries()) lane.loaf.push({ startTime: e.startTime, duration: e.duration, blockingDuration: e.blockingDuration });
        }).observe({ type: "long-animation-frame", buffered: true });
        return true;
      })()
      JS

    private def center_of(selector : String) : Tuple(Float64, Float64)
      point = evaluate_as(Array(Float64)?, %((() => { const e = document.querySelector(#{selector.to_json}); if (!e) return null; const r = e.getBoundingClientRect(); return [r.left + r.width / 2, r.top + r.height / 2]; })()))
      raise "no element #{selector}" unless point && point.size == 2
      {point[0], point[1]}
    end

    private def scroll_into_view(selector : String) : Nil
      evaluate(%(document.querySelector(#{selector.to_json}).scrollIntoView({block: "center"})))
      sleep(100.milliseconds)
    end

    private def mouse(type : String, x : Float64, y : Float64) : Nil
      button = type == "mouseMoved" ? "none" : "left"
      @devtools.call("Input.dispatchMouseEvent", {type: type, x: x, y: y, button: button, clickCount: 1}.to_json)
    end

    private def tap(selector : String) : Nil
      x, y = center_of(selector)
      mouse("mouseMoved", x, y)
      mouse("mousePressed", x, y)
      mouse("mouseReleased", x, y)
    end

    private def wait_for_rest(selector : String, timeout : Time::Span = 5.seconds) : Nil
      deadline = Time.instant + timeout
      until evaluate_bool(%(document.querySelector(#{selector.to_json}).getAttribute("data-ap-state") === null))
        raise "#{selector} never came back to rest" if Time.instant > deadline
        sleep(50.milliseconds)
      end
    end

    private def clear_lane : Nil
      evaluate("__lane.apEvents.length = 0; __lane.eventEntries.length = 0; __lane.loaf.length = 0; __lane.inputPaints.length = 0; APControls.debug.records.length = 0; true")
    end

    private def records_for(id : String) : Array(PageValues::DebugRecord)
      evaluate_as(Array(PageValues::DebugRecord), %(APControls.debug.records.filter((r) => r.control === #{id.to_json})))
    end

    private def ap_events_for(id : String) : Array(PageValues::ControlEvent)
      evaluate_as(Array(PageValues::ControlEvent), %(__lane.apEvents.filter((e) => e.id === #{id.to_json})))
    end

    private def motion_tokens : Hash(String, Float64)
      evaluate_as(Hash(String, Float64), "APControls.motion()")
    end

    # Hover, press and focus: CSS draws them, so the look must change in
    # the first frame after the input. Before each input the probe waits for
    # every transition on the plain button to end and takes its settled
    # look; in the first frame after the input, the page checks that the
    # catalog's change for that input began (see `lane.expectedChange`).
    # The same sampling on a copy of the page without its hover, press and
    # focus rules must find no change at all, which shows the gate can fail.
    private def measure_input_first_paint : Nil
      paints = sample_input_looks(cycles: 30, focus_moves: 10)
      checked = paints.select(&.checked)
      frame_interval = measure_refresh_interval
      frames = paints.map(&.frame).sort!
      latencies = paints.map(&.latency).sort!
      @result.refresh_interval_ms = frame_interval
      @result.input_changed_in_next_frame_percent = checked.empty? ? 0.0 : (checked.count(&.changed) * 100.0 / checked.size).round(1)
      @result.list_of_unchanged_inputs = checked.reject(&.changed).map { |paint| "#{paint.input_type} (focus #{paint.focus}, look #{paint.look})" }
      # A frame was skipped when the frame carrying the change began more
      # than one and a half frames after the input.
      skipped = paints.select { |paint| paint.frame > frame_interval * 1.5 }
      @result.input_frames_skipped = skipped.size
      @result.list_of_skipped_inputs = skipped.map { |paint| "#{paint.input_type}: frame began #{paint.frame.round(1)} ms after the input" }
      @result.input_next_frame_p95_ms = percentile(frames, 0.95)
      @result.input_next_frame_max_ms = frames.last? || -1.0
      @result.input_first_paint_p95_ms = percentile(latencies, 0.95)
      @result.input_first_paint_max_ms = latencies.last? || -1.0
      @result.input_first_paint_samples = checked.size
      # Event Timing as Chrome reports it. Headless Chrome has no display, so
      # its presentation times are not a screen's; the lane reports them and
      # gates on the frame numbers above.
      entries = evaluate_as(Array(PageValues::EventEntry), "__lane.eventEntries")
      relevant = entries.select { |entry| %w[pointerover pointerdown pointerup click keydown].includes?(entry.event_name) }
      @result.event_timing_max_ms = relevant.max_of?(&.duration) || 0.0
      @result.event_timing_processing_max_ms = relevant.max_of? { |entry| entry.processing_end - entry.start_time } || 0.0
    end

    # Loads the copy of the catalog page without its hover, press and focus
    # rules and samples it the same way; every input must read unchanged.
    private def check_input_gate_on_unstyled_page : Nil
      load_page(reduced_motion: false, query: UNSTYLED_QUERY)
      paints = sample_input_looks(cycles: 5, focus_moves: 3).select(&.checked)
      @result.input_samples_on_unstyled_page = paints.size
      @result.input_changed_on_unstyled_page = paints.count(&.changed)
    end

    private def sample_input_looks(cycles : Int32, focus_moves : Int32) : Array(PageValues::InputPaint)
      scroll_into_view("#plain-button")
      x, y = center_of("#plain-button")
      # Warm up: the first input after a load waits on the first frame.
      mouse("mouseMoved", x, y)
      mouse("mouseMoved", 5.0, 5.0)
      sleep(300.milliseconds)
      # The checker's breach flash is an outline animation; this phase keeps
      # its console line and leaves the button's look to the catalog's CSS.
      evaluate(%(document.documentElement.setAttribute("data-ap-debug", "console"); document.activeElement?.blur()))
      clear_lane
      cycles.times do
        mouse("mouseMoved", 5.0, 5.0)
        settle_plain_button
        mouse("mouseMoved", x, y)
        settle_plain_button
        mouse("mousePressed", x, y)
        settle_plain_button
        mouse("mouseReleased", x, y)
        settle_plain_button
      end
      # Focus in: Tab from the page heading lands on the plain button, the
      # page's first focusable control.
      mouse("mouseMoved", 5.0, 5.0)
      focus_moves.times do
        evaluate(%((() => { const heading = document.querySelector("h1"); heading.tabIndex = -1; heading.focus(); })()))
        settle_plain_button
        @devtools.press_key("Tab", "Tab", 9)
        settle_plain_button
      end
      sleep(100.milliseconds)
      paints = evaluate_as(Array(PageValues::InputPaint), "__lane.inputPaints")
      evaluate(%(document.documentElement.setAttribute("data-ap-debug", ""); __lane.beforeLook = null))
      paints
    end

    # Waits until no transition runs on the plain button (at most two
    # seconds, ten times the longest motion token), then records its look
    # as the one the next input is compared with.
    private def settle_plain_button : Nil
      evaluate_as(Bool, <<-JS)
        new Promise((resolve) => {
          const button = document.getElementById("plain-button");
          const deadline = performance.now() + 2000;
          const step = () => {
            if (button.getAnimations().length === 0 || performance.now() > deadline) {
              __lane.beforeLook = __lane.lookOf(button);
              resolve(true);
            } else {
              requestAnimationFrame(step);
            }
          };
          requestAnimationFrame(step);
        })
        JS
    end

    private def percentile(sorted : Array(Float64), fraction : Float64) : Float64
      return -1.0 if sorted.empty?
      sorted[((sorted.size - 1) * fraction).round.to_i]
    end

    # The refresh interval of the display under test: the median gap between
    # REFRESH_SAMPLES requestAnimationFrame callbacks, never assumed. 16.67 ms
    # at 60 Hz, 8.33 ms at 120 Hz.
    private def measure_refresh_interval : Float64
      interval = evaluate_as(Float64, <<-JS)
        new Promise((resolve) => {
          const stamps = [];
          const step = (time) => {
            stamps.push(time);
            if (stamps.length <= #{REFRESH_SAMPLES}) { requestAnimationFrame(step); return; }
            const gaps = stamps.slice(1).map((t, i) => t - stamps[i]).sort((a, b) => a - b);
            resolve(gaps[Math.floor(gaps.length / 2)]);
          };
          requestAnimationFrame(step);
        })
        JS
      raise "requestAnimationFrame gave no refresh interval" unless interval > 0
      interval.round(3)
    end

    # The refresh interval measure_input_first_paint took; every later
    # measure that counts frames uses it.
    private def refresh_interval_ms : Float64
      interval = @result.refresh_interval_ms
      raise "the refresh interval was not measured" unless interval > 0
      interval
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
      main_thread = stop_trace(refresh_interval_ms)

      {"quick-save", "slow-publish", "short-busy"}.each do |id|
        rows = records_for(id)
        rows.each_with_index do |row, index|
          earlier = rows[0...index].reverse
          case row.to
          when "busy"
            if shown = row.trigger_to_paint_ms
              busy_first_paint << shown
            end
            if pending = earlier.find { |candidate| candidate.to == "pending" && candidate.trigger_at == row.trigger_at }
              busy_delay_error << ((row.at - pending.at) - motion_token("delayBusy")).abs
            end
          when "success"
            if shown = row.result_to_paint_ms
              result_first_paint << shown
            end
            if busy = earlier.find { |candidate| candidate.to == "busy" && candidate.trigger_at == row.trigger_at }
              busy_hold << row.at - busy.at
            end
          when "rest"
            # Only a rest the hold timer reached; a new tap ends success early.
            if success = earlier.find { |candidate| candidate.to == "success" && candidate.trigger_at == row.trigger_at }
              hold_success_error << ((row.at - success.at) - motion_token("holdSuccess")).abs
            end
          end
        end
        pendings = ap_events_for(id).count { |event| event.event_type == "pending" }
        dropped_taps += 1 if id != "quick-save" && pendings != 4
      end
      records_for("failing-send").each do |row|
        next unless row.to == "error"
        if shown = row.result_to_paint_ms
          result_first_paint << shown
        end
      end

      @result.list_of_busy_first_paint_ms = busy_first_paint
      @result.busy_first_paint_max_ms = busy_first_paint.max? || -1.0
      @result.list_of_result_first_paint_ms = result_first_paint
      @result.result_first_paint_max_ms = result_first_paint.max? || -1.0
      @result.busy_min_hold_ms = busy_hold.min? || -1.0
      @result.busy_hold_samples = busy_hold.size
      @result.motion_duration_error_ms = MotionErrors.new(busy_delay_error.max? || -1.0, hold_success_error.max? || -1.0)
      @result.controls_with_undropped_taps = dropped_taps
      @result.main_thread = main_thread
      @result.long_animation_frames = evaluate_as(Int32, "__lane.loaf.length")
    end

    private def motion_token(name : String) : Float64
      evaluate_as(Float64?, "APControls.motion().#{name}") || raise "motion token #{name} is missing"
    end

    TRACE_CATEGORIES = ["toplevel", "devtools.timeline", "disabled-by-default-devtools.timeline"]

    private def start_trace : Nil
      @devtools.take_events("Tracing.dataCollected")
      @devtools.call("Tracing.start", {transferMode: "ReportEvents", traceConfig: {includedCategories: TRACE_CATEGORIES}}.to_json)
    end

    # Sums the renderer main thread's task time in each bin of the traced
    # window one refresh interval (*interval_ms*) long, for the 4 ms p95
    # budget, and counts the stretches of work longer than the interval: a
    # bin cannot hold more work than its own length, so the dropped-frame
    # rule counts stretches, not bins.
    private def stop_trace(interval_ms : Float64) : MainThreadCost
      @devtools.call("Tracing.end")
      @devtools.wait_for_event("Tracing.tracingComplete", 60.seconds)
      events = @devtools.take_events("Tracing.dataCollected").flat_map do |message|
        TracingChunk.from_json(message.to_json).params.value
      end
      main = events.find { |event| event.phase == "M" && event.event_name == "thread_name" && event.thread_name == "CrRendererMain" }
      raise "the trace has no renderer main thread" unless main
      tasks = events.select { |event| event.pid == main.pid && event.tid == main.tid && event.phase == "X" && event.event_name == "RunTask" }
      raise "the trace has no main-thread tasks" if tasks.empty?
      first = tasks.min_of(&.timestamp_us)
      last = tasks.max_of { |task| task.timestamp_us + task.duration_us }
      bin_microseconds = interval_ms * 1000.0
      bins = Array.new(((last - first) / bin_microseconds).ceil.to_i + 1, 0.0)
      tasks.each do |task|
        start = task.timestamp_us
        finish = task.timestamp_us + task.duration_us
        index = ((start - first) / bin_microseconds).to_i
        while start < finish && index < bins.size
          bin_end = first + (index + 1) * bin_microseconds
          slice = Math.min(finish, bin_end) - start
          bins[index] += slice
          start = bin_end
          index += 1
        end
      end
      sorted = bins.map { |microseconds| microseconds / 1000.0 }.sort!
      p95 = sorted[((sorted.size - 1) * 0.95).round.to_i]
      list_of_stretch_lengths_ms = work_stretch_lengths_ms(tasks)
      MainThreadCost.new(sorted.size, p95.round(3), sorted.last.round(3), interval_ms,
        list_of_stretch_lengths_ms.count { |ms| ms > interval_ms }, (list_of_stretch_lengths_ms.max? || 0.0).round(3))
    end

    # The lengths, in milliseconds, of the stretches of work in *tasks*:
    # tasks less than STRETCH_GAP_MICROSECONDS apart (or nested) are one
    # stretch.
    private def work_stretch_lengths_ms(tasks : Array(TraceEvent)) : Array(Float64)
      list_of_stretches = [] of {Float64, Float64}
      tasks.sort_by(&.timestamp_us).each do |task|
        start = task.timestamp_us
        finish = start + task.duration_us
        last = list_of_stretches.last?
        if last && start - last[1] < STRETCH_GAP_MICROSECONDS
          list_of_stretches[-1] = {last[0], Math.max(last[1], finish)}
        else
          list_of_stretches << {start, finish}
        end
      end
      list_of_stretches.map { |stretch| (stretch[1] - stretch[0]) / 1000.0 }
    end

    private def state_of(selector : String) : String
      evaluate_as(String, %(document.querySelector(#{selector.to_json}).getAttribute("data-ap-state") || "rest"))
    end

    private def attribute(selector : String, name : String) : String?
      evaluate_as(String?, %(document.querySelector(#{selector.to_json}).getAttribute(#{name.to_json})))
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
      sequence = ap_events_for("slow-publish").map(&.event_type)
      checks["events: ap:pending, ap:busy, ap:success, ap:rest in order"] = sequence == %w[pending busy success rest]
      checks["events: every detail carries from, to, at and elapsed"] = ap_events_for("slow-publish").all?(&.has_a_full_detail?)

      scroll_into_view("#failing-send")
      tap("#failing-send")
      sleep(400.milliseconds)
      described = attribute("#failing-send", "aria-describedby") || ""
      message = evaluate_as(PageValues::MessageView?, %((() => { const m = document.getElementById(#{described.split.first?.to_s.to_json}); return m ? { text: m.textContent, role: m.getAttribute("role"), hidden: m.hidden } : null; })()))
      message_is_shown = !message.nil? && message.text == "The server refused the draft." && message.role == "alert" && !message.hidden
      checks["error: data-ap-state error, aria-invalid, message linked by aria-describedby"] = state_of("#failing-send") == "error" && attribute("#failing-send", "aria-invalid") == "true" && message_is_shown
      x, y = center_of("#failing-send")
      mouse("mousePressed", x, y)
      checks["error to rest: the next press clears the error"] = state_of("#failing-send") != "error" && attribute("#failing-send", "aria-invalid").nil?
      mouse("mouseReleased", x, y)
      sleep(400.milliseconds)

      scroll_into_view("#revert-checkbox")
      tap("#revert-checkbox")
      sleep(20.milliseconds)
      checks["optimistic: the checkbox ticks at once"] = evaluate_bool(%(document.querySelector("#revert-checkbox").checked))
      sleep(400.milliseconds)
      checks["revert: the checkbox unticks, ap:revert fires, error shows"] = !evaluate_bool(%(document.querySelector("#revert-checkbox").checked)) &&
                                                                             ap_events_for("revert-checkbox").any? { |event| event.event_type == "revert" } && state_of("#revert-checkbox") == "error"

      scroll_into_view("#wifi-toggle")
      tap("#wifi-toggle")
      sleep(500.milliseconds)
      checks["toggle success: the switch keeps its new value"] = evaluate_bool(%(document.querySelector("#wifi-toggle").checked)) && state_of("#wifi-toggle") == "success"

      evaluate(%((() => { const s = document.querySelector("#plan-select"); s.value = "team"; s.dispatchEvent(new Event("change", { bubbles: true })); })()))
      sleep(300.milliseconds)
      checks["select revert: the shown value goes back to the old one"] = evaluate_as(String, %(document.querySelector("#plan-select").value)) == "starter" && state_of("#plan-select") == "error"

      evaluate(%((() => { const s = document.querySelector("#volume-slider"); s.value = "7"; s.dispatchEvent(new Event("change", { bubbles: true })); })()))
      sleep(10.milliseconds)
      held = evaluate_as(String, %(document.querySelector("#volume-slider").value))
      sleep(300.milliseconds)
      checks["not optimistic: the slider keeps its old value until the server agrees"] = held == "4" && evaluate_as(String, %(document.querySelector("#volume-slider").value)) == "7"

      evaluate(%((() => { const f = document.querySelector("#handle-field"); f.value = "taken"; f.dispatchEvent(new Event("change", { bubbles: true })); })()))
      sleep(300.milliseconds)
      in_error = state_of("#handle-field") == "error"
      evaluate(%(document.querySelector("#handle-field").dispatchEvent(new Event("input", { bubbles: true }))))
      checks["text field: an error clears on the next keystroke"] = in_error && state_of("#handle-field") == "rest"

      checks["design-system.js behaviors load with the module"] = evaluate_bool("typeof globalThis.AssetPipelineDesignSystem === 'object'")
      @result.states = checks
    end

    private def check_effect_registry : Nil
      result = evaluate_as(PageValues::EffectRegistryLog, <<-JS)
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
      log = result.log.map(&.join(" "))
      @result.effect_registry = {
        "attach runs for an element already on the page"  => log[0]? == "attach duration-probe number",
        "detach runs when the name leaves data-ap-effect" => log[1]? == "detach duration-probe",
        "attach runs again when the name comes back"      => log[2]? == "attach duration-probe number",
        "attach runs for an element added later"          => log[3]? == "attach lane-extra number",
        "detach runs when the element is removed"         => log[4]? == "detach lane-extra",
        "a second registration of one name throws"        => result.duplicate,
      }
    end

    # A click listener that holds the main thread past the pending budget must
    # produce one [experience] report and an ap:budget-exceeded event.
    private def check_debug_checker : Nil
      clear_lane
      evaluate("__lane.excluded.push([performance.now(), Infinity])")
      evaluate(%(addEventListener("click", () => { const until = performance.now() + 40; while (performance.now() < until) {} }, { capture: true, once: true }); true))
      scroll_into_view("#quick-save")
      tap("#quick-save")
      sleep(500.milliseconds)
      exceeded = ap_events_for("quick-save").count { |event| event.event_type == "budget-exceeded" }
      @result.debug_checker_reports_breach = exceeded >= 1
      wait_for_rest("#quick-save")
      evaluate("__lane.excluded[__lane.excluded.length - 1][1] = performance.now()")
    end

    # The probe's background change runs on `duration-fast`; its measured
    # length must match the token within one frame. Transition events fire
    # on frame boundaries, so a correct transition already reads up to one
    # frame long: the gate is the median of seven samples, in frames of the
    # page's measured interval.
    private def measure_transition_duration : Nil
      result = evaluate_as(PageValues::TransitionSamples, <<-JS)
        (async () => {
          const probe = document.querySelector("#duration-probe");
          const samples = [];
          for (let i = 0; i < 7; i += 1) {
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
      samples = result.samples.sort
      @result.list_of_transition_samples_ms = samples.map(&.round(2))
      return if samples.empty?
      median = samples[samples.size // 2]
      error = (median - result.token).abs
      @result.transition_duration_error_ms = error.round(2)
      @result.transition_duration_error_frames = (error / refresh_interval_ms).round(3)
    end

    # INP as browsers define it: each interaction's longest event, then the
    # worst of them with one left out per 50 interactions. The debug check's
    # deliberately slowed tap is not counted.
    private def measure_inp : Nil
      entries = evaluate_as(Array(PageValues::EventEntry), <<-JS)
        __lane.interactions.filter((e) => !__lane.excluded.some(([from, to]) => e.startTime >= from && e.startTime <= to))
        JS
      latencies = entries.group_by(&.interaction_id).values.map(&.max_of(&.duration)).sort!.reverse!
      @result.inp_interactions = latencies.size
      @result.inp_ms = latencies.empty? ? 0.0 : latencies[Math.min(latencies.size // 50, latencies.size - 1)]
    end

    # With Reduce Motion on, deadlines and holds stay; the lifecycle still
    # runs and meets them.
    private def measure_reduced_motion_lifecycle : Nil
      clear_lane
      scroll_into_view("#slow-publish")
      tap("#slow-publish")
      wait_for_rest("#slow-publish")
      sequence = ap_events_for("slow-publish").map(&.event_type)
      rows = records_for("slow-publish")
      busy = rows.find { |row| row.to == "busy" }
      @result.list_of_reduced_motion_events = sequence
      @result.reduced_motion_busy_first_paint_ms = busy.try(&.trigger_to_paint_ms) || -1.0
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

require "./effect_pages_probe"

WebLatencyProbe.main(ARGV)
