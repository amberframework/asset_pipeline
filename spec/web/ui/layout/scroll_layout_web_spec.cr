require "../../spec_helper"
require "../../../../src/ui"
require "../../../../src/ui/validation_scenes/scroll_layout_catalog_page"

# Wave C7 on the web: what the renderer writes for scroll snap, scroll
# padding, the collapsing header and masonry packing, the rules the token
# sheet carries for them, and the committed catalog pages.
private def render(view : UI::View) : String
  UI::Web::Renderer.new.render(view)
end

private def snap_scroller(snap : UI::ScrollSnap) : UI::ScrollView
  pages = UI::VStack.new
  pages << UI::Label.new("One").as(UI::View)
  scroller = UI::ScrollView.new(pages)
  scroller.snap = snap
  scroller
end

describe "UI::ScrollView on the web" do
  it "writes no snap or padding by default" do
    html = render(UI::ScrollView.new(UI::VStack.new))
    html.should_not contain("scroll-snap-type")
    html.should_not contain("scroll-padding")
    html.should_not contain("data-ap-snap-align")
  end

  it "snaps on the vertical axis, mandatory or proximity" do
    render(snap_scroller(UI::ScrollSnap::Mandatory)).should contain("scroll-snap-type: y mandatory")
    render(snap_scroller(UI::ScrollSnap::Proximity)).should contain("scroll-snap-type: y proximity")
  end

  it "snaps sideways for a sideways scroll view, with its alignment" do
    scroller = snap_scroller(UI::ScrollSnap::Mandatory)
    scroller.scroll_horizontal = true
    scroller.scroll_vertical = false
    scroller.snap_align = UI::ScrollSnapAlign::Center
    html = render(scroller)
    html.should contain("scroll-snap-type: x mandatory")
    html.should contain(%(data-ap-snap-align="center"))
  end

  it "writes the scroll padding with logical inline sides" do
    scroller = snap_scroller(UI::ScrollSnap::Mandatory)
    scroller.scroll_padding = UI::EdgeInsets.new(leading: 10.0)
    html = render(scroller)
    html.should contain("scroll-padding: 0px 0px 0px 10px")
    html.should contain("scroll-padding-inline: 10px 0px")
  end

  it "puts the collapsing header first in the scroll content, with its sizes" do
    scroller = UI::ScrollView.new(UI::VStack.new)
    scroller.collapsing_header = UI::CollapsingHeader.new("Inbox")
    html = render(scroller)
    html.should contain(%(data-ap-collapsing-scroller=""))
    html.should match(/data-ap-collapsing-scroller=""[^>]*><div data-ap-collapsing-header=""/)
    html.should contain("--ap-header-expanded: 152px; --ap-header-collapsed: 64px; --ap-header-distance: 88px")
    html.should contain("--ap-header-title-scale: 0.6875")
    html.should contain(%(<span data-ap-header-title="">Inbox</span>))
  end
end

describe "UI::Grid masonry on the web" do
  it "marks a masonry grid with its column count and gaps" do
    grid = UI::Grid.new([UI::Grid::Column.new, UI::Grid::Column.new, UI::Grid::Column.new])
    grid.packing = UI::GridPacking::Masonry
    grid.add_row([UI::Label.new("A").as(UI::View)])
    html = render(grid)
    html.should contain(%(data-ap-packing="masonry"))
    html.should contain("--ap-masonry-columns: 3")
    html.should_not contain("grid-template-columns: repeat(3, 1fr)")
  end

  it "keeps a rows grid as it was" do
    grid = UI::Grid.new([UI::Grid::Column.new, UI::Grid::Column.new])
    grid.add_row([UI::Label.new("A").as(UI::View), UI::Label.new("B").as(UI::View)])
    html = render(grid)
    html.should contain("grid-template-columns: repeat(2, 1fr)")
    html.should_not contain("data-ap-packing")
  end
end

describe UI::DesignTokens::WebGenerator::LayoutRules do
  css = UI::DesignTokens::WebGenerator.generate(UI::DesignTokens::Tokens.default)

  it "writes the fluid spacing tokens with round() and an unrounded fallback" do
    css.should contain("--ap-space-fluid-lg: round(calc(1rem + 3vw), 0.125rem);")
    css.should contain("@supports not (width: round(1px, 1px))")
    css.should contain("--ap-space-fluid-lg: calc(1rem + 3vw);")
    css.should contain(".ap-p-fluid-lg { padding: var(--ap-space-fluid-lg); }")
  end

  it "writes masonry with its multi-column fallback and grid-lanes" do
    css.should contain("grid-template-rows: masonry")
    css.should contain("@supports not (grid-template-rows: masonry)")
    css.should contain("break-inside: avoid")
    css.should contain("@supports (display: grid-lanes)")
  end

  it "runs the header's title scale and tint on the scroll timeline" do
    css.should contain("animation-timeline: scroll(nearest block)")
    css.should contain("animation-range: 0 var(--ap-header-distance)")
    css.should contain("top: calc(0px - var(--ap-header-distance))")
  end

  it "makes each child of a snapping content stack a snap point" do
    css.should contain(%([data-ap-snap-align="start"] > :not([data-ap-collapsing-header]) > * { scroll-snap-align: start; }))
  end

  it "cycles hues with mod()" do
    css.should contain("mod(var(--i, 0), var(--ap-cycle-count, 6))")
  end

  it "takes a brand's fluid spacing" do
    tokens = UI::DesignTokens::Tokens.default.copy_with(
      fluid_spacing: UI::DesignTokens::Tokens.default.fluid_spacing.copy_with(snap_rem: 0.25))
    UI::DesignTokens::WebGenerator.generate(tokens).should contain("--ap-space-fluid-lg: round(calc(1rem + 3vw), 0.25rem);")
  end
end

describe UI::ValidationScenes::ScrollLayoutCatalogPage do
  root = File.expand_path("../../../..", __DIR__)

  it "matches every committed page" do
    UI::ValidationScenes::ScrollLayoutCatalogPage.pages(root).each do |file_name, html|
      path = File.join(root, UI::ValidationScenes::ScrollLayoutCatalogPage::OUTPUT_DIRECTORY, file_name)
      File.exists?(path).should be_true
      File.read(path).should eq(html)
    end
  end

  it "gives each effect its timing, Reduce Motion form, web-only part and Linux look" do
    UI::ValidationScenes::ScrollLayoutCatalogPage.pages(root).each do |_file_name, html|
      %w[Timing Reduce\ Motion Web\ only macOS\ and\ iOS Linux].each { |term| html.should contain("<dt>#{term}</dt>") }
    end
  end

  it "has a route for every page" do
    routes = File.read(File.join(root, "docs/web-design-system/web-demo.routes.yml"))
    UI::ValidationScenes::ScrollLayoutCatalogPage::LIST_OF_ENTRIES.each do |entry|
      routes.should contain("catalog/effects/#{entry.file_name}")
    end
  end
end
