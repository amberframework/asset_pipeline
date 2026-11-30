module UI
  module Effects
    # A ring that grows out of a view and fades, on a loop: the pulsing
    # status dot (survey row 30). The ring takes the view's corner radius
    # and, unless `color` is given, its fill, so a round dot sends out a
    # round ring. A view with no fill of its own (a stack, a dot ring loader)
    # needs `color`. The ring grows past the view, so the view and its
    # ancestors must leave it unclipped.
    #
    # ```
    # UI::Circle.new(size: 10.0).with_effect(UI::Effects::PulseRing.new)
    # ```
    #
    # Timing: one ring per `loop-pulse` (1800 ms) on `ease-out`, scale 1 to
    # `ring_scale` and opacity 0.7 to 0. Reduce Motion stops the ring; the
    # dot stays.
    struct PulseRing < UI::Effect
      runs_on :render_server

      # How large the ring grows, as a multiple of the view, 1.5 to 4.
      getter ring_scale : Float64
      getter trigger : LoopTrigger
      getter motion : UI::Motion
      # The ring's color; nil copies the view's fill.
      getter color : UI::Color?

      def initialize(@ring_scale : Float64 = 2.4, @trigger : LoopTrigger = LoopTrigger::WhileShown, @motion : UI::Motion = UI::Motion.default, @color : UI::Color? = nil)
        unless 1.5 <= @ring_scale <= 4.0
          raise InvalidOptionError.new("PulseRing ring_scale must be 1.5 to 4, got #{@ring_scale}")
        end
      end

      def web_attributes : UI::Effect::WebAttributes
        list_of_custom_properties = [UI::Effect::CustomProperty.new("--ap-pulse-scale", ring_scale.round(3).to_s)]
        list_of_data_attributes = Effects.loop_trigger_attributes(trigger, :before)
        if ring_color = color
          list_of_custom_properties << UI::Effect::CustomProperty.new("--ap-pulse-color", Effects.css_rgb(ring_color))
          list_of_data_attributes << UI::Effect::DataAttribute.new("data-ap-pulse-fill", "color")
        end
        UI::Effect::WebAttributes.new("pulse-ring", list_of_custom_properties, list_of_data_attributes, :before,
          draws_past_host: true)
      end

      def attach_native(layer : Void*) : Nil
        {% if flag?(:macos) || flag?(:ios) %}
          x1, y1, x2, y2 = motion.ease_out.control_points
          ring_color = color
          LibSwiftKitBusyIndicators.apsk_effect_pulse_ring_attach(layer, motion.loop_pulse.total_seconds, ring_scale,
            x1, y1, x2, y2, trigger.value, motion.hold_busy_min.total_seconds,
            ring_color ? 1 : 0, ring_color.try(&.r) || 0.0, ring_color.try(&.g) || 0.0, ring_color.try(&.b) || 0.0, ring_color.try(&.a) || 0.0)
        {% end %}
      end

      def reduced_motion_form : UI::Effect::ReducedMotionForm
        UI::Effect::ReducedMotionForm::Stop
      end

      def linux_fallback : UI::Effect::LinuxFallback
        UI::Effect::LinuxFallback.new(
          static_look: "the steady dot, with no ring",
          gtk_technique: "GTK CSS: @keyframes growing a box-shadow spread while it fades")
      end
    end
  end
end
