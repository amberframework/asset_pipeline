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
        native = UI::AppKit::Renderer.new.render(stack).children.first
        ratio = LayoutUtilitiesNativeSpec.aspect_ratio_of(native)
        fail "#{view.class} has ratio #{ratio}" unless (ratio - 16.0 / 9.0).abs < 0.0001
      end
    end

    it "marks each visit shape's native view to pass hits through" do
      LayoutUtilitiesNativeSpec.list_of_visit_shapes.each do |view|
        view.pass_hits_through
        native = UI::AppKit::Renderer.new.render(view)
        fail "#{view.class} is not marked" unless LayoutUtilitiesNativeSpec.passes_hits_through?(native)
      end
    end

    it "leaves a view with no layout utilities unmarked and unconstrained" do
      native = UI::AppKit::Renderer.new.render(UI::Label.new("Plain"))
      LayoutUtilitiesNativeSpec.passes_hits_through?(native).should be_false
      LayoutUtilitiesNativeSpec.aspect_ratio_of(native).should eq(0.0)
    end

    it "renders a ZStack as the overlay stack, with only its decorative child marked" do
      stack = UI::ZStack.new
      stack << UI::Button.new("Buy")
      stack << UI::Label.new("Special offer").pass_hits_through
      native = UI::AppKit::Renderer.new.render(stack)
      LayoutUtilitiesNativeSpec.class_name_of(native).should eq("APSKOverlayStackView")
      LayoutUtilitiesNativeSpec.passes_hits_through?(native.children[0]).should be_false
      LayoutUtilitiesNativeSpec.passes_hits_through?(native.children[1]).should be_true
    end

    it "sends a label's text with its whitespace rule applied, on render and on change" do
      label = UI::Label.new("a   b")
      label.whitespace = UI::Whitespace::Collapse
      label.displayed_text.should eq("a b")
      UI::AppKit::Renderer.new.render(label)
      label.swiftkit_state_handle.should_not be_nil
      label.text = "c    d"
      label.displayed_text.should eq("c d")
    end
  end
{% end %}
