require "spec"
require "../../src/ui"

# `UI::Checkbox` and `UI::Slider` mount as plain AppKit controls on macOS
# (an NSButton checkbox in the toggle's view, an NSSlider), not SwiftUI
# hosting views; an override the AppKit control cannot draw keeps the
# facade. Behavior (clicks, steps, programmatic values, accessibility) is
# covered by the Swift package's AppKitCheckboxSliderTests.
{% if flag?(:macos) %}
  lib LibAppKitCheckboxSliderSpecRuntime
    fun object_getClassName(object : Void*) : UInt8*
    # objc_msgSend for a method returning a double (arm64 returns it in d0).
    fun objc_send_returning_double = objc_msgSend(object : Void*, selector : Void*) : Float64
  end

  module AppKitCheckboxSliderSpec
    alias Bridge = UI::AppKit::LibObjCBridge

    def self.class_name(native : UI::NativeView) : String
      String.new(LibAppKitCheckboxSliderSpecRuntime.object_getClassName(native.handle.ptr!))
    end

    def self.double_value(native : UI::NativeView) : Float64
      LibAppKitCheckboxSliderSpecRuntime.objc_send_returning_double(native.handle.ptr!, Bridge.sel_registerName("doubleValue"))
    end

    # Runs the main run loop briefly, so the main-queue blocks the Swift
    # setters dispatch run.
    def self.pump_main_run_loop : Nil
      run_loop = Bridge.objc_send(Bridge.objc_getClass("NSRunLoop"), Bridge.sel_registerName("mainRunLoop"))
      date = Bridge.objc_send_1d_ret_id(Bridge.objc_getClass("NSDate"), Bridge.sel_registerName("dateWithTimeIntervalSinceNow:"), 0.05)
      Bridge.objc_send_void_id(run_loop, Bridge.sel_registerName("runUntilDate:"), date)
    end
  end

  describe "UI::Checkbox on AppKit" do
    it "mounts the toggle's AppKit view with a checkbox, not a hosting view" do
      native = UI::AppKit::Renderer.new.render(UI::Checkbox.new("Option", true))
      AppKitCheckboxSliderSpec.class_name(native).should contain("APSKAppKitToggleView")
      native.handle.label.should eq("NSView[Checkbox]")
      native.handle.state_handle.should_not be_nil
    end

    it "keeps the SwiftUI facade for an override the AppKit checkbox cannot draw" do
      checkbox = UI::Checkbox.new("Option", false)
      checkbox.background = UI::Color.new(r: 1.0, g: 0.0, b: 0.0)
      native = UI::AppKit::Renderer.new.render(checkbox)
      AppKitCheckboxSliderSpec.class_name(native).should contain("HostingView")
      native.handle.state_handle.should be_nil
    end
  end

  describe "UI::Slider on AppKit" do
    it "mounts an NSSlider at its value, not a hosting view" do
      native = UI::AppKit::Renderer.new.render(UI::Slider.new(0.0, 1.0, 0.6))
      AppKitCheckboxSliderSpec.class_name(native).should contain("APSKAppKitSlider")
      native.handle.label.should eq("NSView[Slider]")
      AppKitCheckboxSliderSpec.double_value(native).should be_close(0.6, 1e-9)
    end

    it "moves the knob when Crystal sets the value" do
      slider = UI::Slider.new(0.0, 100.0, 20.0)
      native = UI::AppKit::Renderer.new.render(slider)
      slider.value = 75.0
      AppKitCheckboxSliderSpec.pump_main_run_loop
      AppKitCheckboxSliderSpec.double_value(native).should be_close(75.0, 1e-9)
    end

    it "keeps the SwiftUI facade and its state for an override the NSSlider cannot draw" do
      slider = UI::Slider.new(0.0, 1.0, 0.5)
      slider.padding = UI::EdgeInsets.new(top: 4.0, trailing: 4.0, bottom: 4.0, leading: 4.0)
      native = UI::AppKit::Renderer.new.render(slider)
      AppKitCheckboxSliderSpec.class_name(native).should contain("HostingView")
      # The facade storage answers apsk_slider_set_value too
      # (AppKitCheckboxSliderTests#testASliderWithAnOverrideItCannotDrawKeepsSwiftUI).
      slider.swiftkit_state_handle.should_not be_nil
    end
  end
{% end %}
