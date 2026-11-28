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
    # thread.
    #
    # iOS: the root view fills the scene's window, inside the safe area.
    # `run` does not return. The app's Info.plist needs a
    # `UIApplicationSceneManifest` dictionary; the host supplies the scene
    # configuration.
    #
    # `will_terminate` runs exactly once before the app quits: on macOS after
    # a close, Cmd-Q, a Dock quit, SIGTERM, SIGINT or SIGHUP, before `run`
    # returns; on a logout, restart or shutdown (and when iOS terminates the
    # app), just before the process exits through `exit`, which runs at_exit
    # handlers and flushes the log.
    #
    # Every callback, the block included, runs on the main thread inside the
    # platform run loop, so keep it short: start slow work elsewhere.
    #
    # ```
    # exit UI::App.run(will_terminate: -> { Drafts.save_all }) { Drafts::MainView.new.build }
    # ```
    def self.run(title : String? = nil, width : Float64 = 480.0, height : Float64 = 320.0,
                 will_terminate : -> Nil = -> { }, &build_view : -> UI::View) : Int32
      {% unless flag?(:macos) || flag?(:ios) %}
        {% raise "UI::App.run opens a native window: build with -Dmacos or an Apple target such as --target arm64-apple-ios16.0-simulator" %}
      {% end %}
      UI::AppHost.run(UI::AppHost.new(build_view, will_terminate), title, width, height)
    end
  end
end
