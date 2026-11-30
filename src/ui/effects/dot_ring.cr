module UI
  module Effects
    # A ring of dots that light up one after another: a loading spinner
    # (survey row 49's dot ring). Natively one `CAReplicatorLayer` draws the
    # dots and delays each copy; on the web each dot's delay is its index
    # times the step.
    #
    # ```
    # UI::Rectangle.new(width: 28.0, height: 28.0).with_effect(UI::Effects::DotRing.new)
    # ```
    #
    # Timing: one turn per `loop-spin` (1000 ms); each dot starts
    # `loop-spin / dot_count` after the one before. It is a spinner, so it
    # keeps turning under Reduce Motion (design guide, section 1.6).
    struct DotRing < UI::Effect
      runs_on :render_server

      # How many dots, 6 to 16.
      getter dot_count : Int32
      # Each dot's diameter, in points.
      getter dot_diameter : Float64
      getter color : UI::Color
      getter motion : UI::Motion

      def initialize(@dot_count : Int32 = 8, @dot_diameter : Float64 = 4.0, @color : UI::Color = UI::Color.new(r: 0.40, g: 0.42, b: 0.47), @motion : UI::Motion = UI::Motion.default)
        unless 6 <= @dot_count <= 16
          raise InvalidOptionError.new("DotRing dot_count must be 6 to 16, got #{@dot_count}")
        end
        unless 1.0 <= @dot_diameter <= 12.0
          raise InvalidOptionError.new("DotRing dot_diameter must be 1 to 12 points, got #{@dot_diameter}")
        end
      end

      def web_attributes : UI::Effect::WebAttributes
        UI::Effect::WebAttributes.new("dot-ring", [
          UI::Effect::CustomProperty.new("--ap-dot-count", dot_count.to_s),
          UI::Effect::CustomProperty.new("--ap-dot-size", "#{dot_diameter.round(2)}px"),
          UI::Effect::CustomProperty.new("--ap-dot-color", Effects.css_rgb(color)),
        ])
      end

      def attach_native(layer : Void*) : Nil
        {% if flag?(:macos) || flag?(:ios) %}
          LibSwiftKitBusyIndicators.apsk_effect_dot_ring_attach(layer, motion.loop_spin.total_seconds, dot_count,
            dot_diameter, color.r, color.g, color.b, color.a)
        {% end %}
      end

      def reduced_motion_form : UI::Effect::ReducedMotionForm
        UI::Effect::ReducedMotionForm::Continue
      end

      def linux_fallback : UI::Effect::LinuxFallback
        UI::Effect::LinuxFallback.new(
          static_look: "a GtkSpinner",
          gtk_technique: "GTK CSS: one @keyframes opacity fade per dot, with an animation-delay class per index")
      end
    end
  end
end
