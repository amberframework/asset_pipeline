require "../../spec_helper"
require "../../../../src/ui/design_tokens"
require "../../../../src/ui/design_tokens/apple_theme"

private alias DT = UI::DesignTokens

describe UI::DesignTokens::AppleTheme do
  describe ".for" do
    it "omits a missing surface choice" do
      UI::DesignTokens::AppleTheme.for(DT::Tokens.default).should be_nil
    end

    context "at the boundary: both endpoints" do
      it "projects both endpoints of selection coverage" do
        tokens = DT::Tokens.default.with_brand(DT::Amber.new)
        {0.0, 1.0}.each do |fraction|
          choice = tokens.copy_with(state_tint: DT::StateTint.new(selection_fraction: fraction))
          UI::DesignTokens::AppleTheme.for(choice).try(&.light.selection).should_not be_nil
        end
      end
    end

    context "just past the boundary: invalid selection" do
      it "refuses a mix outside the color space" do
        tokens = DT::Tokens.default.with_brand(DT::Amber.new)
        {0.0.prev_float, 1.0.next_float}.each do |fraction|
          expect_raises(ArgumentError, "StateTint fractions are shares of a mix, from 0.0 to 1.0; got #{fraction}") do
            UI::DesignTokens::AppleTheme.for(tokens.copy_with(state_tint: DT::StateTint.new(selection_fraction: fraction)))
          end
        end
      end
    end
  end
end

describe UI::DesignTokens::AppleTheme::Palette do
  describe ".new" do
    it "uses the ink for the requested appearance" do
      tokens = DT::Tokens.default.with_brand(DT::Amber.new)
      palette = UI::DesignTokens::AppleTheme::Palette.new(DT::ThemeColors.for(tokens, :light))
      palette.ink.r.should eq(33 / 255.0)
    end

    context "at the boundary: both endpoints" do
      it "preserves full selection coverage" do
        tokens = DT::Tokens.default.with_brand(DT::Amber.new).copy_with(state_tint: DT::StateTint.new(selection_fraction: 1.0))
        palette = UI::DesignTokens::AppleTheme::Palette.new(DT::ThemeColors.for(tokens, :dark))
        selection = palette.selection || raise "Missing selection"
        primary = palette.primary || raise "Missing primary"
        selection.r.should be_close(primary.r, 0.000001)
        selection.g.should be_close(primary.g, 0.000001)
        selection.b.should be_close(primary.b, 0.000001)
      end
    end

    context "just past the boundary: invalid selection" do
      it "never exports an unresolved system accent as RGB" do
        palette = UI::DesignTokens::AppleTheme::Palette.new(DT::ThemeColors.for(DT::Tokens.default, :light))
        palette.primary.should be_nil
        palette.selection.should be_nil
        fraction = 1.0.next_float
        expect_raises(ArgumentError, "StateTint fractions are shares of a mix, from 0.0 to 1.0; got #{fraction}") do
          tokens = DT::Tokens.default.copy_with(state_tint: DT::StateTint.new(selection_fraction: 1.0.next_float))
          UI::DesignTokens::AppleTheme::Palette.new(DT::ThemeColors.for(tokens, :dark))
        end
      end
    end
  end
end

describe "Apple surface tokens" do
  it "keeps system chrome until requested and preserves opt-in through copies" do
    system = DT::Tokens.default
    system.native_surfaces?.should be_false
    custom = system.copy_with(native_surfaces: true)
    custom.native_surfaces?.should be_true
    custom.copy_with.native_surfaces?.should be_true
    custom.copy_with(native_surfaces: false).native_surfaces?.should be_false
    system.native_surfaces?.should be_false
  end

  it "uses the website palette, corners, spacing, shadows and families" do
    tokens = DT::Tokens.default.with_brand(DT::Amber.new)
    tokens.native_surfaces?.should be_true
    light = tokens.colors_light
    dark = tokens.colors_dark
    {light.surface_canvas, light.surface_panel, light.text_primary, light.text_muted,
     light.border_subtle, light.border_focus, light.brand_secondary, dark.surface_canvas,
     dark.surface_elevated}.map(&.to_hex).should eq({"#fff9ef", "#fffdf9", "#211914",
                                                     "#76675d", "#e9d3b9", "#147f80", "#8051a7", "#171311", "#211b18"})
    {tokens.radius.sm, tokens.radius.md, tokens.radius.lg}.map { |r| r * 16 }.should eq({10, 16, 24})
    tokens.spacing.x5.should eq(1.375)
    {tokens.shadow.raised, tokens.shadow.floating, tokens.shadow.overlay}.map do |layers|
      layer = layers.first
      {layer.offset_y * 16, layer.blur * 16, layer.color.alpha}
    end.should eq({ {12, 34, 0.08}, {24, 70, 0.13}, {38, 100, 0.18} })
    tokens.type.family_sans.should eq("Manrope")
    tokens.type.family_display.should eq("Fraunces")
  end

  [:light, :dark].each do |scheme|
    it "meets 4.5 to 1 on every supported #{scheme} text pair" do
      theme = DT::ThemeColors.for(DT::Tokens.default.with_brand(DT::Amber.new), scheme)
      p = theme.palette
      {p.surface_canvas, p.surface_panel, p.surface_elevated, p.surface_sunken}.each do |surface|
        {p.text_primary, p.text_secondary, p.text_muted, p.text_link, p.brand_primary, p.success, p.warning, p.danger, p.info}.each do |ink|
          DT::ColorMath.contrast_ratio(ink, surface).should be >= 4.5
        end
      end
      selection = theme.selection_background || raise "Missing selection"
      DT::ColorMath.contrast_ratio(theme.selection_text, selection).should be >= 4.5
      DT::ColorMath.contrast_ratio(p.text_inverse, p.surface_inverse).should be >= 4.5
      {p.brand_primary, p.brand_primary_hover, p.brand_primary_active}.each do |fill|
        DT::ColorMath.contrast_ratio(p.text_inverse, fill).should be >= 4.5
      end
      theme.list_of_fill_colors.each do |fill|
        DT::ColorMath.contrast_ratio(fill.label, fill.fill).should be >= 4.5
      end
    end
  end
end

describe "Apple mount" do
  it "projects both appearances and resolves selection without mutating system defaults" do
    base = DT::Tokens.default
    UI::DesignTokens::AppleTheme.for(base).should be_nil
    amber = base.with_brand(DT::Amber.new)
    amber.with_brand(DT::Amber.new).colors_light.should eq(amber.colors_light)
    payload = UI::DesignTokens::AppleTheme.for(amber) || raise "Missing Apple theme"
    copy = UI::DesignTokens::AppleTheme.from_json(payload.to_json)
    copy.light.canvas.r.should eq(1.0)
    copy.dark.canvas.r.should eq(23 / 255.0)
    copy.light.primary.should_not eq(copy.dark.primary)
    copy.light.selection.should_not eq(copy.dark.selection)
    copy.card_radius.should eq(16)
    copy.field_radius.should eq(10)
    copy.inset.should eq(22)
    copy.raised.first.blur.should eq(34)
    copy.display_face.should eq("Fraunces")
    copy.interface_face.should eq("Manrope")
    UI::DesignTokens::AppleTheme.for(amber.copy_with(native_surfaces: false)).should be_nil
  end

  it "keeps the system accent when there is no fixed color" do
    payload = UI::DesignTokens::AppleTheme.for(DT::Tokens.default.copy_with(native_surfaces: true)) || raise "Missing Apple theme"
    payload.light.primary.should be_nil
    payload.dark.selection.should be_nil
  end
end
