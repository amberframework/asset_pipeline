# Render the same public trees as portable, static HTML checkpoints.
require "./screens"

destination = ARGV.first
Dir.mkdir_p(destination)
renderer = UI::Web::Renderer.new
renderer.design_tokens = UI::DesignTokens::Tokens.default.with_brand(UI::DesignTokens::Amber.new)
%w[01 02 03 04 05a 05b 06 07a 07b].each do |chapter|
  store = PetTracker::Store.new(chapter)
  [false, true].each do |compact|
    view = PetTracker::Screens.new(store, compact).build
    html = renderer.render_document(view, "Pet Tracker")
    suffix = compact ? "-compact" : ""
    File.write(File.join(destination, chapter + suffix + ".html"), html)
  end
end

# Keep the illustrated chapter intact and exercise a fresh notes field in Chrome.
store = PetTracker::Store.new("06")
store.dispatch("notes", "")
view = PetTracker::Screens.new(store, false).build
File.write(File.join(destination, "06-empty.html"), renderer.render_document(view, "Pet Tracker"))
