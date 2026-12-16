# `UI::App.run`: the native app host. An app's whole entry point is
#
# ```
# require "asset_pipeline/ui"
#
# UI::App.run { MyApp::MainView.new.build }
# ```
#
# The host (`src/ui/native/app_host.m`, a member of libasset_pipeline_bridge.a)
# opens the window on the main thread, asks Crystal once for the root view,
# renders it with the platform renderer the target selects, and runs the
# platform's main run loop. `UI::App` itself is the declarative screen
# registry in `asset_pipeline/native_app`; `run` is its class method so an
# app can call it on `UI::App` or on its own subclass.

require "./native/app_host"

module UI
  abstract class App
    # Opens the app's window, shows the view the block builds, and runs the
    # platform's main run loop. Call it once, from the main fiber on the main
    # thread, as the last line of the app's entry file.
    #
    # macOS: the window is `width` by `height` points and titled `title`, or,
    # when `title` is nil, the bundle's `CFBundleDisplayName` or
    # `CFBundleName` (the process name outside a bundle). `run` returns once
    # the window closes or the user quits: 0 after a normal close or quit,
    # 1 when the root view could not be rendered, 2 when called off the main
    # thread, 3 when a host is already running, 4 when one of the host's own
    # AppKit calls (setting up the menus and the window, ordering it front)
    # raised an Objective-C exception. An Objective-C exception raised once
    # the loop runs does not reach `run`: one thrown from a main-queue block
    # (`UI::MainQueue.post`) aborts the process (status 134), because
    # libdispatch sits between the throw and the host, and AppKit swallows
    # one thrown from a run-loop timer, so `run` later returns 0. An
    # Objective-C exception raised while the view block or the renderer runs
    # still ends the process with a crash, until crimson-knight/crystal#119
    # is fixed.
    #
    # iOS: the root view fills the scene's window, inside the safe area.
    # `run` does not return. The block runs until it first renders a root
    # view; when iOS reconnects the scene, that root view moves into the new
    # window, and a scene that connects after a failed render runs the block
    # again. Give the app's Info.plist a `UIApplicationSceneManifest`
    # dictionary with `UIApplicationSupportsMultipleScenes` set to false (the
    # root view lives in one window); the host supplies the scene
    # configuration.
    #
    # `will_terminate` runs exactly once for a run that started (never for a
    # call that returns 2 or 3, nor when the host stops a migrated main fiber,
    # below). On macOS it runs after a close,
    # Cmd-Q, a Dock quit, SIGTERM, SIGINT or SIGHUP, before `run` returns; on
    # a logout, restart or shutdown it runs just before the process exits
    # through `exit`, which runs at_exit handlers and flushes the log. On iOS
    # it runs only when the system delivers `applicationWillTerminate:`, which
    # it usually skips for a suspended app, so save state as the app goes to
    # the background.
    #
    # Threads and fibers: every callback, the block and `on_tap` blocks
    # included, runs on the main thread inside the platform run loop. The
    # default execution context (where `spawn` puts fibers and where the
    # `Log` dispatcher writes) gets a turn on the main thread at the end of
    # each run-loop pass (`UI::MainQueue.install_run_loop_turns`), so keep
    # each callback, and each such fiber's turn, short. Slow work goes in an `action:` (`UI::Action`): it runs
    # in the `ui-work` execution context while the control shows busy, and
    # its outcome comes back to the main thread through `UI::MainQueue`,
    # which this run loop drains. Other threads hand work back the same way,
    # with `UI::MainQueue.post`. `UI::MainThread` keeps the main fiber on the
    # main thread across blocking syscalls (crimson-knight/crystal#118); the
    # host still checks after the view block and again after rendering, and
    # when it finds the fiber moved anyway, it logs the failure and ends the
    # process with status 70 at once, without `will_terminate` or at_exit
    # handlers. The host writes its own failures to the platform log (NSLog)
    # as well, so they show even while the loop runs.
    #
    # On every platform, `width` and `height` must be finite and greater
    # than zero; any other size raises `ArgumentError` before the host
    # starts. iOS ignores the size (the window fills the scene) but checks it
    # the same way, so one call works on both platforms.
    #
    # ```
    # exit UI::App.run(will_terminate: -> { Drafts.save_all }) { Drafts::MainView.new.build }
    # ```
    def self.run(title : String? = nil, width : Float64 = 480.0, height : Float64 = 320.0,
                 will_terminate : -> Nil = -> { }, &build_view : -> UI::View) : Int32
      {% unless flag?(:macos) || flag?(:ios) %}
        {% raise "UI::App.run opens a native window: build with -Dmacos or an Apple target such as --target arm64-apple-ios16.0-simulator" %}
      {% end %}
      check_window_size("width", width)
      check_window_size("height", height)
      UI::AppHost.run(UI::AppHost.new(build_view, will_terminate), title, width, height)
    end

    # Runs the view block given to `run` again and patches the window to
    # match: only the native views whose inputs changed are touched
    # (`UI::MountedScreen`), so call it after any state change, as often as
    # it changes; an action's `UI::ActionOutcome::Changed` block, or its
    # `on_outcome` hook, is the place for it. Views inside containers the
    # patch does not descend into yet (navigation, tabs, forms) are mounted
    # again, as a full rebuild would.
    # Main thread (an `on_tap` block, or a block posted with
    # `UI::MainQueue.post`). Returns what the patch changed, or nil when no
    # window is up yet.
    def self.update_view : UI::MountedScreen::PatchSummary?
      {% unless flag?(:macos) || flag?(:ios) %}
        {% raise "UI::App.update_view patches a native window: build with -Dmacos or an Apple target" %}
      {% end %}
      UI::AppHost.update_running_view
    end

    # AppKit raises for a window size that is not finite, and clamps one that
    # is not positive, so a bad size fails here with its name and value.
    private def self.check_window_size(dimension : String, points : Float64) : Nil
      return if points.finite? && points > 0
      raise ArgumentError.new("UI::App.run: #{dimension} must be a finite number of points greater than zero, got #{points}")
    end
  end
end
