module UI
  module Effects
    # A light band that sweeps across a view on a loop: the skeleton
    # placeholder shimmer (survey row 18). The view stays still; only the
    # band moves, on the render server (`CAGradientLayer` end points natively,
    # `background-position` on the web).
    #
    # ```
    # UI::RoundedRectangle.new(width: 240.0, height: 14.0).with_effect(UI::Effects::SweepingShimmer.new)
    # UI::Button.new("Sync").with_effect(UI::Effects::SweepingShimmer.new(trigger: :while_busy))
    # ```
    #
    # Timing: one sweep per `loop-shimmer` (1200 ms), linear. Reduce Motion
    # stops the band; the view keeps its resting fill.
    struct SweepingShimmer < UI::Effect
      runs_on :render_server

      # The band's width as a share of the view's width, 0.05 to 0.9.
      getter band_width_fraction : Float64
      getter trigger : LoopTrigger
      # The motion tokens native timing reads (the web reads the CSS tokens).
      getter motion : UI::Motion

      def initialize(@band_width_fraction : Float64 = 0.3, @trigger : LoopTrigger = LoopTrigger::WhileShown, @motion : UI::Motion = UI::Motion.default)
        unless 0.05 <= @band_width_fraction <= 0.9
          raise InvalidOptionError.new("SweepingShimmer band_width_fraction must be 0.05 to 0.9, got #{@band_width_fraction}")
        end
      end

      def web_attributes : UI::Effect::WebAttributes
        UI::Effect::WebAttributes.new("sweeping-shimmer",
          [UI::Effect::CustomProperty.new("--ap-shimmer-band", "#{(band_width_fraction * 100).round.to_i}%")],
          Effects.loop_trigger_attributes(trigger, :after), :after,
          clips_host: true)
      end

      def attach_native(layer : Void*) : Nil
        {% if flag?(:macos) || flag?(:ios) %}
          LibSwiftKitBusyIndicators.apsk_effect_sweeping_shimmer_attach(layer, motion.loop_shimmer.total_seconds,
            band_width_fraction, trigger.value, motion.hold_busy_min.total_seconds)
        {% end %}
      end

      def reduced_motion_form : UI::Effect::ReducedMotionForm
        UI::Effect::ReducedMotionForm::Stop
      end

      def linux_fallback : UI::Effect::LinuxFallback
        UI::Effect::LinuxFallback.new(
          static_look: "the view's resting fill, with no band",
          gtk_technique: "GTK CSS: a linear-gradient background twice the widget's width, background-position moved by @keyframes")
      end
    end
  end
end
