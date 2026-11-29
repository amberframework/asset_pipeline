# Dot ring loader: a ring of dots that light up in turn, a spinner for a
# region or a button (BUILD_PLAN C4, survey row 49).
# Part of the asset_pipeline cross-platform UI::View catalog.

require "../view"

module UI
  # A loading spinner drawn as a ring of dots (`UI::Effects::DotRing`). It is
  # a spinner, so it keeps turning under Reduce Motion.
  #
  # ```
  # UI::DotRingLoader.new(diameter: 28.0)
  # ```
  class DotRingLoader < View
    property diameter : Float64
    property dot_count : Int32
    property color : UI::Color = UI::Color.new(r: 0.40, g: 0.42, b: 0.47)
    # The motion tokens native timing reads.
    property motion : UI::Motion = UI::Motion.default

    def initialize(@diameter : Float64 = 28.0, @dot_count : Int32 = 8)
    end

    # Each dot's diameter: about a seventh of the ring.
    def dot_diameter : Float64
      (diameter * 0.15).clamp(1.0, 12.0).round(2)
    end

    # The dot ring this loader draws.
    def dot_ring : UI::Effects::DotRing
      UI::Effects::DotRing.new(dot_count: dot_count, dot_diameter: dot_diameter, color: color, motion: motion)
    end

    # The native look: a clear circle the dot ring draws in (round, so a
    # pulse ring added to the loader is round too).
    def fallback_view : View
      square = RoundedRectangle.new(corner_radius: diameter / 2.0, width: diameter, height: diameter)
      square.fill_color = UI::Color.new(r: 0.0, g: 0.0, b: 0.0, a: 0.0)
      square.accessibility_label = accessibility_label || "Loading"
      square.id = id
      square.test_id = test_id
      square.with_effect(dot_ring)
      square.adopt_effects_from(self)
      square
    end

    def accept(visitor : PlatformVisitor)
      visitor.visit(self)
    end
  end
end
