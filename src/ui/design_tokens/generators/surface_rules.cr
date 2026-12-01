# The surface rules the web token sheet carries (BUILD_PLAN C5): the frosted
# material, the background patterns, the corner shape utilities and the
# avatar photo's fade. They ship with the tokens, so every page the web
# renderer writes (`UI::Web::Renderer#inject_theme_css`) has them, with no
# extra stylesheet and no build step.

require "../../design_tokens"
# The pattern defaults live on the effect; loading it loads the view tree.
require "../../../ui"

module UI
  module DesignTokens
    module WebGenerator
      # Writes the surface rules. Every timing reads a motion token; every
      # look reads a material or pattern custom property, so a brand's token
      # overrides reach them.
      module SurfaceRules
        extend self

        # Zero specificity (`:where`), so a class an app writes for the panel
        # (its own border, its own fill) wins over the material's defaults.
        # An inline `background` on the view replaces the material's fill: a
        # frosted view takes its fill from the effect.
        FROSTED = %(:where([data-ap-effect~="frosted-material"]))

        # How much more opaque the fill gets where nothing behind it can be
        # blurred, so text on the panel keeps its contrast.
        FALLBACK_FILL_LIFT = 0.25

        # The light and dark edge colors of the frosted material: a faint
        # highlight, stronger on light surfaces where white reads less.
        EDGE_LIGHT = "oklch(1 0 0 / 0.55)"
        EDGE_DARK  = "oklch(1 0 0 / 0.16)"

        # The custom properties the surface rules add to `:root`.
        def emit_root_vars(io : IO, tokens : Tokens, indent : String) : Nil
          io << "#{indent}/* surfaces — corner shape and material edge (C5) */\n"
          io << "#{indent}--ap-corner-shape: #{tokens.corner_shape.css_keyword};\n"
          emit_edge_var(io, :light, indent)
        end

        # The material edge for *scheme*, emitted with each palette block.
        def emit_edge_var(io : IO, scheme : Symbol, indent : String) : Nil
          io << "#{indent}--ap-material-edge: #{scheme == :dark ? EDGE_DARK : EDGE_LIGHT};\n"
        end

        # The rules themselves.
        def emit_rules(io : IO, tokens : Tokens) : Nil
          io << "/* surfaces (BUILD_PLAN C5) */\n"
          emit_frosted_material(io)
          emit_background_patterns(io)
          emit_corner_utilities(io)
          emit_avatar(io)
        end

        private def emit_frosted_material(io : IO) : Nil
          filter = "blur(var(--ap-frost-blur, var(--ap-material-blur-regular))) " \
                   "saturate(var(--ap-frost-saturate, var(--ap-material-saturation-regular))) " \
                   "brightness(var(--ap-frost-brightness, var(--ap-material-brightness-regular)))"
          io << "#{FROSTED} {\n"
          io << "  background: color-mix(in oklch, var(--ap-color-surface-panel) calc(var(--ap-frost-fill, var(--ap-material-opacity-regular)) * 100%), transparent);\n"
          io << "  -webkit-backdrop-filter: #{filter};\n"
          io << "  backdrop-filter: #{filter};\n"
          io << "  border: var(--ap-frost-edge-width, 1px) solid var(--ap-material-edge);\n"
          io << "  transition: opacity var(--ap-motion-duration-fast) var(--ap-motion-ease-out);\n"
          io << "}\n"
          io << "@starting-style {\n  #{FROSTED} { opacity: 0; }\n}\n"
          io << "@media (prefers-reduced-motion: reduce) {\n"
          io << "  #{FROSTED} { transition-duration: var(--ap-motion-duration-reduced-motion); transition-timing-function: linear; }\n"
          io << "}\n"
          io << "@supports not ((backdrop-filter: blur(1px)) or (-webkit-backdrop-filter: blur(1px))) {\n"
          io << "  #{FROSTED} { background: color-mix(in oklch, var(--ap-color-surface-panel) calc(min(1, var(--ap-frost-fill, var(--ap-material-opacity-regular)) + #{FALLBACK_FILL_LIFT}) * 100%), transparent); }\n"
          io << "}\n"
          io << "@media (prefers-reduced-transparency: reduce) {\n"
          io << "  #{FROSTED} { background: var(--ap-color-surface-panel); -webkit-backdrop-filter: none; backdrop-filter: none; }\n"
          io << "}\n"
        end

        private def emit_background_patterns(io : IO) : Nil
          UI::Effects::BackgroundPattern::Shape.each do |pattern_shape|
            cell = "var(--ap-pattern-cell, #{format_px(UI::Effects::BackgroundPattern.default_cell_size(pattern_shape))})"
            mark = "var(--ap-pattern-mark, #{format_px(UI::Effects::BackgroundPattern.default_mark_width(pattern_shape, UI::Effects::BackgroundPattern.default_cell_size(pattern_shape)))})"
            ink = "var(--ap-pattern-ink, #{UI::Effects.css_rgb(UI::Effects::BackgroundPattern::DEFAULT_INK)})"
            name = pattern_shape.css_name
            io << %([data-ap-effect~="pattern-#{name}"], .ap-bg-#{name} {\n)
            case pattern_shape
            when .grid?
              io << "  background-image: linear-gradient(#{ink} #{mark}, transparent #{mark}), linear-gradient(90deg, #{ink} #{mark}, transparent #{mark});\n"
              io << "  background-size: #{cell} #{cell};\n"
            when .dots?
              io << "  background-image: radial-gradient(circle at center, #{ink} calc(#{mark} / 2), transparent calc(#{mark} / 2 + 0.5px));\n"
              io << "  background-size: #{cell} #{cell};\n"
            when .stripes?
              io << "  background-image: repeating-linear-gradient(45deg, #{ink} 0 #{mark}, transparent #{mark} #{cell});\n"
              # One tile of side cell * sqrt(2), the tile native platforms
              # repeat, so both start the bands at each tile's bottom-left
              # corner and line up from the top-left as every tile does.
              io << "  background-size: calc(#{cell} * 1.41421356) calc(#{cell} * 1.41421356);\n"
            when .checkerboard?
              io << "  background-image: repeating-conic-gradient(#{ink} 0 25%, transparent 0 50%);\n"
              io << "  background-size: calc(#{cell} * 2) calc(#{cell} * 2);\n"
            end
            io << "}\n"
          end
        end

        private def emit_corner_utilities(io : IO) : Nil
          UI::CornerShape.each do |shape|
            io << ".ap-corner-#{shape.css_keyword} { corner-shape: #{shape.css_keyword}; }\n"
          end
        end

        # The photo fades in once it has loaded: ap-controls.js marks a photo
        # that is still loading with data-ap-avatar-waiting and removes the
        # mark on load. A page without the runtime shows the photo as soon as
        # it decodes, with no fade.
        private def emit_avatar(io : IO) : Nil
          photo = "[data-ap-avatar-photo]"
          io << "#{photo} { transition: opacity var(--ap-motion-duration-fast) var(--ap-motion-ease-out); }\n"
          io << "#{photo}[data-ap-avatar-waiting] { opacity: 0; transition: none; }\n"
          io << "@media (prefers-reduced-motion: reduce) {\n"
          io << "  #{photo} { transition-duration: var(--ap-motion-duration-reduced-motion); transition-timing-function: linear; }\n"
          io << "}\n"
        end

        private def format_px(points : Float64) : String
          UI::Effects.css_px(points)
        end
      end
    end
  end
end
