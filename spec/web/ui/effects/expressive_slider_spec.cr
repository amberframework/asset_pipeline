require "../../spec_helper"
require "../../../../src/ui"

# The expressive slider (effect survey row 62, BUILD_PLAN C6c) on the web:
# the HTML the renderer writes, the CSS that draws and times each state
# (rest, press, drag, step snap, focus, disabled, error and the revert,
# Reduce Motion), and the ap-controls.js listener that places it. The
# native half is spec/native_macos/expressive_slider_spec.cr and the Swift
# package's ExpressiveSliderTests.
module ExpressiveSliderWebSpec
  REPO_ROOT   = File.expand_path("../../../..", __DIR__)
  EFFECTS_CSS = File.read(File.join(REPO_ROOT, "public/css/ap-effects.css"))
  CONTROLS_JS = File.read(File.join(REPO_ROOT, "public/js/ap-controls.js"))
  TOKENS_CSS  = File.read(File.join(REPO_ROOT, "src/ui/design_tokens/dist/web_tokens.css"))
  WRAPPER     = %([data-ap-slider-style="expressive"])

  def self.expressive(value : Float64 = 60.0, label : String = "") : UI::Slider
    slider = UI::Slider.new(0.0, 100.0, value)
    slider.style = UI::SliderStyle::Expressive
    slider.label = label
    slider
  end

  def self.render(view : UI::View) : String
    UI::Web::Renderer.new.render(view)
  end

  # The C6c row 62 block of ap-effects.css.
  def self.slider_css : String
    start = EFFECTS_CSS.index("/* C6c row 62: expressive slider") || raise "ap-effects.css has no C6c row 62 block"
    finish = EFFECTS_CSS.index("/* C6c row", start + 1) || EFFECTS_CSS.size
    EFFECTS_CSS[start...finish]
  end

  # The row 62 Reduce Motion block.
  def self.reduced_motion_block : String
    css = slider_css
    start = css.index("@media (prefers-reduced-motion: reduce)") || raise "no row 62 Reduce Motion block"
    css[start..]
  end

  # The declarations of the rule whose selector is exactly *selector*.
  def self.rule(selector : String) : String
    css = slider_css
    start = css.index("\n#{selector} {") || raise "no rule for #{selector}"
    body_start = css.index("{", start) || raise "no body for #{selector}"
    body_end = css.index("\n}", body_start) || raise "unclosed rule for #{selector}"
    css[body_start + 1...body_end]
  end

  def self.part(name : String) : String
    "#{WRAPPER} > [data-ap-slider-rail] > #{name}"
  end
end

