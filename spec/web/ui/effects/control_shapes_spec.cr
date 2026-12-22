require "../../spec_helper"
require "../../../../src/ui"

# Control shape and indicator motion (BUILD_PLAN C6b) on the web and in
# Crystal: the press squeeze and lit button effects, the connected and
# gliding segmented controls, the split button and the expressive switch;
# their HTML, their native fallbacks, and the CSS that times each state from
# the motion tokens (two curves per press, the Reduce Motion block). The
# native half is spec/native_macos/control_shapes_spec.cr and the Swift
# package's ControlShapeEffectsTests, ExpressiveSwitchTests,
# SegmentedAndSplitTests and ShapeMorphTests.
module ControlShapesWebSpec
  REPO_ROOT   = File.expand_path("../../../..", __DIR__)
  EFFECTS_CSS = File.read(File.join(REPO_ROOT, "public/css/ap-effects.css"))

  def self.render(view : UI::View) : String
    UI::Web::Renderer.new.render(view)
  end

  # The C6b part of ap-effects.css.
  def self.control_shapes_css : String
    start = EFFECTS_CSS.index("Control shape and indicator motion (BUILD_PLAN C6b)") || raise "ap-effects.css has no C6b section"
    EFFECTS_CSS[start..]
  end

  # The declarations of the first rule whose selector list is exactly
  # *selector*, inside the C6b section.
  def self.rule(selector : String, within css : String = control_shapes_css) : String
    start = css.index("\n#{selector} {") || raise "no rule for #{selector}"
    body_start = css.index("{", start) || raise "no body for #{selector}"
    body_end = css.index("\n}", body_start) || raise "unclosed rule for #{selector}"
    css[body_start + 1...body_end]
  end

  # The C6b Reduce Motion block.
  def self.reduced_motion_block : String
    start = control_shapes_css.index("@media (prefers-reduced-motion: reduce)") || raise "no C6b Reduce Motion block"
    control_shapes_css[start..]
  end
end

describe UI::Effects::PressSqueeze do
  it "runs on the render server and cross-fades under Reduce Motion" do
    UI::Effects::PressSqueeze.runs_on.should eq(UI::Effect::RunsOn::RenderServer)
    UI::Effects::PressSqueeze.new.reduced_motion_form.should eq(UI::Effect::ReducedMotionForm::CrossFade)
  end

  it "defaults to the design guide's 0.97 press scale and rejects a scale outside 0.85 to 0.99" do
    UI::Effects::PressSqueeze.new.scale.should eq(0.97)
    expect_raises(UI::Effects::InvalidOptionError, /0.85 to 0.99/) { UI::Effects::PressSqueeze.new(scale: 0.5) }
    expect_raises(UI::Effects::InvalidOptionError) { UI::Effects::PressSqueeze.new(scale: 1.0) }
  end

  it "writes its name and scale on the element" do
    html = ControlShapesWebSpec.render(UI::Button.new("Hold").with_effect(UI::Effects::PressSqueeze.new(scale: 0.94)))
    html.should contain(%(data-ap-effect="press-squeeze"))
    html.should contain("--ap-squeeze-scale: 0.94")
  end

  it "presses in on spring-interactive and releases on spring-snappy (two curves)" do
    release = ControlShapesWebSpec.rule(%([data-ap-effect~="press-squeeze"]))
    release.should contain("scale var(--ap-motion-spring-snappy-duration) var(--ap-motion-spring-snappy)")
    press = ControlShapesWebSpec.rule(%([data-ap-effect~="press-squeeze"]:active:not(:disabled)))
    press.should contain("scale: var(--ap-squeeze-scale, 0.97)")
    press.should contain("transition: scale var(--ap-motion-spring-interactive-duration) var(--ap-motion-spring-interactive)")
  end

  it "shows part of the press in the first frame: spring-interactive moves before 16 ms" do
    spring = UI::Motion.spring_interactive
    first_frame = spring.position(1.0 / 60.0)
    first_frame.should be > 0.1
    spring.seconds_to_reach(0.9).should be < 0.1
  end

  it "dims instead of shrinking under Reduce Motion" do
    block = ControlShapesWebSpec.reduced_motion_block
    block.should contain("scale: none")
    block.should contain("opacity: 0.85")
    block.should contain("var(--ap-motion-duration-reduced-motion)")
  end
end

