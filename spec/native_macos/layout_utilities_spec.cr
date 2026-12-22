require "spec"
require "../../src/ui"

# The layout utilities of BUILD_PLAN wave C2 through the real AppKit renderer:
# an aspect ratio and pass-through hit testing reach the native view of every
# visit shape, a ZStack is the overlay stack that honors pass-through, and a
# label's whitespace rule reaches the native text.
{% if flag?(:macos) %}
  lib LibObjCClassName
    fun object_getClassName(object : Void*) : UInt8*
  end

  lib LibLayoutSpecObjC
    struct Frame
      x : Float64
      y : Float64
      width : Float64
      height : Float64
    end

    fun sel_registerName(name : UInt8*) : Void*
    fun dlsym(handle : Void*, name : UInt8*) : Void*
    fun apsk_label_text(state : Void*) : UInt8*
    fun free(pointer : Void*)
  end

  module LayoutUtilitiesNativeSpec
    alias Bridge = UI::AppKit::LibObjCBridge
    alias Layout = UI::Layout::LibSwiftKitLayout

    def self.class_name_of(native : UI::NativeView) : String
      String.new(LibObjCClassName.object_getClassName(native.handle.ptr!))
    end

    def self.aspect_ratio_of(native : UI::NativeView) : Float64
      Layout.apsk_layout_aspect_ratio(native.handle.ptr!)
    end

    def self.passes_hits_through?(native : UI::NativeView) : Bool
      Layout.apsk_layout_passes_hits_through(native.handle.ptr!) == 1
    end

    # `objc_msgSend` through its address (the frame-shaped `frame` and
    # `setFrame:`, and `layoutSubtreeIfNeeded`): spec/native_macos/support/
    # objc_rect_message.cr holds the one `fun` binding of the symbol.
    OBJC_MSG_SEND = LibLayoutSpecObjC.dlsym(Pointer(Void).new(-2_i64.to_u64!), "objc_msgSend")

    def self.frame_of(native : UI::NativeView) : LibLayoutSpecObjC::Frame
      Proc(Void*, Void*, LibLayoutSpecObjC::Frame).new(OBJC_MSG_SEND, Pointer(Void).null)
        .call(native.handle.ptr!, LibLayoutSpecObjC.sel_registerName("frame"))
    end

    # Gives *root* an 800 x 600 frame and runs Auto Layout over it.
    def self.lay_out(root : UI::NativeView) : Nil
      root_pointer = root.handle.ptr!
      Proc(Void*, Void*, LibLayoutSpecObjC::Frame, Nil).new(OBJC_MSG_SEND, Pointer(Void).null)
        .call(root_pointer, LibLayoutSpecObjC.sel_registerName("setFrame:"),
          LibLayoutSpecObjC::Frame.new(x: 0.0, y: 0.0, width: 800.0, height: 600.0))
      Proc(Void*, Void*, Void*).new(OBJC_MSG_SEND, Pointer(Void).null)
        .call(root_pointer, LibLayoutSpecObjC.sel_registerName("layoutSubtreeIfNeeded"))
    end

    # A ZStack pinned at *width* x *height*, inside a leading VStack, laid
    # out; returns the stack's native view.
    def self.laid_out_zstack(stack : UI::ZStack, width : Float64, height : Float64) : UI::NativeView
      stack.minimum_width = width
      stack.maximum_width = width
      stack.minimum_height = height
      stack.maximum_height = height
      root = UI::VStack.new(alignment: UI::Alignment::Leading)
      root << stack
      native_root = UI::AppKit::Renderer.new.full_remount(root)
      lay_out(native_root)
      native_root.children.first
    end

    # The text the label's SwiftUI state holds, as the label draws it.
    def self.drawn_text_of(label : UI::Label) : String
      state = label.swiftkit_state_handle || raise ArgumentError.new("label was not rendered")
      text_pointer = LibLayoutSpecObjC.apsk_label_text(state)
      String.new(text_pointer).tap { LibLayoutSpecObjC.free(text_pointer.as(Void*)) }
    end

    # One view of each visit shape: a SwiftUI-hosted leaf, a plain AppKit
    # container, a control, and views that render through a fallback view.
    def self.list_of_visit_shapes : Array(UI::View)
      [
        UI::Label.new("Inbox"),
        UI::Button.new("Save"),
        UI::Image.new("photo"),
        UI::AsyncImage.new,
        UI::VStack.new,
        UI::ZStack.new,
        UI::Card.new(UI::Label.new("Body")),
        UI::Gauge.new(value: 40.0),
        UI::Panel.new("Inspector", UI::Label.new("Body")),
      ] of UI::View
    end
  end

  describe "UI layout utilities on AppKit" do
    it "places one aspect-ratio constraint on each visit shape's native view" do
      LayoutUtilitiesNativeSpec.list_of_visit_shapes.each do |view|
        view.aspect_ratio(16, 9)
        stack = UI::VStack.new
        stack << view
        native = UI::AppKit::Renderer.new.full_remount(stack).children.first
        ratio = LayoutUtilitiesNativeSpec.aspect_ratio_of(native)
        fail "#{view.class} has ratio #{ratio}" unless (ratio - 16.0 / 9.0).abs < 0.0001
      end
    end

    it "marks each visit shape's native view to pass hits through" do
      LayoutUtilitiesNativeSpec.list_of_visit_shapes.each do |view|
        view.pass_hits_through
        native = UI::AppKit::Renderer.new.full_remount(view)
        fail "#{view.class} is not marked" unless LayoutUtilitiesNativeSpec.passes_hits_through?(native)
      end
    end

    it "leaves a view with no layout utilities unmarked and unconstrained" do
      native = UI::AppKit::Renderer.new.full_remount(UI::Label.new("Plain"))
      LayoutUtilitiesNativeSpec.passes_hits_through?(native).should be_false
      LayoutUtilitiesNativeSpec.aspect_ratio_of(native).should eq(0.0)
    end

    it "renders a ZStack as the overlay stack, with only its decorative child marked" do
      stack = UI::ZStack.new
      stack << UI::Button.new("Buy")
      stack << UI::Label.new("Special offer").pass_hits_through
      native = UI::AppKit::Renderer.new.full_remount(stack)
      LayoutUtilitiesNativeSpec.class_name_of(native).should eq("APSKOverlayStackView")
      LayoutUtilitiesNativeSpec.passes_hits_through?(native.children[0]).should be_false
      LayoutUtilitiesNativeSpec.passes_hits_through?(native.children[1]).should be_true
    end

    it "sends a label's text with its whitespace rule applied, on render and on change" do
      label = UI::Label.new("a   b")
      label.whitespace = UI::Whitespace::Collapse
      UI::AppKit::Renderer.new.full_remount(label)
      LayoutUtilitiesNativeSpec.drawn_text_of(label).should eq("a b")
      label.text = "c    d"
      LayoutUtilitiesNativeSpec.drawn_text_of(label).should eq("c d")
    end

    it "keeps a Fill ZStack's pinned size around a hosted button and stretches its backdrop" do
      stack = UI::ZStack.new(UI::Alignment::Fill)
      stack << UI::Button.new("Buy now")
      stack << UI::VStack.new.pass_hits_through
      native = LayoutUtilitiesNativeSpec.laid_out_zstack(stack, 160.0, 36.0)
      frame = LayoutUtilitiesNativeSpec.frame_of(native)
      {frame.width, frame.height}.should eq({160.0, 36.0})
      backdrop = LayoutUtilitiesNativeSpec.frame_of(native.children[1])
      {backdrop.width, backdrop.height}.should eq({160.0, 36.0})
    end

    it "fills a centered ZStack with a VStack backdrop and centers its label at natural size" do
      backdrop = UI::VStack.new
      backdrop.background = UI::Color.new(r: 0.2, g: 0.4, b: 0.9, a: 0.3)
      backdrop << UI::Label.new("Backdrop")
      stack = UI::ZStack.new
      stack << backdrop
      stack << UI::VStack.new
      stack << UI::Label.new("Centered")
      native = LayoutUtilitiesNativeSpec.laid_out_zstack(stack, 300.0, 120.0)
      filled = LayoutUtilitiesNativeSpec.frame_of(native.children[0])
      {filled.width, filled.height}.should eq({300.0, 120.0})
      empty = LayoutUtilitiesNativeSpec.frame_of(native.children[1])
      {empty.width, empty.height}.should eq({300.0, 120.0})
      label = LayoutUtilitiesNativeSpec.frame_of(native.children[2])
      label.width.should be < 300.0
      (label.x + label.width / 2).should be_close(150.0, 1.0)
      (label.y + label.height / 2).should be_close(60.0, 1.0)
    end
  end
{% end %}
