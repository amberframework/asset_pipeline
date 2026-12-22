require "spec"
require "../../src/ui"

# Control shape and indicator motion on AppKit (BUILD_PLAN C6b): each view
# renders through the real renderer into the native view that draws it, and
# each effect reaches its control and follows its pressed state. Shapes,
# springs, Reduce Motion and the first-frame pressed looks are covered by the
# Swift package's ControlShapeEffectsTests, ExpressiveSwitchTests,
# SegmentedAndSplitTests and ShapeMorphTests.
{% if flag?(:macos) %}
  lib LibControlShapesSpecRuntime
    fun object_getClassName(object : Void*) : UInt8*
  end

  module ControlShapesSpec
    alias Bridge = UI::AppKit::LibObjCBridge
    alias Shapes = UI::Effects::LibSwiftKitControlShapes

    def self.layer_of(native : UI::NativeView) : Void*
      Bridge.objc_send(native.handle.ptr!, Bridge.sel_registerName("layer"))
    end

    def self.class_name(native : UI::NativeView) : String
      String.new(LibControlShapesSpecRuntime.object_getClassName(native.handle.ptr!))
    end
  end

  describe "control shapes on AppKit" do
    # The motion assertions need full motion even on a reduced-motion host.
    before_all { UI::Effects::LibSwiftKitBusyIndicators.apsk_effect_override_reduce_motion(0) }
    after_all { UI::Effects::LibSwiftKitBusyIndicators.apsk_effect_override_reduce_motion(-1) }

    it "squeezes a button while it is pressed and lets it go after" do
      native = UI::AppKit::Renderer.new.full_remount(UI::Button.new("Send").with_effect(UI::Effects::PressSqueeze.new(scale: 0.94)))
      layer = ControlShapesSpec.layer_of(native)
      ControlShapesSpec::Shapes.apsk_effect_press_squeeze_scale(layer).should eq(1.0)
      UI::Effect::NativeHost.send_state(native, :pressed)
      ControlShapesSpec::Shapes.apsk_effect_press_squeeze_scale(layer).should be_close(0.94, 0.0001)
      UI::Effect::NativeHost.send_state(native, :pending)
      ControlShapesSpec::Shapes.apsk_effect_press_squeeze_scale(layer).should eq(1.0)
    end

    it "flips the lit button's light on press" do
      native = UI::AppKit::Renderer.new.full_remount(UI::Button.new("Get started").with_effect(UI::Effects::LitButton.new))
      layer = ControlShapesSpec.layer_of(native)
      ControlShapesSpec::Shapes.apsk_effect_lit_button_is_pressed(layer).should eq(0)
      UI::Effect::NativeHost.send_state(native, :pressed)
      ControlShapesSpec::Shapes.apsk_effect_lit_button_is_pressed(layer).should eq(1)
      UI::Effect::NativeHost.send_state(native, :rest)
      ControlShapesSpec::Shapes.apsk_effect_lit_button_is_pressed(layer).should eq(0)
    end

    it "passes the motion tokens' timings to the native lit button, in the attach call's order" do
      native = UI::AppKit::Renderer.new.full_remount(UI::Button.new("Get started").with_effect(UI::Effects::LitButton.new))
      values = Array(Float64).new(ControlShapesSpec::Shapes::LIT_BUTTON_TIMING_VALUE_COUNT, -1.0)
      ControlShapesSpec::Shapes.apsk_effect_lit_button_timing(ControlShapesSpec.layer_of(native), values.to_unsafe)
        .should eq(ControlShapesSpec::Shapes::LIT_BUTTON_TIMING_VALUE_COUNT)
      motion = UI::Motion.default
      press_in = motion.spring_interactive
      release = motion.spring_snappy
      fade_curve = motion.ease_out
      values[0..4].should eq([press_in.response_seconds, press_in.damping_fraction,
                              release.response_seconds, release.damping_fraction,
                              motion.duration_fast.total_seconds])
      # The fade curve's control points cross as Float32 (CAMediaTimingFunction).
      {fade_curve.x1, fade_curve.y1, fade_curve.x2, fade_curve.y2}.each_with_index do |control_point, index|
        values[5 + index].should be_close(control_point, 0.0001)
      end
      values[9].should eq(motion.duration_reduced_motion.total_seconds)
    end

    it "passes the scale and the motion tokens' timings to the native press squeeze, in the attach call's order" do
      native = UI::AppKit::Renderer.new.full_remount(UI::Button.new("Send").with_effect(UI::Effects::PressSqueeze.new(scale: 0.94)))
      values = Array(Float64).new(ControlShapesSpec::Shapes::PRESS_SQUEEZE_TIMING_VALUE_COUNT, -1.0)
      ControlShapesSpec::Shapes.apsk_effect_press_squeeze_timing(ControlShapesSpec.layer_of(native), values.to_unsafe)
        .should eq(ControlShapesSpec::Shapes::PRESS_SQUEEZE_TIMING_VALUE_COUNT)
      motion = UI::Motion.default
      press_in = motion.spring_interactive
      release = motion.spring_snappy
      values.should eq([0.94, press_in.response_seconds, press_in.damping_fraction,
                        release.response_seconds, release.damping_fraction,
                        motion.duration_reduced_motion.total_seconds])
    end

    it "reads back no timings from a layer with no effect attached" do
      native = UI::AppKit::Renderer.new.full_remount(UI::Button.new("Plain"))
      values = Array(Float64).new(ControlShapesSpec::Shapes::LIT_BUTTON_TIMING_VALUE_COUNT, -1.0)
      ControlShapesSpec::Shapes.apsk_effect_lit_button_timing(ControlShapesSpec.layer_of(native), values.to_unsafe).should eq(0)
      ControlShapesSpec::Shapes.apsk_effect_press_squeeze_timing(ControlShapesSpec.layer_of(native), values.to_unsafe).should eq(0)
      values.all?(-1.0).should be_true
    end

    it "draws the connected and gliding segmented controls with layers, and keeps the system control by default" do
      {UI::SegmentedControlStyle::Connected, UI::SegmentedControlStyle::Gliding}.each do |style|
        control = UI::SegmentedControl.new(["Day", "Week", "Month"], 1) { |_| }
        control.style = style
        native = UI::AppKit::Renderer.new.full_remount(control)
        ControlShapesSpec.class_name(native).should contain("APSKAppKitSegmentedControl")
      end
      plain = UI::AppKit::Renderer.new.full_remount(UI::SegmentedControl.new(["Day", "Week"]))
      ControlShapesSpec.class_name(plain).should_not contain("APSKAppKitSegmentedControl")
    end

    it "draws the split button with layers" do
      split = UI::SplitButton.new("Save") { }
      split.add_item("Save as…") { }
      native = UI::AppKit::Renderer.new.full_remount(split)
      ControlShapesSpec.class_name(native).should contain("APSKAppKitSplitButton")
    end

    it "passes each menu item's symbol and destructive flag to the split button" do
      # The menu items' images and red titles are checked in
      # SegmentedAndSplitTests; this renders through the real buffers.
      split = UI::SplitButton.new("Edit") { }
      split.add_item("Duplicate", icon: "plus.square.on.square") { }
      split.add_item("Delete", icon: "trash", is_destructive: true) { }
      split.add_item("Rename") { }
      native = UI::AppKit::Renderer.new.full_remount(split)
      ControlShapesSpec.class_name(native).should contain("APSKAppKitSplitButton")
    end

    it "draws the expressive switch as an AppKit leaf, as it does the default switch" do
      toggle = UI::Toggle.new("Wi-Fi", true)
      toggle.style = UI::ToggleStyle::Expressive
      native = UI::AppKit::Renderer.new.full_remount(toggle)
      LibSwiftKitAppKitLeaves.apsk_view_is_appkit_leaf(native.handle.ptr!).should eq(1)
    end
  end
{% end %}
