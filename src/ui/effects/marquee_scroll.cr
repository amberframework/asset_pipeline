module UI
  module Effects
    # Slides a strip that holds its content twice to the left by one copy's
    # width, on a loop, so the strip never shows a seam (survey row 05). Put
    # it on the strip inside a clipping view; `UI::Marquee` builds both.
    #
    # Timing: the strip moves 100 points per `marquee-pace` (2500 ms), linear.
    # On the web it pauses while the pointer is over it. Reduce Motion stops
    # it and shows the first items, still.
    struct MarqueeScroll < UI::Effect
      runs_on :render_server

      getter motion : UI::Motion

      def initialize(@motion : UI::Motion = UI::Motion.default)
      end

      def web_attributes : UI::Effect::WebAttributes
        UI::Effect::WebAttributes.new("marquee-scroll")
      end

      def attach_native(layer : Void*) : Nil
        {% if flag?(:macos) || flag?(:ios) %}
          LibSwiftKitBusyIndicators.apsk_effect_marquee_scroll_attach(layer, motion.marquee_pace.total_seconds)
        {% end %}
      end

      def reduced_motion_form : UI::Effect::ReducedMotionForm
        UI::Effect::ReducedMotionForm::Stop
      end

      def linux_fallback : UI::Effect::LinuxFallback
        UI::Effect::LinuxFallback.new(
          static_look: "the first items in a still row",
          gtk_technique: "GTK CSS: @keyframes on transform: translateX in pixels set from code (GTK CSS has no percent of the widget's own width)")
      end
    end
  end
end