describe "the expressive slider on the web" do
  describe "HTML" do
    it "writes two tracks and a handle on a rail, placed from --ap-slider-value, under a real range input" do
      html = ExpressiveSliderWebSpec.render(ExpressiveSliderWebSpec.expressive(60.0, "Volume"))
      html.should contain(%(data-ap-slider-style="expressive" style="--ap-slider-value: 60.0%"))
      html.should contain(%(<span data-ap-slider-rail="" aria-hidden="true"><span data-ap-slider-track="active"></span><span data-ap-slider-track="inactive"></span><span data-ap-slider-handle=""></span></span>))
      html.should contain(%(<input type="range" min="0.0" max="100.0" value="60.0" step="any" aria-label="Volume">))
      html.should contain("<span>Volume</span>")
    end

    it "places the value as a percentage of the range" do
      slider = UI::Slider.new(10.0, 30.0, 15.0)
      slider.style = UI::SliderStyle::Expressive
      ExpressiveSliderWebSpec.render(slider).should contain("--ap-slider-value: 25.0%")
    end

    it "marks a stepped slider and gives its input the step" do
      slider = ExpressiveSliderWebSpec.expressive
      slider.step = 10.0
      html = ExpressiveSliderWebSpec.render(slider)
      html.should contain("data-ap-slider-stepped")
      html.should contain(%(step="10.0"))
    end

    it "disables the input of a disabled slider" do
      slider = ExpressiveSliderWebSpec.expressive
      slider.disabled = true
      ExpressiveSliderWebSpec.render(slider).should contain(%(disabled="disabled"))
    end

    it "keeps the browser's range input for the automatic style" do
      html = ExpressiveSliderWebSpec.render(UI::Slider.new(0.0, 100.0, 60.0))
      html.should_not contain("data-ap-slider-style")
      html.should contain(%(type="range"))
    end
  end

  describe "CSS" do
    it "draws the rest look: 16px tracks with 8 and 2 radii, a 4 x 44 handle, 6px gaps and a stop dot" do
      active = ExpressiveSliderWebSpec.rule(ExpressiveSliderWebSpec.part(%([data-ap-slider-track="active"])))
      active.should contain("width: max(0px, calc(var(--ap-slider-value) - 6px));")
      active.should contain("border-radius: 8px 2px 2px 8px;")
      inactive = ExpressiveSliderWebSpec.rule(ExpressiveSliderWebSpec.part(%([data-ap-slider-track="inactive"])))
      inactive.should contain("left: calc(var(--ap-slider-value) + 8px);")
      inactive.should contain("border-radius: 2px 8px 8px 2px;")
      track = ExpressiveSliderWebSpec.rule(ExpressiveSliderWebSpec.part("[data-ap-slider-track]"))
      track.should contain("height: 16px;")
      handle = ExpressiveSliderWebSpec.rule(ExpressiveSliderWebSpec.part("[data-ap-slider-handle]"))
      handle.should contain("left: var(--ap-slider-value);")
      handle.should contain("width: 4px;")
      handle.should contain("height: 44px;")
      handle.should contain("border-radius: 2px;")
      dot = ExpressiveSliderWebSpec.rule(ExpressiveSliderWebSpec.part(%([data-ap-slider-track="inactive"])) + "::after")
      dot.should contain("width: 4px;")
      dot.should contain("right: 6px;")
      ExpressiveSliderWebSpec.rule(%(#{ExpressiveSliderWebSpec::WRAPPER} > [data-ap-slider-rail])).should contain("inset: 0 2px;")
    end

    it "lays the range input over the slider at opacity 0 with a 4px thumb" do
      input = ExpressiveSliderWebSpec.rule(%(#{ExpressiveSliderWebSpec::WRAPPER} > input[type="range"]))
      input.should contain("opacity: 0;")
      input.should contain("inset: 0;")
      ExpressiveSliderWebSpec.rule(%(#{ExpressiveSliderWebSpec::WRAPPER} > input[type="range"]::-webkit-slider-thumb)).should contain("width: 4px;")
    end

    it "narrows the handle to 2px on spring-interactive while pressed and widens it on ease-out" do
      pressed = ExpressiveSliderWebSpec.rule(%(#{ExpressiveSliderWebSpec::WRAPPER}:has(> input:active:not(:disabled)) > [data-ap-slider-rail] > [data-ap-slider-handle]))
      pressed.should contain("width: 2px;")
      pressed.should contain("width var(--ap-motion-spring-interactive-duration) var(--ap-motion-spring-interactive)")
      pressed.should_not contain("left var(")
      ExpressiveSliderWebSpec.rule(ExpressiveSliderWebSpec.part("[data-ap-slider-handle]")).should contain("width var(--ap-motion-duration-fast) var(--ap-motion-ease-out)")
    end

    it "follows the drag one to one: no transition on the tracks' place while held" do
      held = ExpressiveSliderWebSpec.rule(%(#{ExpressiveSliderWebSpec::WRAPPER}:not([data-ap-slider-stepped]):has(> input:active:not(:disabled)) > [data-ap-slider-rail] > [data-ap-slider-track]))
      held.should_not contain("left")
      held.should_not contain("width")
    end

    it "snaps onto a step and a keyboard step on spring-snappy" do
      ExpressiveSliderWebSpec.rule(ExpressiveSliderWebSpec.part("[data-ap-slider-handle]")).should contain("left var(--ap-motion-spring-snappy-duration) var(--ap-motion-spring-snappy)")
      stepped = ExpressiveSliderWebSpec.rule(%(#{ExpressiveSliderWebSpec::WRAPPER}[data-ap-slider-stepped]:has(> input:active:not(:disabled)) > [data-ap-slider-rail] > [data-ap-slider-handle]))
      stepped.should contain("left var(--ap-motion-spring-snappy-duration) var(--ap-motion-spring-snappy)")
    end

    it "rings the handle on keyboard focus and dims a disabled slider to 0.5" do
      ExpressiveSliderWebSpec.rule(%(#{ExpressiveSliderWebSpec::WRAPPER}:has(> input:focus-visible) > [data-ap-slider-rail] > [data-ap-slider-handle])).should contain("outline: 2px solid var(--ap-color-border-focus);")
      ExpressiveSliderWebSpec.rule(%(#{ExpressiveSliderWebSpec::WRAPPER}:has(> input:disabled))).should contain("opacity: 0.5;")
    end

    it "springs back on spring-smooth over duration-slow in the error state, in the error color" do
      handle = ExpressiveSliderWebSpec.rule(%(#{ExpressiveSliderWebSpec::WRAPPER}:has(> input[data-ap-state="error"]) > [data-ap-slider-rail] > [data-ap-slider-handle]))
      handle.should contain("left var(--ap-motion-duration-slow) var(--ap-motion-spring-smooth)")
      tracks = ExpressiveSliderWebSpec.rule(%(#{ExpressiveSliderWebSpec::WRAPPER}:has(> input[data-ap-state="error"]) > [data-ap-slider-rail] > [data-ap-slider-track]))
      tracks.should contain("width var(--ap-motion-duration-slow) var(--ap-motion-spring-smooth)")
      tracks.should contain("left var(--ap-motion-duration-slow) var(--ap-motion-spring-smooth)")
      ExpressiveSliderWebSpec.rule(%(#{ExpressiveSliderWebSpec::WRAPPER}:has(> input[data-ap-state="error"]) > [data-ap-slider-rail] > [data-ap-slider-track="active"])).should contain("background: var(--ap-color-danger);")
      ExpressiveSliderWebSpec.rule(%(#{ExpressiveSliderWebSpec::WRAPPER} > .ap-control-message)).should contain("top: 100%;")
      # duration-slow is 420 ms: at least 300 ms of motion, done by 500 ms.
      ExpressiveSliderWebSpec::TOKENS_CSS.should contain("--ap-motion-duration-slow: 420ms;")
    end

    it "cross-fades the press narrow and the revert under Reduce Motion, with no slide" do
      block = ExpressiveSliderWebSpec.reduced_motion_block
      moves = block[0, block.index("@keyframes") || block.size]
      moves.should_not contain("left var(")
      moves.should_not contain("width var(")
      moves.should contain(%(:has(> input[data-ap-state="error"]) > [data-ap-slider-rail] {\n    animation: ap-slider-revert-fade var(--ap-motion-duration-reduced-motion) linear;))
      moves.should contain("animation: ap-slider-press-fade var(--ap-motion-duration-reduced-motion) linear;")
      block.should contain("@keyframes ap-slider-revert-fade {\n  from { opacity: 0; }")
    end

    it "uses only motion tokens, which Reduce Motion collapses to the 100 ms move" do
      css = ExpressiveSliderWebSpec.slider_css
      css.scan(/\d+ms/).should be_empty
      reduced = ExpressiveSliderWebSpec::TOKENS_CSS[(ExpressiveSliderWebSpec::TOKENS_CSS.index("@media (prefers-reduced-motion: reduce)") || raise "no Reduce Motion tokens")..]
      {"--ap-motion-duration-slow: 100ms;", "--ap-motion-spring-smooth-duration: 100ms;",
       "--ap-motion-spring-snappy-duration: 100ms;", "--ap-motion-spring-interactive-duration: 100ms;"}.each do |token|
        reduced.should contain(token)
      end
    end
  end

  describe "ap-controls.js" do
    it "copies the range value into --ap-slider-value on input and when the lifecycle writes a value back" do
      js = ExpressiveSliderWebSpec::CONTROLS_JS
      js.should contain("// C6c row 62: expressive slider")
      js.should contain(%q{input.parentElement.style.setProperty("--ap-slider-value"})
      js.should contain("event.target.matches(EXPRESSIVE_SLIDER_INPUT)) showSliderValue(event.target)")
      write_value = js[(js.index("function writeValue(el, value)") || raise "no writeValue")..]
      write_value[0, write_value.index("\n}\n") || 0].should contain("showSliderValue(el)")
    end
  end
end

describe "UI::Web::Renderer expressive slider position" do
  it "places the handle at the value's share of the range" do
    ExpressiveSliderWebSpec.render(ExpressiveSliderWebSpec.expressive(50.0)).should contain("--ap-slider-value: 50.0%")
  end

  context "at the boundary: the minimum and the maximum" do
    it "places the handle at 0% and 100%" do
      ExpressiveSliderWebSpec.render(ExpressiveSliderWebSpec.expressive(0.0)).should contain("--ap-slider-value: 0.0%")
      ExpressiveSliderWebSpec.render(ExpressiveSliderWebSpec.expressive(100.0)).should contain("--ap-slider-value: 100.0%")
    end
  end

  context "just past the boundary: the smallest written step outside either end, a whole unit outside, and an empty or reversed range" do
    it "holds the handle at 0% and 100%" do
      [-0.001, -1.0].each do |value|
        ExpressiveSliderWebSpec.render(ExpressiveSliderWebSpec.expressive(value)).should contain("--ap-slider-value: 0.0%")
      end
      [100.001, 101.0].each do |value|
        ExpressiveSliderWebSpec.render(ExpressiveSliderWebSpec.expressive(value)).should contain("--ap-slider-value: 100.0%")
      end
    end

    it "places the handle at 0% when the maximum is not above the minimum" do
      slider = UI::Slider.new(5.0, 5.0, 5.0)
      slider.style = UI::SliderStyle::Expressive
      ExpressiveSliderWebSpec.render(slider).should contain("--ap-slider-value: 0%")
    end

    it "places the handle at 0% when the maximum is below the minimum" do
      slider = UI::Slider.new(10.0, 5.0, 7.0)
      slider.style = UI::SliderStyle::Expressive
      ExpressiveSliderWebSpec.render(slider).should contain("--ap-slider-value: 0%")
    end
  end
end
