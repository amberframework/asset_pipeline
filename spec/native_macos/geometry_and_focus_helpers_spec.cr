require "spec"
require "../../src/ui"

# `objc_get_frame`, `objc_layout_now` and `ap_view_become_first_responder`:
# the bridge helpers an app's specs and probes read resolved geometry with
# and move focus with. Nothing here opens a window.
{% if flag?(:macos) %}
  describe "UI::AppKit::LibObjCBridge geometry and focus helpers" do
    it "reads a view's frame once its layout has run" do
      box = UI::VStack.new
      box.minimum_width = 120.0
      box.maximum_width = 120.0
      box.minimum_height = 40.0
      column = UI::VStack.new(spacing: 0.0)
      column << box
      native = UI::AppKit::Renderer.new.render(column)
      column_pointer = native.handle.ptr!

      UI::AppKit::LibObjCBridge.objc_layout_now(column_pointer)
      box_frame = UI::AppKit::LibObjCBridge.objc_get_frame(native.children.first.handle.ptr!)
      box_frame.width.should eq(120.0)
      box_frame.height.should be >= 40.0
    end

    it "reports no focus for a view that is in no window" do
      native = UI::AppKit::Renderer.new.render(UI::TextField.new("Name"))
      UI::AppKit::LibObjCBridge.ap_view_become_first_responder(native.handle.ptr!).should be_false
    end
  end
{% end %}
