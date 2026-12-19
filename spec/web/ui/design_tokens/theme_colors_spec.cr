require "spec"
require "../../../../src/ui/design_tokens"
require "../../../../src/ui/design_tokens/generators/web_generator"
require "../../../../src/ui/design_tokens/generators/apple_theme_colors"

private class ThemeSpecBrand < UI::DesignTokens::Brand
  protected def override_color_light(palette : UI::DesignTokens::ColorPalette) : UI::DesignTokens::ColorPalette
    palette.copy_with(brand_primary: UI::DesignTokens::Color.hex("#1d4ed8"))
  end

  protected def override_color_dark(palette : UI::DesignTokens::ColorPalette) : UI::DesignTokens::ColorPalette
    palette.copy_with(brand_primary: UI::DesignTokens::Color.hex("#93c5fd"))
  end
end

private class PaleBrand < UI::DesignTokens::Brand
  protected def override_color_light(palette : UI::DesignTokens::ColorPalette) : UI::DesignTokens::ColorPalette
    palette.copy_with(brand_primary: UI::DesignTokens::Color.hex("#f5e050"), warning: UI::DesignTokens::Color.hex("#808080"))
  end

  protected def override_state_tint(tint : UI::DesignTokens::StateTint) : UI::DesignTokens::StateTint
    tint.copy_with(pressed_fraction: 0.3)
  end
end

private def every_token_set : Array(UI::DesignTokens::Tokens)
  default = UI::DesignTokens::Tokens.default
  [default, default.with_brand(ThemeSpecBrand.new), default.with_brand(PaleBrand.new)]
end

describe UI::DesignTokens::ColorMath do
  it "measures WCAG contrast: black on white is 21:1, a color on itself 1:1" do
    math = UI::DesignTokens::ColorMath
    math.contrast_ratio(UI::DesignTokens::ColorMath::BLACK, UI::DesignTokens::ColorMath::WHITE).should be_close(21.0, 0.001)
    lemon = UI::DesignTokens::Color.hex("#f5e050")
    math.contrast_ratio(lemon, lemon).should be_close(1.0, 0.0001)
  end

  it "picks the label the video's own example picks (lemon #F5E050 takes black at 15.66:1)" do
    math = UI::DesignTokens::ColorMath
    lemon = UI::DesignTokens::Color.hex("#f5e050")
    math.label_color_for(lemon).should eq(UI::DesignTokens::ColorMath::BLACK)
    math.contrast_ratio(lemon, UI::DesignTokens::ColorMath::BLACK).round(2).should eq(15.66)
    math.label_color_for(UI::DesignTokens::Color.hex("#6b21a8")).should eq(UI::DesignTokens::ColorMath::WHITE)
  end

  it "mixes in OKLab: the ends are the inputs and a tint keeps its hue" do
    math = UI::DesignTokens::ColorMath
    red = UI::DesignTokens::Color.oklch(0.45, 0.18, 28.0)
    canvas = UI::DesignTokens::Color.oklch(0.15, 0.025, 260.0)
    math.mix(red, canvas, 0.0).to_hex.should eq(red.to_hex)
    math.mix(red, canvas, 1.0).to_hex.should eq(canvas.to_hex)
    halfway = math.mix(red, canvas, 0.5)
    hue = halfway.h || 0.0
    # A straight OKLab line from red (28) toward a faint blue never passes
    # magenta (about 330): the hue stays on red's side.
    (hue < 60.0 || hue > 200.0).should be_true
  end

  it "refuses to mix the system accent, which has no fixed value" do
    expect_raises(ArgumentError) do
      UI::DesignTokens::ColorMath.mix(UI::DesignTokens::Color::SYSTEM_ACCENT, UI::DesignTokens::ColorMath::BLACK, 0.1)
    end
  end
end

