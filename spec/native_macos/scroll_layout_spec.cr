require "spec"
require "../../src/ui"
require "../../src/ui/validation_scenes/scroll_layout_scene"
require "./support/objc_rect_message"

# Wave C7 on AppKit (BUILD_PLAN "Scroll and grid layout"), rendered from the
# catalog's own scene (UI::ValidationScenes::ScrollLayoutScene): masonry
# frames follow UI::MasonryPlacement (row 03); a snap scroller settles on
# the padded child edge when a live scroll ends, and a proximity one stays
# put when far from every point (rows 39 and 69); the collapsing header's
# height and title scale follow UI::CollapsingHeader (row 25); and the
# ScrollLayout/ Swift folder holds no per-frame callback. The Swift rules
# themselves are covered by the package's ScrollLayoutRulesTests.
{% if flag?(:macos) %}
  module ScrollLayoutSpec
    alias Bridge = UI::AppKit::LibObjCBridge
    alias ScrollLayout = LibSwiftKitScrollLayout
    alias ScrollLayoutAppKit = LibSwiftKitScrollLayoutAppKit

    SCROLL_LAYOUT_DIRECTORY = File.expand_path("../../swift/AssetPipelineSwiftKit/Sources/AssetPipelineSwiftKit/ScrollLayout", __DIR__)

    def self.sel(name : String) : Void*
      Bridge.sel_registerName(name)
    end

    def self.render(view : UI::View) : UI::NativeView
      native = UI::AppKit::Renderer.new.render(view)
      Bridge.objc_send(native.handle.ptr!, sel("layoutSubtreeIfNeeded"))
      native
    end

    def self.flipped?(view : Void*) : Bool
      Bridge.objc_send(view, sel("isFlipped")).address & 0xff != 0
    end

    # *view*'s frame in *ancestor*, as its leading x, its top measured down
    # from the ancestor's top edge, its width and its height.
    def self.frame_in(view : Void*, ancestor : Void*) : {Float64, Float64, Float64, Float64}
      own = LibObjCRectMessage.send_rect(view, sel("frame"))
      leading = 0.0
      top = 0.0
      current = view
      while current != ancestor
        parent = Bridge.objc_send(current, sel("superview"))
        raise "the view is not inside the ancestor" if parent.null?
        frame = LibObjCRectMessage.send_rect(current, sel("frame"))
        parent_bounds = LibObjCRectMessage.send_rect(parent, sel("bounds"))
        top_in_parent = flipped?(parent) ? frame.y - parent_bounds.y : parent_bounds.height - (frame.y - parent_bounds.y) - frame.height
        leading += frame.x - parent_bounds.x
        top += top_in_parent
        current = parent
      end
      {leading, top, own.width, own.height}
    end

    def self.header_state(native : UI::NativeView) : Array(Float64)
      state = Array(Float64).new(4, 0.0)
      ScrollLayout.apsk_collapsing_header_state(native.handle.ptr!, state.to_unsafe).should eq(1)
      state
    end
  end

  describe "the scroll and grid layout wave on AppKit" do
    it "packs masonry cards into the column UI::MasonryPlacement picks, each under the last" do
      scene = UI::ValidationScenes::ScrollLayoutScene.new
      grid = scene.masonry.as(UI::Grid)
      native = ScrollLayoutSpec.render(grid)
      grid_view = native.handle.ptr!
      ScrollLayoutSpec::Bridge.objc_send(grid_view, ScrollLayoutSpec.sel("layoutSubtreeIfNeeded"))
      native.children.size.should eq(9)
      list_of_frames = native.children.map do |card|
        window_frame = LibObjCRectMessage.send_rect(card.handle.ptr!, ScrollLayoutSpec.sel("frame"))
        {window_frame, card.handle.ptr!}
      end
      list_of_heights = list_of_frames.map { |(frame, _)| frame.height }
      list_of_heights.should eq(UI::ValidationScenes::ScrollLayoutScene::LIST_OF_CARD_HEIGHTS)
      list_of_columns = UI::MasonryPlacement.list_of_columns(list_of_heights, column_count: 3, spacing: 12.0)
      column_width = (420.0 - 2 * 12.0) / 3.0
      list_of_column_bottoms = [0.0, 0.0, 0.0]
      # Measured from the grid content's own top-left corner (card 1's),
      # so a hosting view with no window to size it still compares.
      list_of_placed = list_of_frames.map { |(_, card_view)| ScrollLayoutSpec.frame_in(card_view, grid_view) }
      origin_leading = list_of_placed.min_of(&.[0])
      origin_top = list_of_placed.min_of(&.[1])
      list_of_placed.each_with_index do |(placed_leading, placed_top, width, _height), index|
        leading = placed_leading - origin_leading
        top = placed_top - origin_top
        column = list_of_columns[index]
        expected_top = list_of_column_bottoms[column] > 0.0 ? list_of_column_bottoms[column] + 12.0 : 0.0
        fail "card #{index + 1} is at x #{leading}, expected column #{column}" unless (leading - column * (column_width + 12.0)).abs < 1.0
        fail "card #{index + 1} top is #{top}, expected #{expected_top}" unless (top - expected_top).abs < 1.0
        width.should be_close(column_width, 1.0)
        list_of_column_bottoms[column] = expected_top + list_of_heights[index]
      end
    end

    it "settles a mandatory carousel on the child edge moved in by the scroll padding" do
      scroller = UI::ValidationScenes::ScrollLayoutScene.new.scroll_padding.as(UI::ScrollView)
      native = ScrollLayoutSpec.render(scroller)
      rule = scroller.snap_target(400.0)
      expected = rule.target_offset(200.0, (0..4).map { |index| {index * 380.0, 380.0} }, 1900.0)
      expected.should eq(370.0)
      ScrollLayoutSpec::ScrollLayoutAppKit.apsk_scroll_view_live_scroll_to(native.handle.ptr!, 200.0, 1).should eq(1)
      ScrollLayoutSpec::ScrollLayout.apsk_scroll_view_offset(native.handle.ptr!, 1).should be_close(expected, 0.5)
    end

    it "settles a mandatory vertical scroller on a page, placeholder rows included" do
      pair = ScrollLayoutSpec.render(UI::ValidationScenes::ScrollLayoutScene.new.scroll_snap)
      mandatory = pair.children[0].children[1]
      ScrollLayoutSpec::ScrollLayoutAppKit.apsk_scroll_view_live_scroll_to(mandatory.handle.ptr!, 130.0, 0)
      ScrollLayoutSpec::ScrollLayout.apsk_scroll_view_offset(mandatory.handle.ptr!, 0).should be_close(240.0, 0.5)
    end

    it "leaves a proximity scroller where it stopped when every point is far" do
      pair = ScrollLayoutSpec.render(UI::ValidationScenes::ScrollLayoutScene.new.scroll_snap)
      proximity = pair.children[1].children[1]
      ScrollLayoutSpec::ScrollLayoutAppKit.apsk_scroll_view_live_scroll_to(proximity.handle.ptr!, 120.0, 0)
      ScrollLayoutSpec::ScrollLayout.apsk_scroll_view_offset(proximity.handle.ptr!, 0).should be_close(120.0, 0.5)
      ScrollLayoutSpec::ScrollLayoutAppKit.apsk_scroll_view_live_scroll_to(proximity.handle.ptr!, 200.0, 0)
      ScrollLayoutSpec::ScrollLayout.apsk_scroll_view_offset(proximity.handle.ptr!, 0).should be_close(240.0, 0.5)
    end

    it "sets the header's height and title scale from UI::CollapsingHeader at offsets 0, 50 and 100" do
      scroller = UI::ValidationScenes::ScrollLayoutScene.new.collapsing_header.as(UI::ScrollView)
      header = scroller.collapsing_header || raise "the scene's scroller has no collapsing header"
      native = ScrollLayoutSpec.render(scroller)
      {0.0, 50.0, 100.0}.each do |offset|
        ScrollLayoutSpec::ScrollLayoutAppKit.apsk_scroll_view_scroll_to(native.handle.ptr!, offset, 0)
        progress, height, title_scale, tint = ScrollLayoutSpec.header_state(native)
        progress.should be_close(header.progress_at(offset), 0.0001)
        height.should be_close(header.height_at(header.progress_at(offset)), 0.0001)
        title_scale.should be_close(header.title_size_at(header.progress_at(offset)) / header.expanded_title_size, 0.0001)
        tint.should be_close(header.progress_at(offset), 0.0001)
      end
    end

    it "keeps per-frame callbacks out of the ScrollLayout/ Swift folder" do
      check = UI::Effect::StructuralCheck.new(ScrollLayoutSpec::SCROLL_LAYOUT_DIRECTORY)
      list_of_files = Dir.glob(File.join(check.swift_directory, "*.swift")).map { |path| File.basename(path) }
      list_of_files.should contain("APSKMasonryLayout.swift")
      list_of_files.should contain("APSKScrollSnapHelper.swift")
      check.list_of_findings.map(&.to_s).should eq([] of String)
    end
  end
{% end %}
