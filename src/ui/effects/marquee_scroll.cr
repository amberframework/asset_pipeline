module UI
  module Effects
    # Slides a strip that holds its content in `copy_count` equal copies to
    # the left by one copy (the strip's width over `copy_count`), on a loop,
    # so the strip never shows a seam (survey row 05). Put it on the strip
    # inside a clipping view; `UI::Marquee` builds both and picks the count
    # that covers its window.
    #
    # Timing: the strip moves 100 points per `marquee-pace` (2500 ms), linear.
    # On the web it pauses while the pointer is over it. Reduce Motion stops
    # it and shows the first items, still.
    struct MarqueeScroll < UI::Effect
      runs_on :render_server

      getter motion : UI::Motion
      # How many equal copies the strip holds; one loop slides by one copy.
      # The web's markup always holds two (`translateX(-50%)`).
      getter copy_count : Int32

      def initialize(@motion : UI::Motion = UI::Motion.default, @copy_count : Int32 = 2)
        raise ArgumentError.new("a marquee strip holds at least two copies, not #{@copy_count}") if @copy_count < 2
      end

      def web_attributes : UI::Effect::WebAttributes
        UI::Effect::WebAttributes.new("marquee-scroll")
      end

      def attach_native(layer : Void*) : Nil
        {% if flag?(:macos) || flag?(:ios) %}
          LibSwiftKitBusyIndicators.apsk_effect_marquee_scroll_attach(layer, motion.marquee_pace.total_seconds, copy_count)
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
