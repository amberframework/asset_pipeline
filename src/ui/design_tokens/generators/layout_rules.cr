# The scroll and grid layout rules the web token sheet carries (BUILD_PLAN
# C7): scroll snap alignment, masonry packing with its fallbacks, the
# collapsing header on a scroll timeline, the fluid spacing tokens rounded
# with `round()`, and the palette cycle utility on `mod()`. They ship with
# the tokens, so every page the web renderer writes has them, with no extra
# stylesheet and no build step.

require "../../design_tokens"

module UI
  module DesignTokens
    module WebGenerator
      # Writes the scroll and grid layout rules.
      module LayoutRules
        extend self

        # The fluid spacing tokens (`--ap-space-fluid-*`), rounded to the
        # scale's snap step.
        def emit_root_vars(io : IO, tokens : Tokens, indent : String) : Nil
          scale = tokens.fluid_spacing
          io << "#{indent}/* fluid spacing — round() to the snap step (C7, row 54) */\n"
          scale.to_h.each do |key, step|
            io << "#{indent}--ap-space-fluid-#{key}: #{step.to_css(scale.snap_rem)};\n"
          end
        end

        def emit_rules(io : IO, tokens : Tokens) : Nil
          emit_fluid_fallback(io, tokens)
          emit_snap_rules(io)
          emit_masonry_rules(io)
          emit_collapsing_header_rules(io)
          emit_palette_cycle_rules(io)
        end

        # Browsers without `round()` keep the unrounded expression, so the
        # padding still grows with the window.
        private def emit_fluid_fallback(io : IO, tokens : Tokens) : Nil
          io << "@supports not (width: round(1px, 1px)) {\n  :root {\n"
          tokens.fluid_spacing.to_h.each do |key, step|
            io << "    --ap-space-fluid-#{key}: #{step.to_css_unrounded};\n"
          end
          io << "  }\n}\n"
          tokens.fluid_spacing.to_h.each_key do |key|
            io << ".ap-p-fluid-#{key} { padding: var(--ap-space-fluid-#{key}); }\n"
            io << ".ap-gap-fluid-#{key} { gap: var(--ap-space-fluid-#{key}); }\n"
          end
        end

        # Each child of a snapping scroll view's content stack is a snap point;
        # a collapsing header's title is not.
        private def emit_snap_rules(io : IO) : Nil
          {"start", "center", "end"}.each do |align|
            io << %([data-ap-snap-align="#{align}"] > :not([data-ap-collapsing-header]) > * { scroll-snap-align: #{align}; }\n)
          end
        end

        # `grid-template-rows: masonry` where supported, multi-column flow
        # where it is not, and the newer `display: grid-lanes` where a browser
        # ships that syntax instead.
        private def emit_masonry_rules(io : IO) : Nil
          io << %([data-ap-packing="masonry"] { display: grid; grid-template-columns: repeat(var(--ap-masonry-columns), minmax(0, 1fr)); grid-template-rows: masonry; align-items: start; }\n)
          io << "@supports not (grid-template-rows: masonry) {\n"
          io << %(  [data-ap-packing="masonry"] { display: block; columns: var(--ap-masonry-columns); column-gap: var(--ap-masonry-column-gap); }\n)
          io << %(  [data-ap-packing="masonry"] > * { break-inside: avoid; margin-block-end: var(--ap-masonry-row-gap); }\n)
          io << "}\n"
          io << "@supports (display: grid-lanes) {\n"
          io << %(  [data-ap-packing="masonry"] { display: grid-lanes; columns: auto; grid-template-columns: repeat(var(--ap-masonry-columns), minmax(0, 1fr)); }\n)
          io << %(  [data-ap-packing="masonry"] > * { margin-block-end: 0; }\n)
          io << "}\n"
        end

        # The header is sticky with its top `collapse_distance` above the
        # scroller, so it loses that height as the content scrolls. Its title
        # scale and tint run on `animation-timeline: scroll()` (transform and
        # opacity, so the compositor runs them); without scroll timelines,
        # ap-controls.js writes `--ap-header-progress` once per frame from a
        # passive scroll listener. The header follows the person's own
        # scrolling, so Reduce Motion leaves it as it is.
        private def emit_collapsing_header_rules(io : IO) : Nil
          io << <<-CSS
          [data-ap-collapsing-header] {
            position: sticky; top: calc(0px - var(--ap-header-distance)); z-index: 1; isolation: isolate;
            box-sizing: border-box; height: var(--ap-header-expanded); display: flex; align-items: flex-end;
            padding: 0 16px calc((var(--ap-header-collapsed) - var(--ap-header-title-size) * var(--ap-header-title-scale) * 1.2) / 2);
            background: var(--ap-color-surface-canvas);
          }
          [data-ap-collapsing-header]::before {
            content: ""; position: absolute; inset: 0; z-index: -1; pointer-events: none;
            background: var(--ap-color-surface-sunken); border-block-end: 1px solid color-mix(in oklch, currentColor 12%, transparent);
            opacity: var(--ap-header-progress, 0);
          }
          [data-ap-header-title] {
            font-size: var(--ap-header-title-size); font-weight: 700; line-height: 1.2; transform-origin: 0% 100%;
            transform: scale(calc(1 - var(--ap-header-progress, 0) * (1 - var(--ap-header-title-scale))));
          }
          [dir="rtl"] [data-ap-header-title] { transform-origin: 100% 100%; }
          @keyframes ap-header-tint { from { opacity: 0; } to { opacity: 1; } }
          @keyframes ap-header-title { from { transform: scale(1); } to { transform: scale(var(--ap-header-title-scale)); } }
          @supports (animation-timeline: scroll()) {
            [data-ap-collapsing-header]::before, [data-ap-header-title] {
              animation-timing-function: linear; animation-fill-mode: both; animation-duration: auto;
              animation-timeline: scroll(nearest block); animation-range: 0 var(--ap-header-distance);
            }
            [data-ap-collapsing-header]::before { animation-name: ap-header-tint; }
            [data-ap-header-title] { animation-name: ap-header-title; }
          }

          CSS
        end

        # `.ap-cycle-hue` colors item `--i` with the `mod(--i, count)`-th of
        # `--ap-cycle-count` evenly spaced hues (6 by default). Without
        # `mod()`, the hue angle alone wraps every 360 degrees, which lands on
        # the same colors for whole cycles.
        private def emit_palette_cycle_rules(io : IO) : Nil
          io << ".ap-cycle-hue { background-color: hsl(calc(mod(var(--i, 0), var(--ap-cycle-count, 6)) * 360deg / var(--ap-cycle-count, 6)) 70% 50%); }\n"
          io << "@supports not (width: mod(1px, 1px)) {\n"
          io << "  .ap-cycle-hue { background-color: hsl(calc(var(--i, 0) * 360deg / var(--ap-cycle-count, 6)) 70% 50%); }\n"
          io << "}\n"
        end
      end
    end
  end
end
