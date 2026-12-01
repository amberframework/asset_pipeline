# Writes the effect catalog pages (docs/web-design-system/catalog/effects/).
#   crystal-alpha run scripts/regenerate_effects_catalog.cr
require "./effects_catalog"

EffectsCatalog.pages.each do |file_name, html|
  path = File.join(EffectsCatalog::OUTPUT_DIRECTORY, file_name)
  File.write(path, html)
  STDOUT.puts "wrote #{path}"
end
