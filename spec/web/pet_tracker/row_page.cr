# Write the Pet Tracker form with empty notes inside a swipe row, which renders
# its content through a second renderer, for notes_test.rb.
require "../../../samples/pet_tracker/screens"

store = PetTracker::Store.new("06")
store.dispatch("notes", "")
row = UI::SwipeActionRow.new(PetTracker::Screens.new(store, false).build)
renderer = UI::Web::Renderer.new
renderer.design_tokens = UI::DesignTokens::Tokens.default.with_brand(UI::DesignTokens::Amber.new)
File.write(ARGV.first, renderer.render_document(row, "Pet Tracker"))
