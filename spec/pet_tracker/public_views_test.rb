require "minitest/autorun"
require_relative "../../scripts/check_pet_tracker_views"

class PublicViewsTest < Minitest::Test
  def test_accepts_the_public_catalog
    assert_empty PetTrackerViews.errors('UI::VStack.new << UI::Card.new(UI::Label.new("Mochi"))')
    assert_empty PetTrackerViews.errors("UI::Web::Renderer.new\nUI::Grid.new << UI::Icon.new(UI::Icon::Glyph::Cat)")
  end

  def test_refuses_nested_implementation_and_palette_access
    %w[AppKit::Frame UIKit::Renderer::Layer Web::Components DesignTokens::Color Grid::Canvas].each do |name|
      refute_empty PetTrackerViews.errors("UI::VStack.new\nUI::#{name}.new"), name
    end
  end

  def test_refuses_missing_views_and_drawing_in_the_app
    refute_empty PetTrackerViews.errors("")
    ['UI::Native::Paper.new', 'UI::Other.new', 'root.box("label",x,y,w,h)',
     'UI::HStack.new(20)', 'v.font = name', 'UI::Label.new("Manrope")', 'v.background = "#fff"'].each do |line|
      refute_empty PetTrackerViews.errors("UI::VStack.new\n"+line)
    end
  end
end
