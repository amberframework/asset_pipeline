require "../spec_helper"
require "../../../src/ui"

# `UI::InteractionFeedback`, `UI::PreviewState` and a button's hovered and
# pressed surface styles: the inputs, how they compare for a patch, and the
# web renderer's hooks and rules.
describe UI::View, "interaction inputs" do
  it "defaults to no feedback and no preview state, with no interaction look" do
    button = UI::Button.new("Save")
    button.interaction_feedback.should eq(UI::InteractionFeedback::None)
    button.preview_state.should eq(UI::PreviewState::None)
    button.hovered_surface_style.should be_nil
    button.pressed_surface_style.should be_nil
    button.has_interaction_states?.should be_false
  end

  it "has an interaction look for each feedback and preview state other than None" do
    UI::InteractionFeedback.values.each do |feedback|
      stack = UI::HStack.new
      stack.interaction_feedback = feedback
      stack.has_interaction_states?.should eq(!feedback.none?)
    end
    UI::PreviewState.values.each do |state|
      label = UI::Label.new("Row")
      label.preview_state = state
      label.has_interaction_states?.should eq(!state.none?)
    end
  end

  it "has an interaction look for a button with only a hovered or only a pressed face" do
    hovered = UI::Button.new("Save")
    hovered.hovered_surface_style = UI::SurfaceStyle.new(background_fill_color: UI::ColorRole::SurfacePanel)
    hovered.has_interaction_states?.should be_true

    pressed = UI::Button.new("Save")
    pressed.pressed_surface_style = UI::SurfaceStyle.new
    pressed.has_interaction_states?.should be_true
  end

  it "keeps the enum values Crystal shares with SwiftKit" do
    UI::InteractionFeedback::None.value.should eq(0)
    UI::InteractionFeedback::Sink.value.should eq(1)
    UI::InteractionFeedback::Lift.value.should eq(2)
    UI::InteractionFeedback::Edge.value.should eq(3)
    UI::PreviewState::None.value.should eq(0)
    UI::PreviewState::Hover.value.should eq(1)
    UI::PreviewState::Pressed.value.should eq(2)
    UI::PreviewState::Focus.value.should eq(3)
  end

  it "accepts the last value of each enum and refuses one past either end" do
    UI::InteractionFeedback.from_value?(0).should eq(UI::InteractionFeedback::None)
    UI::InteractionFeedback.from_value?(3).should eq(UI::InteractionFeedback::Edge)
    UI::InteractionFeedback.from_value?(4).should be_nil
    UI::InteractionFeedback.from_value?(-1).should be_nil
    UI::PreviewState.from_value?(3).should eq(UI::PreviewState::Focus)
    UI::PreviewState.from_value?(4).should be_nil
    UI::PreviewState.from_value?(-1).should be_nil
    expect_raises(ArgumentError) { UI::PreviewState.parse("Active") }
  end

  it "matches interaction inputs only when feedback, preview state and both faces are equal" do
    style = UI::SurfaceStyle.new(background_fill_color: UI::Color.new(r: 0.9, g: 0.9, b: 0.9))
    first = UI::Button.new("Save")
    second = UI::Button.new("Save")
    first.interaction_states_match?(second).should be_true

    first.hovered_surface_style = style
    first.interaction_states_match?(second).should be_false
    second.hovered_surface_style = UI::SurfaceStyle.new(background_fill_color: UI::Color.new(r: 0.9, g: 0.9, b: 0.9))
    first.interaction_states_match?(second).should be_true

    second.pressed_surface_style = style
    first.interaction_states_match?(second).should be_false
    first.pressed_surface_style = style
    first.interaction_states_match?(second).should be_true

    first.preview_state = UI::PreviewState::Focus
    first.interaction_states_match?(second).should be_false
    second.preview_state = UI::PreviewState::Focus
    second.interaction_feedback = UI::InteractionFeedback::Edge
    first.interaction_states_match?(second).should be_false
  end

  it "tells a look-only change from a face-only change" do
    first = UI::Button.new("Save")
    second = UI::Button.new("Save")
    second.preview_state = UI::PreviewState::Hover
    first.interaction_look_matches?(second).should be_false
    first.interaction_faces_match?(second).should be_true

    third = UI::Button.new("Save")
    third.pressed_surface_style = UI::SurfaceStyle.new
    first.interaction_look_matches?(third).should be_true
    first.interaction_faces_match?(third).should be_false

    UI::HStack.new.interaction_faces_match?(UI::HStack.new).should be_true
  end

  it "rests the look of a disabled button, icon button or toggle, and of no other view" do
    button = UI::Button.new("Save")
    button.disabled_for_interaction?.should be_false
    button.disabled = true
    button.disabled_for_interaction?.should be_true
    icon_button = UI::IconButton.new("star")
    icon_button.disabled = true
    icon_button.disabled_for_interaction?.should be_true
    toggle = UI::Toggle.new("Sync")
    toggle.disabled = true
    toggle.disabled_for_interaction?.should be_true
    UI::HStack.new.disabled_for_interaction?.should be_false
  end

  it "counts the interaction inputs among the inputs a native view compares" do
    first = UI::Button.new("Save")
    second = UI::Button.new("Save")
    second.interaction_feedback = UI::InteractionFeedback::Sink
    first.native_inputs_match?(second).should be_false
    first.native_inputs_match?(second, except: {"interaction_feedback"}).should be_true
  end
