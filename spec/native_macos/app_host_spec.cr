require "file_utils"
require "spec"
require "../../src/ui"

# `UI::App.run` ends in several ways a spec process could not survive (a
# logout quit calls `exit`), so each example runs the fixture app in
# spec/native_macos/fixtures/app_host_fixture.cr in a child process, ends it
# the way a person or the system would, and checks the child's exit status
# and the marker lines it wrote. A quit path that ends the process early
# loses its `run returned` line; one that never stops the loop times out.
#
# The fixture links the same bridge archives as this spec. They come from
# build/native/macos/link_flags (written by `make test-macos`), or from
# AP_NATIVE_LINK_FLAGS when the spec runs on its own.
{% if flag?(:macos) %}
  module AppHostSpec
    ROOT            = File.expand_path("../..", __DIR__)
    FIXTURES        = File.join(__DIR__, "fixtures")
    BUILD_DIR       = File.join(Dir.tempdir, "app_host_spec-#{Process.pid}")
    FIXTURE_APP     = File.join(BUILD_DIR, "app_host_fixture")
    QUIT_SENDER     = File.join(BUILD_DIR, "send_quit_event")
    LINK_FLAGS_FILE = File.join(ROOT, "build/native/macos/link_flags")
    DEADLINE        = 30.seconds
    MACOS_FLOOR     = "26.0"

    # A Crystal program running an AppKit run loop with the Boehm collector
    # crashes now and then while the run loop drains its autorelease pool
    # (crimson-knight/crystal#115). The host is not involved: a bare
    # NSApplication program crashes the same way. A run whose stderr carries
    # exactly that crash (see `known_collector_crash?`) is tried again, up to
    # this many times in all; any other crash fails the example at once.
    ATTEMPTS_FOR_KNOWN_CRASH = 3
    KNOWN_CRASH_ISSUE        = "https://github.com/crimson-knight/crystal/issues/115"

    # The marker lines of a quit that stops the loop and returns from `run`.
    RETURNED_FROM_RUN = ["ready", "will_terminate", "run returned 0", "at_exit"]

    # `exit_code` is nil when a signal ended the child.
    record FixtureRun, exit_code : Int32?, markers : Array(String), error_output : String

    def self.link_flags : String
      if flags = ENV["AP_NATIVE_LINK_FLAGS"]?
        return flags
      end
      return File.read(LINK_FLAGS_FILE).strip if File.exists?(LINK_FLAGS_FILE)
      raise "app_host_spec needs the bridge link flags: run `make test-macos`, or set AP_NATIVE_LINK_FLAGS"
    end

    # Builds the fixture app and the Apple-event sender once per spec run.
    def self.build_tools : Nil
      return if File.exists?(FIXTURE_APP) && File.exists?(QUIT_SENDER)
      Dir.mkdir_p(BUILD_DIR)
      # --single-module: crystal-alpha 1.22.3's split-module codegen fails on
      # this fixture ("Terminator found in the middle of a basic block",
      # crimson-knight/crystal#116).
      run_build("crystal-alpha", ["build", "--single-module", File.join(FIXTURES, "app_host_fixture.cr"),
                                  "-o", FIXTURE_APP, "-Dmacos", "--link-flags=#{link_flags}"])
      run_build("xcrun", ["clang", "-mmacosx-version-min=#{MACOS_FLOOR}", "-framework", "CoreServices",
                          File.join(FIXTURES, "send_quit_event.c"), "-o", QUIT_SENDER])
    end

    private def self.run_build(command : String, args : Array(String)) : Nil
      output = IO::Memory.new
      env = {"MACOSX_DEPLOYMENT_TARGET" => MACOS_FLOOR}
      status = Process.run(command, args, env: env, output: output, error: output)
      raise "#{command} #{args.join(" ")} failed:\n#{output}" unless status.success?
    end

    # True when `error_output` is the crimson-knight/crystal#115 crash: a
    # segfault whose first frame after the signal trampoline is the
    # autorelease pool's release, reached from the run loop's per-callout
    # pool pop. A segfault anywhere else is not this crash.
    def self.known_collector_crash?(error_output : String) : Bool
      return false unless error_output.includes?("Invalid memory access")
      lines = error_output.lines
      trampoline = lines.index(&.includes?("_sigtramp"))
      return false unless trampoline
      first_frame = lines[trampoline + 1]?
      return false unless first_frame
      (first_frame.includes?("AutoreleasePoolPage12releaseUntil") || first_frame.includes?("objc_autoreleasePoolPop")) &&
        error_output.includes?("__CFRunLoopPerCalloutARPEnd")
    end

    # Runs the fixture in `mode` (see `run_fixture_once`), trying again when a
    # run hit the known collector crash. An error from the block that drives
    # the child (a signal sent after the child died, say) is raised only when
    # the run was not that crash.
    def self.run_fixture(mode : String, wait_until_ready : Bool = true, settle : Time::Span = 0.seconds,
                         ready_marker : String = "ready",
                         & : Int64 -> _) : FixtureRun
      attempt = 1
      loop do
        drive_error = nil
        result = run_fixture_once(mode, wait_until_ready, settle, ready_marker) do |pid|
          yield pid
        rescue error
          drive_error = error
        end
        unless known_collector_crash?(result.error_output)
          if error = drive_error
            raise error
          end
          return result
        end
        if attempt == ATTEMPTS_FOR_KNOWN_CRASH
          fail "the fixture in mode #{mode} hit the known collector crash #{ATTEMPTS_FOR_KNOWN_CRASH} times " \
               "(#{KNOWN_CRASH_ISSUE}):\n#{result.error_output}"
        end
        STDERR.puts "app_host_spec: mode #{mode} hit the known collector crash (#{KNOWN_CRASH_ISSUE}); trying again"
        attempt += 1
      end
    end

    # Starts the fixture in `mode`, waits for the `ready_marker` line when
    # `wait_until_ready` is set and then for `settle` more, yields the child's
    # pid, and returns how the child ended.
    private def self.run_fixture_once(mode : String, wait_until_ready : Bool, settle : Time::Span, ready_marker : String,
                                      & : Int64 -> _) : FixtureRun
      build_tools
      run_id = "#{mode}-#{Random.new.hex(4)}"
      markers_path = File.join(BUILD_DIR, "markers-#{run_id}.txt")
      error_path = File.join(BUILD_DIR, "stderr-#{run_id}.txt")
      process = File.open(error_path, "w") do |error_file|
        Process.new(FIXTURE_APP, [mode, markers_path], env: {"CRYSTAL_WORKERS" => "1"},
          output: Process::Redirect::Close, error: error_file)
      end
      started_at = Time.instant
      if wait_until_ready
        until marker_lines(markers_path).includes?(ready_marker) || process.terminated?
          fail_on_deadline(process, started_at, mode, error_path)
          sleep 50.milliseconds
        end
        sleep settle
      end
      yield process.pid unless process.terminated?
      until process.terminated?
        fail_on_deadline(process, started_at, mode, error_path)
        sleep 50.milliseconds
      end
      FixtureRun.new(process.wait.exit_code?, marker_lines(markers_path), File.read(error_path))
    end

    def self.send_quit_event(pid : Int64, reason : String? = nil) : Nil
      args = [pid.to_s]
      args << reason if reason
      status = Process.run(QUIT_SENDER, args)
      raise "send_quit_event #{args.join(" ")} failed" unless status.success?
    end

    private def self.marker_lines(path : String) : Array(String)
      File.exists?(path) ? File.read_lines(path) : [] of String
    end

    private def self.fail_on_deadline(process : Process, started_at : Time::Instant, mode : String,
                                      error_path : String) : Nil
      return if Time.instant - started_at < DEADLINE
      process.signal(Signal::KILL) rescue nil
      fail "the fixture in mode #{mode} did not finish within #{DEADLINE.total_seconds.to_i} s:\n#{File.read(error_path)}"
    end

    # The background alpha a renderer gives a VStack without a background.
    def self.root_fill_alpha(renders_for_a_live_window : Bool) : Float64
      renderer = UI::AppKit::Renderer.new
      renderer.renders_for_a_live_window = renders_for_a_live_window
      stack = UI::VStack.new(spacing: 12.0)
      stack << UI::Label.new("Hello")
      stack_view = renderer.render(stack).handle.ptr!
      bridge = UI::AppKit::LibObjCBridge
      layer = bridge.objc_send(stack_view, bridge.sel_registerName("layer"))
      color = bridge.objc_send(layer, bridge.sel_registerName("backgroundColor"))
      color.null? ? 0.0 : LibGraphics.CGColorGetAlpha(color)
    end

    def self.with_capture_appearance(value : String, &)
      previous = ENV["HIG_APPEARANCE"]?
      ENV["HIG_APPEARANCE"] = value
      yield
    ensure
      ENV["HIG_APPEARANCE"] = previous
    end

    lib LibGraphics
      fun CGColorGetAlpha(color : Void*) : Float64
    end
  end

  Spec.after_suite { FileUtils.rm_rf(AppHostSpec::BUILD_DIR) }

  describe UI::App do
    describe ".run" do
      it "returns 0 after the window closes (close button, Cmd-W)" do
        result = AppHostSpec.run_fixture("close") { }
        result.markers.should eq(["ready", "window found", "will_terminate", "run returned 0", "at_exit"])
        result.exit_code.should eq(0)
      end

      it "returns 0 after Quit (Cmd-Q, the app menu)" do
        result = AppHostSpec.run_fixture("quit") { }
        result.markers.should eq(AppHostSpec::RETURNED_FROM_RUN)
        result.exit_code.should eq(0)
      end

      it "returns 0 after Quit from the Dock (kAEQuitApplication)" do
        result = AppHostSpec.run_fixture("wait") { |pid| AppHostSpec.send_quit_event(pid) }
        result.markers.should eq(AppHostSpec::RETURNED_FROM_RUN)
        result.exit_code.should eq(0)
      end

      {% for signal in %w[TERM INT HUP] %}
        it "returns 0 after SIG{{ signal.id }}" do
          result = AppHostSpec.run_fixture("wait") { |pid| Process.signal(Signal::{{ signal.id }}, pid) }
          result.markers.should eq(AppHostSpec::RETURNED_FROM_RUN)
          result.exit_code.should eq(0)
        end
      {% end %}

      it "returns 0 after SIGTERM reaches a hidden, idle run loop" do
        result = AppHostSpec.run_fixture("wait_hidden", ready_marker: "hidden", settle: 3.seconds) do |pid|
          Process.signal(Signal::TERM, pid)
        end
        result.markers.should eq(["ready", "hidden", "will_terminate", "run returned 0", "at_exit"])
        result.exit_code.should eq(0)
      end

      it "returns 0 after SIGTERM arrives while the view block runs the run loop" do
        result = AppHostSpec.run_fixture("build_spins", ready_marker: "building") { |pid| Process.signal(Signal::TERM, pid) }
        result.markers.should eq(["building", "will_terminate", "run returned 0", "at_exit"])
        result.exit_code.should eq(0)
      end

      it "returns 0 after SIGTERM arrives while a modal alert is open" do
        result = AppHostSpec.run_fixture("modal", ready_marker: "modal open") { |pid| Process.signal(Signal::TERM, pid) }
        result.markers.should eq(["ready", "modal open", "will_terminate", "run returned 0", "at_exit"])
        result.exit_code.should eq(0)
      end

      it "returns 0 after SIGTERM arrives while a main-queue block runs a modal alert" do
        result = AppHostSpec.run_fixture("modal_main_queue", ready_marker: "modal open", settle: 500.milliseconds) do |pid|
          Process.signal(Signal::TERM, pid)
        end
        result.markers.should eq(["ready", "modal open", "will_terminate", "run returned 0", "at_exit"])
        result.exit_code.should eq(0)
      end

      it "gives processes it starts the default signal dispositions and restores its own after run" do
        result = AppHostSpec.run_fixture("child_signal") { }
        result.markers.should eq(["ready", "child wait status 15", "will_terminate", "run returned 0",
                                  "sigterm after run: default", "at_exit"])
        result.exit_code.should eq(0)
      end

      it "returns 2 off the main thread without running will_terminate" do
        result = AppHostSpec.run_fixture("offmain", wait_until_ready: false) { }
        result.markers.should eq(["offmain run returned 2", "at_exit"])
        result.exit_code.should eq(0)
      end

      {% for reason in %w[logout restart shutdown really_logout restart_dialog shutdown_dialog] %}
        it "exits through Crystal's exit on a {{ reason.id }} (kAEQuitReason)" do
          result = AppHostSpec.run_fixture("wait") { |pid| AppHostSpec.send_quit_event(pid, {{ reason }}) }
          result.markers.should eq(["ready", "will_terminate", "at_exit"])
          result.exit_code.should eq(0)
        end
      {% end %}

      it "returns 1 and still runs will_terminate once when the view block raises" do
        result = AppHostSpec.run_fixture("fail_render", wait_until_ready: false) { }
        result.markers.should eq(["will_terminate", "run returned 1", "at_exit"])
        result.exit_code.should eq(1)
      end

      it "runs a failing will_terminate once and still returns 0" do
        result = AppHostSpec.run_fixture("fail_shutdown") { }
        result.markers.should eq(AppHostSpec::RETURNED_FROM_RUN)
        result.exit_code.should eq(0)
      end

      it "returns 3 from a nested run without running its will_terminate" do
        result = AppHostSpec.run_fixture("nested") { }
        result.markers.should eq(["ready", "nested run returned 3", "will_terminate", "run returned 0", "at_exit"])
        result.exit_code.should eq(0)
      end

      it "shows the root view without a fill of its own (#40)" do
        result = AppHostSpec.run_fixture("root_fill") { }
        result.markers.should eq(["ready", "root fill alpha 0.0", "will_terminate", "run returned 0", "at_exit"])
        result.exit_code.should eq(0)
      end
    end
  end

  # The root fill behind amberframework/asset_pipeline#40: a renderer for a
  # live window leaves a background-less VStack transparent, whatever the
  # capture harness's HIG_APPEARANCE says; the offscreen capture path keeps
  # its opaque fill.
  describe UI::AppKit::Renderer do
    describe "#renders_for_a_live_window?" do
      it "leaves a VStack without a background transparent in a live window" do
        AppHostSpec.with_capture_appearance("light") { AppHostSpec.root_fill_alpha(true).should eq(0.0) }
      end

      it "keeps the opaque capture fill offscreen" do
        AppHostSpec.with_capture_appearance("light") { AppHostSpec.root_fill_alpha(false).should eq(1.0) }
      end
    end
  end
{% end %}
