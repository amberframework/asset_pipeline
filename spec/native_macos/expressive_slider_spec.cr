require "spec"
require "../../src/ui"

# The expressive slider on AppKit (effect survey row 62, BUILD_PLAN C6c): the
# slider renders through the real renderer into the layer-drawn control,
# its release reaches Crystal once, and the read-backs the tap-latency lane
# uses report the handle. The springs, the drag, Reduce Motion and the
# revert are covered by the Swift package's ExpressiveSliderTests.
{% if flag?(:macos) %}
  lib LibExpressiveSliderSpecRuntime
    fun object_getClassName(object : Void*) : UInt8*
  end

  module ExpressiveSliderSpec
    alias Slider = UI::Native::LibSwiftKitExpressiveSlider

    def self.class_name(native : UI::NativeView) : String
      String.new(LibExpressiveSliderSpecRuntime.object_getClassName(native.handle.ptr!))
    end

    # Holds its action open until the spec sends on the gate, then fails.
    class FailAfterGate < UI::Action
      def initialize(@gate : Channel(Nil))
      end

      def perform : UI::ActionOutcome
        @gate.receive
        UI::ActionOutcome::Failure.new("Could not save the volume")
      end
    end

    # Drains `UI::MainQueue` until the block is true or the deadline passes.
    def self.drain_until(deadline : Time::Span = 3.seconds, &) : Bool
      give_up_at = Time.instant + deadline
      while Time.instant < give_up_at
        UI::MainQueue.drain
        return true if yield
        sleep 2.milliseconds
      end
      false
    end

    def self.failing_slider(gate : Channel(Nil)) : UI::Slider
      UI::Slider.new(0.0, 100.0, 60.0,
        action_builder: Proc(Float64, UI::Action).new { |_level| FailAfterGate.new(gate).as(UI::Action) })
    end

    def self.expressive(value : Float64, &on_change : Float64 -> Nil) : UI::Slider
      slider = UI::Slider.new(0.0, 100.0, value, &on_change)
      slider.style = UI::SliderStyle::Expressive
      slider
    end
  end

  describe "the expressive slider on AppKit" do
    it "mounts the layer-drawn slider for the expressive style and keeps SwiftUI's by default" do
      native = UI::AppKit::Renderer.new.full_remount(ExpressiveSliderSpec.expressive(60.0) { })
      ExpressiveSliderSpec.class_name(native).should contain("APSKExpressiveSliderView")
      plain = UI::AppKit::Renderer.new.full_remount(UI::Slider.new(0.0, 100.0, 60.0))
      ExpressiveSliderSpec.class_name(plain).should_not contain("APSKExpressiveSliderView")
    end

    it "reads the resting handle back: 4 points wide, at the value" do
      native = UI::AppKit::Renderer.new.full_remount(ExpressiveSliderSpec.expressive(60.0) { })
      view = native.handle.ptr!
      ExpressiveSliderSpec::Slider.apsk_expressive_slider_handle_width(view).should eq(4.0)
      ExpressiveSliderSpec::Slider.apsk_expressive_slider_value(view).should eq(60.0)
      model_x = ExpressiveSliderSpec::Slider.apsk_expressive_slider_handle_model_x(view)
      model_x.should be_close(2.0 + 0.6 * 196.0, 0.001)
      ExpressiveSliderSpec::Slider.apsk_expressive_slider_handle_presented_x(view).should be_close(model_x, 0.001)
    end

    it "reports a committed release to on_change once" do
      list_of_values = [] of Float64
      native = UI::AppKit::Renderer.new.full_remount(ExpressiveSliderSpec.expressive(60.0) { |value| list_of_values << value })
      view = native.handle.ptr!
      ExpressiveSliderSpec::Slider.apsk_expressive_slider_commit(view, 25.0).should eq(1)
      list_of_values.should eq([25.0])
      ExpressiveSliderSpec::Slider.apsk_expressive_slider_handle_model_x(view).should be_close(2.0 + 0.25 * 196.0, 0.001)
      ExpressiveSliderSpec::Slider.apsk_expressive_slider_commit(view, 25.0).should eq(-1)
      list_of_values.size.should eq(1)
    end

    it "snaps a committed value onto the slider's step" do
      slider = ExpressiveSliderSpec.expressive(60.0) { }
      slider.step = 10.0
      native = UI::AppKit::Renderer.new.full_remount(slider)
      ExpressiveSliderSpec::Slider.apsk_expressive_slider_commit(native.handle.ptr!, 33.0).should eq(1)
      ExpressiveSliderSpec::Slider.apsk_expressive_slider_value(native.handle.ptr!).should eq(30.0)
    end

    it "turns the action phases on for a slider with an action" do
      slider = UI::Slider.new(0.0, 100.0, 60.0,
        action_builder: Proc(Float64, UI::Action).new { |_level| UI::ReportActionBuildFailure.new("Could not save") })
      slider.style = UI::SliderStyle::Expressive
      native = UI::AppKit::Renderer.new.full_remount(slider)
      state = native.handle.state_handle
      state.should_not be_nil
      # 0 is idle; -1 would mean the state carries no action phase.
      LibSwiftKitBridge.apsk_action_phase(state).should eq(0) if state
    end

    it "runs a failing action once and springs the native slider back to the old value in the error phase" do
      gate = Channel(Nil).new
      slider = ExpressiveSliderSpec.failing_slider(gate)
      native = UI::AppKit::Renderer.new.full_remount(slider)
      view = native.handle.ptr!
      state = native.handle.state_handle
      state.should_not be_nil
      ExpressiveSliderSpec::Slider.apsk_expressive_slider_commit(view, 30.0).should eq(1)
      slider.running_an_action?.should be_true
      slider.value.should eq(30.0)
      # A second release while the action runs is refused by the native slider.
      ExpressiveSliderSpec::Slider.apsk_expressive_slider_commit(view, 80.0).should eq(-1)
      gate.send(nil)
      ExpressiveSliderSpec.drain_until { !slider.running_an_action? }.should be_true
      slider.value.should eq(60.0)
      ExpressiveSliderSpec::Slider.apsk_expressive_slider_value(view).should eq(60.0)
      # 4 is the error phase (`APSKActionPhaseKind.error`).
      LibSwiftKitBridge.apsk_action_phase(state).should eq(4) if state
    end

    it "keeps the mounted slider and its running action across a re-render, then reverts it" do
      gate = Channel(Nil).new
      build = -> {
        root = UI::VStack.new
        root << ExpressiveSliderSpec.failing_slider(gate).as(UI::View)
        root.as(UI::View)
      }
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build.call)
      native = mounted.native_view.children[0]
      slider_view = mounted.view.as(UI::VStack).children[0].as(UI::Slider)
      ExpressiveSliderSpec::Slider.apsk_expressive_slider_commit(native.handle.ptr!, 30.0).should eq(1)
      slider_view.running_an_action?.should be_true

      summary = mounted.update(build.call)
      summary.mounted_view_count.should eq(0)
      mounted.native_view.children[0].should be(native)
      # Still running: the native slider refuses another change.
      ExpressiveSliderSpec::Slider.apsk_expressive_slider_commit(native.handle.ptr!, 80.0).should eq(-1)

      gate.send(nil)
      ExpressiveSliderSpec.drain_until { !slider_view.running_an_action? }.should be_true
      ExpressiveSliderSpec::Slider.apsk_expressive_slider_value(native.handle.ptr!).should eq(60.0)
      if state = native.handle.state_handle
        LibSwiftKitBridge.apsk_action_phase(state).should eq(4)
      end
    end

    it "sets a new value from the screen in place when no action runs" do
      build = ->(level : Float64) {
        root = UI::VStack.new
        slider = UI::Slider.new(0.0, 100.0, level)
        slider.style = UI::SliderStyle::Expressive
        root << slider.as(UI::View)
        root.as(UI::View)
      }
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build.call(60.0))
      native = mounted.native_view.children[0]
      summary = mounted.update(build.call(20.0))
      summary.patched_view_count.should eq(1)
      mounted.native_view.children[0].should be(native)
      ExpressiveSliderSpec::Slider.apsk_expressive_slider_value(native.handle.ptr!).should eq(20.0)
    end

    it "answers another kind of view with the wrong-view status" do
      native = UI::AppKit::Renderer.new.full_remount(UI::Label.new("Volume"))
      ExpressiveSliderSpec::Slider.apsk_expressive_slider_commit(native.handle.ptr!, 10.0).should eq(0)
      ExpressiveSliderSpec::Slider.apsk_expressive_slider_handle_width(native.handle.ptr!).should eq(-1.0)
    end
  end
{% end %}
