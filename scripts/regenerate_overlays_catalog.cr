# Writes the C6a catalog pages (docs/web-design-system/catalog/effects/).
#   crystal-alpha run scripts/regenerate_overlays_catalog.cr
require "./overlays_catalog"

Dir.mkdir_p(OverlaysCatalog::OUTPUT_DIRECTORY)
OverlaysCatalog.pages.each do |file_name, html|
  path = File.join(OverlaysCatalog::OUTPUT_DIRECTORY, file_name)
  File.write(path, html)
  STDOUT.puts "wrote #{path}"
end
