# Writes the scroll and grid layout wave's catalog pages (BUILD_PLAN C7) to
# docs/web-design-system/catalog/effects/.
#
#   crystal-alpha run scripts/regenerate_scroll_layout_catalog.cr
#
# spec/web/ui/layout/scroll_layout_catalog_spec.cr fails when a committed
# page differs from what this script writes.

require "../src/ui"
require "../src/ui/validation_scenes/scroll_layout_catalog_page"

root = File.expand_path("..", __DIR__)
directory = File.join(root, UI::ValidationScenes::ScrollLayoutCatalogPage::OUTPUT_DIRECTORY)
Dir.mkdir_p(directory)
UI::ValidationScenes::ScrollLayoutCatalogPage.pages(root).each do |file_name, html|
  path = File.join(directory, file_name)
  File.write(path, html)
  STDOUT.puts "wrote #{path}"
end
