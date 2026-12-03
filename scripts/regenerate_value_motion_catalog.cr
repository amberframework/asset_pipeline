# Writes the value motion catalog pages (scripts/value_motion_catalog.cr).
require "./value_motion_catalog"

ValueMotionCatalog.pages.each do |file_name, html|
  File.write(File.join(ValueMotionCatalog::OUTPUT_DIRECTORY, file_name), html)
end