end

describe UI::Web::Renderer, "interaction looks" do
  it "emits the feedback and preview hooks with their snake case names" do
    {
      {UI::InteractionFeedback::Sink, "sink"},
      {UI::InteractionFeedback::Lift, "lift"},
      {UI::InteractionFeedback::Edge, "edge"},
    }.each do |feedback, expected|
      button = UI::Button.new("Save")
      button.interaction_feedback = feedback
      UI::Web::Renderer.new.render(button).should contain(%(data-ap-feedback="#{expected}"))
    end
    {
      {UI::PreviewState::Hover, "hover"},
      {UI::PreviewState::Pressed, "pressed"},
      {UI::PreviewState::Focus, "focus"},
    }.each do |state, expected|
      button = UI::Button.new("Save")
      button.preview_state = state
      UI::Web::Renderer.new.render(button).should contain(%(data-ap-preview-state="#{expected}"))
    end
  end

  it "emits neither hook at the defaults" do
    html = UI::Web::Renderer.new.render(UI::Button.new("Save"))
    html.should_not contain("data-ap-feedback")
    html.should_not contain("data-ap-preview-state")
  end

  it "emits the hooks on a stack only, not on its children" do
    stack = UI::HStack.new
    stack.interaction_feedback = UI::InteractionFeedback::Edge
    stack.preview_state = UI::PreviewState::Focus
    stack << UI::Button.new("Child")
    html = UI::Web::Renderer.new.render(stack)
    html.scan("data-ap-feedback").size.should eq(1)
    html.scan("data-ap-preview-state").size.should eq(1)
  end

  it "draws no hovered or pressed face on the web" do
    button = UI::Button.new("Save")
    button.hovered_surface_style = UI::SurfaceStyle.new(background_fill_color: UI::Color.new(r: 0.1, g: 0.2, b: 0.3))
    html = UI::Web::Renderer.new.render(button)
    html.should_not contain("rgba(26, 51, 77")
    html.should_not contain("data-ap-feedback")
  end

  it "maps each feedback and preview state to a rule, and stills motion under Reduce Motion" do
    css = UI::Web::Renderer.new.inject_theme_css
    css.should contain(%([data-ap-feedback="sink"]:active{transform:translateY(1px)}))
    css.should contain(%([data-ap-feedback="sink"][data-ap-preview-state="pressed"]))
    css.should contain(%([data-ap-feedback="lift"][data-ap-preview-state="hover"]))
    css.should contain(%([data-ap-feedback="edge"][data-ap-preview-state="pressed"]::before))
    css.should contain(%([data-ap-preview-state="focus"]:not([data-ap-feedback="edge"])))
    css.should contain("@media (prefers-reduced-motion: reduce){[data-ap-feedback]{transition:none!important;transform:none!important}")
  end
end
