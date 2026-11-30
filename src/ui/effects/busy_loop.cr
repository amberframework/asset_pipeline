# What the busy-indicator effects share (BUILD_PLAN C4): when a loop runs,
# the error their options raise, and the SwiftKit entry points they call.

require "../motion"

module UI
  module Effects
    # Raised when an effect is built with an option outside its range.
    class InvalidOptionError < ArgumentError
    end

    # When a looping effect (a shimmer, a pulse, a flowing gradient) runs.
    enum LoopTrigger
      # From the moment the view is on screen until it leaves: a skeleton
      # placeholder, a status dot, a thinking bar.
      WhileShown = 0
      # Only while the control it is on shows busy. Once it has started, it
      # keeps running at least `hold-busy-min` (300 ms), so it never flashes
      # (design guide, section 1.4).
      WhileBusy = 1
    end

    # Writes a `UI::Color` as a CSS `rgb()` value, for an effect's custom
    # properties.
    # :nodoc:
    def self.css_rgb(color : UI::Color) : String
      "rgb(#{(color.r * 255).round.to_i} #{(color.g * 255).round.to_i} #{(color.b * 255).round.to_i} / #{color.a.round(3)})"
    end

    # The attribute a `WhileBusy` loop writes, named for the pseudo-element
    # it draws on (`data-ap-loop-after="busy"`), so its CSS runs only while
    # `data-ap-state="busy"` and leaves another loop on the element alone.
    # :nodoc:
    def self.loop_trigger_attributes(trigger : LoopTrigger, pseudo_element : UI::Effect::PseudoElement) : Array(UI::Effect::DataAttribute)
      return [] of UI::Effect::DataAttribute if trigger.while_shown?
      [UI::Effect::DataAttribute.new("data-ap-loop-#{pseudo_element.to_s.downcase}", "busy")]
    end

    {% if flag?(:macos) || flag?(:ios) %}
      # The `@_cdecl` entry points of the busy-indicator effects
      # (`Sources/AssetPipelineSwiftKit/Effects/LoopingGradient.swift`,
      # `PulseRing.swift`, `Stagger.swift` and `Marquee.swift`). Every time
      # is in seconds and comes from the motion tokens; a curve is its four
      # cubic Bézier control points.
      @[Link(framework: "QuartzCore")]
      lib LibSwiftKitBusyIndicators
        fun apsk_effect_sweeping_shimmer_attach(layer : Void*, period : Float64, band_width_fraction : Float64, loop_trigger : Int32, hold_busy_min : Float64)
        fun apsk_effect_flowing_gradient_attach(layer : Void*, period : Float64, rgba_components : Float64*, color_count : Int32, loop_trigger : Int32, hold_busy_min : Float64)
        fun apsk_effect_pulse_ring_attach(layer : Void*, period : Float64, ring_scale : Float64, x1 : Float64, y1 : Float64, x2 : Float64, y2 : Float64, loop_trigger : Int32, hold_busy_min : Float64,
                                          has_color : Int32, r : Float64, g : Float64, b : Float64, a : Float64)
        fun apsk_effect_dot_ring_attach(layer : Void*, period : Float64, dot_count : Int32, dot_diameter : Float64, red : Float64, green : Float64, blue : Float64, alpha : Float64)
        fun apsk_effect_staggered_entrance_attach(layer : Void*, step : Float64, duration : Float64, offset : Float64, x1 : Float64, y1 : Float64, x2 : Float64, y2 : Float64)
        fun apsk_effect_marquee_scroll_attach(layer : Void*, pace : Float64, copy_count : Int32)
        # Whether the loop of the busy-indicator effect named *effect_name*
        # on *layer* is running (1), stopped (0), or not attached (-1).
        # Specs and the gates use it.
        fun apsk_effect_busy_loop_state(layer : Void*, effect_name : UInt8*) : Int32
        # Forces Reduce Motion on (1) or off (0), or back to the platform
        # setting (-1). For the catalog capture tool and specs.
        fun apsk_effect_override_reduce_motion(mode : Int32)
      end
    {% end %}
  end
end
