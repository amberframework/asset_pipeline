require "minitest/autorun"
require_relative "../../scripts/check_pet_tracker_views"

class PublicViewsTest < Minitest::Test
  def test_accepts_the_public_catalog
    assert_empty PetTrackerViews.errors('UI::VStack.new << UI::Card.new(UI::Label.new("Mochi"))')
  end

  def test_refuses_missing_views_and_drawing_in_the_app
    refute_empty PetTrackerViews.errors("")
    ['UI::Native::Paper.new', 'UI::Other.new', 'root.box("label",x,y,w,h)',
     'UI::HStack.new(20)', 'v.font = name', 'UI::Label.new("Manrope")', 'v.background = "#fff"'].each do |line|
      refute_empty PetTrackerViews.errors("UI::VStack.new\n"+line)
    end
  end
end