describe UI::Effects::LitButton do
  it "runs on the render server and draws past its element" do
    UI::Effects::LitButton.runs_on.should eq(UI::Effect::RunsOn::RenderServer)
    UI::Effects::LitButton.new.web_attributes.draws_past_host?.should be_true
  end

  it "writes the radius, and the color only when one is given" do
    plain = ControlShapesWebSpec.render(UI::Button.new("Get started").with_effect(UI::Effects::LitButton.new))
    plain.should contain(%(data-ap-effect="lit-button"))
    plain.should contain("--ap-lit-radius: 10.0px")
    plain.should_not contain("--ap-lit-color")
    tinted = UI::Effects::LitButton.new(color: UI::Color.new(r: 0.36, g: 0.36, b: 0.94))
    ControlShapesWebSpec.render(UI::Button.new("Buy").with_effect(tinted)).should contain("--ap-lit-color: rgb(92 92 240 / 1.0)")
  end

  it "rejects a corner radius past 32 points" do
    expect_raises(UI::Effects::InvalidOptionError) { UI::Effects::LitButton.new(corner_radius: 40.0) }
  end

  it "stacks the four layers of light at rest and flips them in the first frame on press" do
    rest = ControlShapesWebSpec.rule(%(button[data-ap-effect~="lit-button"],\n[data-ap-effect~="lit-button"]))
    rest.should contain("inset 0 1px 0 rgb(255 255 255 / 0.35)")
    rest.should contain("inset 0 -2px 0 rgb(0 0 0 / 0.2)")
    rest.should contain("0 1px 2px rgb(0 0 0 / 0.4)")
    rest.should contain("0 8px 24px -6px")
    rest.should contain("box-shadow var(--ap-motion-duration-fast) var(--ap-motion-ease-out)")
    pressed = ControlShapesWebSpec.rule(%(button[data-ap-effect~="lit-button"]:active:not(:disabled),\n[data-ap-effect~="lit-button"]:active:not(:disabled)))
    pressed.should contain("box-shadow: inset 0 2px 4px rgb(0 0 0 / 0.27)")
    pressed.should contain("translate: 0 1px")
    # The pressed transition names only the sink, so the light lands at once.
    pressed.should_not contain("box-shadow var(")
    pressed.should contain("translate var(--ap-motion-spring-interactive-duration) var(--ap-motion-spring-interactive)")
  end

  it "flips the gradient at once on press and fades it back over duration-fast on release" do
    css = File.read(File.join(__DIR__, "../../../../public/css/ap-effects.css"))
    css.should contain(%(@property --ap-lit-stop-top {\n  syntax: "<color>";))
    css.should contain(%(@property --ap-lit-stop-bottom {\n  syntax: "<color>";))
    rest = ControlShapesWebSpec.rule(%(button[data-ap-effect~="lit-button"],\n[data-ap-effect~="lit-button"]))
    rest.should contain("background: linear-gradient(var(--ap-lit-stop-top), var(--ap-lit-stop-bottom))")
    rest.should contain("--ap-lit-stop-top var(--ap-motion-duration-fast) var(--ap-motion-ease-out)")
    rest.should contain("--ap-lit-stop-bottom var(--ap-motion-duration-fast) var(--ap-motion-ease-out)")
    pressed = ControlShapesWebSpec.rule(%(button[data-ap-effect~="lit-button"]:active:not(:disabled),\n[data-ap-effect~="lit-button"]:active:not(:disabled)))
    pressed.should contain("--ap-lit-stop-top: var(--ap-lit-fill)")
    pressed.should contain("--ap-lit-stop-bottom: var(--ap-lit-top)")
    pressed.should_not contain("--ap-lit-stop-top var(")
  end
end

describe "UI::SegmentedControl styles" do
  it "keeps the platform control by default" do
    html = ControlShapesWebSpec.render(UI::SegmentedControl.new(["Day", "Week"]))
    html.should_not contain("data-ap-segmented-style")
  end

  it "writes the connected style as radio inputs in labels" do
    control = UI::SegmentedControl.new(["Day", "Week", "Month"], 1)
    control.style = UI::SegmentedControlStyle::Connected
    control.accessibility_label = "Range"
    html = ControlShapesWebSpec.render(control)
    html.should contain(%(role="radiogroup"))
    html.should contain(%(data-ap-segmented-style="connected"))
    html.should contain(%(aria-label="Range"))
    html.scan(/type="radio"/).size.should eq(3)
    html.should contain(%(value="1" checked="checked"))
    html.should_not contain("data-ap-segment-indicator")
  end

  it "gives the gliding style one indicator and the same group name to every radio" do
    control = UI::SegmentedControl.new(["Monthly", "Yearly", "Team"])
    control.style = UI::SegmentedControlStyle::Gliding
    html = ControlShapesWebSpec.render(control)
    html.scan(/data-ap-segment-indicator/).size.should eq(1)
    names = html.scan(/name="([^"]+)"/).map(&.[1]).uniq
    names.size.should eq(1)
  end

  it "renders the same HTML for the same tree (render-order ids)" do
    build = -> do
      row = UI::VStack.new
      first = UI::SegmentedControl.new(["A", "B"])
      first.style = UI::SegmentedControlStyle::Gliding
      second = UI::SegmentedControl.new(["C", "D"])
      second.style = UI::SegmentedControlStyle::Connected
      row << first
      row << second
      row
    end
    html = ControlShapesWebSpec.render(build.call)
    html.should eq(ControlShapesWebSpec.render(build.call))
    html.scan(/name="([^"]+)"/).map(&.[1]).uniq.size.should eq(2)
    html.scan(/id="segments"/).size.should eq(1)
    reused = UI::Web::Renderer.new
    reused.render(build.call).should eq(reused.render(build.call))
  end

  it "rounds the selected connected segment into a pill and tightens a pressed one on spring-interactive" do
    css = ControlShapesWebSpec.control_shapes_css
    ControlShapesWebSpec.rule(%([data-ap-segmented-style="connected"] > [data-ap-segment]:has(:checked))).should contain("--ap-segment-inner: var(--ap-control-round)")
    # A radius past half the height is clamped, so the morph runs to the drawn half height.
    ControlShapesWebSpec.rule("[data-ap-segmented-style]").should contain("--ap-control-round: calc(var(--ap-touch-target-min, 44px) / 2)")
    css.should_not contain("--ap-segment-inner: 9999px")
    pressed = ControlShapesWebSpec.rule(%([data-ap-segmented-style="connected"] > [data-ap-segment]:active))
    pressed.should contain("--ap-segment-inner: 4px")
    pressed.should contain("border-radius var(--ap-motion-spring-interactive-duration) var(--ap-motion-spring-interactive)")
    css.should contain("border-radius var(--ap-motion-spring-snappy-duration) var(--ap-motion-spring-snappy)")
  end

  it "anchors the gliding indicator to the checked segment and glides on spring-snappy, with a fallback" do
    indicator = ControlShapesWebSpec.rule(%([data-ap-segmented-style="gliding"] > [data-ap-segment-indicator]))
    indicator.should contain("position-anchor: --ap-segment")
    indicator.should contain("left var(--ap-motion-spring-snappy-duration) var(--ap-motion-spring-snappy)")
    ControlShapesWebSpec.control_shapes_css.should contain("@supports not (anchor-name: --ap-segment)")
    ControlShapesWebSpec.rule(%([data-ap-segmented-style="gliding"])).should contain("anchor-scope: --ap-segment")
  end
