require "spec"
require "../../src/ui"
require "./support/objc_rect_message"

# The renderer draws a path control as a row of labels when it renders for a
# screenshot (HIG_SCREENSHOT_PATH). Nothing here opens a window.
{% if flag?(:macos) %}
  module PathControlCaptureSpec
    alias Bridge = UI::AppKit::LibObjCBridge

    def self.frame(native : UI::NativeView) : LibObjCRectMessage::Rect
      LibObjCRectMessage.send_rect(native.handle.ptr!, Bridge.sel_registerName("frame"))
    end

    def self.render_for_screenshot(names : Array(String), icon : String? = nil) : UI::NativeView
      previous = ENV["HIG_SCREENSHOT_PATH"]?
      ENV["HIG_SCREENSHOT_PATH"] = "path-control.png"
      control = UI::PathControl.new(names.map { |name| UI::PathControl::Component.new(name: name, icon: icon) })
      native = UI::AppKit::Renderer.new.render(control)
      pointer = native.handle.ptr!
      Bridge.objc_constrain_width(pointer, 400.0)
      Bridge.objc_send(pointer, Bridge.sel_registerName("layoutSubtreeIfNeeded"))
      native
    ensure
      ENV["HIG_SCREENSHOT_PATH"] = previous
    end
  end

  describe UI::PathControl, "in a screenshot" do
    it "lays its segments out side by side on one line" do
      native = PathControlCaptureSpec.render_for_screenshot(["Home", "Documents", "Demo"])
      frames = native.children.map { |segment| PathControlCaptureSpec.frame(segment) }
      frames.size.should eq(5) # three names and the two chevrons between them
      middles = frames.map { |frame| frame.y + frame.height / 2 }
      middles.each { |middle| middle.should be_close(middles.first, 1.0) }
      frames.each_cons_pair { |left, right| right.x.should be >= left.x + left.width }
      frames.each { |frame| frame.height.should be < 24.0 }
    end

    it "sets a segment's icon and name side by side on one line" do
      segment = PathControlCaptureSpec.render_for_screenshot(["Projects"], icon: "folder").children.first
      icon, name = segment.children.map { |part| PathControlCaptureSpec.frame(part) }
      icon.width.should be > 0.0
      name.x.should be >= icon.x + icon.width
      (name.y + name.height / 2).should be_close(icon.y + icon.height / 2, 1.5)
    end

    it "draws nothing for an empty path" do
      PathControlCaptureSpec.render_for_screenshot([] of String).children.should be_empty
    end

    it "lays one segment out on one line" do
      native = PathControlCaptureSpec.render_for_screenshot(["Home"])
      native.children.size.should eq(1)
      PathControlCaptureSpec.frame(native.children.first).height.should be_close(16.0, 4.0)
    end
  end
{% end %}
