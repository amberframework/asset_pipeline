# `UI::Action`: work a control starts when tapped, run off the main thread.
#
# The interaction contract (view-layer PLAN.md section 2): a tap costs the
# main thread under 2 ms of Crystal time. The tap records the intent, hands
# the work to a worker in the `ui-work` execution context, and returns; the
# native control shows pending, then busy after 100 ms, then the outcome.
#
# ```
# class Drafts::SaveDraft < UI::Action
#   def initialize(@draft : Drafts::DraftValues)
#   end
#
#   def perform : UI::ActionOutcome
#     Drafts::Store.save(@draft)
#     UI::ActionOutcome::Success.new
#   rescue error : Drafts::Store::Error
#     UI::ActionOutcome::Failure.new("Could not save: #{error.message}")
#   end
# end
#
# UI::Button.new("Save draft", action: Drafts::SaveDraft.new(draft_values))
# ```

require "./action_outcome"
require "./main_queue"
require "./form_state"
require "./native/platform_log"
{% if flag?(:macos) || flag?(:ios) %}
  require "./native/swiftkit_bridge"
{% end %}

module UI
  # An action a control runs when tapped. It is a process manager: it takes
  # everything it needs in `initialize`, on the main thread, and `perform`
  # runs on a worker thread in the `ui-work` context. Give it its own copies
  # of what it reads (values, not the views or state the main thread keeps
  # changing), and change the screen only through the outcome it returns.
  abstract class Action
    # Does the work and says how it went. Runs on a worker thread; an
    # exception it raises becomes `ActionOutcome::Failure`.
    abstract def perform : ActionOutcome

    # Runs on the main thread just before `perform` goes to a worker, each
    # time the control starts this action: copy here what `perform` needs
    # from state the main thread owns. The default does nothing.
    def prepare_on_main_thread : Nil
    end

    @progress_listener : Proc(Float64, Nil)? = nil

    # Tells the control how far a long action has got, as a fraction from 0
    # to 1 (a long form save, say). Call it from `perform`, on the worker,
    # as often as is useful: the control shows a progress bar under itself
    # while busy, updated on the main thread. Values outside 0..1 are
    # clamped. Without a control listening (a spec), it does nothing.
    def report_progress(fraction : Float64) : Nil
      if listener = @progress_listener
        listener.call(fraction.clamp(0.0, 1.0))
      end
    end

    # :nodoc:
    # Set by the control that starts the action, on the main thread.
    def progress_listener=(@progress_listener : Proc(Float64, Nil)?) : Nil
    end

    # :nodoc:
    def progress_listener : Proc(Float64, Nil)?
      @progress_listener
    end
  end

  # Submits a form: at the tap, on the main thread, it copies the values the
  # person typed (`UI::FormState`), then builds the app's action from that
  # copy and performs it on a worker. Built by `UI::Form#submit_button`.
  class SubmitForm < Action
    @submitted_values = {} of String => String

    def initialize(@form_state : FormState, &@build_action : Hash(String, String) -> Action)
    end

    def prepare_on_main_thread : Nil
      @submitted_values = @form_state.values.dup
    end

    def perform : ActionOutcome
      built_action = @build_action.call(@submitted_values)
      built_action.progress_listener = progress_listener
      built_action.perform
    end
  end

  # The `ui-work` execution context, where actions run.
  module ActionWorkers
    # The context's name, as thread names and logs show it.
    CONTEXT_NAME = "ui-work"

    {% if flag?(:darwin) %}
      lib LibPerformanceCores
        fun sysctlbyname(name : LibC::Char*, oldp : Void*, oldlenp : LibC::SizeT*, newp : Void*, newlen : LibC::SizeT) : LibC::Int
      end
    {% end %}

    {% if ::Fiber.has_constant?("ExecutionContext") %}
      @@context : Fiber::ExecutionContext::Parallel? = nil
      @@lock = Mutex.new

      # The `ui-work` context, created on first use with `worker_count`
      # threads.
      def self.context : Fiber::ExecutionContext::Parallel
        {% if flag?(:without_mt) || flag?(:preview_mt) && !flag?(:execution_context) %}
          {% raise "UI actions run in a Fiber::ExecutionContext::Parallel named ui-work; build without -Dwithout_mt / -Dpreview_mt" %}
        {% end %}
        @@lock.synchronize do
          @@context ||= Fiber::ExecutionContext::Parallel.new(CONTEXT_NAME, worker_count)
        end
      end
    {% end %}

    # Whether actions run on their own threads (`ui-work`). False on a
    # compiler without execution contexts (before Crystal 1.21, the web
    # target's oldest supported compiler included): there an action runs
    # in a fiber of the calling thread, which is enough for the web
    # renderer and for specs, and the native targets need 1.21 or later.
    def self.runs_off_the_calling_thread? : Bool
      {% if ::Fiber.has_constant?("ExecutionContext") %}
        true
      {% else %}
        false
      {% end %}
    end

    # Runs *block* on a `ui-work` worker (see `runs_off_the_calling_thread?`).
    {% if ::Fiber.has_constant?("ExecutionContext") %}
      def self.spawn_worker(name : String, &block : -> Nil) : Nil
        context.spawn(name: name, &block)
      end
    {% elsif flag?(:macos) || flag?(:ios) || flag?(:android) %}
      # Native targets run actions on worker threads, never on the main one.
      # Without execution contexts the action is refused, and the control
      # shows this as its failure, instead of freezing the screen. (It is a
      # run-time error so that compile-only checks of other gates, which
      # build for -Dios with any compiler, still compile.)
      def self.spawn_worker(name : String, &block : -> Nil) : Nil
        raise NoActionWorkersError.new
      end
    {% else %}
      def self.spawn_worker(name : String, &block : -> Nil) : Nil
        spawn(name: name, &block)
      end
    {% end %}

    # Raised when a native build has no `ui-work` context to run an action in.
    class NoActionWorkersError < Exception
      def initialize
        super("UI actions on native targets run in a Fiber::ExecutionContext::Parallel named ui-work: " \
              "build with crystal-alpha (1.21 or later), without -Dwithout_mt / -Dpreview_mt")
      end
    end

    # One worker per performance core, less the one the main thread uses,
    # and at least one.
    def self.worker_count : Int32
      {% if flag?(:darwin) %}
        performance_cores = 0_i32
        size = LibC::SizeT.new(sizeof(Int32))
        status = LibPerformanceCores.sysctlbyname("hw.perflevel0.physicalcpu", pointerof(performance_cores).as(Void*), pointerof(size), Pointer(Void).null, LibC::SizeT.new(0))
        if status == 0 && performance_cores > 0
          return Math.max(performance_cores - 1, 1)
        end
      {% end %}
      Math.max(System.cpu_count.to_i32 - 1, 1)
    end
  end

  # Runs *action* on a `ui-work` worker and posts its outcome to the main
  # thread, where *on_finished* receives it.
  class PerformActionOffMainThread
    Log = ::Log.for(self)

    def initialize(@action : Action, @on_finished : ActionOutcome -> Nil)
    end

    def perform : Nil
      action = @action
      on_finished = @on_finished
      ActionWorkers.spawn_worker("ui-action") do
        outcome = PerformActionOffMainThread.outcome_of(action)
        MainQueue.post { on_finished.call(outcome) }
      end
    end

    # :nodoc:
    def self.outcome_of(action : Action) : ActionOutcome
      action.perform
    rescue error
      failure_for(action.class.name, error)
    end

    # :nodoc:
    def self.failure_for(source_name : String, error : Exception) : ActionOutcome::Failure
      Log.error(exception: error) { "#{source_name} raised; the control shows it as a failure" }
      # Class names only: the platform log is readable outside the app, and
      # an exception message can carry the person's data.
      PlatformLog.write("#{source_name} raised #{error.class}; the control shows it as a failure")
      ActionOutcome::Failure.new(error.message || error.class.name)
    end
  end

  # :nodoc:
  # Stands in for an action a control could not build (its builder raised),
  # so the control shows the failure like any other outcome.
  class ReportActionBuildFailure < Action
    def initialize(@message : String)
    end

    def perform : ActionOutcome
      ActionOutcome::Failure.new(@message)
    end
  end

  # :nodoc:
  # What a tap on a `UI::Button` or `UI::IconButton` runs: its `action:`, or
  # else its `on_tap` block. The native tap binding calls it.
  module AnswersTaps
    abstract def has_an_action? : Bool
    abstract def run_action_for_tap : Nil
    abstract def on_tap : Proc(Nil)?
  end

  # The Crystal half of the interaction contract, mixed into controls that
  # take an `action:` (`UI::Button`, `UI::IconButton`, `UI::Toggle`). Every
  # method runs on the main thread.
  #
  # One action runs at a time per control instance. When the same instance
  # is rendered again while its action runs, the new native control shows
  # busy too and gets the outcome. A rebuilt screen of new view instances
  # does not carry a running action over (views get an identity in phase 2
  # of the view-layer plan); the old native control still shows the outcome.
  module RunsActions
    @[RuntimeState]
    @runs_an_action_now : Bool = false

    # The native states showing the running action: the one tapped, and any
    # this control was rendered into since. Each holds a retain until the
    # outcome lands, so a rebuild meanwhile cannot free one.
    @[RuntimeState]
    @list_of_waiting_states : Array(Void*) = [] of Void*

    # Runs on the main thread after the control has shown an outcome of its
    # action, for app work beyond the control itself (navigation, say).
    property on_outcome : Proc(ActionOutcome, Nil)? = nil

    @[RuntimeState]
    @reported_progress : Float64? = nil

    # The fraction the running action last reported (`Action#report_progress`),
    # or nil when it has reported none. Main thread.
    def reported_progress : Float64?
      @reported_progress
    end

    # Whether an action this control started has not reported back yet. The
    # native control drops taps meanwhile; this is the Crystal-side guard
    # for the same rule (one action at a time per control).
    def running_an_action? : Bool
      @runs_an_action_now
    end

    # :nodoc:
    # Shows the running action on a native state this control was rendered
    # into after the tap (busy at once), and sends it the outcome later.
    # Renderers call it; it does nothing when no action runs.
    def show_running_action_on(state_handle : Void*?) : Nil
      return unless @runs_an_action_now
      return unless state_handle
      return if @list_of_waiting_states.includes?(state_handle)
      hold_native_state(state_handle)
      {% if flag?(:macos) || flag?(:ios) %}
        LibSwiftKitBridge.apsk_action_resume(state_handle)
      {% end %}
    end

    # Starts *action* off the main thread unless one is already running.
    # Returns whether it started. A tap refused because an action runs came
    # from a native control rendered after the first tap; that control shows
    # busy and gets the outcome too.
    protected def start_action(action : Action) : Bool
      if @runs_an_action_now
        show_running_action_on(swiftkit_state_handle)
        return false
      end
      @runs_an_action_now = true
      @reported_progress = nil
      hold_native_state(swiftkit_state_handle)
      on_finished = ->(outcome : ActionOutcome) { finish_action(outcome) }
      action.progress_listener = ->(fraction : Float64) {
        MainQueue.post { show_progress(fraction) }
        nil
      }
      begin
        action.prepare_on_main_thread
        PerformActionOffMainThread.new(action, on_finished).perform
      rescue error
        # Never let it unwind into the native tap handler: the control shows
        # the failure, through the main queue like any other outcome.
        failure = PerformActionOffMainThread.failure_for(action.class.name, error)
        MainQueue.post { on_finished.call(failure) }
      end
      true
    end

    private def hold_native_state(state_handle : Void*?) : Nil
      return unless state_handle
      {% if flag?(:macos) || flag?(:ios) %}
        LibSwiftKitBridge.apsk_state_retain(state_handle)
      {% end %}
      @list_of_waiting_states << state_handle
    end

    private def show_progress(fraction : Float64) : Nil
      # A report that arrives after the outcome (posted just before it) is
      # dropped: the control has moved on.
      return unless @runs_an_action_now
      @reported_progress = fraction
      {% if flag?(:macos) || flag?(:ios) %}
        @list_of_waiting_states.each do |state_handle|
          LibSwiftKitBridge.apsk_action_progress(state_handle, fraction)
        end
      {% end %}
    end

    private def finish_action(outcome : ActionOutcome) : Nil
      @runs_an_action_now = false
      @reported_progress = nil
      list_of_states = @list_of_waiting_states
      @list_of_waiting_states = [] of Void*
      begin
        {% if flag?(:macos) || flag?(:ios) %}
          message = outcome.message
          list_of_states.each do |state_handle|
            LibSwiftKitBridge.apsk_action_finish(state_handle, outcome.native_kind,
              message ? message.to_unsafe : Pointer(UInt8).null)
          end
        {% end %}
        outcome.apply.call if outcome.is_a?(ActionOutcome::Changed)
        if hook = @on_outcome
          hook.call(outcome)
        end
        {% if flag?(:macos) || flag?(:ios) %}
          # The changed state reaches the screen as a patch (`UI::App.update_view`).
          UI::AppHost.update_running_view if outcome.is_a?(ActionOutcome::Changed)
        {% end %}
      ensure
        # Runs even when the app's apply block or hook raised, and before
        # the retains go, so the control's own follow-up reaches live state.
        begin
          show_outcome(outcome, list_of_states)
        ensure
          {% if flag?(:macos) || flag?(:ios) %}
            list_of_states.each { |state_handle| LibSwiftKitBridge.apsk_state_release(state_handle) }
          {% end %}
        end
      end
    end

    # Control-specific follow-up to an outcome (a toggle puts its value back
    # after a failure), given the native states that showed the action. The
    # default does nothing.
    private def show_outcome(outcome : ActionOutcome, list_of_states : Array(Void*)) : Nil
    end
  end
end
