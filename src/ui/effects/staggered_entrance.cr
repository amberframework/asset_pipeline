module UI
  module Effects
    # The children of a stack fade and rise in one after another, each a
    # `stagger-step` (30 ms) after the one before (survey row 49). Use it when
    # results arrive after a busy state ends. It plays once, when the stack
    # appears.
    #
    # ```
    # UI::VStack.new(spacing: 8.0).with_effect(UI::Effects::StaggeredEntrance.new)
    # ```
    #
    # Timing: each child moves `offset_points` (8 points) up and fades in over
    # `duration-base` (240 ms) on `ease-out`. Reduce Motion turns it into one
    # 100 ms cross-fade of every child at once.
    struct StaggeredEntrance < UI::Effect
      runs_on :render_server

      # How far each child rises as it enters, 4 to 16 points.
      getter offset_points : Float64
      getter motion : UI::Motion

      def initialize(@offset_points : Float64 = 8.0, @motion : UI::Motion = UI::Motion.default)
        unless 4.0 <= @offset_points <= 16.0
          raise InvalidOptionError.new("StaggeredEntrance offset_points must be 4 to 16, got #{@offset_points}")
        end
      end

      def web_attributes : UI::Effect::WebAttributes
        UI::Effect::WebAttributes.new("staggered-entrance",
          [UI::Effect::CustomProperty.new("--ap-stagger-offset", "#{offset_points.round(2)}px")])
      end

      def attach_native(layer : Void*) : Nil
        {% if flag?(:macos) || flag?(:ios) %}
          x1, y1, x2, y2 = motion.ease_out.control_points
          LibSwiftKitBusyIndicators.apsk_effect_staggered_entrance_attach(layer, motion.stagger_step.total_seconds,
            motion.duration_base.total_seconds, offset_points, x1, y1, x2, y2)
        {% end %}
      end

      def reduced_motion_form : UI::Effect::ReducedMotionForm
        UI::Effect::ReducedMotionForm::CrossFade
      end

      def linux_fallback : UI::Effect::LinuxFallback
        UI::Effect::LinuxFallback.new(
          static_look: "every child shown at once",
          gtk_technique: "GTK CSS: an entrance @keyframes with a style class per row index setting animation-delay")
      end
    end
  end
end
