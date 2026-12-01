require "../../spec_helper"
require "../../../../src/ui"

# Wave C7's layout math: the snap target (rows 39 and 69), the collapsing
# header's progress (row 25), masonry placement (row 03) and the CSS
# round()/mod() mirrors (row 54). Native renderers call these, so the web
# and native numbers agree.
describe UI::ScrollSnapTarget do
  edges = [{0.0, 400.0}, {400.0, 400.0}, {800.0, 400.0}]

  describe "#target_offset" do
    it "rests where the scroll stopped when snapping is off" do
      rule = UI::ScrollSnapTarget.new(UI::ScrollSnap::None, UI::ScrollSnapAlign::Start, 400.0)
      rule.target_offset(130.0, edges, 1200.0).should eq(130.0)
    end

    it "always moves to the nearest child under mandatory" do
      rule = UI::ScrollSnapTarget.new(UI::ScrollSnap::Mandatory, UI::ScrollSnapAlign::Start, 400.0)
      rule.target_offset(190.0, edges, 1200.0).should eq(0.0)
      rule.target_offset(210.0, edges, 1200.0).should eq(400.0)
    end

    it "moves only when near a point under proximity" do
      rule = UI::ScrollSnapTarget.new(UI::ScrollSnap::Proximity, UI::ScrollSnapAlign::Start, 400.0)
      rule.target_offset(100.0, edges, 1200.0).should eq(0.0)
      rule.target_offset(190.0, edges, 1200.0).should eq(190.0)
    end

    it "stops a start-aligned child short of the edge by the scroll padding" do
      rule = UI::ScrollSnapTarget.new(UI::ScrollSnap::Mandatory, UI::ScrollSnapAlign::Start, 400.0, leading_padding: 10.0)
      rule.target_offset(380.0, edges, 1200.0).should eq(390.0)
    end

    it "centers a child inside the padded viewport" do
      rule = UI::ScrollSnapTarget.new(UI::ScrollSnap::Mandatory, UI::ScrollSnapAlign::Center, 400.0)
      rule.list_of_snap_offsets([{0.0, 200.0}, {200.0, 200.0}, {400.0, 200.0}], 600.0).should eq([0.0, 100.0, 200.0])
    end

    it "end-aligns a child against the trailing edge" do
      rule = UI::ScrollSnapTarget.new(UI::ScrollSnap::Mandatory, UI::ScrollSnapAlign::End, 400.0)
      rule.list_of_snap_offsets(edges, 1200.0).should eq([0.0, 400.0, 800.0])
    end

    it "clamps offsets to the scrollable range" do
      rule = UI::ScrollSnapTarget.new(UI::ScrollSnap::Mandatory, UI::ScrollSnapAlign::Start, 400.0, leading_padding: 10.0)
      rule.list_of_snap_offsets(edges, 1000.0).should eq([0.0, 390.0, 600.0])
    end
  end

  it "takes the sideways padding for a sideways scroll view" do
    scroller = UI::ScrollView.new
    scroller.scroll_horizontal = true
    scroller.scroll_vertical = false
    scroller.scroll_padding = UI::EdgeInsets.new(top: 4.0, leading: 10.0, trailing: 6.0)
    rule = scroller.snap_target(400.0)
    rule.leading_padding.should eq(10.0)
    rule.trailing_padding.should eq(6.0)
  end
end

describe UI::CollapsingHeader do
  header = UI::CollapsingHeader.new("Inbox")

  it "collapses linearly over its collapse distance and clamps past it" do
    header.progress_at(-20.0).should eq(0.0)
    header.progress_at(44.0).should eq(0.5)
    header.collapse_distance.should eq(88.0)
    header.progress_at(400.0).should eq(1.0)
  end

  it "interpolates height and title size from the progress" do
    header.height_at(0.0).should eq(152.0)
    header.height_at(0.5).should eq(108.0)
    header.height_at(1.0).should eq(64.0)
    header.title_size_at(0.5).should eq(27.0)
  end

  it "rejects a title size of 0" do
    expect_raises(ArgumentError) { UI::CollapsingHeader.new("Inbox", collapsed_title_size: 0.0) }
  end

  it "rejects a compact height that is not smaller than the expanded one" do
    expect_raises(ArgumentError) { UI::CollapsingHeader.new("Inbox", expanded_height: 64.0, collapsed_height: 64.0) }
  end
end

describe UI::MasonryPlacement do
  it "puts each cell in the shortest column, leading column on ties" do
    UI::MasonryPlacement.list_of_columns([100.0, 40.0, 60.0, 30.0], column_count: 2, spacing: 8.0).should eq([0, 1, 1, 0])
  end

  it "fills every column once before stacking when cells are equal" do
    UI::MasonryPlacement.list_of_columns([10.0, 10.0, 10.0, 10.0], column_count: 3).should eq([0, 1, 2, 0])
  end

  it "rejects zero columns" do
    expect_raises(ArgumentError) { UI::MasonryPlacement.list_of_columns([1.0], column_count: 0) }
  end
end

describe UI::LayoutMath do
  it "rounds to the nearest step, halfway up, as CSS round() does" do
    UI::LayoutMath.round_to_step(17.3, 2.0).should eq(18.0)
    UI::LayoutMath.round_to_step(17.0, 2.0).should eq(18.0)
    UI::LayoutMath.round_to_step(16.9, 2.0).should eq(16.0)
    UI::LayoutMath.round_to_step(-1.0, 2.0).should eq(0.0)
  end

  it "cycles indexes with the sign of the count, as CSS mod() does" do
    UI::LayoutMath.cycle_index(7, 6).should eq(1)
    UI::LayoutMath.cycle_index(-1, 6).should eq(5)
    UI::LayoutMath.cycle_hue_degrees(8, 6).should eq(120.0)
  end

  it "converts hsl() to sRGB as CSS does" do
    UI::LayoutMath.hsl_color(0.0, 1.0, 0.5).should eq(UI::Color.new(r: 1.0, g: 0.0, b: 0.0))
    UI::LayoutMath.hsl_color(120.0, 1.0, 0.5).should eq(UI::Color.new(r: 0.0, g: 1.0, b: 0.0))
    color = UI::LayoutMath.hsl_color(240.0, 0.7, 0.5)
    {color.r.round(3), color.g.round(3), color.b.round(3)}.should eq({0.15, 0.15, 0.85})
  end

  it "computes fluid spacing in points as the web does" do
    scale = UI::DesignTokens::Tokens.default.fluid_spacing
    scale.lg.to_css(scale.snap_rem).should eq("round(calc(1rem + 3vw), 0.125rem)")
    scale.lg.points(1000.0, scale.snap_rem).should eq(46.0)
    scale.lg.points(390.0, scale.snap_rem).should eq(28.0)
  end
end
