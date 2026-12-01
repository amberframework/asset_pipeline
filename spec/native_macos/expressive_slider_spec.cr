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

    def self.expressive(value : Float64, &on_change : Float64 -> Nil) : UI::Slider
      slider = UI::Slider.new(0.0, 100.0, value, &on_change)
      slider.style = UI::SliderStyle::Expressive
      slider
    end
  end

  describe "the expressive slider on AppKit" do
    it "mounts the layer-drawn slider for the expressive style and keeps SwiftUI's by default" do
      native = UI::AppKit::Renderer.new.render(ExpressiveSliderSpec.expressive(60.0) { })
      ExpressiveSliderSpec.class_name(native).should contain("APSKExpressiveSliderView")
      plain = UI::AppKit::Renderer.new.render(UI::Slider.new(0.0, 100.0, 60.0))
      ExpressiveSliderSpec.class_name(plain).should_not contain("APSKExpressiveSliderView")
    end

    it "reads the resting handle back: 4 points wide, at the value" do
      native = UI::AppKit::Renderer.new.render(ExpressiveSliderSpec.expressive(60.0) { })
      view = native.handle.ptr!
      ExpressiveSliderSpec::Slider.apsk_expressive_slider_handle_width(view).should eq(4.0)
      ExpressiveSliderSpec::Slider.apsk_expressive_slider_value(view).should eq(60.0)
      model_x = ExpressiveSliderSpec::Slider.apsk_expressive_slider_handle_model_x(view)
      model_x.should be_close(2.0 + 0.6 * 196.0, 0.001)
      ExpressiveSliderSpec::Slider.apsk_expressive_slider_handle_presented_x(view).should be_close(model_x, 0.001)
    end

    it "reports a committed release to on_change once" do
      list_of_values = [] of Float64
      native = UI::AppKit::Renderer.new.render(ExpressiveSliderSpec.expressive(60.0) { |value| list_of_values << value })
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
      native = UI::AppKit::Renderer.new.render(slider)
      ExpressiveSliderSpec::Slider.apsk_expressive_slider_commit(native.handle.ptr!, 33.0).should eq(1)
      ExpressiveSliderSpec::Slider.apsk_expressive_slider_value(native.handle.ptr!).should eq(30.0)
    end

    it "turns the action phases on for a slider with an action" do
      slider = UI::Slider.new(0.0, 100.0, 60.0,
        action_builder: Proc(Float64, UI::Action).new { |_level| UI::ReportActionBuildFailure.new("Could not save") })
      slider.style = UI::SliderStyle::Expressive
      native = UI::AppKit::Renderer.new.render(slider)
      state = native.handle.state_handle
      state.should_not be_nil
      # 0 is idle; -1 would mean the state carries no action phase.
      LibSwiftKitBridge.apsk_action_phase(state).should eq(0) if state
    end

    it "answers another kind of view with the wrong-view status" do
      native = UI::AppKit::Renderer.new.render(UI::Label.new("Volume"))
      ExpressiveSliderSpec::Slider.apsk_expressive_slider_commit(native.handle.ptr!, 10.0).should eq(0)
      ExpressiveSliderSpec::Slider.apsk_expressive_slider_handle_width(native.handle.ptr!).should eq(-1.0)
    end
  end
{% end %}
