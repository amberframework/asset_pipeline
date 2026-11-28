# The native app host behind `UI::App.run` (src/ui/app.cr): the Crystal half of
# src/ui/native/app_host.m.

{% if flag?(:macos) || flag?(:ios) %}
  require "../renderers/appkit_renderer"
  require "../renderers/uikit_renderer"

  module UI
    # :nodoc:
    # Owns the root view the native host shows, from the first render to the
    # end of the run loop.
    class AppHost
      Log = ::Log.for(self)

      # Exit codes `ap_app_host_run` returns.
      NO_ROOT_VIEW       = 1
      NOT_ON_MAIN_THREAD = 2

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
      end

      # The running host. This class variable is the garbage collector's root
      # for the boxed context the native side calls back with, and for the
      # renderer and views the platform shows. Only the main thread touches it.
      @@running_host : AppHost? = nil

      # Runs the native host with `host` until the run loop stops. On iOS the
      # run loop never returns.
      def self.run(host : AppHost, title : String?, width : Float64, height : Float64) : Int32
        @@running_host = host
        exit_code = LibAppHost.ap_app_host_run(
          ARGC_UNSAFE, ARGV_UNSAFE,
          title ? title.to_unsafe : Pointer(LibC::Char).null,
          width, height,
          ->(context : Void*) { Box(AppHost).unbox(context).render_root_view },
          ->(context : Void*) { Box(AppHost).unbox(context).finish_for_system_quit },
          Box.box(host)
        )
        Log.error { "UI::App.run must be called on the main thread" } if exit_code == NOT_ON_MAIN_THREAD
        host.finish
        exit_code
      ensure
        @@running_host = nil
      end

      {% if flag?(:ios) %}
        @renderer : UI::UIKit::Renderer? = nil
      {% else %}
        @renderer : UI::AppKit::Renderer? = nil
      {% end %}
      @root_view : UI::NativeView? = nil
      @finished = false

      def initialize(@build_view : -> UI::View, @will_terminate : -> Nil)
      end

      # Called by the native host once it has made the window. An exception
      # must not unwind through the Objective-C frames, so a failure is logged
      # and reported as a null view, which makes `run` return 1.
      def render_root_view : Void*
        renderer = new_renderer
        root_view = renderer.render(@build_view.call)
        @renderer = renderer
        @root_view = root_view
        root_view.handle.ptr!
      rescue error
        Log.error(exception: error) { "Could not render the root view" }
        Pointer(Void).null
      end

      # Called by the native host on a logout, restart or shutdown (macOS) or
      # when the system terminates the app (iOS): runs the app's shutdown,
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
        Log.error(exception: error) { "The app's will_terminate callback failed" }
      end

      private def new_renderer
        {% if flag?(:ios) %}
          UI::UIKit::Renderer.new
        {% else %}
          UI::AppKit::Renderer.new
        {% end %}
      end
    end
  end
{% end %}
