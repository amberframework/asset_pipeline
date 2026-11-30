# A small app for spec/native_macos/app_host_spec.cr: it runs `UI::App.run`
# and writes one line to a markers file at each step the spec checks, so a
# quit path that ends the process early, or never ends it, shows up in the
# spec as a wrong exit status, a missing line or a timeout.
#
#   app_host_fixture MODE MARKERS_PATH
#
# Modes:
#   wait              runs until the spec ends it (a signal or an Apple event)
#   wait_hidden       hides the app first, so no window-server events wake it
#   close             closes the window once the run loop runs
#   quit              sends -[NSApplication terminate:] (Cmd-Q, Quit in the menu)
#   fail_render       the view block raises
#   fail_shutdown     will_terminate raises
#   nested            calls UI::App.run again from inside the run loop, then quits
#   modal             opens a modal alert the way a button action does, writes
#                     "modal open", and waits there for the spec to end it
#   modal_main_queue  runs a modal alert inside a main-queue block (the shape of
#                     a worker's outcome posted to the main queue), writes
#                     "modal open", and waits there
#   build_spins       the view block spins the run loop for 4 s after writing
#                     "building" (rendering work that runs the loop)
#   child_signal      a child shell sends itself SIGTERM while the loop runs,
#                     and the SIGTERM disposition is checked after `run`
#   offmain           calls UI::App.run from a thread other than the main one
#   root_fill         writes the root view's background alpha, then quits
#   update_cycle      writes whether AppKit's update cycle is on, then quits
#   modal_session     begins a modal session it never runs or ends, writes
#                     "modal session open", and waits for the spec to end it
#   sequential        runs the app twice: the first run quits itself, the second
#                     writes "ready 2" and waits for the spec to end it
#   objc_exception    -[NSWindow center] throws an NSException, so one of the
#                     host's own AppKit calls raises
#   objc_exception_title
#                     -[NSWindow setTitle:] throws an NSException while the host
#                     makes the window
#   stale_stop        runs the app twice; the first run ends by a close while a
#                     SIGTERM's modal retry is still queued, and the second run's
#                     view block spins the run loop for 200 ms while that stale
#                     retry lands, then quits itself
#   migration_abort   calls UI::AppHost.abort_unless_on_main_thread from a
#                     thread other than the main one
#   update_view       calls UI::App.update_view twice: the first patch changes the
#                     label's text in place, the second changes the root stack's
#                     spacing, so the root is mounted again and the host shows it;
#                     writes what each patch did, then quits
#   action_outcome    taps a UI::Button whose action: sleeps 300 ms on a ui-work
#                     thread; writes where perform ran and where the outcome
#                     landed (UI::MainQueue, drained by the host's run loop),
#                     then quits
require "../../../src/ui"

