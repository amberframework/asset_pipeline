module UI::DesignTokens
  # The Amber website brand. Register the two bundled faces before rendering.
  #
  # ```
  # renderer.design_tokens = UI::DesignTokens::Tokens.default.with_brand(UI::DesignTokens::Amber.new)
  # ```
  class Amber < Brand
    # Source: amberframework.org/app/assets/css/amber-brand.css.
    PAPER           = Color.hex("#fffdf9")
    INK             = Color.hex("#211914")
    SOFT_INK        = Color.hex("#453930")
    MUTED           = Color.hex("#76675d")
    LINE            = Color.hex("#e9d3b9")
    STRONG_LINE     = Color.hex("#d9ad7e")
    TERMINAL        = Color.hex("#171311")
    TERMINAL_RAISED = Color.hex("#211b18")
    TEAL            = Color.hex("#147f80")
    TEAL_DARK       = Color.hex("#105e60")
    TEAL_SOFT       = Color.hex("#e2f1ef")
    VIOLET          = Color.hex("#8051a7")
    VIOLET_DARK     = Color.hex("#63407d")
    VIOLET_SOFT     = Color.hex("#f0e9f7")
    GREEN           = Color.hex("#64c488")
    AMBER_50        = Color.hex("#fff9ef")
    AMBER_100       = Color.hex("#fff0d7")
    AMBER_200       = Color.hex("#ffdfb0")
    AMBER_300       = Color.hex("#ffc777")
    AMBER_400       = Color.hex("#ffa13b")
    AMBER_500       = Color.hex("#f47a16")
    AMBER_600       = Color.hex("#d95b0a")
    AMBER_700       = Color.hex("#a93d08")
    AMBER_800       = Color.hex("#72300c")

    # Adds native component roles and the Amber interaction timings.
    def apply(base : Tokens) : Tokens
      super.copy_with(native_surfaces: true, component_palette: NATIVE)
    end

    protected def override_motion(scale : MotionScale) : MotionScale
      scale.copy_with(
        spring_snappy: Spring.new(response_seconds: 0.28, damping_fraction: 0.86),
        stagger_step_ms: 45, hold_busy_min_ms: 550, hold_success_ms: 800, loop_spin_ms: 750,
      )
    end

    protected def override_color_light(palette : ColorPalette) : ColorPalette
      palette.copy_with(
        brand_primary: AMBER_700, brand_primary_hover: AMBER_800, brand_primary_active: INK,
        brand_secondary: VIOLET, brand_accent: AMBER_500,
        surface_canvas: AMBER_50, surface_panel: PAPER, surface_elevated: Color.hex("#ffffff"),
        surface_sunken: AMBER_100, surface_inverse: TERMINAL,
        text_primary: INK, text_secondary: SOFT_INK, text_muted: MUTED,
        text_inverse: PAPER, text_link: AMBER_700,
        border_subtle: LINE, border_default: STRONG_LINE, border_strong: AMBER_600,
        border_focus: TEAL, success: TEAL_DARK, warning: AMBER_800, danger: AMBER_700, info: VIOLET_DARK,
      )
    end

    protected def override_color_dark(palette : ColorPalette) : ColorPalette
      palette.copy_with(
        brand_primary: AMBER_400, brand_primary_hover: AMBER_300, brand_primary_active: AMBER_200,
        brand_secondary: VIOLET_SOFT, brand_accent: AMBER_500,
        surface_canvas: TERMINAL, surface_panel: INK, surface_elevated: TERMINAL_RAISED,
        surface_sunken: TERMINAL, surface_inverse: PAPER,
        text_primary: PAPER, text_secondary: LINE, text_muted: STRONG_LINE,
        text_inverse: TERMINAL, text_link: AMBER_300,
        border_subtle: SOFT_INK, border_default: MUTED, border_strong: STRONG_LINE,
        border_focus: TEAL_SOFT, success: GREEN, warning: AMBER_200, danger: AMBER_400, info: VIOLET_SOFT,
      )
    end

    protected def override_type(scale : TypeScale) : TypeScale
      scale.copy_with(family_display: "Fraunces", family_sans: "Manrope",
        body: scale.body.copy_with(line_height: 1.65, weight: 400),
        display: scale.display.copy_with(weight: 700))
    end

    protected def override_radius(scale : RadiusScale) : RadiusScale
      scale.copy_with(sm: 0.625, md: 1.0, lg: 1.5, card: 1.0, sheet: 1.5)
    end

    protected def override_spacing(scale : SpacingScale) : SpacingScale
      # The website's container leaves 44 px across both edges.
      scale.copy_with(x5: 1.375)
    end

    protected def override_shadow(scale : ShadowScale) : ShadowScale
      scale.copy_with(
        raised: [shadow(12, 34, "#5d3214", 0.08)],
        floating: [shadow(24, 70, "#5d3214", 0.13)],
        overlay: [shadow(38, 100, "#44220d", 0.18)],
      )
    end

    private def shadow(offset : UInt8, blur : UInt8, color : String, alpha : Float64) : ShadowLevel
      ShadowLevel.new(0.0, offset / 16.0, blur / 16.0, 0.0, Color.hex(color).copy_with(alpha: alpha))
    end
  end
end
