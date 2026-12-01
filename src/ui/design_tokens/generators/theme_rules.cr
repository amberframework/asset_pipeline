# The web half of the theme and color utilities (BUILD_PLAN C1): derived
# color custom properties, `light-dark()`, `contrast-color()`, and the
# `accent-color`, `caret-color`, `::selection` and `:has()` rules that
# `WebGenerator` writes into web_tokens.css.

require "../theme_colors"

module UI
  module DesignTokens
    # Writes the C1 theme rules into the web tokens file.
    #
    # Each fill role (`ThemeColors::FILL_ROLES`) gets four derived custom
    # properties per scheme:
    #
    # | Property | Value |
    # |---|---|
    # | `--ap-color-<role>-label` | black or white, whichever reads better (WCAG); `contrast-color()` where the browser has it, for roles that follow the system accent |
    # | `--ap-color-<role>-hovered` | `color-mix(in oklab, <role>, <away from label> 8%)` |
    # | `--ap-color-<role>-pressed` | the same mix at 16 % |
    # | `--ap-color-<role>-disabled` | `color-mix(in oklab, <role>, surface-canvas 55%)` |
    #
    # The mixes reference the role's custom property, so a brand that
    # overrides `--ap-color-<role>` in CSS carries its tints with it. Native
    # platforms bake the same mixes (`ColorMath.mix`) into Swift.
    module ThemeRules
      extend self

      # The color a fill's state tints move toward when its label color is
      # not known at build time (the system accent): Apple draws white text
      # on the accent, so the accent darkens.
      SYSTEM_ACCENT_LABEL = "#fff"

      # The custom properties derived from *tokens* in *scheme*, as
      # `{name, value}` pairs in a fixed order.
      def derived_vars(tokens : Tokens, scheme : Symbol) : Array(Tuple(String, String))
        theme = ThemeColors.for(tokens, scheme)
        state_tint = tokens.state_tint
        list_of_vars = [] of Tuple(String, String)
        colors_by_role = theme.palette.to_h
        ThemeColors::FILL_ROLES.each do |role|
          fill = colors_by_role[role]
          if fill.system_accent?
            label = SYSTEM_ACCENT_LABEL
            target = "#000"
          else
            fill_colors = theme.fill_colors_for(role, fill)
            label = fill_colors.label.to_hex
            target = fill_colors.state_target.to_hex
          end
          list_of_vars << {"--ap-color-#{role}-label", label}
          list_of_vars << {"--ap-color-#{role}-hovered", mix_css(role, target, state_tint.hover_fraction)}
          list_of_vars << {"--ap-color-#{role}-pressed", mix_css(role, target, state_tint.pressed_fraction)}
          list_of_vars << {"--ap-color-#{role}-disabled", mix_css(role, "var(--ap-color-surface-canvas)", state_tint.disabled_fraction)}
        end
        list_of_vars << {"--ap-color-control-accent", "var(--ap-color-brand-primary)"}
        list_of_vars << {"--ap-color-caret", "var(--ap-color-brand-primary)"}
        list_of_vars << {"--ap-color-caret-error", "var(--ap-color-danger)"}
        list_of_vars << {"--ap-color-selection-background",
                         "color-mix(in oklab, var(--ap-color-surface-canvas), var(--ap-color-brand-primary) #{percent(state_tint.selection_fraction)})"}
        list_of_vars << {"--ap-color-selection-text", "var(--ap-color-text-primary)"}
        list_of_vars
      end

      # Writes the derived properties for *scheme* inside an open block.
      def emit_derived_vars(io : IO, tokens : Tokens, scheme : Symbol, indent : String) : Nil
        io << "#{indent}/* derived theme colors (C1): labels, state tints, caret, selection */\n"
        derived_vars(tokens, scheme).each do |name, value|
          io << "#{indent}#{name}: #{value};\n"
        end
      end

      # Writes everything after the scheme blocks: `light-dark()`,
      # `contrast-color()`, and the control rules.
      def emit_rules(io : IO, tokens : Tokens) : Nil
        emit_light_dark(io, tokens)
        io << "\n"
        emit_contrast_color(io, tokens)
        io << "\n"
        emit_control_rules(io, tokens)
      end

      # Every color token as one `light-dark()` pair (survey row 76). The
      # `@media (prefers-color-scheme: dark)` and `[data-ap-theme]` blocks
      # above stay as the path for browsers without `light-dark()`; where it
      # exists this block comes later and wins, so each token follows the
      # `color-scheme` of the element that uses it.
      private def emit_light_dark(io : IO, tokens : Tokens) : Nil
        io << "/* every color token follows color-scheme through light-dark() (C1, row 76) */\n"
        io << "[data-ap-theme=\"light\"] { color-scheme: light; }\n"
        io << "[data-ap-theme=\"dark\"] { color-scheme: dark; }\n"
        io << "@supports (color: light-dark(#000, #fff)) {\n"
        io << "  :root, [data-ap-theme] {\n"
        light_palette = tokens.colors_light.to_h
        dark_palette = tokens.colors_dark.to_h
        light_palette.each do |name, light_color|
          dark_color = dark_palette[name]
          io << "    --ap-color-#{name}: #{light_dark(light_color.to_css, dark_color.to_css)};\n"
        end
        light_vars = derived_vars(tokens, :light)
        dark_vars = derived_vars(tokens, :dark).to_h
        light_vars.each do |name, light_value|
          dark_value = dark_vars[name]
          value = light_value == dark_value ? light_value : light_dark(light_value, dark_value)
          io << "    #{name}: #{value};\n"
        end
        io << "  }\n"
        io << "}\n"
      end

      # Labels on fills whose value is only known in the browser (row 74).
      # A role that follows the system accent asks `contrast-color()`; so
      # does `.ap-fill-custom`, a fill set at runtime through `--ap-fill`.
      private def emit_contrast_color(io : IO, tokens : Tokens) : Nil
        io << "/* readable labels on runtime fills: contrast-color() where supported (C1, row 74) */\n"
        io << ".ap-fill-custom {\n"
        io << "  background-color: var(--ap-fill);\n"
        io << "  color: var(--ap-fill-label, #{SYSTEM_ACCENT_LABEL});\n"
        io << "  transition: background-color var(--ap-motion-duration-fast) var(--ap-motion-ease-out);\n"
        io << "}\n"
        io << ".ap-fill-custom:hover { background-color: color-mix(in oklab, var(--ap-fill), var(--ap-fill-state-target, #000) #{percent(tokens.state_tint.hover_fraction)}); }\n"
        io << ".ap-fill-custom:active { background-color: color-mix(in oklab, var(--ap-fill), var(--ap-fill-state-target, #000) #{percent(tokens.state_tint.pressed_fraction)}); transition-duration: 0s; }\n"
        io << "@supports (color: contrast-color(red)) {\n"
        accent_roles = (ThemeColors.for(tokens, :light).system_accent_roles + ThemeColors.for(tokens, :dark).system_accent_roles).uniq
        unless accent_roles.empty?
          io << "  :root, [data-ap-theme] {\n"
          accent_roles.each do |role|
            io << "    --ap-color-#{role}-label: contrast-color(var(--ap-color-#{role}));\n"
            # The tints move away from that label: contrast-color() of the
            # label is the other of black and white, so contrast only grows.
            away_from_label = "contrast-color(contrast-color(var(--ap-color-#{role})))"
            io << "    --ap-color-#{role}-hovered: #{mix_css(role, away_from_label, tokens.state_tint.hover_fraction)};\n"
            io << "    --ap-color-#{role}-pressed: #{mix_css(role, away_from_label, tokens.state_tint.pressed_fraction)};\n"
          end
          io << "  }\n"
        end
        io << "  .ap-fill-custom { color: contrast-color(var(--ap-fill)); }\n"
        # Runtime fills move away from that label too.
        custom_away = "contrast-color(contrast-color(var(--ap-fill)))"
        io << "  .ap-fill-custom:hover { background-color: color-mix(in oklab, var(--ap-fill), #{custom_away} #{percent(tokens.state_tint.hover_fraction)}); }\n"
        io << "  .ap-fill-custom:active { background-color: color-mix(in oklab, var(--ap-fill), #{custom_away} #{percent(tokens.state_tint.pressed_fraction)}); }\n"
        io << "}\n"
      end

      # Form controls, caret, selection, fills and `:has()` state rules.
      # Selectors sit in `:where()` so an app's own rules win at any
      # specificity.
      private def emit_control_rules(io : IO, tokens : Tokens) : Nil
        io << "/* form controls take the brand: accent-color and caret-color, set again on each\n"
        io << "   [data-ap-theme] region so its own color-scheme resolves them (C1, rows 72, 21, 73) */\n"
        io << ":root, [data-ap-theme] {\n"
        io << "  accent-color: var(--ap-color-control-accent);\n"
        io << "  caret-color: var(--ap-color-caret);\n"
        io << "}\n"
        io << ":where([aria-invalid=\"true\"]) { caret-color: var(--ap-color-caret-error); }\n"
        io << "\n"
        io << "/* selected text in the brand (C1, row 42) */\n"
        io << "::selection {\n"
        io << "  background-color: var(--ap-color-selection-background);\n"
        io << "  color: var(--ap-color-selection-text);\n"
        io << "}\n"
        io << "\n"
        io << "/* fills with readable labels and derived state tints (C1, rows 40 and 74).\n"
        io << "   Hover eases in over duration-fast; press is instant; release eases out. */\n"
        ThemeColors::FILL_ROLES.each do |role|
          io << ":where(.ap-fill-#{role}) {\n"
          io << "  background-color: var(--ap-color-#{role});\n"
          io << "  color: var(--ap-color-#{role}-label);\n"
          io << "  transition: background-color var(--ap-motion-duration-fast) var(--ap-motion-ease-out);\n"
          io << "}\n"
          io << ":where(.ap-fill-#{role}):hover { background-color: var(--ap-color-#{role}-hovered); }\n"
          io << ":where(.ap-fill-#{role}):active { background-color: var(--ap-color-#{role}-pressed); transition-duration: 0s; }\n"
          io << ":where(.ap-fill-#{role}):disabled, :where(.ap-fill-#{role})[aria-disabled=\"true\"] { background-color: var(--ap-color-#{role}-disabled); }\n"
        end
        io << "\n"
        io << "/* state styling with :has(), no script (C1, row 10) */\n"
        io << ":where(.ap-field) {\n"
        io << "  border: 1px solid var(--ap-color-border-default);\n"
        io << "  border-radius: var(--ap-radius-md);\n"
        io << "  transition: border-color var(--ap-motion-duration-fast) var(--ap-motion-ease-out), box-shadow var(--ap-motion-duration-fast) var(--ap-motion-ease-out);\n"
        io << "}\n"
        io << ":where(.ap-field):has(:focus-visible) { border-color: var(--ap-color-border-focus); box-shadow: 0 0 0 3px color-mix(in oklch, var(--ap-color-border-focus) 35%, transparent); }\n"
        io << ":where(.ap-field):has([aria-invalid=\"true\"]) { border-color: var(--ap-color-danger); }\n"
        io << ":where(.ap-field):has([aria-invalid=\"true\"]) :where(.ap-field__message) { color: var(--ap-color-danger); }\n"
        io << ":where(.ap-option-card) {\n"
        io << "  border: 1px solid var(--ap-color-border-default);\n"
        io << "  border-radius: var(--ap-radius-md);\n"
        io << "  transition: border-color var(--ap-motion-duration-fast) var(--ap-motion-ease-out), background-color var(--ap-motion-duration-fast) var(--ap-motion-ease-out);\n"
        io << "}\n"
        io << ":where(.ap-option-card):has(:checked) {\n"
        io << "  border-color: var(--ap-color-control-accent);\n"
        io << "  background-color: color-mix(in oklch, var(--ap-color-surface-panel), var(--ap-color-control-accent) 10%);\n"
        io << "}\n"
        io << ":where(.ap-option-card):has(:disabled) { color: var(--ap-color-text-muted); }\n"
      end

      # The inline style that gives an element a fill chosen at runtime:
      # the fill, its WCAG label color and the color its state tints move
      # toward, all computed here (the `.ap-fill-custom` class reads them).
      def custom_fill_style(fill : Color) : String
        if fill.system_accent?
          return "--ap-fill: AccentColor; --ap-fill-label: #{SYSTEM_ACCENT_LABEL}; --ap-fill-state-target: #000"
        end
        label = ColorMath.label_color_for(fill)
        target = label == ColorMath::BLACK ? ColorMath::WHITE : ColorMath::BLACK
        "--ap-fill: #{fill.to_oklch_css}; --ap-fill-label: #{label.to_hex}; --ap-fill-state-target: #{target.to_hex}"
      end

      private def mix_css(role : String, target : String, fraction : Float64) : String
        "color-mix(in oklab, var(--ap-color-#{role}), #{target} #{percent(fraction)})"
      end

      private def light_dark(light : String, dark : String) : String
        "light-dark(#{light}, #{dark})"
      end

      private def percent(fraction : Float64) : String
        value = (fraction * 100.0).round(2)
        value == value.to_i ? "#{value.to_i}%" : "#{value}%"
      end
    end
  end
end
