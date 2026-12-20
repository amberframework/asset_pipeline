require "../../spec_helper"
require "../../../../src/ui/design_tokens"
require "../../../../src/ui/design_tokens/apple_theme"

private alias DT = UI::DesignTokens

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
    DT::AppleTheme.for(base).should be_nil
    amber = base.with_brand(DT::Amber.new)
    amber.with_brand(DT::Amber.new).colors_light.should eq(amber.colors_light)
    payload = DT::AppleTheme.for(amber) || raise "Missing Apple theme"
    copy = DT::AppleTheme.from_json(payload.to_json)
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
    DT::AppleTheme.for(amber.copy_with(native_surfaces: false)).should be_nil
  end

  it "keeps the system accent when there is no fixed color" do
    payload = DT::AppleTheme.for(DT::Tokens.default.copy_with(native_surfaces: true)) || raise "Missing Apple theme"
    payload.light.primary.should be_nil
    payload.dark.selection.should be_nil
  end
end