end

describe UI::SplitButton do
  it "writes a pill of two buttons and a popover menu anchored to it" do
    split = UI::SplitButton.new("Save") { }
    split.add_item("Save as…") { }
    split.add_item("Delete", is_destructive: true) { }
    html = ControlShapesWebSpec.render(split)
    html.should contain(%(data-component="split-button"))
    html.should contain(%(data-ap-split-part="primary" data-action="click">Save</button>))
    menu_id = html.match(/popovertarget="([^"]+)"/).try(&.[1]) || fail "no popovertarget"
    html.should contain(%(id="#{menu_id}" popover="auto" role="menu"))
    html.should contain("anchor-name: --#{menu_id}")
    html.should contain("position-anchor: --#{menu_id}")
    html.should contain(%(aria-label="More options for Save"))
    html.should contain(%(aria-haspopup="menu"))
    html.scan(/role="menuitem"/).size.should eq(2)
    html.should contain(%(data-destructive="true"))
  end

  it "keeps the menu on screen, turns the chevron and rounds the menu half while open" do
    css = ControlShapesWebSpec.control_shapes_css
    ControlShapesWebSpec.rule("[data-ap-split-menu]").should contain("position-try-fallbacks: flip-block, flip-inline")
    ControlShapesWebSpec.rule(%([data-ap-split]:has(+ :popover-open) > [data-ap-split-part="menu"])).should contain("--ap-split-inner: var(--ap-control-round)")
    ControlShapesWebSpec.rule("[data-ap-split]:has(+ :popover-open) [data-ap-chevron]").should contain("rotate: 225deg")
    css.should contain("rotate var(--ap-motion-spring-snappy-duration) var(--ap-motion-spring-snappy)")
  end

  it "builds a valid anchor name from any view id, keeping the real id on the menu" do
    split = UI::SplitButton.new("Save") { }
    split.id = "save.as:v2"
    html = ControlShapesWebSpec.render(split)
    html.should contain(%(id="save.as:v2-menu"))
    html.should contain("anchor-name: --save_as_v2-menu")
    html.should contain("position-anchor: --save_as_v2-menu")
  end

  it "falls back to a button and a pull-down menu button on other renderers" do
    split = UI::SplitButton.new("Save")
    split.add_item("Export")
    row = split.fallback_view
    row.should be_a(UI::HStack)
    children = row.as(UI::HStack).children
    children[0].as(UI::Button).label.should eq("Save")
    menu = children[1].as(UI::MenuButton)
    menu.is_pull_down.should be_true
    menu.items.map(&.label).should eq(["Export"])
  end
