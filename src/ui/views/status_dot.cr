# Status dot: a small colored dot beside a label, sending out a fading ring
# while the status is live (BUILD_PLAN C4, survey row 30).
# Part of the asset_pipeline cross-platform UI::View catalog.

require "../view"

module UI
  # A status indicator: a dot in the tone's color, its label, and a ring
  # that pulses out of the dot (`UI::Effects::PulseRing`) for every tone
  # but `Offline`.
  #
  # ```
  # UI::StatusDot.new("Online now")
  # UI::StatusDot.new("Deploying…", tone: :busy)
  # UI::StatusDot.new("Offline", tone: :offline)
  # ```
  class StatusDot < View
    # What the dot says.
    enum Tone
      # Present and reachable: green.
      Online
      # Working on something long: amber.
      Busy
      # Recording or streaming: red.
      Live
      # Away: gray, and it does not pulse.
      Offline
    end

    property label : String
    property tone : Tone
    # Whether the ring pulses out of the dot.
    property? pulses : Bool
    property dot_diameter : Float64 = 10.0
    # The motion tokens native timing reads.
    property motion : UI::Motion = UI::Motion.default

    def initialize(@label : String, @tone : Tone = Tone::Online, pulses : Bool? = nil)
      @pulses = pulses.nil? ? !@tone.offline? : pulses
    end

    # The dot's color for its tone.
    def tone_color : UI::Color
      case tone
      in .online?  then UI::Color.new(r: 0.133, g: 0.773, b: 0.369)
      in .busy?    then UI::Color.new(r: 0.961, g: 0.620, b: 0.043)
      in .live?    then UI::Color.new(r: 0.937, g: 0.267, b: 0.267)
      in .offline? then UI::Color.new(r: 0.580, g: 0.600, b: 0.640)
      end
    end

    # The ring the dot sends out, or nil when it does not pulse.
    def pulse_ring : UI::Effects::PulseRing?
      UI::Effects::PulseRing.new(motion: motion) if pulses?
    end

    # The dot alone, with its ring.
    def dot_view : Circle
      dot = Circle.new(size: dot_diameter)
      dot.fill_color = tone_color
      if ring = pulse_ring
        dot.with_effect(ring)
      end
      dot
    end

    # The native look: the dot and its label in a row, with room for the
    # ring to grow.
    def fallback_view : View
      row = HStack.new(spacing: dot_diameter, alignment: UI::Alignment::Center)
      row << dot_view.as(View)
      row << Label.new(label).as(View)
      row.accessibility_label = accessibility_label
      row.id = id
      row.test_id = test_id
      row.adopt_effects_from(self)
      row
    end

    def accept(visitor : PlatformVisitor)
      visitor.visit(self)
    end
  end
end
