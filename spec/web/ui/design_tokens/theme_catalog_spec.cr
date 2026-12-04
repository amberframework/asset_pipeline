require "spec"
require "../../../../src/ui/validation_scenes/theme_catalog_page"

describe UI::ValidationScenes::ThemeCatalogPage do
  root = File.expand_path("../../../..", __DIR__)

  it "matches every committed page (regenerate with scripts/regenerate_theme_catalog.cr)" do
    UI::ValidationScenes::ThemeCatalogPage.pages.each do |file_name, html|
      path = File.join(root, UI::ValidationScenes::ThemeCatalogPage::OUTPUT_DIRECTORY, file_name)
      File.read(path).should eq(html)
    end
  end

  it "gives every build a page with its demo in light and dark and its lane row" do
    pages = UI::ValidationScenes::ThemeCatalogPage.pages
    pages.size.should eq(7)
    UI::ValidationScenes::ThemeCatalogPage::LIST_OF_ENTRIES.each do |entry|
      html = pages[entry.file_name]
      html.should contain(%(data-ap-theme="light"))
      html.should contain(%(data-ap-theme="dark"))
      html.should contain(entry.lane_row)
    end
  end

  it "prints the build-time contrast of each runtime fill (lemon picks black at 15.66:1)" do
    UI::ValidationScenes::ThemeCatalogPage.pages["74-contrast-color.html"].should contain("Lemon 15.66:1")
  end
end
