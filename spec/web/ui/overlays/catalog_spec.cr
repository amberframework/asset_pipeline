require "../../spec_helper"
require "../../../../scripts/overlays_catalog"

# The committed C6a catalog pages match what scripts/overlays_catalog.cr
# writes today; regenerate with
# `crystal-alpha run scripts/regenerate_overlays_catalog.cr`.
describe OverlaysCatalog do
  describe ".pages" do
    it "matches every committed page" do
      OverlaysCatalog.pages.each do |file_name, html|
        path = File.join(OverlaysCatalog::OUTPUT_DIRECTORY, file_name)
        File.exists?(path).should be_true
        File.read(path).should eq(html)
      end
    end

    it "has a page for each of the wave's seven builds, each with its gate numbers section" do
      pages = OverlaysCatalog.pages
      pages.keys.sort.should eq([
        "04-anchored-tooltip.html", "15-state-cursor.html", "19-share-button.html", "48-exclusive-accordion.html",
        "64-menu-stagger.html", "71-sign-in-sheet.html", "80-toast-close.html",
      ])
      pages.each_value do |html|
        html.should contain("<h2>Gate numbers</h2>")
        html.should contain("ap-overlays.css")
        html.should contain("ap-overlays.js")
      end
    end

    it "lists every route in web-demo.routes.yml" do
      routes = File.read(File.expand_path("../../../../docs/web-design-system/web-demo.routes.yml", __DIR__))
      OverlaysCatalog.pages.each_key do |file_name|
        routes.should contain("catalog/effects/#{file_name}")
      end
    end
  end
end
