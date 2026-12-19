require "spec"
require "../../../src/ui"

# The Crystal half of the interaction contract (view-layer phase 1): actions
# run in the `ui-work` execution context, and their outcomes come back to
# the main thread through `UI::MainQueue`. These specs run without a native
# host, so they drain the queue themselves, the way a host's run loop does.

module ActionContractSpec
  # The current thread's name, where the compiler has thread names.
  def self.thread_name : String?
    {% if Thread.has_method?(:name) %}
      Thread.current.name
    {% else %}
      nil
    {% end %}
  end

  # Drains `UI::MainQueue` until the block is true or the deadline passes.
  def self.drain_until(deadline : Time::Span = 3.seconds, &) : Bool
    give_up_at = Time.utc + deadline
    while Time.utc < give_up_at
      UI::MainQueue.drain
      return true if yield
      sleep 2.milliseconds
    end
    false
  end

  # Records where `perform` ran and returns the outcome it was given.
  class RecordThread < UI::Action
    getter performed_on : String? = nil

    def initialize(@outcome : UI::ActionOutcome)
    end

    def perform : UI::ActionOutcome
      @performed_on = ActionContractSpec.thread_name
      @outcome
    end
  end

  # Waits until the spec opens the gate, so the action is still running when
  # the spec taps again.
  class WaitForGate < UI::Action
    getter count_of_performs = Atomic(Int32).new(0)

    def initialize(@gate : Channel(Nil))
    end

    def perform : UI::ActionOutcome
      count_of_performs.add(1)
      @gate.receive
      UI::ActionOutcome::Success.new("done")
    end
  end

  class RaiseInPerform < UI::Action
    def perform : UI::ActionOutcome
      raise "disk full"
    end
  end

  # Holds the app's state lock for a while, as a save that locks the model.
  class HoldLock < UI::Action
    def initialize(@lock : Mutex, @held : Channel(Nil))
    end

    def perform : UI::ActionOutcome
      @lock.synchronize do
        @held.send(nil)
        sleep 200.milliseconds
      end
      UI::ActionOutcome::Success.new
    end
  end

  class RaiseInPrepare < UI::Action
    def prepare_on_main_thread : Nil
      raise "form is gone"
    end

    def perform : UI::ActionOutcome
      UI::ActionOutcome::Success.new
    end
  end

  # Reports halfway, then waits for the spec before it finishes.
  class ReportHalfway < UI::Action
    def initialize(@gate : Channel(Nil))
    end

    def perform : UI::ActionOutcome
      report_progress(0.5)
      @gate.receive
      UI::ActionOutcome::Success.new
    end
  end

  # Logs many lines from its worker, more than the log channel holds.
  class LogManyLines < UI::Action
    Log = ::Log.for("action_contract_spec")

    def perform : UI::ActionOutcome
      3000.times { |index| Log.info { "line #{index}" } }
      UI::ActionOutcome::Success.new
    end
  end

  class EchoValues < UI::Action
    def initialize(@values : Hash(String, String))
    end

    def perform : UI::ActionOutcome
      UI::ActionOutcome::Success.new(@values["title"]?)
    end
  end
end

describe UI::MainQueue do
  it "runs posted blocks in order when drained" do
    UI::MainQueue.drain
    list_of_seen = [] of Int32
    3.times { |index| UI::MainQueue.post { list_of_seen << index } }
    UI::MainQueue.pending_count.should eq(3)
    UI::MainQueue.drain.should eq(3)
    list_of_seen.should eq([0, 1, 2])
  end

  it "takes posts from other threads" do
    UI::MainQueue.drain
    count_of_runs = 0
    UI::ActionWorkers.spawn_worker("spec") { 10.times { UI::MainQueue.post { count_of_runs += 1 } } }
    ActionContractSpec.drain_until { count_of_runs == 10 }.should be_true
  end

  it "keeps running later blocks after one raises" do
    UI::MainQueue.drain
    ran_after = false
    UI::MainQueue.post { raise "posted block failed" }
    UI::MainQueue.post { ran_after = true }
    UI::MainQueue.drain
    ran_after.should be_true
  end