# macOS only: the spec builds this file with -Dmacos.
{% if flag?(:macos) %}
  lib LibAppHostFixture
    $_dispatch_main_q : UInt8
    $kCFRunLoopDefaultMode : Void*
    fun dispatch_async_f(queue : Void*, context : Void*, work : Void* -> Void)
    fun CGColorGetAlpha(color : Void*) : Float64
    fun CFRunLoopRunInMode(mode : Void*, seconds : Float64, return_after_source_handled : UInt8) : Int32
    fun system(command : LibC::Char*) : LibC::Int
    fun class_getInstanceMethod(cls : Void*, selector : Void*) : Void*
    fun method_setImplementation(method : Void*, implementation : Void*) : Void*
    fun objc_exception_throw(exception : Void*) : NoReturn
  end

  module AppHostFixture
    alias Bridge = UI::AppKit::LibObjCBridge

    MODE    = ARGV[0]
    MARKERS = ARGV[1]

    # Boxed work queued with `on_main_queue`, kept reachable for the garbage
    # collector while only the main queue holds it.
    @@queued_work = [] of Void*

    @@run_number = 0

    # update_view: how many times the view block ran.
    @@count_of_builds = 0

    # action_outcome: the tapped button, reachable while its action runs.
    @@kept_button : UI::Button? = nil

    # action_outcome: records where perform runs.
    class PerformOffTheMainThread < UI::Action
      def perform : UI::ActionOutcome
        sleep 300.milliseconds
        AppHostFixture.mark("perform on the main thread: #{UI::MainThread.on_main_thread?}")
        UI::ActionOutcome::Success.new("saved")
      end
    end

    # stale_stop: the modal session the first run begins, and the original
    # -[NSApplication abortModal] the fixture wraps.
    @@modal_session = Pointer(Void).null
    @@original_abort_modal = Pointer(Void).null
    @@abort_modal_seen = false

    # Appends `line` to the markers file with plain open/write/close calls.
    # Crystal's File IO can hand the main fiber to another thread when a call
    # blocks (crimson-knight/crystal#118), and these marks run
    # inside AppKit callbacks, which must stay on the main thread.
    def self.mark(line : String) : Nil
      bytes = "#{line}\n".to_slice
      fd = LibC.open(MARKERS, LibC::O_WRONLY | LibC::O_APPEND | LibC::O_CREAT, 0o644)
      return if fd < 0
      LibC.write(fd, bytes, bytes.size)
      LibC.close(fd)
    end

    def self.run_app : Int32
      @@run_number += 1
      UI::App.run(title: "App host fixture", will_terminate: ->AppHostFixture.will_terminate) do
        AppHostFixture.root_view
      end
    end

    # Runs `work` on the main queue, once the host's run loop is running.
    def self.on_main_queue(&work : -> Nil) : Nil
      boxed_work = Box.box(work)
      @@queued_work << boxed_work
      LibAppHostFixture.dispatch_async_f(pointerof(LibAppHostFixture._dispatch_main_q).as(Void*), boxed_work,
        ->(context : Void*) { Box(Proc(Nil)).unbox(context).call })
    end

    def self.send(receiver : Void*, selector : String) : Void*
      Bridge.objc_send(receiver, Bridge.sel_registerName(selector))
    end

    def self.send_with_nil(receiver : Void*, selector : String) : Nil
      Bridge.objc_send_id(receiver, Bridge.sel_registerName(selector), Pointer(Void).null)
    end

    def self.shared_application : Void*
      send(Bridge.objc_getClass("NSApplication"), "sharedApplication")
    end

    def self.new_alert : Void*
      send(send(Bridge.objc_getClass("NSAlert"), "alloc"), "init")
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

    # Replaces the implementation of `-[class selector]` with `implementation`
    # and returns the one it had.
    def self.replace_method(class_name : String, selector : String, implementation : Void*) : Void*
      method = LibAppHostFixture.class_getInstanceMethod(Bridge.objc_getClass(class_name), Bridge.sel_registerName(selector))
      LibAppHostFixture.method_setImplementation(method, implementation)
    end

    # objc_exception: -[NSWindow center], which the host calls after it adds
    # the root view, throws an NSException. The replacement has no rescue, so
    # the exception unwinds straight to the host's @catch.
    # objc_exception_title: -[NSWindow setTitle:], which the host calls while
    # it makes the window, before the root view or the signal handlers exist,
    # throws an NSException.
    def self.make_window_set_title_throw : Nil
      throwing_set_title = ->(_window : Void*, _selector : Void*, _title : Void*) {
        exception = Bridge.objc_send_id_id_id(Bridge.objc_getClass("NSException"),
          Bridge.sel_registerName("exceptionWithName:reason:userInfo:"),
          Bridge.nsstring_from_cstr("FixtureException"), Bridge.nsstring_from_cstr("raised by -[NSWindow setTitle:]"),
          Pointer(Void).null)
        LibAppHostFixture.objc_exception_throw(exception)
      }
      replace_method("NSWindow", "setTitle:", throwing_set_title.pointer)
    end

    def self.make_window_center_throw : Nil
      throwing_center = ->(_window : Void*, _selector : Void*) {
        exception = Bridge.objc_send_id_id_id(Bridge.objc_getClass("NSException"),
          Bridge.sel_registerName("exceptionWithName:reason:userInfo:"),
          Bridge.nsstring_from_cstr("FixtureException"), Bridge.nsstring_from_cstr("raised by -[NSWindow center]"),
          Pointer(Void).null)
        LibAppHostFixture.objc_exception_throw(exception)
      }
      replace_method("NSWindow", "center", throwing_center.pointer)
    end

    # stale_stop: wraps -[NSApplication abortModal]. The host calls it when a
    # stop meets a modal, then queues a retry 20 ms out; on the first call the
    # fixture ends the modal session and closes the window right away, in the
    # same main-thread pass, so the first run returns while that retry is
    # queued.
    def self.watch_abort_modal : Nil
      watching_abort_modal = ->(application : Void*, selector : Void*) {
        Proc(Void*, Void*, Nil).new(AppHostFixture.original_abort_modal, Pointer(Void).null).call(application, selector)
        AppHostFixture.end_first_run_after_abort_modal
      }
      @@original_abort_modal = replace_method("NSApplication", "abortModal", watching_abort_modal.pointer)
    end

    def self.original_abort_modal : Void*
      @@original_abort_modal
    end

    def self.end_first_run_after_abort_modal : Nil
      return if @@abort_modal_seen
      @@abort_modal_seen = true
      Bridge.objc_send_id(shared_application, Bridge.sel_registerName("endModalSession:"), @@modal_session)
      mark("modal session ended")
      send_with_nil(window_titled("App host fixture"), "performClose:")
    end

    def self.root_view : UI::View
      raise "the view could not be built" if MODE == "fail_render"

      if MODE == "build_spins"
        mark("building")
        LibAppHostFixture.CFRunLoopRunInMode(LibAppHostFixture.kCFRunLoopDefaultMode, 4.0, 0)
      elsif MODE == "stale_stop" && @@run_number == 2
        mark("building 2")
        LibAppHostFixture.CFRunLoopRunInMode(LibAppHostFixture.kCFRunLoopDefaultMode, 0.2, 0)
        on_main_queue { act_once_running }
      elsif MODE != "update_view" || @@count_of_builds == 0
        # update_view builds the view again for each patch; only the first
        # build schedules the mode.
        on_main_queue { act_once_running }
      end
      @@count_of_builds += 1

      # update_view: the second build changes the label, the third the spacing.
      spacing = MODE == "update_view" && @@count_of_builds >= 3 ? 20.0 : 12.0
      title = MODE == "update_view" && @@count_of_builds >= 2 ? "App host fixture, patched" : "App host fixture"
      stack = UI::VStack.new(spacing: spacing)
      stack << UI::Label.new(title)
      stack
    end

    # What the mode does once the run loop runs.
    def self.act_once_running : Nil
      mark(MODE.in?("sequential", "stale_stop") ? "ready #{@@run_number}" : "ready")
      case MODE
      when "sequential"
        send_with_nil(shared_application, "terminate:") if @@run_number == 1
      when "stale_stop"
        if @@run_number == 1
          alert = new_alert
          @@modal_session = Bridge.objc_send_id(shared_application, Bridge.sel_registerName("beginModalSessionForWindow:"),
            send(alert, "window"))
          LibC.kill(Process.pid, Signal::TERM.value)
        else
          send_with_nil(shared_application, "terminate:")
        end
      when "modal_session"
        alert = new_alert
        Bridge.objc_send_id(shared_application, Bridge.sel_registerName("beginModalSessionForWindow:"), send(alert, "window"))
        mark("modal session open")
      when "wait_hidden"
        send_with_nil(shared_application, "hide:")
        mark("hidden")
      when "close"
        window = window_titled("App host fixture")
        mark(window.null? ? "window missing" : "window found")
        send_with_nil(window, "performClose:") unless window.null?
      when "quit", "fail_shutdown"
        send_with_nil(shared_application, "terminate:")
      when "nested"
        nested_exit_code = UI::App.run(title: "Nested", will_terminate: ->AppHostFixture.mark_nested_will_terminate) do
          UI::Label.new("nested")
        end
        mark("nested run returned #{nested_exit_code}")
        send_with_nil(shared_application, "terminate:")
      when "modal"
        # Opened from a run-loop source, the way a button action opens one.
        Bridge.objc_send_id_id_id(new_alert, Bridge.sel_registerName("performSelectorOnMainThread:withObject:waitUntilDone:"),
          Bridge.sel_registerName("runModal"), Pointer(Void).null, Pointer(Void).null)
        mark_when_modal_open
      when "modal_main_queue"
        alert = new_alert
        mark("modal open")
        send(alert, "runModal")
      when "child_signal"
        # A child that kept SIG_IGN from the host would survive and write a line.
        status = LibAppHostFixture.system("kill -TERM $$; echo 'child survived' >> '#{MARKERS}'")
        mark("child wait status #{status}")
        send_with_nil(shared_application, "terminate:")
      when "action_outcome"
        button = UI::Button.new("Save", action: PerformOffTheMainThread.new, on_outcome: ->(outcome : UI::ActionOutcome) {
          AppHostFixture.mark("outcome #{outcome.message} on the main thread: #{UI::MainThread.on_main_thread?}")
          AppHostFixture.send_with_nil(AppHostFixture.shared_application, "terminate:")
          nil
        })
        @@kept_button = button
        button.run_action_for_tap
        mark("tap returned")
      when "update_view"
        root_before = shown_root_view
        if first = UI::App.update_view
          mark("patched #{first.patched_view_count} mounted #{first.mounted_view_count} root replaced #{first.root_replaced?}")
        end
        mark("same root shown: #{shown_root_view == root_before}")
        if second = UI::App.update_view
          mark("patched #{second.patched_view_count} mounted #{second.mounted_view_count} root replaced #{second.root_replaced?}")
        end
        mark("new root shown: #{shown_root_view != root_before && !shown_root_view.null?}")
        send_with_nil(shared_application, "terminate:")
      when "root_fill"
        mark("root fill alpha #{root_fill_alpha}")
        send_with_nil(shared_application, "terminate:")
      when "update_cycle"
        mark("update cycle #{update_cycle_state}")
        send_with_nil(shared_application, "terminate:")
      end
    end

    # Whether AppKit's update cycle is on: 1 or 0 from NSUpdateCycleEnabled,
    # an AppKit function (macOS 26) without a header, looked up at run time
    # so the fixture still loads where AppKit has no such function (-1).
    def self.update_cycle_state : Int32
      function = LibC.dlsym(LibC::RTLD_DEFAULT, "NSUpdateCycleEnabled")
      return -1 if function.null?
      Proc(LibC::Int).new(function, Pointer(Void).null).call
    end

    # Writes "modal open" once a modal session is running.
    def self.mark_when_modal_open : Nil
      on_main_queue do
        if send(shared_application, "modalWindow").null?
          mark_when_modal_open
        else
          mark("modal open")
        end
      end
    end

    # The root view the host shows in the window's content view.
    def self.shown_root_view : Void*
      content_view = send(window_titled("App host fixture"), "contentView")
      send(send(content_view, "subviews"), "firstObject")
    end

    # The background alpha of the root view the host put in the window.
    def self.root_fill_alpha : Float64
      content_view = send(window_titled("App host fixture"), "contentView")
      root_view = send(send(content_view, "subviews"), "firstObject")
      color = send(send(root_view, "layer"), "backgroundColor")
      color.null? ? 0.0 : LibAppHostFixture.CGColorGetAlpha(color)
    end

    # "default" when SIGTERM has its default disposition again.
    def self.sigterm_disposition : String
      action = uninitialized LibC::Sigaction
      LibC.sigaction(Signal::TERM.value, nil, pointerof(action))
      case action.sa_sigaction.pointer.address
      when 0 then "default"
      when 1 then "ignored"
      else        "handled"
      end
    end

    def self.mark_nested_will_terminate : Nil
      mark("nested will_terminate")
    end

    def self.will_terminate : Nil
      mark("will_terminate")
      raise "shutdown failed" if MODE == "fail_shutdown"
    end
  end

  at_exit { AppHostFixture.mark("at_exit") }

  if AppHostFixture::MODE == "offmain"
    context = Fiber::ExecutionContext::Isolated.new("offmain") do
      offmain_exit_code = UI::App.run(title: "App host fixture", will_terminate: ->AppHostFixture.will_terminate) do
        AppHostFixture.root_view
      end
      AppHostFixture.mark("offmain run returned #{offmain_exit_code}")
    end
    context.wait
    exit 0
  end

  if AppHostFixture::MODE == "migration_abort"
    context = Fiber::ExecutionContext::Isolated.new("migrated") do
      AppHostFixture.mark("checking off the main thread")
      UI::AppHost.abort_unless_on_main_thread("a spec step")
      AppHostFixture.mark("check returned")
    end
    context.wait
    exit 0
  end

  AppHostFixture.make_window_center_throw if AppHostFixture::MODE == "objc_exception"
  AppHostFixture.make_window_set_title_throw if AppHostFixture::MODE == "objc_exception_title"
  AppHostFixture.watch_abort_modal if AppHostFixture::MODE == "stale_stop"

  if AppHostFixture::MODE.in?("sequential", "stale_stop")
    AppHostFixture.mark("first run returned #{AppHostFixture.run_app}")
  end
  exit_code = AppHostFixture.run_app
  AppHostFixture.mark("run returned #{exit_code}")
  AppHostFixture.mark("sigterm after run: #{AppHostFixture.sigterm_disposition}") if AppHostFixture::MODE == "child_signal"
  exit exit_code
{% end %}
