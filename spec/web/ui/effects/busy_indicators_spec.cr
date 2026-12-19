require "../../spec_helper"
require "../../../../src/ui"

# The busy indicators (BUILD_PLAN C4) on the web and in Crystal: each effect's
# options, web attributes and declared forms; each view's HTML and its
# native fallback; the motion CSS (compositor-only loops, token timing, the
# Reduce Motion block); and the script ap-controls.js adds. The native half
# is spec/native_macos/busy_indicators_spec.cr and the Swift package's
# BusyIndicatorTests.
module BusyIndicatorsWebSpec
  REPO_ROOT   = File.expand_path("../../../..", __DIR__)
  EFFECTS_CSS = File.read(File.join(REPO_ROOT, "public/css/ap-effects.css"))
  CONTROLS_JS = File.read(File.join(REPO_ROOT, "public/js/ap-controls.js"))

  LIST_OF_LOOP_EFFECTS = {"sweeping-shimmer", "flowing-gradient", "pulse-ring", "dot-ring", "marquee-scroll"}

  def self.render(view : UI::View) : String
    UI::Web::Renderer.new.render(view)
  end

  # The body of each `@keyframes ap-*` block, by name.
  def self.keyframes : Hash(String, String)
    found = {} of String => String
    EFFECTS_CSS.scan(/@keyframes (ap-[a-z-]+) \{(.*?)\n\}/m) { |match| found[match[1]] = match[2] }
    found
  end

  # The `@media (prefers-reduced-motion: reduce)` block.
  def self.reduced_motion_block : String
    start = EFFECTS_CSS.index("@media (prefers-reduced-motion: reduce)") || raise "ap-effects.css has no Reduce Motion block"
    EFFECTS_CSS[start..]
  end
end