end

describe UI::ActionWorkers do
  it "sizes ui-work to at least one worker" do
    UI::ActionWorkers.worker_count.should be >= 1
  end
end

describe UI::PerformActionOffMainThread do
  it "performs on a ui-work thread and hands the outcome to the draining thread" do
    action = ActionContractSpec::RecordThread.new(UI::ActionOutcome::Success.new("saved"))
    received : UI::ActionOutcome? = nil
    received_on : String? = nil
    UI::PerformActionOffMainThread.new(action, ->(outcome : UI::ActionOutcome) {
      received = outcome
      received_on = ActionContractSpec.thread_name
      nil
    }).perform
    ActionContractSpec.drain_until { !received.nil? }.should be_true

    if UI::ActionWorkers.runs_off_the_calling_thread?
      action.performed_on.to_s.should start_with(UI::ActionWorkers::CONTEXT_NAME)
      received_on.should eq(ActionContractSpec.thread_name)
    end
    received.try(&.message).should eq("saved")
  end

  it "turns an exception in perform into a failure" do
    received : UI::ActionOutcome? = nil
    UI::PerformActionOffMainThread.new(ActionContractSpec::RaiseInPerform.new, ->(outcome : UI::ActionOutcome) {
      received = outcome
      nil
    }).perform
    ActionContractSpec.drain_until { !received.nil? }.should be_true
    received.should be_a(UI::ActionOutcome::Failure)
    received.try(&.message).should eq("disk full")
  end
end

describe UI::Button do
  describe "#run_action_for_tap" do
    it "runs one action at a time and reports the outcome on the draining thread" do
      gate = Channel(Nil).new
      action = ActionContractSpec::WaitForGate.new(gate)
      list_of_outcomes = [] of UI::ActionOutcome
      button = UI::Button.new("Save", action: action, on_outcome: ->(outcome : UI::ActionOutcome) {
        list_of_outcomes << outcome
        nil
      })

      button.run_action_for_tap
      button.running_an_action?.should be_true
      # A second tap while busy starts nothing.
      button.run_action_for_tap
      ActionContractSpec.drain_until { action.count_of_performs.get == 1 }.should be_true
      gate.send(nil)
      ActionContractSpec.drain_until { list_of_outcomes.size == 1 }.should be_true

      action.count_of_performs.get.should eq(1)
      button.running_an_action?.should be_false
      list_of_outcomes.first.message.should eq("done")

      # Once the outcome is in, the next tap runs again.
      button.run_action_for_tap
      gate.send(nil)
      ActionContractSpec.drain_until { list_of_outcomes.size == 2 }.should be_true
      action.count_of_performs.get.should eq(2)
    end

    it "costs the tapping thread under 2 ms while another action's worker holds a lock" do
      lock = Mutex.new
      held = Channel(Nil).new
      first = UI::Button.new("Save", action: ActionContractSpec::HoldLock.new(lock, held))
      second = UI::Button.new("Sync", action: ActionContractSpec::RecordThread.new(UI::ActionOutcome::Success.new))
      first.run_action_for_tap
      held.receive

      Time.measure { second.run_action_for_tap }.should be < 2.milliseconds

      ActionContractSpec.drain_until { !first.running_an_action? && !second.running_an_action? }.should be_true
    end

    it "runs a Changed outcome's apply block before on_outcome" do
      label = UI::Label.new("before")
      list_of_steps = [] of String
      changed = UI::ActionOutcome::Changed.new do
        label.text = "after"
        list_of_steps << "apply"
      end
      button = UI::Button.new("Refresh", action: ActionContractSpec::RecordThread.new(changed),
        on_outcome: ->(_outcome : UI::ActionOutcome) { list_of_steps << "on_outcome"; nil })
      button.run_action_for_tap
      ActionContractSpec.drain_until { list_of_steps.size == 2 }.should be_true
      list_of_steps.should eq(["apply", "on_outcome"])
      label.text.should eq("after")
    end

    it "does nothing for a button without an action" do
      tapped = false
      button = UI::Button.new("Plain") { tapped = true }
      button.run_action_for_tap
      button.running_an_action?.should be_false
      tapped.should be_false
    end
  end
