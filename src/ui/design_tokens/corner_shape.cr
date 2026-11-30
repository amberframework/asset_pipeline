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

    # The shape *view*'s rounded corners draw with: the view's own shape;
    # else `Round` for a circle or capsule (a radius of at least half its
    # smaller pinned side), so it stays round; else *app_shape*.
    def self.for_view(view : View, app_shape : CornerShape) : CornerShape
      if own_shape = view.corner_shape
        return own_shape
      end
      list_of_sides = [view.minimum_width, view.maximum_width, view.minimum_height, view.maximum_height].compact.select(&.positive?)
      smaller_side = list_of_sides.min?
      return Round if smaller_side && view.corner_radius * 2.0 >= smaller_side
      app_shape
    end
  end
end
