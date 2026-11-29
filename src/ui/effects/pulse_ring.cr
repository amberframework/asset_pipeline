module UI
  module Effects
    # A ring that grows out of a view and fades, on a loop: the pulsing
    # status dot (survey row 30). The ring takes the view's own fill and
    # corner radius, so a round dot sends out a round ring.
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

      def initialize(@ring_scale : Float64 = 2.4, @trigger : LoopTrigger = LoopTrigger::WhileShown, @motion : UI::Motion = UI::Motion.default)
        unless 1.5 <= @ring_scale <= 4.0
          raise InvalidOptionError.new("PulseRing ring_scale must be 1.5 to 4, got #{@ring_scale}")
        end
      end

      def web_attributes : UI::Effect::WebAttributes
        UI::Effect::WebAttributes.new("pulse-ring",
          [UI::Effect::CustomProperty.new("--ap-pulse-scale", ring_scale.round(3).to_s)],
          Effects.loop_trigger_attributes(trigger, :before), :before,
          draws_past_host: true)
      end

      def attach_native(layer : Void*) : Nil
        {% if flag?(:macos) || flag?(:ios) %}
          x1, y1, x2, y2 = motion.ease_out.control_points
          LibSwiftKitBusyIndicators.apsk_effect_pulse_ring_attach(layer, motion.loop_pulse.total_seconds, ring_scale,
            x1, y1, x2, y2, trigger.value, motion.hold_busy_min.total_seconds)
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