end

describe UI::IconButton do
  it "runs its action off the tapping thread" do
    action = ActionContractSpec::RecordThread.new(UI::ActionOutcome::Success.new)
    button = UI::IconButton.new("star", action: action)
    button.run_action_for_tap
    ActionContractSpec.drain_until { !button.running_an_action? }.should be_true
    if UI::ActionWorkers.runs_off_the_calling_thread?
      action.performed_on.to_s.should start_with(UI::ActionWorkers::CONTEXT_NAME)
    end
  end
end

describe UI::Toggle do
  describe "#run_action_for_change" do
    it "keeps the new value after a success" do
      toggle = UI::Toggle.new("Sync", false, action_builder: Proc(Bool, UI::Action).new { |is_on|
        ActionContractSpec::RecordThread.new(UI::ActionOutcome::Success.new)
      })
      toggle.run_action_for_change(true)
      toggle.is_on.should be_true
      ActionContractSpec.drain_until { !toggle.running_an_action? }.should be_true
      toggle.is_on.should be_true
    end

    it "puts the value back after a failure" do
      toggle = UI::Toggle.new("Sync", false, action_builder: Proc(Bool, UI::Action).new { |is_on|
        ActionContractSpec::RecordThread.new(UI::ActionOutcome::Failure.new("offline"))
      })
      toggle.run_action_for_change(true)
      ActionContractSpec.drain_until { !toggle.running_an_action? }.should be_true
      toggle.is_on.should be_false
    end
  end
end

# C6c row 62: the slider runs its action once per release, like the toggle.
describe UI::Slider do
  describe "#run_action_for_change" do
    it "keeps the new value after a success" do
      slider = UI::Slider.new(0.0, 100.0, 60.0, action_builder: Proc(Float64, UI::Action).new { |_level|
        ActionContractSpec::RecordThread.new(UI::ActionOutcome::Success.new).as(UI::Action)
      })
      slider.run_action_for_change(30.0)
      slider.value.should eq(30.0)
      ActionContractSpec.drain_until { !slider.running_an_action? }.should be_true
      slider.value.should eq(30.0)
    end

    it "puts the value from before the release back after a failure" do
      list_of_outcomes = [] of UI::ActionOutcome
      slider = UI::Slider.new(0.0, 100.0, 60.0, action_builder: Proc(Float64, UI::Action).new { |_level|
        ActionContractSpec::RecordThread.new(UI::ActionOutcome::Failure.new("offline")).as(UI::Action)
      }, on_outcome: ->(outcome : UI::ActionOutcome) { list_of_outcomes << outcome; nil })
      slider.run_action_for_change(30.0)
      ActionContractSpec.drain_until { !slider.running_an_action? }.should be_true
      slider.value.should eq(60.0)
      list_of_outcomes.first.should be_a(UI::ActionOutcome::Failure)
    end

    it "refuses a second release while the first action runs" do
      gate = Channel(Nil).new
      list_of_levels = [] of Float64
      slider = UI::Slider.new(0.0, 100.0, 60.0, action_builder: Proc(Float64, UI::Action).new { |level|
        list_of_levels << level
        ActionContractSpec::ReportHalfway.new(gate).as(UI::Action)
      })
      slider.run_action_for_change(30.0)
      slider.run_action_for_change(80.0)
      slider.value.should eq(30.0)
      list_of_levels.should eq([30.0])
      gate.send(nil)
      ActionContractSpec.drain_until { !slider.running_an_action? }.should be_true
      slider.value.should eq(30.0)
    end

    it "shows a raising builder as a failure and puts the value back" do
      slider = UI::Slider.new(0.0, 100.0, 60.0, action_builder: Proc(Float64, UI::Action).new { |_level|
        raise ArgumentError.new("no volume service")
      })
      slider.run_action_for_change(30.0)
      ActionContractSpec.drain_until { !slider.running_an_action? }.should be_true
      slider.value.should eq(60.0)
    end

    it "leaves a slider without an action to its on_change" do
      list_of_levels = [] of Float64
      slider = UI::Slider.new(0.0, 100.0, 60.0) { |level| list_of_levels << level }
      slider.has_an_action?.should be_false
      slider.run_action_for_change(30.0)
      list_of_levels.should be_empty
    end
  end

  describe "#style" do
    it "draws a slider with an action in the expressive style and refuses the automatic one" do
      slider = UI::Slider.new(0.0, 100.0, 60.0, action_builder: Proc(Float64, UI::Action).new { |_level|
        ActionContractSpec::RecordThread.new(UI::ActionOutcome::Success.new).as(UI::Action)
      })
      slider.style.expressive?.should be_true
      expect_raises(ArgumentError, /expressive style/) { slider.style = UI::SliderStyle::Automatic }
      plain = UI::Slider.new(0.0, 100.0, 60.0)
      plain.style.automatic?.should be_true
      plain.action_builder = Proc(Float64, UI::Action).new { |_level| UI::ReportActionBuildFailure.new("no").as(UI::Action) }
      plain.style.expressive?.should be_true
    end
  end
