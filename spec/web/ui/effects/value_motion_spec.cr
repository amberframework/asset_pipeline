require "../../spec_helper"
require "../../../../src/ui"

# Wave C3 on the web: the digit roll effect (rows 09 and 32), the stepper
# that rolls its value, and the checkbox whose mark draws itself (row 51).
# The motion itself lives in public/js/ap-controls.js and
# public/css/ap-controls.css; these specs pin the markup and the token
# names they key off. The Swift half is ValueMotionTests.

private def render(view : UI::View) : String
  UI::Web::Renderer.new.render(view)
end

private def controls_css : String
  File.read(File.expand_path("../../../../public/css/ap-controls.css", __DIR__))
end

private def controls_js : String
  File.read(File.expand_path("../../../../public/js/ap-controls.js", __DIR__))
end

describe UI::Effects::DigitRoll do
  describe "#web_attributes" do
    it "names the digit-roll effect and its direction" do
      attributes = UI::Effects::DigitRoll.new.web_attributes
      attributes.effect_name.should eq("digit-roll")
      attributes.list_of_custom_properties.map(&.to_css).should eq(["--ap-roll-direction: follow"])
    end

    it "holds the roll up or down" do
      UI::Effects::DigitRoll.new(:up).web_attributes.list_of_custom_properties.first.css_value.should eq("up")
      UI::Effects::DigitRoll.new(:down).web_attributes.list_of_custom_properties.first.css_value.should eq("down")
    end
  end

  it "runs on the render server and cross-fades under Reduce Motion" do
    UI::Effects::DigitRoll.runs_on.should eq(UI::Effect::RunsOn::RenderServer)
    UI::Effects::DigitRoll.new.reduced_motion_form.should eq(UI::Effect::ReducedMotionForm::CrossFade)
  end

  it "is listed for the performance gate" do
    UI::Effect.list_of_declarations.map(&.effect_type_name).should contain("UI::Effects::DigitRoll")
  end

  it "rolls a label's text on the web" do
    html = render(UI::Label.new("$45").with_effect(UI::Effects::DigitRoll.new))
    html.should contain(%(data-ap-effect="digit-roll"))
    html.should contain("--ap-roll-direction: follow")
    html.should contain("$45")
  end

  it "has a registered web effect that plays spring-snappy and fades under Reduce Motion" do
    controls_js.should contain("registerEffect(\"digit-roll\",")
    controls_js.should contain("--ap-motion-spring-snappy")
    controls_js.should contain("tokens.springSnappyDuration")
    controls_js.should contain("tokens.durationReducedMotion")
  end

  it "compares as a value, so a patch keeps an unchanged roll" do
    UI::Effects::DigitRoll.new(:up).should eq(UI::Effects::DigitRoll.new(:up))
    UI::Effects::DigitRoll.new(:up).should_not eq(UI::Effects::DigitRoll.new(:down))
  end
end

describe UI::Stepper do
  describe "#formatted_value" do
    it "shows whole steps without decimals" do
      UI::Stepper.new(0.0, 99.0, 9.0).formatted_value.should eq("9")
    end

    it "shows the decimals the step needs" do
      stepper = UI::Stepper.new(0.0, 10.0, 2.5)
      stepper.step_value = 0.5
      stepper.formatted_value.should eq("2.5")
      stepper.step_value = 0.25
      stepper.formatted_value.should eq("2.50")
    end
  end

  describe "on the web" do
    it "renders minus, the rolling value and plus, with its range" do
      stepper = UI::Stepper.new(0.0, 99.0, 9.0)
      stepper.label = "Guests"
      html = render(stepper)
      html.should contain(%(data-ap-stepper=""))
      html.should contain(%(role="group"))
      html.should contain(%(aria-label="Guests"))
      html.should contain(%(data-ap-min="0.0"))
      html.should contain(%(data-ap-max="99.0"))
      html.should contain(%(data-ap-value="9.0"))
      html.should contain(%(data-ap-step="-1" aria-label="Decrease"))
      html.should contain(%(data-ap-step="1" aria-label="Increase"))
      html.should match(/<output data-ap-stepper-value="" aria-live="polite" data-ap-effect="digit-roll"[^>]*>9<\/output>/)
    end

    it "names its buttons in the app's language" do
      stepper = UI::Stepper.new(0.0, 9.0, 3.0)
      stepper.decrement_label = "Moins"
      stepper.increment_label = "Plus"
      html = render(stepper)
      html.should contain(%(data-ap-step="-1" aria-label="Moins"))
      html.should contain(%(data-ap-step="1" aria-label="Plus"))
    end

    it "carries a held roll direction" do
      stepper = UI::Stepper.new(0.0, 9.0, 3.0)
      stepper.roll_direction = UI::Effects::DigitRoll::Direction::Up
      render(stepper).should contain("--ap-roll-direction: up")
    end

    it "disables the button at a limit unless it wraps" do
      at_minimum = render(UI::Stepper.new(0.0, 9.0, 0.0))
      at_minimum.should match(/data-ap-step="-1" aria-label="Decrease" disabled="disabled"/)
      wrapping = UI::Stepper.new(0.0, 9.0, 0.0)
      wrapping.wraps = true
      render(wrapping).should_not contain(%(disabled="disabled"))
      render(wrapping).should contain(%(data-ap-wraps=""))
    end

    it "is stepped by the web runtime, which rolls the way the button points" do
      controls_js.should contain("export function stepStepper(")
      controls_js.should contain("rollText(output, text, { upward, side: upward ? 1 : -1 })")
      controls_js.should contain("new CustomEvent(\"ap:change\"")
    end
  end
