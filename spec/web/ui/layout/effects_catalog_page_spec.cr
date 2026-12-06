require "../../spec_helper"
require "../../../../src/ui"
require "../../../../src/ui/validation_scenes/effects_catalog_page"

# The layout utilities catalog (BUILD_PLAN wave C2): one card per survey row,
# the committed page is the one the script writes, and every card's utility
# reaches the rendered HTML.

describe UI::ValidationScenes::EffectsScene do
  it "has one card for each of the ten C2 survey rows" do
    rows = UI::ValidationScenes::EffectsScene::LIST_OF_LAYOUT_UTILITY_CARDS.map(&.row)
    rows.should eq(%w[07 13 20 28 35 38 44 46 52 67])
  end

  it "renders every card on the web with its utility applied" do
    html = UI::Web::Renderer.new.render(UI::ValidationScenes::EffectsScene.layout_utilities)
    %w[07 13 20 28 35 38 44 46 52 67].each do |row|
      fail "card #{row} is missing" unless html.includes?(%(id="card-#{row}"))
    end
    html.should contain("aspect-ratio: 16 / 9")
    html.should contain("scrollbar-gutter: stable")
    html.should contain("-webkit-line-clamp: 2")
    html.should contain("white-space-collapse: preserve")
    html.should contain("pointer-events: none")
    html.should contain("壹、Rice")
    html.should contain("place-items: center")
  end
end

describe UI::ValidationScenes::EffectsCatalogPage do
  it "matches the committed page (run scripts/regenerate_effects_catalog.cr)" do
    path = File.expand_path("../../../../#{UI::ValidationScenes::EffectsCatalogPage::LAYOUT_UTILITIES_PATH}", __DIR__)
    File.read(path).should eq(UI::ValidationScenes::EffectsCatalogPage.layout_utilities_html)
  end

  it "holds a web demo for each row's utility class" do
    html = UI::ValidationScenes::EffectsCatalogPage.layout_utilities_html
    {"67-center-two-lines", "35-line-clamp", "13-stop-loading-jumps", "20-scrollbar-layout-shift",
     "46-pointer-events-none", "07-no-copy-text", "44-white-space-collapse",
     "52-chinese-formal-numerals", "38-css-scope", "28-main-image-load-priority"}.each do |anchor|
      fail "#{anchor} is missing" unless html.includes?(%(id="#{anchor}"))
    end
    html.should contain("list-style-type: simp-chinese-formal")
    html.should contain("place-items: center")
  end
end
