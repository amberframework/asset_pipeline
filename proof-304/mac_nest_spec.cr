require "spec"
require "../src/ui"
require "../spec/native_macos/support/objc_rect_message"

# Prints where a natural row inside another one stands on the Mac.
describe UI::AppKit::Renderer do
  it "measures a natural row inside another one" do
    bridge = UI::AppKit::LibObjCBridge
    {"Start route", "Go"}.each do |label|
      {true, false}.each do |natural|
        {354.0, 240.0}.each do |width|
          inner = UI::HStack.new(spacing: 4.0)
          inner.natural_widths = natural
          inner << UI::Button.new(label)
          inner << UI::Button.new("X")
          outer = UI::HStack.new(spacing: 12.0)
          outer.natural_widths = natural
          outer << inner
          outer << UI::Button.new("Save")
          native = UI::AppKit::Renderer.new.render(outer)
          bridge.objc_constrain_width(native.handle.ptr!, width)
          bridge.objc_send(native.handle.ptr!, bridge.sel_registerName("layoutSubtreeIfNeeded"))
          frames = (native.children + native.children[0].children).map do |view|
            frame = LibObjCRectMessage.send_rect(view.handle.ptr!, bridge.sel_registerName("frame"))
            "x #{frame.x.round(2)} w #{frame.width.round(2)} aligned #{bridge.ap_view_alignment_width(view.handle.ptr!).round(2)}"
          end
          puts "PROBE MAC #{label} natural #{natural} in #{width}: nested #{frames[0]} | Save #{frames[1]} | inner #{frames[2]} | X #{frames[3]}"
        end
      end
    end
  end
end
