# Theme and color utilities (BUILD_PLAN C1, survey rows 10, 21/73, 40, 42,
# 72, 74 and 76): WCAG contrast, OKLab mixing, and the state tints, label
# colors and selection colors every platform derives from one palette.
#
# Everything here runs when tokens are built (the generators and the
# renderers' token reads). At runtime only two inputs are mixed: the web's
# `color-mix()`, so a brand's custom properties cascade through the derived
# colors, and a brand tint an Apple app installs at runtime, which
# `APSKThemeRuntime.swift` mixes at the same shares. Neither runs per frame.
#
# Mixes run in OKLab (`color-mix(in oklab, ...)` on the web).

module UI
  module DesignTokens
    # WCAG 2.x contrast and OKLCH mixing over `Color`.
    module ColorMath
      extend self

      # WCAG 2.2 AA for body text (success criterion 1.4.3).
      TEXT_CONTRAST_MINIMUM = 4.5

      # Chroma below this is treated as achromatic (no hue).
      ACHROMATIC_CHROMA = 0.0001

      BLACK = Color.rgb(0.0, 0.0, 0.0)
      WHITE = Color.rgb(1.0, 1.0, 1.0)

      # WCAG 2.x relative luminance of *color*'s sRGB bake, on [0, 1].
      # Alpha is ignored: pairs are judged as opaque fills.
      def relative_luminance(color : Color) : Float64
        red = Conversion.srgb_to_linear(color.r)
        green = Conversion.srgb_to_linear(color.g)
        blue = Conversion.srgb_to_linear(color.b)
        0.2126 * red + 0.7152 * green + 0.0722 * blue
      end

      # WCAG 2.x contrast ratio between two opaque colors, on [1, 21].
      def contrast_ratio(first : Color, second : Color) : Float64
        lighter, darker = {relative_luminance(first), relative_luminance(second)}.minmax.reverse
        (lighter + 0.05) / (darker + 0.05)
      end

      # Black or white, whichever reads better on *fill* (what CSS
      # `contrast-color()` returns). One of the two always reaches 4.58:1.
      def label_color_for(fill : Color) : Color
        contrast_ratio(fill, BLACK) >= contrast_ratio(fill, WHITE) ? BLACK : WHITE
      end

      # *from* moved *fraction* of the way toward *toward* in OKLab, the same
      # interpolation as CSS `color-mix(in oklab, from, toward <fraction>)`.
      # OKLab mixes along a straight line, so a tint never swings through
      # another hue on its way (an OKLCH mix of red into a blue-gray canvas
      # passes through magenta).
      def mix(from : Color, toward : Color, fraction : Float64) : Color
        if from.system_accent? || toward.system_accent?
          raise ArgumentError.new("Color::SYSTEM_ACCENT has no fixed value to mix; mix it on the platform")
        end
        weight = fraction.clamp(0.0, 1.0)
        from_lightness, from_a, from_b = oklab_of(from)
        toward_lightness, toward_a, toward_b = oklab_of(toward)
        lightness = from_lightness + (toward_lightness - from_lightness) * weight
        a_axis = from_a + (toward_a - from_a) * weight
        b_axis = from_b + (toward_b - from_b) * weight
        chroma = Math.sqrt(a_axis * a_axis + b_axis * b_axis)
        hue = chroma < ACHROMATIC_CHROMA ? 0.0 : (Math.atan2(b_axis, a_axis) * 180.0 / Math::PI) % 360.0
        alpha = from.alpha + (toward.alpha - from.alpha) * weight
        Color.oklch(lightness, chroma, hue, alpha)
      end

      private def oklab_of(color : Color) : Tuple(Float64, Float64, Float64)
        lightness, chroma, hue = oklch_of(color)
        radians = hue * Math::PI / 180.0
        {lightness, chroma * Math.cos(radians), chroma * Math.sin(radians)}
      end

      private def oklch_of(color : Color) : Tuple(Float64, Float64, Float64)
        lightness = color.l
        chroma = color.c
        hue = color.h
        if lightness && chroma && hue
          {lightness, chroma, hue}
        else
          Conversion.srgb_to_oklch(color.r, color.g, color.b)
        end
      end
    end

    # How far each control state moves a fill, as fractions of an OKLCH mix.
    #
    # Hover and pressed move the fill *away* from its label color (toward
    # black under a white label, toward white under a black one), so the
    # label's contrast only grows as the control is pressed. Disabled moves
    # the fill toward the canvas. Selection mixes the brand color into the
    # canvas behind selected text.
    #
    # An app changes these through `Brand#override_state_tint`.
    record StateTint,
      hover_fraction : Float64 = 0.08,
      pressed_fraction : Float64 = 0.16,
      disabled_fraction : Float64 = 0.55,
      selection_fraction : Float64 = 0.28

    # The colors derived from one fill role in one scheme.
    record FillColors,
      role : String,
      fill : Color,
      label : Color,
      hover : Color,
      pressed : Color,
      disabled : Color do
      # The color hover and pressed move toward: the opposite of the label.
      def state_target : Color
        label == ColorMath::BLACK ? ColorMath::WHITE : ColorMath::BLACK
      end
    end

    # The derived theme colors of one palette: fills with their labels and
    # state tints, the caret, and the text selection.
    struct ThemeColors
      # Palette roles that carry text on top of them (buttons, chips, badges,
      # banners). Each gets a label color and hover, pressed and disabled
      # tints. Kebab names match `ColorPalette#to_h`.
      FILL_ROLES = %w[brand-primary brand-secondary brand-accent success warning danger info surface-inverse]

      getter palette : ColorPalette
      getter state_tint : StateTint

      def initialize(@palette : ColorPalette, @state_tint : StateTint)
        {state_tint.hover_fraction, state_tint.pressed_fraction, state_tint.disabled_fraction, state_tint.selection_fraction}.each do |fraction|
          unless 0.0 <= fraction <= 1.0
            raise ArgumentError.new("StateTint fractions are shares of a mix, from 0.0 to 1.0; got #{fraction}")
          end
        end
      end

      def self.for(tokens : Tokens, scheme : Symbol) : ThemeColors
        palette = scheme == :dark ? tokens.colors_dark : tokens.colors_light
        new(palette, tokens.state_tint)
      end

      # The fill roles with fixed values. A `Color::SYSTEM_ACCENT` role is
      # left out: the platform resolves it, so each platform derives its
      # label and tints there (see `system_accent_roles`).
      def list_of_fill_colors : Array(FillColors)
        colors_by_role = palette.to_h
        FILL_ROLES.compact_map do |role|
          fill = colors_by_role[role]
          fill_colors_for(role, fill) unless fill.system_accent?
        end
      end

      # The fill roles that follow the platform accent.
      def system_accent_roles : Array(String)
        colors_by_role = palette.to_h
        FILL_ROLES.select { |role| colors_by_role[role].system_accent? }
      end

      # The derived colors of *fill* under the name *role*.
      def fill_colors_for(role : String, fill : Color) : FillColors
        label = ColorMath.label_color_for(fill)
        target = label == ColorMath::BLACK ? ColorMath::WHITE : ColorMath::BLACK
        FillColors.new(
          role: role,
          fill: fill,
          label: label,
          hover: ColorMath.mix(fill, target, state_tint.hover_fraction),
          pressed: ColorMath.mix(fill, target, state_tint.pressed_fraction),
          disabled: ColorMath.mix(fill, palette.surface_canvas, state_tint.disabled_fraction),
        )
      end

      # The text caret: the brand primary, which may be the system accent.
      def caret : Color
        palette.brand_primary
      end

      # The caret in a field whose value is invalid.
      def caret_for_error : Color
        palette.danger
      end

      # The color form controls take when on (`accent-color`): checkbox
      # fill, radio dot, the filled part of a slider or progress bar.
      def control_accent : Color
        palette.brand_primary
      end

      # The background behind selected text: the brand mixed into the
      # canvas. Nil when the brand is the system accent, so each platform
      # keeps the person's own highlight color.
      def selection_background : Color?
        brand = palette.brand_primary
        return nil if brand.system_accent?
        ColorMath.mix(palette.surface_canvas, brand, state_tint.selection_fraction)
      end

      # Selected text keeps the primary text color.
      def selection_text : Color
        palette.text_primary
      end
    end
  end
end
