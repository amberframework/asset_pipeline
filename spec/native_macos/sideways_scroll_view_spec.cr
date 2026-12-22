require "spec"
require "../../src/ui"
require "./support/objc_rect_message"

# A ScrollView that scrolls only sideways (scroll_horizontal, not
# scroll_vertical) on AppKit: its content keeps its own width, and is at
# least the viewport's height, so taller content keeps its height too. The
# marquee strip and UI::ColumnView rely on it; a vertical ScrollView still
# fills the viewport's width.
{% if flag?(:macos) %}
  module SidewaysScrollSpec
    record Sizes, viewport_width : Float64, viewport_height : Float64, content_width : Float64, content_height : Float64

    def self.sizes(view : UI::View) : Sizes
      native = UI::AppKit::Renderer.new.full_remount(view)
      sel = ->(name : String) { UI::AppKit::LibObjCBridge.sel_registerName(name) }
      scroll_view = native.handle.ptr!
      UI::AppKit::LibObjCBridge.objc_send(scroll_view, sel.call("layoutSubtreeIfNeeded"))
      document = UI::AppKit::LibObjCBridge.objc_send(scroll_view, sel.call("documentView"))
      raise "the scroll view has no document view" if document.null?
      content = LibObjCRectMessage.send_rect(document, sel.call("frame"))
      viewport = LibObjCRectMessage.send_rect(scroll_view, sel.call("bounds"))
      Sizes.new(viewport.width, viewport.height, content.width, content.height)
    end
  end

  describe "a sideways-only ScrollView on AppKit" do
    it "keeps a column view's columns at their own width, wider than the viewport" do
      leaf = UI::ColumnView::Item.new("Leaf")
      middle = UI::ColumnView::Item.new("Middle", children: [leaf])
      root = UI::ColumnView::Item.new("Root", children: [middle])
      column_view = UI::ColumnView.new([root])
      column_view.selected_indexes = [0, 0]
      column_view.viewport_width = 300.0
      sizes = SidewaysScrollSpec.sizes(column_view.fallback_view)
      sizes.viewport_width.should eq(300.0)
      fail "3 columns measure #{sizes.content_width} pt" unless sizes.content_width > 600.0
    end

    it "keeps a column taller than the viewport at its own height" do
      column_view = UI::ColumnView.new((1..40).map { |index| UI::ColumnView::Item.new("Row #{index}") })
      column_view.viewport_width = 300.0
      sizes = SidewaysScrollSpec.sizes(column_view.fallback_view)
      fail "40 rows measure #{sizes.content_height} pt in a #{sizes.viewport_height} pt viewport" unless sizes.content_height > sizes.viewport_height
    end

    it "leaves a vertical ScrollView filling the viewport's width and growing tall" do
      stack = UI::VStack.new(spacing: 4.0)
      40.times { |index| stack << UI::Label.new("Line #{index}").as(UI::View) }
      scroll_view = UI::ScrollView.new(stack.as(UI::View))
      scroll_view.frame_width = 200.0
      scroll_view.frame_height = 100.0
      sizes = SidewaysScrollSpec.sizes(scroll_view)
      sizes.content_width.should eq(sizes.viewport_width)
      fail "the content is #{sizes.content_height} pt tall" unless sizes.content_height > 100.0
    end
  end
{% end %}
