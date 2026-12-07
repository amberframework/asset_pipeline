# Read-only `Time::Span` view of the motion tokens, so Crystal code names a
# token instead of repeating its number.

require "./design_tokens"

module UI
  # Reads the motion scale of a `UI::DesignTokens::Tokens` as `Time::Span`
  # values. Native app code uses it wherever it needs a duration, a hold or
  # a delay, so every number comes from the one token source.
  #
  # The class methods read the library defaults:
  #
  # ```
  # UI::Motion.duration_fast # => 00:00:00.150000000
  # UI::Motion.delay_busy    # => 00:00:00.080000000
  # ```
  #
  # An app with a brand override reads its own tokens:
  #
  # ```
  # motion = UI::Motion.for(UI::DesignTokens::Tokens.default.with_brand(AcmeBrand.new))
  # motion.hold_success
  # ```
  struct Motion
    getter scale : DesignTokens::MotionScale

    def initialize(@scale : DesignTokens::MotionScale)
    end

    # Returns the motion view of *tokens*.
    def self.for(tokens : DesignTokens::Tokens) : Motion
      new(tokens.motion)
    end

    # Returns the motion view of the library defaults.
    def self.default : Motion
      new(DesignTokens::Defaults.motion_scale)
    end

    {% for name in %w(duration_instant duration_fast duration_base duration_slow delay_busy hold_busy_min hold_success stagger_step duration_reduced_motion loop_spin loop_shimmer loop_pulse loop_flow marquee_pace) %}
      # Returns the `{{name.id}}` token as a span.
      def {{name.id}} : Time::Span
        @scale.{{name.id}}_ms.milliseconds
      end

      # Returns the library default `{{name.id}}` token as a span.
      def self.{{name.id}} : Time::Span
        default.{{name.id}}
      end
    {% end %}

    {% for name in %w(ease_standard ease_out ease_in ease_emphasized) %}
      # Returns the `{{name.id}}` curve.
      def {{name.id}} : DesignTokens::CubicBezier
        @scale.{{name.id}}
      end

      # Returns the library default `{{name.id}}` curve.
      def self.{{name.id}} : DesignTokens::CubicBezier
        default.{{name.id}}
      end
    {% end %}

    {% for name in %w(spring_smooth spring_snappy spring_interactive) %}
      # Returns the `{{name.id}}` spring.
      def {{name.id}} : DesignTokens::Spring
        @scale.{{name.id}}
      end

      # Returns the library default `{{name.id}}` spring.
      def self.{{name.id}} : DesignTokens::Spring
        default.{{name.id}}
      end
    {% end %}
  end
end
