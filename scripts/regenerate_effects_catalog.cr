# Writes the effect library's web catalog pages from Crystal.
#
#   crystal-alpha run scripts/regenerate_effects_catalog.cr
#
# spec/web/ui/layout/effects_catalog_page_spec.cr fails when a committed page
# differs from what this script writes.

require "../src/ui"
require "../src/ui/validation_scenes/effects_catalog_page"

path = File.expand_path("../#{UI::ValidationScenes::EffectsCatalogPage::LAYOUT_UTILITIES_PATH}", __DIR__)
Dir.mkdir_p(File.dirname(path))
File.write(path, UI::ValidationScenes::EffectsCatalogPage.layout_utilities_html)
STDOUT.puts "wrote #{path}"
