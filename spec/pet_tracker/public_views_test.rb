require "minitest/autorun"
require_relative "../../scripts/check_pet_tracker_views"

class PublicViewsTest < Minitest::Test
  def test_accepts_the_public_catalog
    assert_empty PetTrackerViews.errors('UI::VStack.new << UI::Card.new(UI::Label.new("Mochi"))')
    assert_empty PetTrackerViews.errors("UI::Web::Renderer.new\nUI::Grid.new << UI::Icon.new(UI::Icon::Glyph::Cat)")
  end

  def test_refuses_missing_views
    assert_equal ["build a public UI::View tree"], PetTrackerViews.errors("")
  end

  def test_refuses_unlisted_types
    %w[AppKit::Frame UIKit::Renderer::Layer Web::Components DesignTokens::Color Grid::Canvas Other].each do |name|
      assert_equal ["2 UI::#{name} is outside the public tutorial catalog"], errors("UI::#{name}.new")
    end
  end

  def test_refuses_private_toolkits
    assert_equal ["2 no private renderer or alternate toolkit"], errors("NSView.new")
  end

  def test_refuses_explicit_layout
    assert_equal ["2 use layout and spacing roles"], errors('root.box("label",x,y,w,h)')
  end

  def test_refuses_positional_coordinates
    assert_equal ["2 positional coordinates"], errors("UI::HStack.new(20)")
  end

  def test_refuses_fonts
    ['v.font = name', 'UI::Label.new("Manrope")'].each do |source|
      assert_equal ["2 use a text role"], errors(source)
    end
  end

  def test_refuses_palette_literals
    assert_equal ["2 use the brand palette"], errors('v.background = "#fff"')
  end

  def test_reports_the_file_and_local_line_for_each_violation
    assert_equal ["form.cr:1 use a text role"], PetTrackerViews.check_files({"list.cr" => "UI::Grid.new", "form.cr" => "v.font = name"})
  end

  private

  def errors(line)
    PetTrackerViews.errors("UI::VStack.new\n" + line)
  end
end