end

describe "the checkbox whose mark draws itself (row 51)" do
  it "renders UI::Checkbox as a label around the input and the mark" do
    html = render(UI::Checkbox.new("Email me updates", true))
    html.should contain(%(<label data-ap-checkbox=""))
    html.should contain(%(<span data-ap-checkbox-box=""><input type="checkbox" data-ap-control="checkbox" checked="checked">))
    html.should contain(%(<svg viewBox="0 0 24 24" aria-hidden="true" focusable="false"><path data-ap-icon-draw="" pathLength="1" d="M6 12.5l4 4L18 8"/></svg>))
    html.should contain("<span>Email me updates</span>")
  end

  it "renders a checkbox-style toggle the same way, disabled when the toggle is" do
    toggle = UI::Toggle.new("Share with the team", false)
    toggle.style = UI::ToggleStyle::Checkbox
    toggle.disabled = true
    html = render(toggle)
    html.should contain(%(data-ap-checkbox=""))
    html.should contain(%(disabled="disabled"))
    html.should_not contain(%(checked="checked"))
  end

  it "fills a tinted checkbox-style toggle with its tint instead of the brand color" do
    toggle = UI::Toggle.new("Share with the team", true)
    toggle.style = UI::ToggleStyle::Checkbox
    toggle.tint_color = UI::Color.new(r: 1.0, g: 0.5, b: 0.0)
    html = render(toggle)
    html.should match(/data-ap-checkbox-box=""[^>]*style="[^"]*--ap-color-brand-primary: rgba\(255, 128, 0, 1.0\)/)
  end

  it "uses the brand color when no tint is set" do
    toggle = UI::Toggle.new("Share with the team", true)
    toggle.style = UI::ToggleStyle::Checkbox
    render(toggle).should_not contain("--ap-color-brand-primary:")
  end

  it "keeps the touch target on the label" do
    render(UI::Checkbox.new("Email me")).should match(/<label data-ap-checkbox="" style="[^"]*min-width: 44(?:\.0)?px; min-height: 44(?:\.0)?px/)
  end

  it "draws in on spring-smooth within the 240 ms success window" do
    controls_css.should contain("transition: stroke-dashoffset var(--ap-motion-duration-base) var(--ap-motion-spring-smooth)")
  end

  it "undraws over the 420 ms revert window after a failed action" do
    controls_css.should contain(%([data-ap-checkbox-box] > input[data-ap-state="error"] + svg path {\n  transition-duration: var(--ap-motion-duration-slow);\n  transition-timing-function: var(--ap-motion-ease-out);))
    # The runtime plays the undraw itself, from wherever the mark is.
    controls_js.should contain("id: CHECK_REVERT_ANIMATION_ID")
    controls_js.should contain("duration: tokenDelay(motion().durationSlow)")
  end

  it "cross-fades under Reduce Motion instead of drawing" do
    controls_css.should match(/@media \(prefers-reduced-motion: reduce\) \{\n  \[data-ap-checkbox-box\] > svg path,[^}]*opacity: 0;\n    transition: opacity var\(--ap-motion-duration-reduced-motion\) linear;/m)
  end

  it "names only tokens the generated CSS defines" do
    tokens = File.read(File.expand_path("../../../../src/ui/design_tokens/dist/web_tokens.css", __DIR__))
    controls_css.scan(/var\((--ap-[a-z0-9-]+)\)/).map { |match| match[1] }.uniq.each do |token|
      tokens.should contain("#{token}:")
    end
  end
end