describe UI::Effects do
  describe "declarations" do
    it "runs every busy indicator on the render server" do
      list_of_names = UI::Effect.list_of_declarations.select(&.runs_on.render_server?).map(&.effect_type_name)
      {"SweepingShimmer", "FlowingGradient", "PulseRing", "DotRing", "StaggeredEntrance", "MarqueeScroll"}.each do |name|
        list_of_names.should contain("UI::Effects::#{name}")
      end
    end

    it "stops every loop under Reduce Motion except the spinner, and cross-fades the entrance" do
      UI::Effects::SweepingShimmer.new.reduced_motion_form.should eq(UI::Effect::ReducedMotionForm::Stop)
      UI::Effects::FlowingGradient.new.reduced_motion_form.should eq(UI::Effect::ReducedMotionForm::Stop)
      UI::Effects::PulseRing.new.reduced_motion_form.should eq(UI::Effect::ReducedMotionForm::Stop)
      UI::Effects::MarqueeScroll.new.reduced_motion_form.should eq(UI::Effect::ReducedMotionForm::Stop)
      UI::Effects::DotRing.new.reduced_motion_form.should eq(UI::Effect::ReducedMotionForm::Continue)
      UI::Effects::StaggeredEntrance.new.reduced_motion_form.should eq(UI::Effect::ReducedMotionForm::CrossFade)
    end

    it "documents a Linux static look and GTK technique for each" do
      [UI::Effects::SweepingShimmer.new, UI::Effects::FlowingGradient.new, UI::Effects::PulseRing.new,
       UI::Effects::DotRing.new, UI::Effects::StaggeredEntrance.new, UI::Effects::MarqueeScroll.new].each do |effect|
        effect.linux_fallback.static_look.should_not be_empty
        effect.linux_fallback.gtk_technique.should contain("GTK")
      end
    end
  end

  describe "options" do
    it "rejects values outside each option's range" do
      expect_raises(UI::Effects::InvalidOptionError, /band_width_fraction/) { UI::Effects::SweepingShimmer.new(band_width_fraction: 0.95) }
      expect_raises(UI::Effects::InvalidOptionError, /2 to 6 colors/) { UI::Effects::FlowingGradient.new(list_of_colors: [UI::Color.new(r: 0.0, g: 0.0, b: 0.0)]) }
      expect_raises(UI::Effects::InvalidOptionError, /ring_scale/) { UI::Effects::PulseRing.new(ring_scale: 1.2) }
      expect_raises(UI::Effects::InvalidOptionError, /dot_count/) { UI::Effects::DotRing.new(dot_count: 3) }
      expect_raises(UI::Effects::InvalidOptionError, /offset_points/) { UI::Effects::StaggeredEntrance.new(offset_points: 30.0) }
    end

    it "compares effects by their options" do
      UI::Effects::PulseRing.new(ring_scale: 2.0).should eq(UI::Effects::PulseRing.new(ring_scale: 2.0))
      UI::Effects::PulseRing.new(ring_scale: 2.0).should_not eq(UI::Effects::PulseRing.new(ring_scale: 3.0))
      UI::Effects::SweepingShimmer.new(trigger: :while_busy).should_not eq(UI::Effects::SweepingShimmer.new)
    end
  end

  describe "web attributes" do
    it "writes each effect's name and custom properties" do
      UI::Effects::SweepingShimmer.new(band_width_fraction: 0.25).web_attributes.list_of_custom_properties.map(&.to_css).should eq(["--ap-shimmer-band: 25%"])
      UI::Effects::PulseRing.new.web_attributes.effect_name.should eq("pulse-ring")
      gradient = UI::Effects::FlowingGradient.new(list_of_colors: [UI::Color.new(r: 1.0, g: 0.0, b: 0.0), UI::Color.new(r: 0.0, g: 0.0, b: 1.0)])
      gradient.css_gradient.should eq("linear-gradient(90deg, rgb(255 0 0 / 1.0), rgb(0 0 255 / 1.0), rgb(255 0 0 / 1.0))")
    end

    it "marks a busy-trigger loop with the pseudo-element it draws on, so its CSS waits for busy" do
      html = BusyIndicatorsWebSpec.render(UI::Button.new("Sync").with_effect(UI::Effects::SweepingShimmer.new(trigger: :while_busy)))
      html.should contain(%(data-ap-loop-after="busy"))
      pulse = BusyIndicatorsWebSpec.render(UI::Button.new("Live").with_effect(UI::Effects::PulseRing.new(trigger: :while_busy)))
      pulse.should contain(%(data-ap-loop-before="busy"))
      BusyIndicatorsWebSpec.render(UI::Skeleton.new).should_not contain("data-ap-loop")
    end

    it "refuses a pulse ring on a view whose shimmer or flow clips it, naming the parent-view fix" do
      expect_raises(UI::Effect::ConflictingWebEffectsError, /pulse-ring draws past the element's box, which flowing-gradient clips on the web; put pulse-ring on a parent view/) do
        BusyIndicatorsWebSpec.render(UI::ThinkingBar.new.with_effect(UI::Effects::PulseRing.new))
      end
      expect_raises(UI::Effect::ConflictingWebEffectsError, /sweeping-shimmer clips/) do
        BusyIndicatorsWebSpec.render(UI::Button.new("Sync").with_effect(UI::Effects::SweepingShimmer.new).with_effect(UI::Effects::PulseRing.new))
      end
    end

    it "animates the pulse ring on ::before and the shimmer and flow on ::after" do
      css = BusyIndicatorsWebSpec::EFFECTS_CSS
      css.should match(/\[data-ap-effect~="pulse-ring"\]::before \{[^}]*animation: ap-pulse-ring /)
      css.should match(/\[data-ap-effect~="sweeping-shimmer"\]::after \{[^}]*animation: ap-sweeping-shimmer /)
      css.should match(/\[data-ap-effect~="flowing-gradient"\]::after \{[^}]*animation: ap-flowing-gradient /)
    end

    it "draws the dot ring loader round, so a pulse ring added to it is round too" do
      BusyIndicatorsWebSpec.render(UI::DotRingLoader.new(diameter: 28.0)).should contain("width: 28px; height: 28px; border-radius: 50%")
    end

    it "gives a pulse ring on a view without a fill the color it is given" do
      ring = UI::Effects::PulseRing.new(color: UI::Color.new(r: 1.0, g: 0.0, b: 0.0))
      html = BusyIndicatorsWebSpec.render(UI::DotRingLoader.new.with_effect(ring))
      html.should contain("dot-ring pulse-ring")
      html.should contain("--ap-pulse-color: rgb(255 0 0 / 1.0)")
      html.should contain(%(data-ap-pulse-fill="color"))
      BusyIndicatorsWebSpec::EFFECTS_CSS.should match(/\[data-ap-pulse-fill="color"\]::before \{\s*background: var\(--ap-pulse-color\);/)
      BusyIndicatorsWebSpec.render(UI::Circle.new(size: 10.0).with_effect(UI::Effects::PulseRing.new)).should_not contain("data-ap-pulse-fill")
    end

    it "refuses two effects on one view that draw on the same pseudo-element" do
      view = UI::Skeleton.new.with_effect(UI::Effects::FlowingGradient.new)
      expect_raises(UI::Effect::ConflictingWebEffectsError, /sweeping-shimmer and flowing-gradient/) do
        BusyIndicatorsWebSpec.render(view)
      end
    end
  end
end

describe UI::Effect::DataAttribute do
  it "accepts a data-ap- name with a kebab-case value" do
    attribute = UI::Effect::DataAttribute.new("data-ap-loop", "busy")
    attribute.attribute_name.should eq("data-ap-loop")
  end

  it "refuses names outside data-ap-, the runtime's own names, and values that could break out" do
    expect_raises(UI::Effect::InvalidWebAttributeError) { UI::Effect::DataAttribute.new("onclick", "busy") }
    expect_raises(UI::Effect::InvalidWebAttributeError) { UI::Effect::DataAttribute.new("data-ap-state", "busy") }
    expect_raises(UI::Effect::InvalidWebAttributeError) { UI::Effect::DataAttribute.new("data-ap-loop", %(busy" onmouseover="x)) }
  end
end

describe "busy indicator views on the web" do
  it "renders a skeleton as one busy status element carrying the shimmer" do
    html = BusyIndicatorsWebSpec.render(UI::Skeleton.new(shape: :circle, width: 40.0))
    html.should contain(%(data-component="skeleton"))
    html.should contain(%(role="status"))
    html.should contain(%(aria-busy="true"))
    html.should contain(%(aria-label="Loading"))
    html.should contain(%(data-ap-effect="sweeping-shimmer"))
    html.should contain("width: 40px")
    html.should contain("height: 40px")
    html.should contain("border-radius: 20px")
  end

  it "builds a text block whose last line is shorter" do
    block = UI::Skeleton.text_block(line_count: 3, width: 300.0)
    widths = block.children.map(&.as(UI::Skeleton).width)
    widths.should eq([300.0, 300.0, 180.0])
  end

  it "puts a status dot's ring on the dot and keeps the label readable" do
    html = BusyIndicatorsWebSpec.render(UI::StatusDot.new("Deploying <prod>", tone: :busy))
    html.should contain(%(data-tone="busy"))
    html.should match(/<span aria-hidden="true" style="[^"]*background: rgb\(245 158 11 \/ 1.0\)[^"]*" data-ap-effect="pulse-ring">/)
    html.should contain("Deploying &lt;prod&gt;")
  end

  it "gives an offline dot no ring unless asked" do
    BusyIndicatorsWebSpec.render(UI::StatusDot.new("Away", tone: :offline)).should_not contain("pulse-ring")
    BusyIndicatorsWebSpec.render(UI::StatusDot.new("Away", tone: :offline, pulses: true)).should contain("pulse-ring")
  end

  it "renders the thinking bar as a busy progress bar with its gradient" do
    html = BusyIndicatorsWebSpec.render(UI::ThinkingBar.new(width: 360.0))
    html.should contain(%(role="progressbar"))
    html.should contain(%(aria-busy="true"))
    html.should contain("--ap-flow-gradient: linear-gradient(90deg, rgb(66 133 244 / 1.0)")
    html.should contain(%(data-ap-effect="flowing-gradient"))
  end

  it "writes the dot ring loader's dots with their indices" do
    html = BusyIndicatorsWebSpec.render(UI::DotRingLoader.new(diameter: 32.0, dot_count: 10))
    html.scan(/class="ap-dot-ring__dot" style="--ap-dot-index: (\d+)"/).map(&.[1].to_i).should eq((0...10).to_a)
    html.should contain("--ap-dot-count: 10")
    html.should contain("--ap-ring-size: 32px")
  end

  it "keeps the dot ring turning under Reduce Motion and lets a pulse ring stop" do
    ring = BusyIndicatorsWebSpec.render(UI::DotRingLoader.new(diameter: 32.0, dot_count: 10))
    ring.should contain(%(data-ap-effect="dot-ring" data-ap-reduced-motion="continue"))
    ring.scan(%(--ap-dot-index: 0" data-ap-reduced-motion="continue")).size.should eq(1)
    BusyIndicatorsWebSpec.render(UI::StatusDot.new("Deploying", tone: :busy)).should_not contain("data-ap-reduced-motion")
  end

  it "writes the marquee's items in two copies and hides the repeats from assistive technology" do
    html = BusyIndicatorsWebSpec.render(UI::Marquee.new(["Nimbus", "Hexlab", "Quartz", "Lumen", "Arcadia"], width: 120.0))
    # Five items' gaps (160 px) already cover a 120 px window: one round each.
    html.scan(">Nimbus<").size.should eq(2)
    html.scan(%(class="ap-marquee__copy")).size.should eq(2)
    html.scan(%(aria-hidden="true")).size.should eq(1)
    html.should contain(%(class="ap-marquee__track" data-ap-effect="marquee-scroll"))
    html.should contain("overflow: hidden")
  end

  it "repeats the items in each copy until one copy and its gap cover a window wider than the items" do
    # Two short items: one round is about 2 x (glyphs + 32 px), far under 560 px.
    html = BusyIndicatorsWebSpec.render(UI::Marquee.new(["A", "B"], width: 560.0))
    copies = html.split(%(class="ap-marquee__copy")).skip(1)
    copies.size.should eq(2)
    copies.each do |copy|
      gaps = copy.scan(/<span /).size
      # Every item is followed by a 32 px gap (the last by the copy's end
      # padding), so the gaps alone are at least the window's width.
      fail "a copy holds #{gaps} items, #{gaps * 32} px of gaps, under the 560 px window" unless gaps * 32 >= 560
    end
    # The first round of the first copy is read; every repeat is hidden.
    html.scan(%(aria-hidden="true")).size.should eq(1 + 18 - 2)
  end

  it "keeps an effect added to the indicator view itself" do
    html = BusyIndicatorsWebSpec.render(UI::ThinkingBar.new.with_effect(UI::Effects::StaggeredEntrance.new))
    html.should contain(%(data-ap-effect="flowing-gradient staggered-entrance"))
  end
end

describe "busy indicator native fallbacks" do
  it "draws each indicator from shapes that carry its effect" do
    skeleton = UI::Skeleton.new(shape: :line, width: 200.0, height: 12.0).fallback_view
    skeleton.should be_a(UI::RoundedRectangle)
    skeleton.list_of_effects.map(&.class).should eq([UI::Effects::SweepingShimmer])
    skeleton.as(UI::RoundedRectangle).corner_radius.should eq(6.0)

    dot_row = UI::StatusDot.new("Live", tone: :live).fallback_view.as(UI::HStack)
    dot_row.has_effects?.should be_false
    dot_row.children.first.list_of_effects.map(&.class).should eq([UI::Effects::PulseRing])

    UI::ThinkingBar.new.fallback_view.list_of_effects.map(&.class).should eq([UI::Effects::FlowingGradient])
    UI::DotRingLoader.new.fallback_view.list_of_effects.map(&.class).should eq([UI::Effects::DotRing])

    window = UI::Marquee.new(["A", "B"], width: 200.0).fallback_view.as(UI::ScrollView)
    window.scroll_vertical.should be_false
    window.shows_indicators.should be_false
    window.frame_width.should eq(200.0)
    track = window.content.as(UI::HStack)
    track.list_of_effects.map(&.class).should eq([UI::Effects::MarqueeScroll])
    track.children.size.should eq(2)
    # Each copy repeats the items until its gaps cover the 200 pt window.
    track.children.first.as(UI::HStack).children.size.should eq(8)
  end

  it "counts the native copies that cover the marquee's window across a whole loop" do
    scene = UI::Marquee.new(["Nimbus", "Hexlab"], width: 560.0)
    # The effects scene: a 470 pt period in a 560 pt window. Two copies leave
    # the window past the strip's end late in each loop; three do not.
    scene.copy_count_to_cover(470.0).should eq(3)
    scene.copy_count_to_cover(560.0).should eq(2)
    scene.copy_count_to_cover(100.0).should eq(7)
    scene.copy_count_to_cover(0.0).should eq(2)
    UI::Marquee.new(["Nimbus"], width: 120.0).copy_count_to_cover(250.0).should eq(2)
    scene.copy_strip(3).list_of_effects.first.as(UI::Effects::MarqueeScroll).copy_count.should eq(3)
    expect_raises(ArgumentError) { UI::Effects::MarqueeScroll.new(copy_count: 1) }
  end

  it "passes an app's motion tokens to the effect it draws with" do
    fast = UI::Motion.new(UI::DesignTokens::Tokens.default.motion.copy_with(loop_shimmer_ms: 900))
    skeleton = UI::Skeleton.new
    skeleton.motion = fast
    skeleton.shimmer.motion.loop_shimmer.should eq(900.milliseconds)
  end
end

describe "ap-effects.css" do
  it "keys every effect off its data-ap-effect name" do
    (BusyIndicatorsWebSpec::LIST_OF_LOOP_EFFECTS.to_a + ["staggered-entrance"]).each do |name|
      BusyIndicatorsWebSpec::EFFECTS_CSS.should contain(%([data-ap-effect~="#{name}"]))
    end
  end

  it "animates only transform and opacity, so the compositor runs every loop" do
    keyframes = BusyIndicatorsWebSpec.keyframes
    # C6c row 79: transformations adds ap-shape-transformation-pop and ap-shape-transformation-spin (transform only).
    # C6c row 11: floating label field adds ap-floating-label-rest and ap-floating-label-up (opacity only).
    # C6c row 62: expressive slider adds ap-slider-press-fade and ap-slider-revert-fade (opacity only).
    keyframes.keys.sort.should eq(%w[ap-dot-ring ap-floating-label-rest ap-floating-label-up ap-flowing-gradient ap-marquee-scroll ap-pulse-ring ap-shape-transformation-pop ap-shape-transformation-spin ap-slider-press-fade ap-slider-revert-fade ap-staggered-entrance ap-staggered-fade ap-sweeping-shimmer])
    keyframes.each do |name, body|
      properties = body.scan(/([a-z-]+):/).map(&.[1]).uniq
      fail "#{name} animates #{properties}" unless (properties - ["transform", "opacity"]).empty?
    end
  end

  it "times every loop from a motion token" do
    {
      "ap-sweeping-shimmer" => "--ap-motion-loop-shimmer", "ap-flowing-gradient" => "--ap-motion-loop-flow",
      "ap-pulse-ring" => "--ap-motion-loop-pulse", "ap-dot-ring" => "--ap-motion-loop-spin",
      "ap-staggered-entrance" => "--ap-motion-duration-base",
    }.each do |animation, token|
      BusyIndicatorsWebSpec::EFFECTS_CSS.should match(/animation: #{animation} var\(#{token}\)/)
    end
    BusyIndicatorsWebSpec::EFFECTS_CSS.should contain("var(--ap-motion-stagger-step)")
  end

  it "stops the shimmer, pulse, flow and marquee under Reduce Motion and keeps the spinner turning" do
    block = BusyIndicatorsWebSpec.reduced_motion_block
    {"sweeping-shimmer", "pulse-ring", "flowing-gradient", "marquee-scroll"}.each do |name|
      block.should contain(%([data-ap-effect~="#{name}"]))
    end
    block.should contain("animation: none")
    block.should_not contain("dot-ring")
    block.should contain("ap-staggered-fade var(--ap-motion-duration-reduced-motion)")
  end

  it "runs a busy-trigger loop only while its control is busy" do
    BusyIndicatorsWebSpec::EFFECTS_CSS.should contain(%([data-ap-loop-after="busy"]:not([data-ap-state="busy"])::after))
    BusyIndicatorsWebSpec::EFFECTS_CSS.should contain(%([data-ap-loop-before="busy"]:not([data-ap-state="busy"])::before))
  end
end

describe "ap-controls.js core effects" do
  it "registers the three effects that need script" do
    {"staggered-entrance", "marquee-scroll", "dot-ring"}.each do |name|
      BusyIndicatorsWebSpec::CONTROLS_JS.should contain("registerEffect(\"#{name}\", {")
    end
  end

  # A dot ring used as an effect on any view gets its dots from the script,
  # not the renderer; each needs its own Reduce Motion mark to keep turning.
  it "marks the dots the dot-ring effect adds to keep turning under Reduce Motion" do
    javascript = BusyIndicatorsWebSpec::CONTROLS_JS
    start = javascript.index("registerEffect(\"dot-ring\", {") || raise "ap-controls.js registers no dot-ring effect"
    attach = javascript[start, javascript.index!("detach(el)", start) - start]
    attach.should contain(%(document.createElement("span")))
    attach.should contain(%(dot.dataset.apReducedMotion = "continue";))
  end

  it "reads the loop tokens with the rest of the motion tokens" do
    {"--ap-motion-loop-spin", "--ap-motion-loop-shimmer", "--ap-motion-loop-pulse", "--ap-motion-loop-flow", "--ap-motion-marquee-pace"}.each do |token|
      BusyIndicatorsWebSpec::CONTROLS_JS.should contain(token)
    end
  end

  it "runs no per-frame script for the core effects" do
    javascript = BusyIndicatorsWebSpec::CONTROLS_JS
    start = javascript.index("Core effects that need a little script") || raise "ap-controls.js has no core effects section"
    section = javascript[start..]
    finish = section.index("// Start") || raise "ap-controls.js has no start section"
    section = section[0, finish]
    section.should_not contain("requestAnimationFrame")
    section.should_not contain("setInterval")
  end
end

private def busy_limits_color_list(count : UInt8) : Array(UI::Color)
  Array(UI::Color).new(count) { |index| UI::Color.new(r: index / 8.0, g: 0.4, b: 0.6) }
end

private BUSY_LIMITS_NON_FINITE = [Float64::NAN, Float64::INFINITY, -Float64::INFINITY]

describe UI::Effects::SweepingShimmer do
  describe "#initialize" do
    it "keeps the default band_width_fraction of 0.3" do
      UI::Effects::SweepingShimmer.new.band_width_fraction.should eq(0.3)
    end

    context "at the boundary: band_width_fraction 0.05 and 0.9" do
      it "accepts both edges" do
        UI::Effects::SweepingShimmer.new(band_width_fraction: 0.05).band_width_fraction.should eq(0.05)
        UI::Effects::SweepingShimmer.new(band_width_fraction: 0.9).band_width_fraction.should eq(0.9)
      end
    end

    context "just past the boundary: the next float outside, and non-finite values" do
      it "refuses each with InvalidOptionError" do
        [0.05.prev_float, 0.9.next_float].concat(BUSY_LIMITS_NON_FINITE).each do |fraction|
          expect_raises(UI::Effects::InvalidOptionError, /\ASweepingShimmer band_width_fraction must be 0\.05 to 0\.9, got /) do
            UI::Effects::SweepingShimmer.new(band_width_fraction: fraction)
          end
        end
      end
    end
  end
end

describe UI::Effects::FlowingGradient do
  describe "#initialize" do
    it "keeps the four default colors" do
      UI::Effects::FlowingGradient.new.list_of_colors.size.should eq(4)
    end

    context "at the boundary: two and six colors" do
      it "accepts both edges" do
        UI::Effects::FlowingGradient.new(list_of_colors: busy_limits_color_list(2_u8)).list_of_colors.size.should eq(2)
        UI::Effects::FlowingGradient.new(list_of_colors: busy_limits_color_list(6_u8)).list_of_colors.size.should eq(6)
      end
    end

    context "just past the boundary: no colors, one color and seven colors" do
      it "refuses each with InvalidOptionError before any gradient is built" do
        {0_u8, 1_u8, 7_u8}.each do |count|
          expect_raises(UI::Effects::InvalidOptionError, /\AFlowingGradient takes 2 to 6 colors, got #{count}\z/) do
            UI::Effects::FlowingGradient.new(list_of_colors: busy_limits_color_list(count))
          end
        end
      end
    end
  end
end

describe UI::Effects::PulseRing do
  describe "#initialize" do
    it "keeps the default ring_scale of 2.4" do
      UI::Effects::PulseRing.new.ring_scale.should eq(2.4)
    end

    context "at the boundary: ring_scale 1.5 and 4.0" do
      it "accepts both edges" do
        UI::Effects::PulseRing.new(ring_scale: 1.5).ring_scale.should eq(1.5)
        UI::Effects::PulseRing.new(ring_scale: 4.0).ring_scale.should eq(4.0)
      end
    end

    context "just past the boundary: the next float outside, and non-finite values" do
      it "refuses each with InvalidOptionError" do
        [1.5.prev_float, 4.0.next_float].concat(BUSY_LIMITS_NON_FINITE).each do |scale|
          expect_raises(UI::Effects::InvalidOptionError, /\APulseRing ring_scale must be 1\.5 to 4, got /) do
            UI::Effects::PulseRing.new(ring_scale: scale)
          end
        end
      end
    end
  end
end

describe UI::Effects::DotRing do
  describe "#initialize" do
    it "keeps the default of 8 dots, 4 points wide" do
      ring = UI::Effects::DotRing.new
      ring.dot_count.should eq(8)
      ring.dot_diameter.should eq(4.0)
    end

    # DotRing declares dot_count as Int32, so these edges stay Int32.
    context "at the boundary: 6 and 16 dots, 1 and 12 points" do
      it "accepts each edge" do
        UI::Effects::DotRing.new(dot_count: 6).dot_count.should eq(6)
        UI::Effects::DotRing.new(dot_count: 16).dot_count.should eq(16)
        UI::Effects::DotRing.new(dot_diameter: 1.0).dot_diameter.should eq(1.0)
        UI::Effects::DotRing.new(dot_diameter: 12.0).dot_diameter.should eq(12.0)
      end
    end

    context "just past the boundary: 5 and 17 dots" do
      it "refuses each with InvalidOptionError" do
        {5, 17}.each do |count|
          expect_raises(UI::Effects::InvalidOptionError, /\ADotRing dot_count must be 6 to 16, got #{count}\z/) do
            UI::Effects::DotRing.new(dot_count: count)
          end
        end
      end
    end

    context "just past the boundary: the next float outside 1 to 12 points, and non-finite values" do
      it "refuses each with InvalidOptionError" do
        [1.0.prev_float, 12.0.next_float].concat(BUSY_LIMITS_NON_FINITE).each do |diameter|
          expect_raises(UI::Effects::InvalidOptionError, /\ADotRing dot_diameter must be 1 to 12 points, got /) do
            UI::Effects::DotRing.new(dot_diameter: diameter)
          end
        end
      end
    end
  end
end

describe UI::Effects::StaggeredEntrance do
  describe "#initialize" do
    it "keeps the default offset_points of 8" do
      UI::Effects::StaggeredEntrance.new.offset_points.should eq(8.0)
    end

    context "at the boundary: offset_points 4 and 16" do
      it "accepts both edges" do
        UI::Effects::StaggeredEntrance.new(offset_points: 4.0).offset_points.should eq(4.0)
        UI::Effects::StaggeredEntrance.new(offset_points: 16.0).offset_points.should eq(16.0)
      end
    end

    context "just past the boundary: the next float outside, and non-finite values" do
      it "refuses each with InvalidOptionError" do
        [4.0.prev_float, 16.0.next_float].concat(BUSY_LIMITS_NON_FINITE).each do |offset|
          expect_raises(UI::Effects::InvalidOptionError, /\AStaggeredEntrance offset_points must be 4 to 16, got /) do
            UI::Effects::StaggeredEntrance.new(offset_points: offset)
          end
        end
      end
    end
  end
end

describe UI::Effects::MarqueeScroll do
  describe "#initialize" do
    it "keeps the default of two copies" do
      UI::Effects::MarqueeScroll.new.copy_count.should eq(2)
    end

    # MarqueeScroll declares copy_count as Int32, so these edges stay Int32.
    context "at the boundary: two copies, and Int32::MAX (no upper limit: the type's own edge)" do
      it "accepts both" do
        UI::Effects::MarqueeScroll.new(copy_count: 2).copy_count.should eq(2)
        UI::Effects::MarqueeScroll.new(copy_count: Int32::MAX).copy_count.should eq(Int32::MAX)
      end
    end

    context "just past the boundary: one copy" do
      it "refuses it with ArgumentError" do
        expect_raises(ArgumentError, /holds at least two copies, not 1\z/) do
          UI::Effects::MarqueeScroll.new(copy_count: 1)
        end
      end
    end
  end
end

describe UI::Marquee do
  describe "#copy_count_to_cover" do
    it "asks for one copy per period across the window, plus one" do
      UI::Marquee.new(["One", "Two"], width: 300.0).copy_count_to_cover(100.0).should eq(4)
    end

    context "at the boundary: a period as wide as the window, and the copy cap" do
      it "asks for two copies, and for exactly MAXIMUM_COPY_COUNT when the window holds 999 periods" do
        marquee = UI::Marquee.new(["One", "Two"], width: 300.0)
        marquee.copy_count_to_cover(300.0).should eq(2)
        marquee.copy_count_to_cover(10_000.0).should eq(2)
        UI::Marquee.new(["One"], width: 999.0).copy_count_to_cover(1.0).should eq(UI::Marquee::MAXIMUM_COPY_COUNT)
      end
    end

    context "just past the boundary: the next float below one window, and past the copy cap" do
      it "asks for a third copy, and holds at MAXIMUM_COPY_COUNT past the cap" do
        below_one_window = UI::Marquee.new(["One", "Two"], width: 300.0).copy_count_to_cover(300.0.prev_float)
        below_one_window.should_not eq(2)
        below_one_window.should eq(3)
        UI::Marquee.new(["One"], width: 999.0.next_float).copy_count_to_cover(1.0).should eq(UI::Marquee::MAXIMUM_COPY_COUNT)
      end

      it "holds at MAXIMUM_COPY_COUNT for a period near zero, where Int32 would overflow (#194)" do
        marquee = UI::Marquee.new(["One", "Two"], width: 300.0)
        marquee.copy_count_to_cover(0.0.next_float).should eq(UI::Marquee::MAXIMUM_COPY_COUNT)
        marquee.copy_count_to_cover(1e-10).should eq(UI::Marquee::MAXIMUM_COPY_COUNT)
        UI::Marquee.new(["One"], width: Float64::INFINITY).copy_count_to_cover(10.0).should eq(UI::Marquee::MAXIMUM_COPY_COUNT)
      end

      it "falls back to two copies for a period that is not above zero or not a number, and for a width that is not a number" do
        marquee = UI::Marquee.new(["One", "Two"], width: 300.0)
        [0.0, -1.0, -Float64::INFINITY, Float64::NAN].each do |period|
          marquee.copy_count_to_cover(period).should eq(2)
        end
        marquee.copy_count_to_cover(Float64::INFINITY).should eq(2)
        UI::Marquee.new(["One"], width: Float64::NAN).copy_count_to_cover(10.0).should eq(2)
      end

      it "falls back to two copies for a zero or negative width, where a tiny period would overflow Int32 (#194)" do
        [0.0, -300.0, -Float64::INFINITY].each do |width|
          marquee = UI::Marquee.new(["One"], width: width)
          marquee.copy_count_to_cover(10.0).should eq(2)
          marquee.copy_count_to_cover(1e-10).should eq(2)
          marquee.copy_count_to_cover(0.0.next_float).should eq(2)
        end
      end
    end
  end

  describe "#item_rounds_per_copy" do
    it "repeats the items until one copy covers the window" do
      UI::Marquee.new(["One", "Two"], width: 480.0).item_rounds_per_copy.should eq(8)
    end

    context "at the boundary: spacing that covers the window in one round, and the round cap" do
      it "repeats the items once, and exactly MAXIMUM_ITEM_ROUNDS times when the window holds 1000 rounds" do
        marquee = UI::Marquee.new(["One", "Two"], width: 64.0)
        marquee.item_spacing = 32.0
        marquee.item_rounds_per_copy.should eq(1)
        below_cap = UI::Marquee.new(["One"], width: 999.0)
        below_cap.item_spacing = 1.0
        below_cap.item_rounds_per_copy.should eq(999)
        capped = UI::Marquee.new(["One"], width: 1_000.0)
        capped.item_spacing = 1.0
        capped.item_rounds_per_copy.should eq(UI::Marquee::MAXIMUM_ITEM_ROUNDS)
      end
    end

    context "just past the boundary: the next float below one round, and past the round cap" do
      it "repeats the items twice, and holds at MAXIMUM_ITEM_ROUNDS" do
        marquee = UI::Marquee.new(["One", "Two"], width: 64.0)
        marquee.item_spacing = 32.0.prev_float
        marquee.item_rounds_per_copy.should_not eq(1)
        marquee.item_rounds_per_copy.should eq(2)
        capped = UI::Marquee.new(["One"], width: 1_000.0.next_float)
        capped.item_spacing = 1.0
        capped.item_rounds_per_copy.should eq(UI::Marquee::MAXIMUM_ITEM_ROUNDS)
      end

      it "holds at MAXIMUM_ITEM_ROUNDS for spacing near zero, where Int32 would overflow (#194)" do
        marquee = UI::Marquee.new(["One", "Two"], width: 64.0)
        marquee.item_spacing = 0.0.next_float
        marquee.item_rounds_per_copy.should eq(UI::Marquee::MAXIMUM_ITEM_ROUNDS)
        endless = UI::Marquee.new(["One"], width: Float64::INFINITY)
        endless.item_spacing = 10.0
        endless.item_rounds_per_copy.should eq(UI::Marquee::MAXIMUM_ITEM_ROUNDS)
      end

      it "repeats the items once for a zero, negative or not-a-number width, even with tiny spacing (#194)" do
        [0.0, -64.0, -Float64::INFINITY, Float64::NAN].each do |width|
          marquee = UI::Marquee.new(["One"], width: width)
          [10.0, 1e-10, 0.0.next_float].each do |spacing|
            marquee.item_spacing = spacing
            marquee.item_rounds_per_copy.should eq(1)
          end
        end
      end

      it "repeats the items once for no items, and for spacing that is zero, negative or not a number" do
        UI::Marquee.new([] of String, width: 64.0).item_rounds_per_copy.should eq(1)
        marquee = UI::Marquee.new(["One", "Two"], width: 64.0)
        [0.0, 0.0.prev_float, -1.0, -Float64::INFINITY, Float64::INFINITY, Float64::NAN].each do |spacing|
          marquee.item_spacing = spacing
          marquee.item_rounds_per_copy.should eq(1)
        end
      end
    end
  end
end

describe UI::DotRingLoader do
  describe "#dot_diameter" do
    it "gives 15% of the default 28-point ring" do
      UI::DotRingLoader.new.dot_diameter.should eq(4.2)
    end

    context "at the boundary: diameters 80 and 1 / 0.15, where the 12 and 1 point clamps start" do
      it "gives 12 points at 80 and 1 point at 1 / 0.15" do
        UI::DotRingLoader.new(diameter: 80.0).dot_diameter.should eq(12.0)
        UI::DotRingLoader.new(diameter: 1.0 / 0.15).dot_diameter.should eq(1.0)
        UI::DotRingLoader.new(diameter: 20.0).dot_diameter.should eq(3.0)
      end
    end

    context "just past the boundary: on either side of each clamp" do
      it "holds 12 points above 80 and follows 15% just below it" do
        UI::DotRingLoader.new(diameter: 80.0.next_float).dot_diameter.should eq(12.0)
        UI::DotRingLoader.new(diameter: Float64::INFINITY).dot_diameter.should eq(12.0)
        UI::DotRingLoader.new(diameter: 79.0).dot_diameter.should eq(11.85)
      end

      it "holds 1 point below 1 / 0.15 and follows 15% above it" do
        UI::DotRingLoader.new(diameter: 6.6).dot_diameter.should eq(1.0)
        UI::DotRingLoader.new(diameter: 0.0).dot_diameter.should eq(1.0)
        UI::DotRingLoader.new(diameter: -Float64::INFINITY).dot_diameter.should eq(1.0)
        UI::DotRingLoader.new(diameter: 6.8).dot_diameter.should eq(1.02)
      end

      it "passes a diameter that is not a number through, so the dot ring refuses it" do
        loader = UI::DotRingLoader.new(diameter: Float64::NAN)
        loader.dot_diameter.nan?.should be_true
        expect_raises(UI::Effects::InvalidOptionError, /\ADotRing dot_diameter must be 1 to 12 points, got NaN\z/) do
          loader.dot_ring
        end
      end
    end
  end

  describe "#dot_ring" do
    it "builds the default ring of 8 dots" do
      UI::DotRingLoader.new.dot_ring.dot_count.should eq(8)
    end

    # DotRingLoader declares dot_count as Int32, so these edges stay Int32.
    context "at the boundary: 6 and 16 dots" do
      it "builds a ring from each" do
        UI::DotRingLoader.new(dot_count: 6).dot_ring.dot_count.should eq(6)
        UI::DotRingLoader.new(dot_count: 16).dot_ring.dot_count.should eq(16)
      end
    end

    context "just past the boundary: 5 and 17 dots" do
      it "passes DotRing's refusal through" do
        {5, 17}.each do |count|
          expect_raises(UI::Effects::InvalidOptionError, /\ADotRing dot_count must be 6 to 16, got #{count}\z/) do
            UI::DotRingLoader.new(dot_count: count).dot_ring
          end
        end
      end
    end
  end
end
