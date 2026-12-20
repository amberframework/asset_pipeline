require "spec"
require "../../samples/pet_tracker/screens"

describe PetTracker::Screens do
  describe "#pet_list" do
    it "uses a scroll view with a public grid and content-sized folded cards" do
      [true, false].each do |compact|
        screen = PetTracker::Screens.new(PetTracker::Store.new("03"), compact)
        stack = screen.pet_list.as(UI::ScrollView).content.as(UI::VStack)
        grid = stack.children.find(&.is_a?(UI::Grid)).as(UI::Grid)
        grid.column_count.should eq(compact ? 1 : 3)
        grid.children.flatten.size.should eq(3)
        card = grid.children.first.first.as(UI::Card)
        card.folded?.should be_true
        card.accessibility_label.should eq("Mochi")
        card.minimum_height.should be_nil
      end
    end
  end

  describe "#full_form" do
    it "shares the real controls with the web renderer" do
      renderer = UI::Web::Renderer.new
      renderer.design_tokens = UI::DesignTokens::Tokens.default.with_brand(UI::DesignTokens::Amber.new)
      [true, false].each do |compact|
        html = renderer.render(PetTracker::Screens.new(PetTracker::Store.new("06"), compact).full_form)
        ["Pip", "Name", "Dog", "Rabbit", "Age", "Group size", "Notes", "Add a pet"].each do |word|
          html.should contain(word)
        end
      end
    end
  end
end
