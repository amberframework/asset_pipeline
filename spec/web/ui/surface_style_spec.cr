require "spec"
require "../../../src/ui"

# A view's surface style: `background_fill_color`, `linear_gradient`,
# `list_of_inner_shadows`, `list_of_drop_shadows` and `UI::SurfaceStyle`.
# The inputs and what the web renderer emits; the AppKit side is in
# spec/native_macos/surface_style_spec.cr.
describe UI::LinearGradient do
  it "requires at least two stops" do
    expect_raises(UI::SurfaceCraftError, "at least two stops") do
      UI::LinearGradient.new([UI::GradientStop.new(UI::ColorRole::SurfacePanel, 0.0)])
    end
  end

  it "requires stop positions from 0 to 1, in ascending order" do
    panel = UI::ColorRole::SurfacePanel
    expect_raises(UI::SurfaceCraftError, "between 0 and 1") do
      UI::LinearGradient.new([UI::GradientStop.new(panel, 0.0), UI::GradientStop.new(panel, 1.5)])
    end
    expect_raises(UI::SurfaceCraftError, "ascending order") do
      UI::LinearGradient.new([UI::GradientStop.new(panel, 0.8), UI::GradientStop.new(panel, 0.2)])
    end
  end
end

describe UI::ColorRole do
  it "names its design token" do
    UI::ColorRole::SurfacePanel.token_name.should eq(:surface_panel)
    UI::ColorRole::TextPrimary.token_name.should eq(:text_primary)
    UI::ColorRole.values.each do |role|
      UI::DesignTokens::Tokens.default.colors_light.lookup(role.token_name).should_not be_nil
    end
  end
end

describe UI::View, "surface style" do
  it "has none by default" do
    UI::VStack.new.has_surface_style?.should be_false
  end

  it "takes its fill and shadows from one SurfaceStyle" do
    style = UI::SurfaceStyle.new(
      background_fill_color: UI::ColorRole::SurfacePanel,
      list_of_inner_shadows: [UI::InnerShadow.new(UI::Color.new(r: 1.0, g: 1.0, b: 1.0, a: 0.2), offset_y: 1.0)],
      list_of_drop_shadows: [UI::DropShadow.new(UI::Color.new(r: 0.0, g: 0.0, b: 0.0, a: 0.4), offset_y: 2.0, blur_radius: 6.0)],
    )
    panel = UI::VStack.new
    panel.surface_style = style
    panel.has_surface_style?.should be_true
    panel.background_fill_color.should eq(UI::ColorRole::SurfacePanel)
    panel.list_of_inner_shadows.size.should eq(1)
    panel.list_of_drop_shadows.size.should eq(1)
  end

  it "matches a view with the same surface, as view inputs" do
    first = UI::VStack.new
    first.linear_gradient = UI::LinearGradient.new([
      UI::GradientStop.new(UI::ColorRole::SurfaceElevated, 0.0),
      UI::GradientStop.new(UI::ColorRole::SurfacePanel, 1.0),
    ], gradient_angle: 180.0)
    second = UI::VStack.new
    second.linear_gradient = UI::LinearGradient.new([
      UI::GradientStop.new(UI::ColorRole::SurfaceElevated, 0.0),
      UI::GradientStop.new(UI::ColorRole::SurfacePanel, 1.0),
    ], gradient_angle: 180.0)
    first.native_inputs_match?(second).should be_true
    second.background_fill_color = UI::ColorRole::SurfaceSunken
    first.native_inputs_match?(second).should be_false
  end
end