end

describe UI::Form do
  describe "#submit_button" do
    it "submits the values typed at the moment of the tap" do
      form_state = UI::FormState.new({"title" => "first"})
      list_of_messages = [] of String?
      button = UI::Form.new.submit_button("Save", form_state) { |values| ActionContractSpec::EchoValues.new(values) }
      button.on_outcome = ->(outcome : UI::ActionOutcome) { list_of_messages << outcome.message; nil }
      button.type.should eq(UI::Button::Type::Submit)

      form_state.update("title", "typed")
      button.run_action_for_tap
      form_state.update("title", "typed later")
      ActionContractSpec.drain_until { list_of_messages.size == 1 }.should be_true
      list_of_messages.should eq(["typed"])
    end
  end
end

describe UI::ActionOutcome do
  it "maps each outcome to the native facade's kind" do
    UI::ActionOutcome::Success.new.native_kind.should eq(0)
    UI::ActionOutcome::Failure.new("no").native_kind.should eq(1)
    UI::ActionOutcome::Changed.new { }.native_kind.should eq(2)
  end
end

describe UI::RunsActions do
  it "hands progress from the worker to the control on the draining thread, until the outcome" do
    gate = Channel(Nil).new
    button = UI::Button.new("Save", action: ActionContractSpec::ReportHalfway.new(gate))
    button.run_action_for_tap
    ActionContractSpec.drain_until { button.reported_progress == 0.5 }.should be_true
    gate.send(nil)
    ActionContractSpec.drain_until { !button.running_an_action? }.should be_true
    button.reported_progress.should be_nil
  end

  it "passes progress through a form submit to the app's action" do
    gate = Channel(Nil).new
    button = UI::Form.new.submit_button("Save", UI::FormState.new) { |_values| ActionContractSpec::ReportHalfway.new(gate) }
    button.run_action_for_tap
    ActionContractSpec.drain_until { button.reported_progress == 0.5 }.should be_true
    gate.send(nil)
    ActionContractSpec.drain_until { !button.running_an_action? }.should be_true
  end

  it "shows an exception from prepare_on_main_thread as a failure" do
    received : UI::ActionOutcome? = nil
    button = UI::Button.new("Save", action: ActionContractSpec::RaiseInPrepare.new,
      on_outcome: ->(outcome : UI::ActionOutcome) { received = outcome; nil })
    button.run_action_for_tap
    ActionContractSpec.drain_until { !received.nil? }.should be_true
    received.should be_a(UI::ActionOutcome::Failure)
    button.running_an_action?.should be_false
  end

  it "shows an exception from a toggle's action builder as a failure and puts the value back" do
    toggle = UI::Toggle.new("Sync", false, action_builder: Proc(Bool, UI::Action).new { |is_on| raise "no account"; ActionContractSpec::RecordThread.new(UI::ActionOutcome::Success.new) })
    toggle.run_action_for_change(true)
    ActionContractSpec.drain_until { !toggle.running_an_action? }.should be_true
    toggle.is_on.should be_false
  end
