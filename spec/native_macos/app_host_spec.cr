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
    ROOT         = File.expand_path("../..", __DIR__)
    FIXTURES     = File.join(__DIR__, "fixtures")
    BUILD_DIR    = File.join(Dir.tempdir, "app_host_spec-#{Process.pid}")
    FIXTURE_APP  = File.join(BUILD_DIR, "app_host_fixture")
    QUIT_SENDER  = File.join(BUILD_DIR, "send_quit_event")
    DEADLINE     = 30.seconds
    MACOS_FLOOR  = "26.0"
    LINK_FLAGS_FILE = File.join(ROOT, "build/native/macos/link_flags")

    record FixtureRun, exit_code : Int32, markers : Array(String)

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
      run_build("crystal-alpha", ["build", File.join(FIXTURES, "app_host_fixture.cr"), "-o", FIXTURE_APP,
                                  "-Dmacos", "--link-flags=#{link_flags}"])
      run_build("xcrun", ["clang", "-mmacosx-version-min=#{MACOS_FLOOR}", "-framework", "CoreServices",
                          File.join(FIXTURES, "send_quit_event.c"), "-o", QUIT_SENDER])
    end

    private def self.run_build(command : String, args : Array(String)) : Nil
      output = IO::Memory.new
      env = {"MACOSX_DEPLOYMENT_TARGET" => MACOS_FLOOR}
      status = Process.run(command, args, env: env, output: output, error: output)
      raise "#{command} #{args.join(" ")} failed:\n#{output}" unless status.success?
    end

    # Starts the fixture in `mode`, waits for its run loop when `wait_until_ready`
    # is set, yields the child's pid, and returns how the child ended.
    def self.run_fixture(mode : String, wait_until_ready : Bool = true, & : Int64 -> _) : FixtureRun
      build_tools
      markers_path = File.join(BUILD_DIR, "markers-#{mode}-#{Random.new.hex(4)}.txt")
      process = Process.new(FIXTURE_APP, [mode, markers_path], env: {"CRYSTAL_WORKERS" => "1"},
        output: Process::Redirect::Close, error: Process::Redirect::Close)
      started_at = Time.instant
      if wait_until_ready
        until marker_lines(markers_path).includes?("ready")
          fail_on_deadline(process, started_at, mode)
          sleep 50.milliseconds
        end
      end
      yield process.pid
      until process.terminated?
        fail_on_deadline(process, started_at, mode)
        sleep 50.milliseconds
      end
      FixtureRun.new(process.wait.exit_code, marker_lines(markers_path))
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

    private def self.fail_on_deadline(process : Process, started_at : Time::Instant, mode : String) : Nil
      return if Time.instant - started_at < DEADLINE
      process.signal(Signal::KILL) rescue nil
      fail "the fixture in mode #{mode} did not finish within #{DEADLINE.total_seconds.to_i} s"
    end
  end

  Spec.after_suite { FileUtils.rm_rf(AppHostSpec::BUILD_DIR) }

  # The marker lines of a quit that stops the loop and returns from `run`.
  RETURNED_FROM_RUN = ["ready", "will_terminate", "run returned 0", "at_exit"]

  describe UI::App do
    describe ".run" do
      it "returns 0 after the window closes (close button, Cmd-W)" do
        result = AppHostSpec.run_fixture("close") { }
        result.markers.should eq(["ready", "window found", "will_terminate", "run returned 0", "at_exit"])
        result.exit_code.should eq(0)
      end

      it "returns 0 after Quit (Cmd-Q, the app menu)" do
        result = AppHostSpec.run_fixture("quit") { }
        result.markers.should eq(RETURNED_FROM_RUN)
        result.exit_code.should eq(0)
      end

      it "returns 0 after Quit from the Dock (kAEQuitApplication)" do
        result = AppHostSpec.run_fixture("wait") { |pid| AppHostSpec.send_quit_event(pid) }
        result.markers.should eq(RETURNED_FROM_RUN)
        result.exit_code.should eq(0)
      end

      {% for signal in %w[TERM INT HUP] %}
        it "returns 0 after SIG{{ signal.id }}" do
          result = AppHostSpec.run_fixture("wait") { |pid| Process.signal(Signal::{{ signal.id }}, pid) }
          result.markers.should eq(RETURNED_FROM_RUN)
          result.exit_code.should eq(0)
        end
      {% end %}

      it "exits through Crystal's exit on a logout (kAEQuitReason = kAELogOut)" do
        result = AppHostSpec.run_fixture("wait") { |pid| AppHostSpec.send_quit_event(pid, "logout") }
        result.markers.should eq(["ready", "will_terminate", "at_exit"])
        result.exit_code.should eq(0)
      end

      it "returns 1 and still runs will_terminate once when the view block raises" do
        result = AppHostSpec.run_fixture("fail_render", wait_until_ready: false) { }
        result.markers.should eq(["will_terminate", "run returned 1", "at_exit"])
        result.exit_code.should eq(1)
      end

      it "runs a failing will_terminate once and still returns 0" do
        result = AppHostSpec.run_fixture("fail_shutdown") { }
        result.markers.should eq(RETURNED_FROM_RUN)
        result.exit_code.should eq(0)
      end

      it "returns 3 from a nested run and keeps the running host" do
        result = AppHostSpec.run_fixture("nested") { }
        result.markers.should eq(["ready", "nested run returned 3", "will_terminate", "run returned 0", "at_exit"])
        result.exit_code.should eq(0)
      end
    end
  end

  # The root fill behind amberframework/asset_pipeline#40: a renderer for a
  # live window leaves a background-less VStack transparent, whatever the
  # capture harness's HIG_APPEARANCE says; the offscreen capture path keeps
  # its opaque fill.
  lib LibAppHostSpecGraphics
    fun CGColorGetAlpha(color : Void*) : Float64
  end

  def root_fill_alpha(renders_for_a_live_window : Bool) : Float64
    renderer = UI::AppKit::Renderer.new
    renderer.renders_for_a_live_window = renders_for_a_live_window
    stack = UI::VStack.new(spacing: 12.0)
    stack << UI::Label.new("Hello")
    stack_view = renderer.render(stack).handle.ptr!
    bridge = UI::AppKit::LibObjCBridge
    layer = bridge.objc_send(stack_view, bridge.sel_registerName("layer"))
    color = bridge.objc_send(layer, bridge.sel_registerName("backgroundColor"))
    color.null? ? 0.0 : LibAppHostSpecGraphics.CGColorGetAlpha(color)
  end

  def with_capture_appearance(value : String, &)
    previous = ENV["HIG_APPEARANCE"]?
    ENV["HIG_APPEARANCE"] = value
    yield
  ensure
    ENV["HIG_APPEARANCE"] = previous
  end

  describe UI::AppKit::Renderer do
    describe "#renders_for_a_live_window?" do
      it "leaves a VStack without a background transparent in a live window" do
        with_capture_appearance("light") { root_fill_alpha(true).should eq(0.0) }
      end

      it "keeps the opaque capture fill offscreen" do
        with_capture_appearance("light") { root_fill_alpha(false).should eq(1.0) }
      end
    end
  end
{% end %}