end

describe "UI::ToggleStyle::Expressive" do
  it "writes a switch-role checkbox inside a label row that is the 44-point hit area" do
    toggle = UI::Toggle.new("Wi-Fi", true)
    toggle.style = UI::ToggleStyle::Expressive
    html = ControlShapesWebSpec.render(toggle)
    html.should contain(%(<label data-component="toggle"))
    html.should contain("min-height: 44")
    html.should contain(%(role="switch" data-ap-toggle-style="expressive" checked="checked"))
    html.should_not contain("width: 42px")
  end

  it "keeps the default switch unchanged" do
    html = ControlShapesWebSpec.render(UI::Toggle.new("Wi-Fi"))
    html.should_not contain("data-ap-toggle-style")
  end

  it "draws three thumb sizes: 16 off, 24 on, 28 while pressed" do
    ControlShapesWebSpec.rule(%(input[data-ap-toggle-style="expressive"]::before)).should contain("width: 16px")
    ControlShapesWebSpec.rule(%(input[data-ap-toggle-style="expressive"]:checked::before)).should contain("width: 24px")
    pressed = ControlShapesWebSpec.rule(%(input[data-ap-toggle-style="expressive"]:active:not(:disabled)::before))
    pressed.should contain("width: 28px")
    pressed.should contain("width var(--ap-motion-spring-interactive-duration) var(--ap-motion-spring-interactive)")
  end

  it "slides back on spring-smooth over duration-slow and shows the error color after a failure" do
    css = ControlShapesWebSpec.control_shapes_css
    css.should contain(%([data-ap-state="error"] input[data-ap-toggle-style="expressive"]))
    css.should contain("left var(--ap-motion-duration-slow) var(--ap-motion-spring-smooth)")
    css.should contain("border-color: var(--ap-color-danger)")
  end
end

describe "C6b motion CSS" do
  it "names a motion token for every duration and curve" do
    css = ControlShapesWebSpec.control_shapes_css
    css.scan(/transition:[^;]*;/m).each do |match|
      declaration = match[0]
      declaration.should_not match(/\d+m?s\b/)
      declaration.should_not contain("cubic-bezier(")
    end
  end

  it "uses no script: every C6b control is HTML and CSS" do
    ControlShapesWebSpec.control_shapes_css.should_not contain("registerEffect")
  end
end

describe UI::Effects::PressSqueeze do
  describe "#initialize" do
    it "keeps the default scale of 0.97" do
      UI::Effects::PressSqueeze.new.scale.should eq(0.97)
    end

    context "at the boundary: scale 0.85 and 0.99" do
      it "accepts both edges" do
        UI::Effects::PressSqueeze.new(scale: 0.85).scale.should eq(0.85)
        UI::Effects::PressSqueeze.new(scale: 0.99).scale.should eq(0.99)
      end
    end

    context "just past the boundary: the next float outside, and non-finite values" do
      it "refuses each with InvalidOptionError" do
        [0.85.prev_float, 0.99.next_float, Float64::NAN, Float64::INFINITY, -Float64::INFINITY].each do |scale|
          expect_raises(UI::Effects::InvalidOptionError, /\APressSqueeze scale must be 0\.85 to 0\.99, got /) do
            UI::Effects::PressSqueeze.new(scale: scale)
          end
        end
      end
    end
  end
end

describe UI::Effects::LitButton do
  describe "#initialize" do
    it "keeps the default corner_radius of 10" do
      UI::Effects::LitButton.new.corner_radius.should eq(10.0)
    end

    context "at the boundary: corner_radius 0 and 32" do
      it "accepts both edges" do
        UI::Effects::LitButton.new(corner_radius: 0.0).corner_radius.should eq(0.0)
        UI::Effects::LitButton.new(corner_radius: 32.0).corner_radius.should eq(32.0)
      end
    end

    context "just past the boundary: the next float outside, and non-finite values" do
      it "refuses each with InvalidOptionError" do
        [0.0.prev_float, 32.0.next_float, Float64::NAN, Float64::INFINITY, -Float64::INFINITY].each do |corner_radius|
          expect_raises(UI::Effects::InvalidOptionError, /\ALitButton corner_radius must be 0\.0 to 32\.0, got /) do
            UI::Effects::LitButton.new(corner_radius: corner_radius)
          end
        end
      end
    end
  end
end