describe UI::DesignTokens::ThemeColors do
  it "gives every generated contrast pair at least 4.5:1, in light and dark, for every brand" do
    math = UI::DesignTokens::ColorMath
    pairs_checked = 0
    every_token_set.each do |tokens|
      [:light, :dark].each do |scheme|
        theme = UI::DesignTokens::ThemeColors.for(tokens, scheme)
        theme.list_of_fill_colors.each do |fill_colors|
          {fill_colors.fill, fill_colors.hover, fill_colors.pressed}.each do |fill|
            ratio = math.contrast_ratio(fill, fill_colors.label)
            fail "#{scheme} #{fill_colors.role}: #{ratio.round(2)}:1" if ratio < UI::DesignTokens::ColorMath::TEXT_CONTRAST_MINIMUM
            pairs_checked += 1
          end
        end
        if selection = theme.selection_background
          ratio = math.contrast_ratio(selection, theme.selection_text)
          fail "#{scheme} selection: #{ratio.round(2)}:1" if ratio < UI::DesignTokens::ColorMath::TEXT_CONTRAST_MINIMUM
          pairs_checked += 1
        end
      end
    end
    pairs_checked.should be >= 120
  end

  it "moves hover and pressed away from the label, so contrast only grows" do
    math = UI::DesignTokens::ColorMath
    UI::DesignTokens::ThemeColors.for(UI::DesignTokens::Tokens.default, :light).list_of_fill_colors.each do |fill_colors|
      at_rest = math.contrast_ratio(fill_colors.fill, fill_colors.label)
      hovered = math.contrast_ratio(fill_colors.hover, fill_colors.label)
      pressed = math.contrast_ratio(fill_colors.pressed, fill_colors.label)
      (hovered >= at_rest).should be_true
      (pressed >= hovered).should be_true
    end
  end

  it "leaves the system accent to the platform: no baked fill, no selection color" do
    theme = UI::DesignTokens::ThemeColors.for(UI::DesignTokens::Tokens.default, :light)
    theme.system_accent_roles.should eq(["brand-primary"])
    theme.list_of_fill_colors.map(&.role).should_not contain("brand-primary")
    theme.selection_background.should be_nil
    theme.caret.system_accent?.should be_true
  end

  it "takes a brand's colors and state tint through the Brand override path" do
    tokens = UI::DesignTokens::Tokens.default.with_brand(PaleBrand.new)
    tokens.state_tint.pressed_fraction.should eq(0.3)
    theme = UI::DesignTokens::ThemeColors.for(tokens, :light)
    theme.selection_background.should_not be_nil
    primary = theme.list_of_fill_colors.find! { |fill_colors| fill_colors.role == "brand-primary" }
    primary.label.should eq(UI::DesignTokens::ColorMath::BLACK)
  end
end

