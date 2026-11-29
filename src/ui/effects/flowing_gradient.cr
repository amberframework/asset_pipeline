module UI
  module Effects
    # A multicolor gradient that flows along a thin bar on a loop, with
    # feathered ends: the thinking bar (survey row 66). The gradient starts
    # and ends on the same color, so the loop has no seam.
    #
    # ```
    # UI::Capsule.new(width: 320.0, height: 4.0).with_effect(UI::Effects::FlowingGradient.new)
    # ```
    #
    # Timing: one pass per `loop-flow` (2000 ms), linear. Reduce Motion stops
    # the flow; the bar shows the gradient still.
    struct FlowingGradient < UI::Effect
      runs_on :render_server

      # Blue, purple, rose and amber, as in the survey video.
      LIST_OF_DEFAULT_COLORS = [
        UI::Color.new(r: 0.259, g: 0.522, b: 0.957),
        UI::Color.new(r: 0.608, g: 0.447, b: 0.796),
        UI::Color.new(r: 0.851, g: 0.396, b: 0.439),
        UI::Color.new(r: 0.976, g: 0.671, b: 0.0),
      ]

      # The colors the gradient flows through, 2 to 6 of them; the first
      # comes back at the end.
      getter list_of_colors : Array(UI::Color)
      getter trigger : LoopTrigger
      getter motion : UI::Motion

      def initialize(@list_of_colors : Array(UI::Color) = LIST_OF_DEFAULT_COLORS.dup, @trigger : LoopTrigger = LoopTrigger::WhileShown, @motion : UI::Motion = UI::Motion.default)
        unless 2 <= @list_of_colors.size <= 6
          raise InvalidOptionError.new("FlowingGradient takes 2 to 6 colors, got #{@list_of_colors.size}")
        end
      end

      # The CSS gradient, back to its first color so the loop is seamless.
      def css_gradient : String
        stops = (list_of_colors + [list_of_colors.first]).map { |color| Effects.css_rgb(color) }
        "linear-gradient(90deg, #{stops.join(", ")})"
      end

      def web_attributes : UI::Effect::WebAttributes
        UI::Effect::WebAttributes.new("flowing-gradient",
          [UI::Effect::CustomProperty.new("--ap-flow-gradient", css_gradient)],
          Effects.loop_trigger_attributes(trigger, :after), :after,
          clips_host: true)
      end

      def attach_native(layer : Void*) : Nil
        {% if flag?(:macos) || flag?(:ios) %}
          rgba_components = list_of_colors.flat_map { |color| [color.r, color.g, color.b, color.a] }
          LibSwiftKitBusyIndicators.apsk_effect_flowing_gradient_attach(layer, motion.loop_flow.total_seconds,
            rgba_components.to_unsafe, list_of_colors.size, trigger.value, motion.hold_busy_min.total_seconds)
        {% end %}
      end

      def reduced_motion_form : UI::Effect::ReducedMotionForm
        UI::Effect::ReducedMotionForm::Stop
      end

      def linux_fallback : UI::Effect::LinuxFallback
        UI::Effect::LinuxFallback.new(
          static_look: "the gradient bar, still, with hard ends",
          gtk_technique: "GTK CSS: a linear-gradient background three times the bar's width, background-position moved by @keyframes; feathered ends need gtk_snapshot_push_mask in a custom widget")
      end
    end
  end
end
