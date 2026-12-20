require "spec"
require "../../src/ui"

{% if flag?(:macos) %}
  private alias RevealBridge = UI::AppKit::LibObjCBridge

  private def reveal_animation(view : UI::NativeView) : Void*
    layer = RevealBridge.objc_send(view.handle.ptr!, RevealBridge.sel_registerName("layer"))
    key = RevealBridge.nsstring_from_cstr("apsk.reveal")
    RevealBridge.objc_send_id(layer, RevealBridge.sel_registerName("animationForKey:"), key)
  end

  describe UI::MountedScreen do
    describe "#update" do
      it "reveals rows when their placeholders become content" do
        screen = UI::MountedScreen.new(UI::AppKit::Renderer.new, UI::Skeleton.text_block(line_count: 2))
        screen.native_view.children.each { |child| reveal_animation(child).null?.should be_true }
        content = UI::VStack.new(spacing: 9.0, alignment: UI::Alignment::Leading)
        content << UI::Label.new("Job")
        content << UI::Label.new("Crew")
        screen.update(content)
        screen.native_view.children.size.should eq(2)
        screen.native_view.children.each { |child| reveal_animation(child).null?.should be_false }
      end

      context "at the boundary" do
        it "fades the first replacement without a delay" do
          screen = UI::MountedScreen.new(UI::AppKit::Renderer.new, UI::Skeleton.new)
          screen.update(UI::Label.new("Job"))
          reveal_animation(screen.native_view).null?.should be_false
        end
      end

      context "just past the boundary" do
        it "does not reveal another placeholder or a normal replacement" do
          screen = UI::MountedScreen.new(UI::AppKit::Renderer.new, UI::Skeleton.new)
          screen.update(UI::Skeleton.new(width: 40.0))
          reveal_animation(screen.native_view).null?.should be_true
          screen.update(UI::Label.new("Job"))
          screen.update(UI::Button.new("Book"))
          reveal_animation(screen.native_view).null?.should be_true
        end
      end
    end
  end
{% end %}
