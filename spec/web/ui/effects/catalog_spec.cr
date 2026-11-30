require "../../spec_helper"
require "../../../../scripts/effects_catalog"

# The effect catalog pages (docs/web-design-system/catalog/effects/) are
# generated: each committed page must match what the generator writes now.
describe EffectsCatalog do
  it "matches every committed catalog page" do
    EffectsCatalog.pages.each do |file_name, html|
      committed = File.read(File.join(EffectsCatalog::OUTPUT_DIRECTORY, file_name))
      fail "#{file_name} drifted; run crystal-alpha run scripts/regenerate_effects_catalog.cr" unless committed == html
    end
  end

  it "gives each effect its demos, timing, behavior and gate sections" do
    EffectsCatalog.pages.each do |file_name, html|
      {"<h2>Timing</h2>", "<h2>Behavior</h2>", "<h2>Gate numbers</h2>", "Reduce Motion", "Linux (native)", "public/css/ap-effects.css", "public/js/ap-controls.js"}.each do |part|
        fail "#{file_name} has no #{part}" unless html.includes?(part)
      end
    end
  end

  it "notes the modern replacement for the dated marquee" do
    EffectsCatalog.pages["05-scrolling-marquee.html"].should contain("Modern replacement")
  end
end
