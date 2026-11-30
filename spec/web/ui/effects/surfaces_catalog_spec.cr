require "../../spec_helper"
require "../../../../src/ui"
require "../../../../src/ui/validation_scenes/surfaces_catalog_page"

# The surfaces wave's catalog pages (BUILD_PLAN C5) are generated from the
# same `SurfacesScene` the macOS capture renders; the committed pages must
# match what `scripts/regenerate_surfaces_catalog.cr` writes.
describe UI::ValidationScenes::SurfacesCatalogPage do
  root = File.expand_path("../../../..", __DIR__)

  it "matches every committed page" do
    UI::ValidationScenes::SurfacesCatalogPage.pages(root).each do |file_name, html|
      path = File.join(root, UI::ValidationScenes::SurfacesCatalogPage::OUTPUT_DIRECTORY, file_name)
      File.exists?(path).should be_true
      File.read(path).should eq(html)
    end
  end

  it "gives each effect its timing, Reduce Motion form, web-only part and Linux look" do
    UI::ValidationScenes::SurfacesCatalogPage.pages(root).each do |_file_name, html|
      %w[Timing Reduce\ Motion Web\ only macOS\ and\ iOS Linux].each { |term| html.should contain("<dt>#{term}</dt>") }
    end
  end

  it "shows the portrait cut to the face a Mac found" do
    avatar_page = UI::ValidationScenes::SurfacesCatalogPage.pages(root).find! { |file_name, _| file_name.starts_with?("45-") }[1]
    avatar_page.should contain(%(data-ap-avatar-crop="face"))
    avatar_page.should contain(%(data-ap-avatar-crop="center"))
  end

  it "keeps the page three quarters of the window wide" do
    UI::ValidationScenes::SurfacesCatalogPage.pages(root).first[1].should contain("width: min(100%, 75vw)")
  end
end
