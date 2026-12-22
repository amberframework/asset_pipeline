require "spec"
require "../../src/ui"

# `objc_get_frame`, `objc_layout_now` and `ap_view_become_first_responder`:
# the bridge helpers an app's specs and probes read resolved geometry with
# and move focus with, and the fixed hosting leaf sizing an app applies to a
# picker or an image whose two axes it pins. Nothing here opens a window.
{% if flag?(:macos) %}
  describe "UI::AppKit::LibObjCBridge geometry and focus helpers" do
    it "reads a view's frame once its layout has run" do
      box = UI::VStack.new
      box.minimum_width = 120.0
      box.maximum_width = 120.0
      box.minimum_height = 40.0
      column = UI::VStack.new(spacing: 0.0)
      column << box
      native = UI::AppKit::Renderer.new.full_remount(column)
      column_pointer = native.handle.ptr!

      UI::AppKit::LibObjCBridge.objc_layout_now(column_pointer)
      box_frame = UI::AppKit::LibObjCBridge.objc_get_frame(native.children.first.handle.ptr!)
      box_frame.width.should eq(120.0)
      box_frame.height.should be >= 40.0
    end

    it "reports no focus for a view that is in no window" do
      native = UI::AppKit::Renderer.new.full_remount(UI::TextField.new("Name"))
      UI::AppKit::LibObjCBridge.ap_view_become_first_responder(native.handle.ptr!).should be_false
    end
  end

  describe "LibSwiftKitBridge fixed hosting leaf sizing" do
    it "switches a picker with both axes fixed to intrinsic sizing and puts it back" do
      picker = UI::Picker.new(["Blue", "Brass"], 0)
      native = UI::AppKit::Renderer.new.full_remount(picker)
      host = native.handle.ptr!

      previous_options = LibSwiftKitBridge.apsk_apply_intrinsic_size_to_fixed_host(host, 180.0, 30.0)
      previous_options.should be >= 0_i64
      # Applying again reads back intrinsic sizing alone (bit 1).
      LibSwiftKitBridge.apsk_apply_intrinsic_size_to_fixed_host(host, 180.0, 30.0).should eq(2_i64)
      LibSwiftKitBridge.apsk_restore_fixed_host_sizing(host, previous_options).should be_true
      LibSwiftKitBridge.apsk_apply_intrinsic_size_to_fixed_host(host, 180.0, 30.0).should eq(previous_options)
    end

    it "leaves a view that is not a SwiftUI hosting leaf alone" do
      native = UI::AppKit::Renderer.new.full_remount(UI::VStack.new)
      LibSwiftKitBridge.apsk_apply_intrinsic_size_to_fixed_host(native.handle.ptr!, 180.0, 30.0).should eq(-1_i64)
      LibSwiftKitBridge.apsk_restore_fixed_host_sizing(native.handle.ptr!, 7_i64).should be_false
    end

    it "refuses a size that is not positive" do
      native = UI::AppKit::Renderer.new.full_remount(UI::Picker.new(["Blue"], 0))
      LibSwiftKitBridge.apsk_apply_intrinsic_size_to_fixed_host(native.handle.ptr!, 0.0, 30.0).should eq(-1_i64)
      LibSwiftKitBridge.apsk_restore_fixed_host_sizing(native.handle.ptr!, 8_i64).should be_false
    end
  end
{% end %}
