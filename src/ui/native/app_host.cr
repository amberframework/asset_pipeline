# The native app host behind `UI::App.run` (src/ui/app.cr): the Crystal half of
# src/ui/native/app_host.m.

{% if flag?(:macos) || flag?(:ios) %}
  require "../renderers/appkit_renderer"
  require "../renderers/uikit_renderer"
  require "../mounted_screen"

  module UI
    # :nodoc:
    # Owns the root view the native host shows, from the first render to the
    # end of the run loop.
    class AppHost
      Log = ::Log.for(self)

      # Exit codes `run` returns besides 0 (a normal close or quit) and 1 (no
      # root view).
      NOT_ON_MAIN_THREAD = 2
      ALREADY_RUNNING    = 3
      OBJC_EXCEPTION     = 4

      # The process exit status when the main fiber left the main thread
      # (`abort_unless_on_main_thread`); 70 is EX_SOFTWARE.
      MAIN_FIBER_MIGRATED = 70

      # From app_host.o in libasset_pipeline_bridge.a.
      @[Link(framework: {{ flag?(:macos) ? "AppKit" : "UIKit" }})]
      @[Link(framework: "Foundation")]
      lib LibAppHost
        alias BuildRootView = Void* -> Void*
        alias SystemQuit = Void* -> Void

        fun ap_app_host_run(argc : LibC::Int, argv : LibC::Char**, title : LibC::Char*,
                            width : LibC::Double, height : LibC::Double,
                            build_root_view : BuildRootView, system_quit : SystemQuit,
                            context : Void*) : LibC::Int

        # Writes `message` to the platform log (NSLog) at once. The host uses it
        # for its own failures, because Crystal's `Log` dispatcher runs in the
        # default execution context, which waits while the run loop holds the
        # main thread.
        fun ap_app_host_log_failure(message : LibC::Char*) : Nil

        # Shows new_root where old_root is (a patch mounted the root again).
        fun ap_app_host_replace_root_view(old_root : Void*, new_root : Void*) : Nil

        # Non-zero on the process's main thread (libSystem).
        fun pthread_main_np : LibC::Int
      end

      # The running host. This class variable is the garbage collector's root
      # for the boxed context the native side calls back with, and for the
      # renderer and views the platform shows. Only the main thread touches it.
      @@running_host : AppHost? = nil

      # Runs the native host with `host` until the run loop stops. On iOS the
      # run loop never returns. A second call while a host runs (from inside a
      # callback, say) returns `ALREADY_RUNNING`, and a call off the main
      # thread returns `NOT_ON_MAIN_THREAD`; neither changes anything or runs
      # `will_terminate`.
      def self.run(host : AppHost, title : String?, width : Float64, height : Float64) : Int32
        if LibAppHost.pthread_main_np == 0
          report_failure("UI::App.run must be called on the main thread")
          return NOT_ON_MAIN_THREAD
        end

        if @@running_host
          report_failure("UI::App.run is already running; call it once, from the app's entry file")
          return ALREADY_RUNNING
        end

        @@running_host = host
        UI::MainQueue.install_run_loop_turns
        begin
          exit_code = LibAppHost.ap_app_host_run(
            ARGC_UNSAFE, ARGV_UNSAFE,
            title ? title.to_unsafe : Pointer(LibC::Char).null,
            width, height,
            ->(context : Void*) {
              root_view = Box(AppHost).unbox(context).render_root_view
              AppHost.abort_unless_on_main_thread("rendering the root view")
              root_view
            },
            ->(context : Void*) { Box(AppHost).unbox(context).finish_for_system_quit },
            Box.box(host)
          )
          host.finish
          exit_code
        ensure
          @@running_host = nil
        end
      end

      # Ends the process with status 70 when the main fiber has moved to
      # another thread during `step`. The Objective-C frames below a callback
      # belong to the main thread's run loop, and AppKit run from any other
      # thread corrupts its state. Crystal can move the main fiber when a call
      # in the callback blocks (crimson-knight/crystal#118); this turns that
      # into one named failure instead of a crash somewhere later in AppKit.
      # It leaves through `_exit`, so neither `will_terminate` nor at_exit
      # handlers run: both would run Crystal code off the main thread.
      def self.abort_unless_on_main_thread(step : String) : Nil
        return unless LibAppHost.pthread_main_np == 0
        LibAppHost.ap_app_host_log_failure(
          "the main fiber left the main thread while #{step} (crimson-knight/crystal#118); stopping")
        LibC._exit(MAIN_FIBER_MIGRATED)
      end

      # Logs a host failure through `Log` and, right away, through the platform
      # log, so it is visible while the run loop holds the main thread (on iOS,
      # for the life of the app).
      protected def self.report_failure(message : String, error : Exception? = nil) : Nil
        Log.error(exception: error) { message }
        detail = error ? "#{message}: #{error.message}" : message
        LibAppHost.ap_app_host_log_failure(detail)
      end

      # The window's screen, kept between updates (`update_view`).
      @mounted_screen : UI::MountedScreen? = nil
      @finished = false

      def initialize(@build_view : -> UI::View, @will_terminate : -> Nil)
      end

      # Called by the native host once it has made the window (on iOS, each
      # time a scene connects). The app's block runs until it first succeeds:
      # a later call hands back the same root view, which the host moves into
      # the new window. An
      # exception must not unwind through the Objective-C frames, so a Crystal
      # failure is logged and reported as a null view, which makes `run` return
      # 1 on macOS. An Objective-C exception raised in here is not one: until
      # crimson-knight/crystal#119 is fixed, the rescue below catches it as a
      # malformed Crystal exception and the process crashes.
      def render_root_view : Void*
        if mounted_screen = @mounted_screen
          return mounted_screen.native_view.handle.ptr!
        end

        view = @build_view.call
        # Before the renderer's AppKit work, so a migrated fiber never lays out views.
        AppHost.abort_unless_on_main_thread("running the view block")
        mounted_screen = UI::MountedScreen.new(new_renderer, view)
        @mounted_screen = mounted_screen
        mounted_screen.native_view.handle.ptr!
      rescue error
        AppHost.report_failure("Could not render the root view", error)
        Pointer(Void).null
      end

      # Runs the app's view block again and patches the window to match
      # (`UI::MountedScreen#update`). Nil when no host runs or its window
      # has no screen yet. Main thread.
      def self.update_running_view : UI::MountedScreen::PatchSummary?
        if host = @@running_host
          host.update_view
        end
      end

      # :nodoc:
      def update_view : UI::MountedScreen::PatchSummary?
        mounted_screen = @mounted_screen
        return nil unless mounted_screen
        AppHost.abort_unless_on_main_thread("UI::App.update_view")
        previous_root = mounted_screen.native_view.handle.ptr!
        view = @build_view.call
        AppHost.abort_unless_on_main_thread("running the view block")
        summary = mounted_screen.update(view)
        if summary.root_replaced?
          LibAppHost.ap_app_host_replace_root_view(previous_root, mounted_screen.native_view.handle.ptr!)
        end
        summary
      rescue error
        # The caller is a tap or an outcome on the main thread; an exception
        # must not unwind into the native frames below it.
        AppHost.report_failure("Could not update the view", error)
        nil
      end

      # Called by the native host on a logout, restart or shutdown (macOS) or
      # when iOS delivers `applicationWillTerminate:`: runs the app's shutdown,
      # then ends the process through Crystal's `exit` so at_exit handlers run
      # and the log is flushed. It does not return.
      def finish_for_system_quit : Nil
        finish
        exit 0
      end

      # Runs the app's `will_terminate` callback the first time it is called.
      # Exceptions are logged here for the same reason as in `render_root_view`.
      def finish : Nil
        return if @finished
        @finished = true
        @will_terminate.call
      rescue error
        AppHost.report_failure("The app's will_terminate callback failed", error)
      end

      private def new_renderer
        {% if flag?(:ios) %}
          UI::UIKit::Renderer.new
        {% else %}
          renderer = UI::AppKit::Renderer.new
          # The window paints its own appearance-following background (#40).
          renderer.renders_for_a_live_window = true
          renderer
        {% end %}
      end
    end
  end
{% end %}
