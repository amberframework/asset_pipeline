require "../../spec_helper"
require "../../../../src/ui"

# The Transformations item (catalog and lane number 79) on the web and in
# Crystal: the effect's options, the attributes it writes, and the CSS for
# each state (rest, busy, success, error, back to rest, Reduce Motion), all
# timed from the motion tokens. The native half is
# spec/native_macos/shape_transformation_spec.cr and the Swift package's
# ShapeTransformationTests.
module ShapeTransformationWebSpec
  REPO_ROOT   = File.expand_path("../../../..", __DIR__)
  EFFECTS_CSS = File.read(File.join(REPO_ROOT, "public/css/ap-effects.css"))
  SELECTOR    = %([data-ap-effect~="shape-transformation"])
  CLOSED      = %(#{SELECTOR}:is([data-ap-state="busy"], [data-ap-state="success"], [data-ap-state="error"]))

  def self.render(view : UI::View) : String
    UI::Web::Renderer.new.render(view)
  end

  # The row 79 part of ap-effects.css.
  def self.section : String
    start = EFFECTS_CSS.index("C6c row 79: transformations") || raise "ap-effects.css has no row 79 section"
    # The section ends where the next C6c row's block begins.
    stop = nil
    if following = EFFECTS_CSS.index("C6c row ", start + "C6c row 79".size)
      stop = EFFECTS_CSS.rindex("\n/*", following)
    end
    stop ? EFFECTS_CSS[start...stop] : EFFECTS_CSS[start..]
  end

  # The declarations of the first rule whose selector list is exactly
  # *selector*, inside *css*.
  def self.rule(selector : String, within css : String = section) : String
    start = css.index("\n#{selector} {") || css.index("\n  #{selector} {") || raise "no rule for #{selector}"
    body_start = css.index("{", start) || raise "no body for #{selector}"
    body_end = css.index("}", body_start) || raise "unclosed rule for #{selector}"
    css[body_start + 1...body_end]
  end

  def self.reduced_motion_block : String
    start = section.index("@media (prefers-reduced-motion: reduce)") || raise "no row 79 Reduce Motion block"
    section[start..]
  end
end

describe UI::Effects::ShapeTransformation do
  it "runs on the render server and cross-fades under Reduce Motion" do
    UI::Effects::ShapeTransformation.runs_on.should eq(UI::Effect::RunsOn::RenderServer)
    UI::Effects::ShapeTransformation.new.reduced_motion_form.should eq(UI::Effect::ReducedMotionForm::CrossFade)
  end

  it "defaults to a circle as tall as the button, an 8-point rest radius and the success pop" do
    effect = UI::Effects::ShapeTransformation.new
    effect.pill_diameter.should be_nil
    effect.rest_corner_radius.should eq(8.0)
    effect.pops_on_success?.should be_true
  end

  it "takes its success and error colors from the design tokens, light and dark" do
    tokens = UI::DesignTokens::Tokens.default
    effect = UI::Effects::ShapeTransformation.new(tokens: tokens)
    effect.success_color_light.should eq(tokens.colors_light.success)
    effect.success_color_dark.should eq(tokens.colors_dark.success)
    effect.error_color_light.should eq(tokens.colors_light.danger)
    effect.error_color_dark.should eq(tokens.colors_dark.danger)
    effect.should eq(UI::Effects::ShapeTransformation.new)
  end

  it "rejects a diameter or a radius outside its range" do
    expect_raises(UI::Effects::InvalidOptionError, /pill_diameter must be 16.0 to 96.0/) { UI::Effects::ShapeTransformation.new(pill_diameter: 8.0) }
    expect_raises(UI::Effects::InvalidOptionError, /rest_corner_radius/) { UI::Effects::ShapeTransformation.new(rest_corner_radius: -1.0) }
    UI::Effects::ShapeTransformation.new(pill_diameter: 32.0).pill_diameter.should eq(32.0)
  end

  it "compares equal when its options are equal" do
    UI::Effects::ShapeTransformation.new.should eq(UI::Effects::ShapeTransformation.new)
    UI::Effects::ShapeTransformation.new(pops_on_success: false).should_not eq(UI::Effects::ShapeTransformation.new)
  end

  it "writes its name, the pill's half height, the rest radius and the pop attribute" do
    html = ShapeTransformationWebSpec.render(UI::Button.new("Save").with_effect(UI::Effects::ShapeTransformation.new))
    html.should contain(%(data-ap-effect="shape-transformation"))
    html.should contain("--ap-morph-half: 22.0px")
    html.should contain("--ap-morph-radius: 8.0px")
    html.should contain(%(data-ap-morph-pop="pop"))
    html.should contain(">Save</button>")

    still = ShapeTransformationWebSpec.render(UI::Button.new("Pay").with_effect(UI::Effects::ShapeTransformation.new(pill_diameter: 36.0, pops_on_success: false)))
    still.should contain("--ap-morph-half: 18.0px")
    still.should contain(%(data-ap-morph-pop="still"))
  end

  it "declares the after pseudo-element and the clip it draws with" do
    attributes = UI::Effects::ShapeTransformation.new.web_attributes
    attributes.pseudo_element.should eq(UI::Effect::PseudoElement::After)
    attributes.clips_host?.should be_true
  end

  it "names its Linux fallback" do
    fallback = UI::Effects::ShapeTransformation.new.linux_fallback
    fallback.static_look.should contain("keeps its shape")
    fallback.gtk_technique.should contain("AdwSpringAnimation")
  end
end

describe "ap-effects.css row 79 (transformations)" do
  it "rests on the full rounded rectangle, past the box for the focus ring, and comes back on the tokens" do
    rest = ShapeTransformationWebSpec.rule(ShapeTransformationWebSpec::SELECTOR)
    rest.should contain("clip-path: inset(-6px round calc(var(--ap-morph-radius, 8px) + 6px))")
    rest.should contain("clip-path var(--ap-motion-spring-snappy-duration) var(--ap-motion-spring-snappy)")
    rest.should contain("color var(--ap-motion-duration-base) var(--ap-motion-ease-standard)")
    rest.should contain("background-color var(--ap-motion-duration-base) var(--ap-motion-ease-standard)")
    rest.should_not contain("width")
  end

  it "closes busy, success and error to a circle as tall as the button on spring-snappy, fading the label over duration-fast" do
    closed = ShapeTransformationWebSpec.rule(ShapeTransformationWebSpec::CLOSED)
    closed.should contain("clip-path: inset(0 calc(50% - var(--ap-morph-half, 22px)) round var(--ap-morph-half, 22px))")
    closed.should contain("color: transparent")
    closed.should contain("clip-path var(--ap-motion-spring-snappy-duration) var(--ap-motion-spring-snappy)")
    closed.should contain("color var(--ap-motion-duration-fast) var(--ap-motion-ease-standard)")
    closed.should_not contain("width:")
  end

  it "shows the spinner while busy, turning on the loop-spin token" do
    busy = ShapeTransformationWebSpec.rule(%(#{ShapeTransformationWebSpec::SELECTOR}[data-ap-state="busy"]::after))
    busy.should contain("opacity: 1")
    busy.should contain("border-radius: 50%")
    busy.should contain("animation: ap-shape-transformation-spin var(--ap-motion-loop-spin) linear infinite")
  end

  it "takes the success color, pops from 0.92 on spring-snappy and draws the check in on spring-smooth" do
    ShapeTransformationWebSpec.rule(%(#{ShapeTransformationWebSpec::SELECTOR}[data-ap-state="success"])).should contain("background-color: var(--ap-color-success)")
    check = ShapeTransformationWebSpec.rule(%(#{ShapeTransformationWebSpec::SELECTOR}[data-ap-state="success"]::after))
    # A stroked check path is the mask; the fill sweeps across it on
    # spring-smooth, from the base 0% width to the full check.
    check.should contain("mask: url(\"data:image/svg+xml")
    check.should contain("background-size: 100% 100%")
    check.should contain("background-size var(--ap-motion-spring-smooth-duration) var(--ap-motion-spring-smooth)")
    ShapeTransformationWebSpec.rule(%(#{ShapeTransformationWebSpec::SELECTOR}::after)).should contain("background-size: 0% 100%")
    check.should contain("opacity var(--ap-motion-duration-fast) var(--ap-motion-ease-out)")
    pop = ShapeTransformationWebSpec.rule(%(#{ShapeTransformationWebSpec::SELECTOR}[data-ap-morph-pop="pop"][data-ap-state="success"]))
    pop.should contain("animation: ap-shape-transformation-pop var(--ap-motion-spring-snappy-duration) var(--ap-motion-spring-snappy)")
    ShapeTransformationWebSpec.section.should contain("from { transform: scale(0.92); }")
  end

  it "returns from an error on ease-standard over duration-fast, inside the 200 ms error-to-rest maximum" do
    back = ShapeTransformationWebSpec.rule(%(#{ShapeTransformationWebSpec::SELECTOR}[data-ap-outcome="error"]:not([data-ap-state="busy"], [data-ap-state="success"], [data-ap-state="error"])))
    {"clip-path", "color", "background-color", "border-color"}.each do |property|
      back.should contain("#{property} var(--ap-motion-duration-fast) var(--ap-motion-ease-standard)")
    end
    back.should_not contain("spring")
    File.read(File.join(ShapeTransformationWebSpec::REPO_ROOT, "public/js/ap-controls.js")).should contain("el.setAttribute(`${AP_PREFIX}outcome`, to)")
  end

  it "takes the error color with the error mark" do
    ShapeTransformationWebSpec.rule(%(#{ShapeTransformationWebSpec::SELECTOR}[data-ap-state="error"])).should contain("background-color: var(--ap-color-danger)")
    ShapeTransformationWebSpec.rule(%(#{ShapeTransformationWebSpec::SELECTOR}[data-ap-state="error"]::after)).should contain(%(content: "!"))
  end

  it "turns every shape change into the 100 ms fade under Reduce Motion, with no pop" do
    block = ShapeTransformationWebSpec.reduced_motion_block
    block.should contain("clip-path var(--ap-motion-duration-reduced-motion) linear")
    block.should contain("animation: none")
    block.should_not contain("spring-snappy")
    block.should_not contain("ap-shape-transformation-spin")
    block.should_not contain("spring-smooth")
  end
end

describe UI::Effects::ShapeTransformation do
  describe "#initialize" do
    it "keeps the default rest_corner_radius of 8 points" do
      UI::Effects::ShapeTransformation.new.rest_corner_radius.should eq(8.0)
    end

    context "at the boundary: pill_diameter nil, 16 and 96 points; rest_corner_radius 0 and 48 points" do
      it "takes no pill_diameter (nil) as a full pill" do
        UI::Effects::ShapeTransformation.new(pill_diameter: nil).pill_diameter.should be_nil
      end

      it "accepts each edge" do
        UI::Effects::ShapeTransformation.new(pill_diameter: 16.0).pill_diameter.should eq(16.0)
        UI::Effects::ShapeTransformation.new(pill_diameter: 96.0).pill_diameter.should eq(96.0)
        UI::Effects::ShapeTransformation.new(rest_corner_radius: 0.0).rest_corner_radius.should eq(0.0)
        UI::Effects::ShapeTransformation.new(rest_corner_radius: 48.0).rest_corner_radius.should eq(48.0)
      end
    end

    context "just past the boundary: the next float outside, and non-finite values" do
      it "refuses each pill_diameter with InvalidOptionError" do
        [16.0.prev_float, 96.0.next_float, Float64::NAN, Float64::INFINITY, -Float64::INFINITY].each do |diameter|
          expect_raises(UI::Effects::InvalidOptionError, /\AShapeTransformation pill_diameter must be 16\.0 to 96\.0 points, got /) do
            UI::Effects::ShapeTransformation.new(pill_diameter: diameter)
          end
        end
      end

      it "refuses each rest_corner_radius with InvalidOptionError" do
        [0.0.prev_float, 48.0.next_float, Float64::NAN, Float64::INFINITY, -Float64::INFINITY].each do |radius|
          expect_raises(UI::Effects::InvalidOptionError, /\AShapeTransformation rest_corner_radius must be 0\.0 to 48\.0 points, got /) do
            UI::Effects::ShapeTransformation.new(rest_corner_radius: radius)
          end
        end
      end
    end
  end
end