describe UI::Web::Renderer, "surface style" do
  it "emits nothing for a view with no surface style" do
    html = UI::Web::Renderer.new.render(UI::VStack.new)
    html.should_not contain("box-shadow")
    html.should_not contain("linear-gradient")
  end

  it "emits a role fill as the theme's custom property and an exact fill as rgba" do
    panel = UI::VStack.new
    panel.background_fill_color = UI::ColorRole::SurfacePanel
    UI::Web::Renderer.new.render(panel).should contain("background-color: var(--ap-color-surface-panel)")

    exact = UI::VStack.new
    exact.background_fill_color = UI::Color.new(r: 1.0, g: 0.0, b: 0.0, a: 0.5)
    UI::Web::Renderer.new.render(exact).should contain("background-color: rgba(255, 0, 0, 0.5)")
  end

  it "emits a gradient with its angle and stops" do
    panel = UI::VStack.new
    panel.linear_gradient = UI::LinearGradient.new([
      UI::GradientStop.new(UI::ColorRole::SurfaceElevated, 0.0),
      UI::GradientStop.new(UI::ColorRole::SurfacePanel, 0.75),
    ], gradient_angle: 180.0)
    UI::Web::Renderer.new.render(panel).should contain(
      "background-image: linear-gradient(180deg, var(--ap-color-surface-elevated) 0%, var(--ap-color-surface-panel) 75%)")
  end

  it "emits inner shadows as inset, then drop shadows, in one box-shadow" do
    panel = UI::VStack.new
    panel.list_of_inner_shadows = [UI::InnerShadow.new(UI::Color.new(r: 1.0, g: 1.0, b: 1.0, a: 0.2), offset_y: 1.0)]
    panel.list_of_drop_shadows = [UI::DropShadow.new(UI::Color.new(r: 0.0, g: 0.0, b: 0.0, a: 0.4), offset_y: 2.0, blur_radius: 6.0)]
    UI::Web::Renderer.new.render(panel).should contain(
      "box-shadow: inset 0px 1px 0px rgba(255, 255, 255, 0.2), 0px 2px 6px rgba(0, 0, 0, 0.4)")
  end
end

describe UI::LinearGradient do
  describe "#initialize" do
    panel = UI::ColorRole::SurfacePanel

    it "keeps three ascending stops" do
      UI::LinearGradient.new([UI::GradientStop.new(panel, 0.0), UI::GradientStop.new(panel, 0.5), UI::GradientStop.new(panel, 1.0)]).list_of_stops.size.should eq(3)
    end

    context "at the boundary: two stops at positions 0 and 1, and equal neighboring positions" do
      it "accepts each" do
        UI::LinearGradient.new([UI::GradientStop.new(panel, 0.0), UI::GradientStop.new(panel, 1.0)]).list_of_stops.size.should eq(2)
        UI::LinearGradient.new([UI::GradientStop.new(panel, 0.5), UI::GradientStop.new(panel, 0.5)]).list_of_stops.size.should eq(2)
      end
    end

    context "just past the boundary: positions outside 0 to 1, out of order, and too few stops" do
      it "refuses a position one float step below 0 or above 1, or not finite" do
        [0.0.prev_float, 1.0.next_float, Float64::NAN, Float64::INFINITY, -Float64::INFINITY].each do |position|
          expect_raises(UI::SurfaceCraftError, /\AGradient stop positions must be between 0 and 1\z/) do
            UI::LinearGradient.new([UI::GradientStop.new(panel, position), UI::GradientStop.new(panel, 1.0)])
          end
        end
      end

      it "refuses a stop one float step before the stop ahead of it" do
        expect_raises(UI::SurfaceCraftError, /\AGradient stop positions must be in ascending order\z/) do
          UI::LinearGradient.new([UI::GradientStop.new(panel, 0.5), UI::GradientStop.new(panel, 0.5.prev_float)])
        end
      end

      it "refuses zero stops and one stop" do
        [[] of UI::GradientStop, [UI::GradientStop.new(panel, 0.0)]].each do |list_of_stops|
          expect_raises(UI::SurfaceCraftError, /\AA linear gradient requires at least two stops\z/) do
            UI::LinearGradient.new(list_of_stops)
          end
        end
      end
    end
  end
end
