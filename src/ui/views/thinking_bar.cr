# Thinking bar: a thin bar with a flowing multicolor gradient, the region
# busy look for work longer than an in-control spinner (BUILD_PLAN C4,
# survey row 66). Part of the asset_pipeline cross-platform UI::View catalog.

require "../view"

module UI
  # An indeterminate progress bar for a page, a panel or an assistant's
  # reply. A gradient flows along it (`UI::Effects::FlowingGradient`) and
  # its ends fade out.
  #
  # ```
  # UI::ThinkingBar.new(width: 360.0)
  # ```
  class ThinkingBar < View
    property width : Float64
    property height : Float64
    property list_of_colors : Array(UI::Color) = UI::Effects::FlowingGradient::LIST_OF_DEFAULT_COLORS.dup
    # The motion tokens native timing reads.
    property motion : UI::Motion = UI::Motion.default

    def initialize(@width : Float64 = 320.0, @height : Float64 = 4.0)
    end

    # The flowing gradient this bar carries.
    def flowing_gradient : UI::Effects::FlowingGradient
      UI::Effects::FlowingGradient.new(list_of_colors: list_of_colors, motion: motion)
    end

    # The bar's track under the gradient: its first color, faint. It is
    # what shows where effects do not run (Android, a Linux app).
    def track_color : UI::Color
      first = list_of_colors.first
      UI::Color.new(r: first.r, g: first.g, b: first.b, a: 0.18)
    end

    # The native look: a fully rounded bar with the flowing gradient.
    def fallback_view : View
      bar = RoundedRectangle.new(corner_radius: height / 2.0, width: width, height: height)
      bar.fill_color = track_color
      bar.accessibility_label = accessibility_label || "Working"
      bar.id = id
      bar.test_id = test_id
      bar.with_effect(flowing_gradient)
      bar.adopt_effects_from(self)
      bar
    end

    def accept(visitor : PlatformVisitor)
      visitor.visit(self)
    end
  end
end
