# The corner shape token (BUILD_PLAN C5, survey rows 14 and 57): how a
# rounded corner meets its straight edges.

module UI
  # How a rounded corner meets its straight edges. The radius stays the
  # view's own `corner_radius` (or a `RadiusScale` token); the shape decides
  # whether the curve starts as a quarter circle or eases in.
  #
  # The app-wide default is `UI::DesignTokens::Tokens#corner_shape`
  # (`Squircle`); one view overrides it with `UI::View#corner_shape`.
  #
  # | Shape | Web | macOS and iOS | Linux (GTK 4) |
  # |---|---|---|---|
  # | `Squircle` | `corner-shape: squircle`, read only by browsers that have it; others draw `border-radius` | `CALayer.cornerCurve = .continuous`, SwiftUI `RoundedRectangle(style: .continuous)` | circular `border-radius` (a continuous corner needs a custom `GskPath`) |
  # | `Round` | `corner-shape: round` | `CALayer.cornerCurve = .circular` | `border-radius` |
  #
  # The shape is static: nothing runs per frame. A corner radius that
  # animates keeps the curve it was given.
  enum CornerShape
    # A quarter-circle corner, the CSS default.
    Round
    # Apple's continuous corner: the curve eases into the straight edge.
    Squircle

    # The CSS `corner-shape` keyword.
    def css_keyword : String
      squircle? ? "squircle" : "round"
    end

    # The `CALayer.cornerCurve` value (`kCACornerCurveContinuous` or
    # `kCACornerCurveCircular`).
    def core_animation_corner_curve : String
      squircle? ? "continuous" : "circular"
    end
  end
end
