# Writes the effect library's web catalog pages from Crystal: the effect
# catalog pages (docs/web-design-system/catalog/effects/) and the layout
# utilities page (docs/web-design-system/catalog/layout-utilities.html).
#
#   crystal-alpha run scripts/regenerate_effects_catalog.cr
#
# spec/web/ui/effects/catalog_spec.cr and
# spec/web/ui/layout/effects_catalog_page_spec.cr fail when a committed page
# differs from what this script writes.

require "./effects_catalog"
require "../src/ui"
require "../src/ui/validation_scenes/effects_catalog_page"

EffectsCatalog.pages.each do |file_name, html|
  path = File.join(EffectsCatalog::OUTPUT_DIRECTORY, file_name)
  File.write(path, html)
  STDOUT.puts "wrote #{path}"
end

layout_utilities_path = File.expand_path("../#{UI::ValidationScenes::EffectsCatalogPage::LAYOUT_UTILITIES_PATH}", __DIR__)
Dir.mkdir_p(File.dirname(layout_utilities_path))
File.write(layout_utilities_path, UI::ValidationScenes::EffectsCatalogPage.layout_utilities_html)
STDOUT.puts "wrote #{layout_utilities_path}"