end

describe "a control rendered again while its action runs" do
  it "starts no second action and gives the outcome once" do
    gate = Channel(Nil).new
    action = ActionContractSpec::WaitForGate.new(gate)
    list_of_outcomes = [] of UI::ActionOutcome
    button = UI::Button.new("Save", action: action, on_outcome: ->(outcome : UI::ActionOutcome) { list_of_outcomes << outcome; nil })
    button.run_action_for_tap
    # A new native control for the same view passed its own begin() and
    # reports a tap: Crystal shows it the running action instead.
    button.run_action_for_tap
    ActionContractSpec.drain_until { action.count_of_performs.get == 1 }.should be_true
    gate.send(nil)
    ActionContractSpec.drain_until { list_of_outcomes.size == 1 }.should be_true
    action.count_of_performs.get.should eq(1)
  end

  it "puts a toggle flipped again while busy back to the value the action keeps" do
    gate = Channel(Nil).new
    toggle = UI::Toggle.new("Sync", false, action_builder: Proc(Bool, UI::Action).new { |is_on| ActionContractSpec::WaitForGate.new(gate) })
    toggle.run_action_for_change(true)
    toggle.run_action_for_change(false)
    toggle.is_on.should be_true
    gate.send(nil)
    ActionContractSpec.drain_until { !toggle.running_an_action? }.should be_true
    toggle.is_on.should be_true
  end
end

describe "logging from ui-work" do
  it "keeps the worker moving when the main thread only drains UI::MainQueue" do
    # The async dispatcher, as an app gets by default: its writer is a fiber
    # in the default context, behind a 2048-entry channel.
    Log.setup("action_contract_spec", :info, Log::IOBackend.new(IO::Memory.new, dispatcher: :async))
    done = false
    button = UI::Button.new("Sync", action: ActionContractSpec::LogManyLines.new,
      on_outcome: ->(_outcome : UI::ActionOutcome) { done = true; nil })
    button.run_action_for_tap
    give_up_at = Time.utc + 10.seconds
    # A native run loop: each pass drains the queue and ends with the turn
    # `install_run_loop_turns` gives; it never sleeps.
    until done || Time.utc > give_up_at
      UI::MainQueue.drain
      UI::MainQueue.give_ready_fibers_a_turn
    end
    Log.setup("action_contract_spec", :none)
    done.should be_true
  end
end

# Reports each fraction it was built with, in order.
private class ReportEachFraction < UI::Action
  def initialize(@list_of_fractions : Array(Float64))
  end

  def perform : UI::ActionOutcome
    @list_of_fractions.each { |fraction| report_progress(fraction) }
    UI::ActionOutcome::Success.new
  end
end

describe UI::Action do
  describe "#report_progress" do
    it "passes a fraction inside 0 to 1 through" do
      list_of_heard = [] of Float64
      action = ReportEachFraction.new([0.5])
      action.progress_listener = ->(fraction : Float64) { list_of_heard << fraction; nil }
      action.perform
      list_of_heard.should eq([0.5])
    end

    context "at the boundary: fractions 0 and 1" do
      it "passes both through" do
        list_of_heard = [] of Float64
        action = ReportEachFraction.new([0.0, 1.0])
        action.progress_listener = ->(fraction : Float64) { list_of_heard << fraction; nil }
        action.perform
        list_of_heard.should eq([0.0, 1.0])
      end
    end

    context "just past the boundary: one float step past either end, and far past it" do
      it "clamps each to the nearer end" do
        list_of_heard = [] of Float64
        action = ReportEachFraction.new([0.0.prev_float, 1.0.next_float, -3.0, 7.0])
        action.progress_listener = ->(fraction : Float64) { list_of_heard << fraction; nil }
        action.perform
        list_of_heard.should_not contain(7.0)
        list_of_heard.should eq([0.0, 1.0, 0.0, 1.0])
      end
    end
  end
end
