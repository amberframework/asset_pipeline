require "./busy_loop"
require "./control_shapes_bridge"

module UI
  module Effects
    # A control shrinks a little while it is held and springs back when it
    # is let go: the press squeeze (survey row 56, at control scale; the
    # design guide's optional press scale, section 2.1).
    #
    # ```
    # UI::Button.new("Send").with_effect(UI::Effects::PressSqueeze.new)
    # UI::Button.new("Hold to talk").with_effect(UI::Effects::PressSqueeze.new(scale: 0.94))
    # ```
    #
    # Timing: the press and the release use two curves. The press starts in
    # the frame of the pointer-down on `spring-interactive` (90 % of the way
    # in 78 ms, inside the timing table's 100 ms for a scale); the release
    # springs back on `spring-snappy`, with its small overshoot. Under
    # Reduce Motion the control does not shrink: it dims a step while held
    # and fades back, each over the 100 ms cross-fade.
    #
    # On macOS the squeeze scales the view's content around its center while
    # the view's frame holds, so the layout never moves. The full-screen
    # squeeze with rounder corners is a premium look (BUILD_PLAN P2).
    struct PressSqueeze < UI::Effect
      runs_on :render_server

      SCALE_RANGE = 0.85..0.99

      # How far the control shrinks while held, as a fraction of its size.
      getter scale : Float64
      # The motion tokens the native timing reads.
      getter motion : UI::Motion

      def initialize(@scale : Float64 = 0.97, @motion : UI::Motion = UI::Motion.default)
        unless SCALE_RANGE.includes?(@scale)
          raise InvalidOptionError.new("PressSqueeze scale must be #{SCALE_RANGE.begin} to #{SCALE_RANGE.end}, got #{@scale}")
        end
      end

      def web_attributes : UI::Effect::WebAttributes
        UI::Effect::WebAttributes.new("press-squeeze", [
          UI::Effect::CustomProperty.new("--ap-squeeze-scale", scale.round(3).to_s),
        ])
      end

      def attach_native(layer : Void*) : Nil
        {% if flag?(:macos) || flag?(:ios) %}
          press_in = motion.spring_interactive
          release = motion.spring_snappy
          LibSwiftKitControlShapes.apsk_effect_press_squeeze_attach(layer, scale,
            press_in.response_seconds, press_in.damping_fraction,
            release.response_seconds, release.damping_fraction,
            motion.duration_reduced_motion.total_seconds)
        {% end %}
      end

      def reduced_motion_form : UI::Effect::ReducedMotionForm
        UI::Effect::ReducedMotionForm::CrossFade
      end

      def linux_fallback : UI::Effect::LinuxFallback
        UI::Effect::LinuxFallback.new(
          static_look: "the control's own pressed color, with no scale",
          gtk_technique: "GTK CSS: transform: scale() on :active, with a cubic-bezier overshoot on release")
      end
    end
  end
end
