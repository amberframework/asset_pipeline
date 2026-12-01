# Fluid spacing snapped to the spacing ladder (BUILD_PLAN wave C7, survey
# row 54): each step grows with the viewport and is rounded to a fixed step
# with CSS `round()`, so padding never lands on an odd fraction of a pixel.

require "../layout/layout_math"

module UI
  module DesignTokens
    # One fluid spacing step: `round(calc(base_rem + viewport_percent vw), snap_rem)`.
    record FluidStep,
      base_rem : Float64,
      viewport_percent : Float64 do
      # The CSS expression, rounded to *snap_rem*.
      def to_css(snap_rem : Float64) : String
        "round(calc(#{FluidStep.css_number(base_rem)}rem + #{FluidStep.css_number(viewport_percent)}vw), #{FluidStep.css_number(snap_rem)}rem)"
      end

      # The same expression with no rounding, for browsers without `round()`.
      def to_css_unrounded : String
        "calc(#{FluidStep.css_number(base_rem)}rem + #{FluidStep.css_number(viewport_percent)}vw)"
      end

      # The step in points for a viewport *viewport_width* points wide, as
      # the web computes it (1 rem = *rem_points*), rounded to *snap_rem*.
      # Native renderers call this at layout time.
      def points(viewport_width : Float64, snap_rem : Float64, rem_points : Float64 = 16.0) : Float64
        UI::LayoutMath.round_to_step(base_rem * rem_points + viewport_percent * viewport_width / 100.0, snap_rem * rem_points)
      end

      # :nodoc:
      def self.css_number(value : Float64) : String
        value == value.round ? value.to_i.to_s : value.to_s
      end
    end

    # The fluid spacing steps (`--ap-space-fluid-sm` to `-xl`) and the step
    # they snap to. A brand overrides it with `Brand#override_fluid_spacing`.
    record FluidSpacingScale,
      snap_rem : Float64,
      sm : FluidStep,
      md : FluidStep,
      lg : FluidStep,
      xl : FluidStep do
      # Every step by its token key, in order.
      def to_h : Hash(String, FluidStep)
        {"sm" => sm, "md" => md, "lg" => lg, "xl" => xl}
      end
    end
  end
end
