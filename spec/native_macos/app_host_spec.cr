require "spec"
require "../../src/ui"

# Drives `UI::App.run` in the spec process: each example opens the real
# window and AppKit run loop, then ends it the way a person or the system
# would (window close, Cmd-Q, a signal) from work queued on the main queue,
# which runs inside the host's run loop.
{% if flag?(:macos) %}
  lib LibAppHostSpec
    $_dispatch_main_q : UInt8
    fun dispatch_async_f(queue : Void*, context : Void*, work : Void* -> Void)
  end

  module AppHostSpec
    alias Bridge = UI::AppKit::LibObjCBridge

    # Boxed work queued with `on_main_queue`, kept reachable for the
    # garbage collector while only the main queue holds it.
    @@queued_work = [] of Void*

    # Runs `work` on the main queue, once the host's run loop is running.
    def self.on_main_queue(&work : -> Nil) : Nil
      boxed_work = Box.box(work)
      @@queued_work << boxed_work
      LibAppHostSpec.dispatch_async_f(pointerof(LibAppHostSpec._dispatch_main_q).as(Void*), boxed_work,
        ->(context : Void*) { Box(Proc(Nil)).unbox(context).call })
    end

    def self.send(receiver : Void*, selector : String) : Void*
      Bridge.objc_send(receiver, Bridge.sel_registerName(selector))
    end

    def self.shared_application : Void*
      send(Bridge.objc_getClass("NSApplication"), "sharedApplication")
    end

    # The app's window titled `title`, or a null pointer.
    def self.window_titled(title : String) : Void*
      windows = send(send(shared_application, "windows"), "objectEnumerator")
      while !(window = send(windows, "nextObject")).null?
        window_title = String.new(send(send(window, "title"), "UTF8String").as(UInt8*))
        return window if window_title == title
      end
      Pointer(Void).null
    end

    def self.fail_shutdown : Nil
      raise "shutdown failed"
    end

    def self.hello_view : UI::View
      stack = UI::VStack.new(spacing: 12.0)
      stack << UI::Label.new("Hello from the app host spec")
      stack
    end
  end

  describe UI::App do
    describe ".run" do
      it "returns 0 and runs will_terminate once after the window closes" do
        terminations = 0
        title_found = false
        exit_code = UI::App.run(title: "App host spec: close", will_terminate: -> { terminations += 1; nil }) do
          AppHostSpec.on_main_queue do
            window = AppHostSpec.window_titled("App host spec: close")
            title_found = !window.null?
            AppHostSpec::Bridge.objc_send_id(window, AppHostSpec::Bridge.sel_registerName("performClose:"), Pointer(Void).null) if title_found
          end
          AppHostSpec.hello_view
        end

        title_found.should be_true
        exit_code.should eq(0)
        terminations.should eq(1)
      end

      it "returns 0 and runs will_terminate once after Quit (Cmd-Q, the Dock)" do
        terminations = 0
        exit_code = UI::App.run(title: "App host spec: quit", will_terminate: -> { terminations += 1; nil }) do
          AppHostSpec.on_main_queue do
            AppHostSpec::Bridge.objc_send_id(AppHostSpec.shared_application,
              AppHostSpec::Bridge.sel_registerName("terminate:"), Pointer(Void).null)
          end
          AppHostSpec.hello_view
        end

        exit_code.should eq(0)
        terminations.should eq(1)
      end

      {% for signal in %w[TERM INT HUP] %}
        it "returns 0 and runs will_terminate once after SIG{{ signal.id }}" do
          terminations = 0
          exit_code = UI::App.run(title: "App host spec: SIG{{ signal.id }}", will_terminate: -> { terminations += 1; nil }) do
            AppHostSpec.on_main_queue { Process.signal(Signal::{{ signal.id }}, Process.pid) }
            AppHostSpec.hello_view
          end

          exit_code.should eq(0)
          terminations.should eq(1)
        end
      {% end %}

      it "returns 1 and still runs will_terminate once when the root view cannot be built" do
        terminations = 0
        exit_code = UI::App.run(title: "App host spec: failure", will_terminate: -> { terminations += 1; nil }) do
          raise "the view could not be built"
        end

        exit_code.should eq(1)
        terminations.should eq(1)
      end

      it "logs and swallows a failing will_terminate so the host still returns" do
        exit_code = UI::App.run(title: "App host spec: failing shutdown", will_terminate: ->AppHostSpec.fail_shutdown) do
          AppHostSpec.on_main_queue { Process.signal(Signal::TERM, Process.pid) }
          AppHostSpec.hello_view
        end

        exit_code.should eq(0)
      end
    end
  end
{% end %}
