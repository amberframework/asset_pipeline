# Writes the theme and color utilities wave's catalog pages (BUILD_PLAN C1)
# to docs/web-design-system/catalog/effects/.
#
#   crystal-alpha run scripts/regenerate_theme_catalog.cr
#
# spec/web/ui/design_tokens/theme_catalog_spec.cr fails when a committed page
# differs from what this script writes.

require "../src/ui/validation_scenes/theme_catalog_page"

root = File.expand_path("..", __DIR__)
directory = File.join(root, UI::ValidationScenes::ThemeCatalogPage::OUTPUT_DIRECTORY)
Dir.mkdir_p(directory)
UI::ValidationScenes::ThemeCatalogPage.pages.each do |file_name, html|
  path = File.join(directory, file_name)
  File.write(path, html)
  STDOUT.puts "wrote #{path}"
end
