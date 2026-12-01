require "spec"
require "../../src/ui"

# Wave C3 on macOS, through the real AppKit renderer: the stepper is an
# AppKit `NSStepper` whose value rolls, it stays mounted (and keeps rolling)
# while the screen renders again after each step, a label with
# `UI::Effects::DigitRoll` carries the roll, and a checkbox-style toggle is
# the AppKit checkbox whose mark draws itself. The motion itself is checked
# in the Swift package's ValueMotionTests.
{% if flag?(:macos) %}
  module ValueMotionSpec
    alias Bridge = UI::AppKit::LibObjCBridge
    alias Leaves = ::LibSwiftKitAppKitLeaves

    def self.class_name_of(native : UI::NativeView) : String
      klass = Bridge.objc_send(native.handle.ptr!, Bridge.sel_registerName("class"))
      name = Bridge.objc_send(klass, Bridge.sel_registerName("description"))
      String.new(Bridge.objc_send(name, Bridge.sel_registerName("UTF8String")).as(UInt8*))
    end

    # The class names of the native view's direct subviews.
    def self.subview_class_names(native : UI::NativeView) : Array(String)
      list = Bridge.objc_send(native.handle.ptr!, Bridge.sel_registerName("subviews"))
      count = Bridge.objc_send(list, Bridge.sel_registerName("count")).address
      Array(String).new(count) do |index|
        subview = Bridge.objc_send_long(list, Bridge.sel_registerName("objectAtIndex:"), index.to_i64)
        klass = Bridge.objc_send(subview, Bridge.sel_registerName("class"))
        name = Bridge.objc_send(klass, Bridge.sel_registerName("description"))
        String.new(Bridge.objc_send(name, Bridge.sel_registerName("UTF8String")).as(UInt8*))
      end
    end

    def self.shown_text(native : UI::NativeView) : String?
      buffer = Bytes.new(64)
      length = Leaves.apsk_appkit_stepper_shown_text(native.handle.ptr!, buffer.to_unsafe, buffer.size)
      return nil if length < 0
      String.new(buffer[0, length])
    end

    def self.layer_of(native : UI::NativeView) : Void*
      Bridge.objc_send(native.handle.ptr!, Bridge.sel_registerName("layer"))
    end

    def self.token_of(native : UI::NativeView) : UInt64
      binding = native.control_binding
      raise "no control binding" unless binding
      binding.token
    end
  end

  describe "C3 value motion on AppKit" do
    it "renders a stepper as the AppKit stepper with its value" do
      stepper = UI::Stepper.new(0.0, 99.0, 9.0)
      stepper.label = "Guests"
      native = UI::AppKit::Renderer.new.render(stepper)
      ValueMotionSpec.class_name_of(native).should contain("APSKAppKitStepperView")
      ValueMotionSpec.shown_text(native).should eq("9")
    end

    it "keeps a stepper mounted while the screen renders each step, so its value rolls" do
      guests = 9.0
      list_of_steps = [] of Float64
      build = -> {
        root = UI::VStack.new
        root << UI::Stepper.new(0.0, 99.0, guests) { |value|
          guests = value
          list_of_steps << value
        }
        root.as(UI::View)
      }
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build.call)
      stepper = mounted.native_view.children[0]
      token = ValueMotionSpec.token_of(stepper)

      UI::CallbackRegistry.invoke_swiftkit(token, 10.0)
      summary = mounted.update(build.call)

      summary.mounted_view_count.should eq(0)
      mounted.native_view.children[0].should be(stepper)
      UI::CallbackRegistry.invoke_swiftkit(token, 11.0)
      list_of_steps.should eq([10.0, 11.0])
    end

    it "rolls a mounted stepper to a value the screen sets" do
      guests = 9.0
      build = -> {
        root = UI::VStack.new
        root << UI::Stepper.new(0.0, 99.0, guests) { |_value| }
        root.as(UI::View)
      }
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build.call)
      stepper = mounted.native_view.children[0]
      guests = 12.0
      summary = mounted.update(build.call)
      summary.patched_view_count.should eq(1)
      mounted.native_view.children[0].should be(stepper)
      ValueMotionSpec.shown_text(stepper).should eq("12")
    end

    it "keeps the SwiftUI facade for a stepper whose overrides AppKit cannot draw" do
      stepper = UI::Stepper.new(0.0, 9.0, 3.0)
      stepper.background = UI::Color.new(1.0, 0.0, 0.0, 1.0)
      native = UI::AppKit::Renderer.new.render(stepper)
      ValueMotionSpec.shown_text(native).should be_nil
    end

    it "attaches the digit roll to a label" do
      label = UI::Label.new("$45").with_effect(UI::Effects::DigitRoll.new)
      native = UI::AppKit::Renderer.new.render(label)
      layer = ValueMotionSpec.layer_of(native)
      UI::Effect::LibSwiftKitEffects.apsk_effect_is_attached(layer, "digit-roll").should eq(1)
    end

    it "renders a checkbox-style toggle as the checkbox whose mark draws itself" do
      toggle = UI::Toggle.new("Email me updates", true)
      toggle.style = UI::ToggleStyle::Checkbox
      native = UI::AppKit::Renderer.new.render(toggle)
      ValueMotionSpec.class_name_of(native).should contain("APSKAppKitToggleView")
      ValueMotionSpec.subview_class_names(native).should contain("AssetPipelineSwiftKit.APSKDrawnCheckbox")
    end
  end
{% end %}