describe UI::DesignTokens::ThemeRules do
  css = UI::DesignTokens::WebGenerator.generate(UI::DesignTokens::Tokens.default)

  it "derives each fill's label and state tints with color-mix() in every scheme block" do
    css.should contain("--ap-color-danger-label: #ffffff;")
    css.should contain("--ap-color-danger-hovered: color-mix(in oklab, var(--ap-color-danger), #000000 8%);")
    css.should contain("--ap-color-danger-pressed: color-mix(in oklab, var(--ap-color-danger), #000000 16%);")
    css.should contain("--ap-color-danger-disabled: color-mix(in oklab, var(--ap-color-danger), var(--ap-color-surface-canvas) 55%);")
    # The dark danger takes black text, so its tints move toward white.
    css.should contain("--ap-color-danger-hovered: color-mix(in oklab, var(--ap-color-danger), #ffffff 8%);")
    css.scan("--ap-color-danger-label:").size.should eq(5)
  end

  it "writes every color token as one light-dark() pair, and data-ap-theme sets color-scheme" do
    css.should contain("@supports (color: light-dark(#000, #fff)) {")
    css.should contain("--ap-color-surface-canvas: light-dark(oklch(0.985 0.009 82.00), oklch(0.150 0.025 260.00));")
    css.should contain("--ap-color-danger-label: light-dark(#ffffff, #000000);")
    css.should contain("[data-ap-theme=\"dark\"] { color-scheme: dark; }")
    UI::DesignTokens::Tokens.default.colors_light.to_h.each_key do |name|
      css.should match(/--ap-color-#{Regex.escape(name)}: light-dark\(/)
    end
  end

  it "rejects a state tint fraction outside 0 to 1" do
    expect_raises(ArgumentError, /from 0.0 to 1.0/) do
      UI::DesignTokens::ThemeColors.new(UI::DesignTokens::Tokens.default.colors_light, UI::DesignTokens::StateTint.new(pressed_fraction: 1.5))
    end
  end

  it "sets accent-color and caret-color on every themed region, so its own scheme resolves them" do
    css.should contain(":root, [data-ap-theme] {\n  accent-color: var(--ap-color-control-accent);\n  caret-color: var(--ap-color-caret);")
  end

  it "moves a system-accent fill away from its contrast-color() label" do
    css.should contain("--ap-color-brand-primary-pressed: color-mix(in oklab, var(--ap-color-brand-primary), contrast-color(contrast-color(var(--ap-color-brand-primary))) 16%);")
  end

  it "moves a runtime fill away from its contrast-color() label on hover and press" do
    css.should contain("  .ap-fill-custom:active { background-color: color-mix(in oklab, var(--ap-fill), contrast-color(contrast-color(var(--ap-fill))) 16%); }")
  end

  it "asks contrast-color() for the system-accent label and for runtime fills" do
    css.should contain("@supports (color: contrast-color(red)) {")
    css.should contain("--ap-color-brand-primary-label: contrast-color(var(--ap-color-brand-primary));")
    css.should contain(".ap-fill-custom { color: contrast-color(var(--ap-fill)); }")
  end

  it "colors form controls, the caret and selected text from the brand" do
    css.should contain("accent-color: var(--ap-color-control-accent);")
    css.should contain("caret-color: var(--ap-color-caret);")
    css.should contain(":where([aria-invalid=\"true\"]) { caret-color: var(--ap-color-caret-error); }")
    css.should contain("::selection {\n  background-color: var(--ap-color-selection-background);")
  end

  it "styles field and option state with :has(), with no script" do
    css.should contain(":where(.ap-field):has([aria-invalid=\"true\"]) { border-color: var(--ap-color-danger); }")
    css.should contain(":where(.ap-field):has(:focus-visible)")
    css.should contain(":where(.ap-option-card):has(:checked) {")
  end

  it "times fill changes from the motion tokens: hover eases over duration-fast, press is instant" do
    css.should contain(":where(.ap-fill-danger) {\n  background-color: var(--ap-color-danger);\n  color: var(--ap-color-danger-label);\n  transition: background-color var(--ap-motion-duration-fast) var(--ap-motion-ease-out);")
    css.should contain(":where(.ap-fill-danger):active { background-color: var(--ap-color-danger-pressed); transition-duration: 0s; }")
  end

  it "gives a runtime fill its WCAG label and tint direction" do
    style = UI::DesignTokens::ThemeRules.custom_fill_style(UI::DesignTokens::Color.hex("#f5e050"))
    style.should contain("--ap-fill-label: #000000")
    style.should contain("--ap-fill-state-target: #ffffff")
  end

  it "matches the committed dist file" do
    committed = File.read(File.join(__DIR__, "../../../../src/ui/design_tokens/dist/web_tokens.css"))
    committed.should eq(css)
  end
end

describe UI::DesignTokens::AppleThemeColors do
  swift = UI::DesignTokens::AppleThemeColors.generate(UI::DesignTokens::Tokens.default)

  it "writes appearance-following colors with every fill's label and tints" do
    swift.should contain("public enum APSKThemeColors {")
    swift.should contain("public static let dangerLabel: APSKThemePlatformColor = dynamic(light: srgb(1.0000, 1.0000, 1.0000, 1.000), dark: srgb(0.0000, 0.0000, 0.0000, 1.000))")
    swift.should contain("public static var brandPrimaryPressed: APSKThemePlatformColor { systemAccent(effect: .pressed) }")
    swift.should contain("public static var selectionBackground: APSKThemePlatformColor? { systemAccentSelection() }")
  end

  it "builds each baked color once and reads only the accent-following roles at mount" do
    swift.should contain("public static let surfaceCanvas: APSKThemePlatformColor = dynamic(")
    swift.should contain("public static let caretError: APSKThemePlatformColor = dynamic(")
    swift.should contain("public static var caret: APSKThemePlatformColor { systemAccent() }")
    swift.lines.select(&.starts_with?("    public static var ")).each do |line|
      UI::DesignTokens::AppleThemeColors::RUNTIME_EXPRESSIONS.any? { |marker| line.includes?(marker) }.should be_true
    end
  end

  it "bakes each scheme on its own when a brand is the system accent in one scheme only" do
    default = UI::DesignTokens::Tokens.default
    half_brand = default.copy_with(colors_light: default.colors_light.copy_with(brand_primary: UI::DesignTokens::Color.hex("#f5e050")))
    half_swift = UI::DesignTokens::AppleThemeColors.generate(half_brand)
    # Lemon takes black in light; dark keeps the system accent's label.
    half_swift.should contain("public static var brandPrimaryLabel: APSKThemePlatformColor { dynamic(light: srgb(0.0000, 0.0000, 0.0000, 1.000), dark: systemAccentLabel) }")
    half_swift.should contain("public static var brandPrimaryPressed: APSKThemePlatformColor { dynamic(light: srgb(")
    half_swift.should contain("dark: platformSelection) }")
  end

  it "matches the committed Swift file" do
    committed = File.read(File.join(__DIR__, "../../../../swift/AssetPipelineSwiftKit/Sources/AssetPipelineSwiftKit/Tokens/AssetPipelineColors.swift"))
    committed.should eq(swift)
  end
end

private def generated_css_for_intensity(intensity : Float64) : String
  defaults = UI::DesignTokens::Tokens.default
  tokens = defaults.copy_with(material: defaults.material.copy_with(intensity: intensity))
  UI::DesignTokens::WebGenerator.generate(tokens)
end

describe UI::DesignTokens::ColorMath do
  describe ".mix" do
    from = UI::DesignTokens::Color.oklch(0.45, 0.18, 28.0)
    toward = UI::DesignTokens::Color.oklch(0.15, 0.025, 260.0)
    math = UI::DesignTokens::ColorMath

    it "mixes halfway at 0.5" do
      math.mix(from, toward, 0.5).to_hex.should_not eq(from.to_hex)
      math.mix(from, toward, 0.5).to_hex.should_not eq(toward.to_hex)
    end

    context "at the boundary: fractions 0 and 1" do
      it "gives the first color at 0 and the second at 1" do
        math.mix(from, toward, 0.0).to_hex.should eq(from.to_hex)
        math.mix(from, toward, 1.0).to_hex.should eq(toward.to_hex)
      end
    end

    context "just past the boundary: below 0 and above 1" do
      it "treats a fraction below 0 as 0 and above 1 as 1" do
        math.mix(from, toward, 0.0.prev_float).to_hex.should eq(math.mix(from, toward, 0.0).to_hex)
        math.mix(from, toward, 1.0.next_float).to_hex.should eq(math.mix(from, toward, 1.0).to_hex)
        math.mix(from, toward, -5.0).to_hex.should_not eq(toward.to_hex)
        math.mix(from, toward, -5.0).to_hex.should eq(from.to_hex)
        math.mix(from, toward, 5.0).to_hex.should eq(toward.to_hex)
      end
    end
  end
end

describe UI::DesignTokens::ThemeColors do
  describe "#initialize" do
    palette = UI::DesignTokens::Tokens.default.colors_light

    it "takes the default state tint" do
      default_tint = UI::DesignTokens::Tokens.default.state_tint
      UI::DesignTokens::ThemeColors.new(palette, default_tint).state_tint.hover_fraction.should eq(default_tint.hover_fraction)
    end

    context "at the boundary: every StateTint fraction at 0.0 and 1.0" do
      it "accepts both edges" do
        UI::DesignTokens::ThemeColors.new(palette, UI::DesignTokens::StateTint.new(0.0, 0.0, 0.0, 0.0)).state_tint.hover_fraction.should eq(0.0)
        UI::DesignTokens::ThemeColors.new(palette, UI::DesignTokens::StateTint.new(1.0, 1.0, 1.0, 1.0)).state_tint.selection_fraction.should eq(1.0)
      end
    end

    context "just past the boundary: one float step outside, and non-finite fractions" do
      it "refuses each fraction with ArgumentError" do
        [0.0.prev_float, 1.0.next_float, Float64::NAN, Float64::INFINITY, -Float64::INFINITY].each do |outside|
          [
            UI::DesignTokens::StateTint.new(hover_fraction: outside),
            UI::DesignTokens::StateTint.new(pressed_fraction: outside),
            UI::DesignTokens::StateTint.new(disabled_fraction: outside),
            UI::DesignTokens::StateTint.new(selection_fraction: outside),
          ].each do |state_tint|
            expect_raises(ArgumentError, /\AStateTint fractions are shares of a mix, from 0\.0 to 1\.0; got /) do
              UI::DesignTokens::ThemeColors.new(palette, state_tint)
            end
          end
        end
      end
    end
  end
end

describe UI::DesignTokens::WebGenerator do
  describe ".generate" do
    it "writes a material intensity inside the range as given" do
      generated_css_for_intensity(1.5).should contain("--ap-material-intensity: 1.5;")
    end

    context "at the boundary: intensity 0 and 2" do
      it "writes both edges" do
        generated_css_for_intensity(0.0).should contain("--ap-material-intensity: 0;")
        generated_css_for_intensity(2.0).should contain("--ap-material-intensity: 2;")
      end
    end

    context "just past the boundary: the smallest written step past either end" do
      it "clamps -0.000001 to 0 and 2.000001 to 2" do
        generated_css_for_intensity(-0.000001).should_not contain("--ap-material-intensity: -")
        generated_css_for_intensity(-0.000001).should contain("--ap-material-intensity: 0;")
        generated_css_for_intensity(2.000001).should contain("--ap-material-intensity: 2;")
      end
    end
  end
end
