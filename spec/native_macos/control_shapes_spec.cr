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
    it "squeezes a button while it is pressed and lets it go after" do
      native = UI::AppKit::Renderer.new.render(UI::Button.new("Send").with_effect(UI::Effects::PressSqueeze.new(scale: 0.94)))
      layer = ControlShapesSpec.layer_of(native)
      ControlShapesSpec::Shapes.apsk_effect_press_squeeze_scale(layer).should eq(1.0)
      UI::Effect::NativeHost.send_state(native, :pressed)
      ControlShapesSpec::Shapes.apsk_effect_press_squeeze_scale(layer).should be_close(0.94, 0.0001)
      UI::Effect::NativeHost.send_state(native, :pending)
      ControlShapesSpec::Shapes.apsk_effect_press_squeeze_scale(layer).should eq(1.0)
    end

    it "flips the lit button's light on press" do
      native = UI::AppKit::Renderer.new.render(UI::Button.new("Get started").with_effect(UI::Effects::LitButton.new))
      layer = ControlShapesSpec.layer_of(native)
      ControlShapesSpec::Shapes.apsk_effect_lit_button_is_pressed(layer).should eq(0)
      UI::Effect::NativeHost.send_state(native, :pressed)
      ControlShapesSpec::Shapes.apsk_effect_lit_button_is_pressed(layer).should eq(1)
      UI::Effect::NativeHost.send_state(native, :rest)
      ControlShapesSpec::Shapes.apsk_effect_lit_button_is_pressed(layer).should eq(0)
    end

    it "draws the connected and gliding segmented controls with layers, and keeps the system control by default" do
      {UI::SegmentedControlStyle::Connected, UI::SegmentedControlStyle::Gliding}.each do |style|
        control = UI::SegmentedControl.new(["Day", "Week", "Month"], 1) { |_| }
        control.style = style
        native = UI::AppKit::Renderer.new.render(control)
        ControlShapesSpec.class_name(native).should contain("APSKAppKitSegmentedControl")
      end
      plain = UI::AppKit::Renderer.new.render(UI::SegmentedControl.new(["Day", "Week"]))
      ControlShapesSpec.class_name(plain).should_not contain("APSKAppKitSegmentedControl")
    end

    it "draws the split button with layers" do
      split = UI::SplitButton.new("Save") { }
      split.add_item("Save as…") { }
      native = UI::AppKit::Renderer.new.render(split)
      ControlShapesSpec.class_name(native).should contain("APSKAppKitSplitButton")
    end

    it "draws the expressive switch as an AppKit leaf, as it does the default switch" do
      toggle = UI::Toggle.new("Wi-Fi", true)
      toggle.style = UI::ToggleStyle::Expressive
      native = UI::AppKit::Renderer.new.render(toggle)
      LibSwiftKitAppKitLeaves.apsk_view_is_appkit_leaf(native.handle.ptr!).should eq(1)
    end
  end
{% end %}
