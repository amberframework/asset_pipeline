# Motion value types for the design-token model: cubic Bézier curves and
# springs in Apple's response / damping-fraction form. Every generator (web
# CSS, Swift) derives its platform form from these numbers, so a curve or a
# spring is written once.

module UI
  module DesignTokens
    # A cubic Bézier timing curve with control points (x1, y1) and (x2, y2).
    # The end points are fixed at (0, 0) and (1, 1), as in CSS
    # `cubic-bezier()` and `CAMediaTimingFunction(controlPoints:)`.
    #
    # ```
    # UI::DesignTokens::CubicBezier.new(0.25, 0.1, 0.25, 1.0).to_css
    # # => "cubic-bezier(0.25, 0.1, 0.25, 1)"
    # ```
    record CubicBezier, x1 : Float64, y1 : Float64, x2 : Float64, y2 : Float64 do
      # Returns the CSS `cubic-bezier()` form.
      def to_css : String
        "cubic-bezier(#{MotionFormat.number(x1)}, #{MotionFormat.number(y1)}, #{MotionFormat.number(x2)}, #{MotionFormat.number(y2)})"
      end

      # Returns the four control-point numbers in order.
      def control_points : Tuple(Float64, Float64, Float64, Float64)
        {x1, y1, x2, y2}
      end
    end

    # A damped spring in Apple's form: the response (seconds) and the damping
    # fraction, with mass 1 and stiffness (2π / response)², as SwiftUI's
    # `.spring(response:dampingFraction:)` defines it.
    #
    # The web has no spring, so `#css_linear` samples the spring's position
    # into a CSS `linear()` curve, and `#settle_ms` gives the CSS duration:
    # the time the spring takes to stay within 0.1 % of its target. The same
    # math lives in `scripts/spring_linear.rb`, which a spec runs as a
    # cross-check.
    #
    # ```
    # spring = UI::DesignTokens::Spring.new(response_seconds: 0.5, damping_fraction: 1.0)
    # spring.settle_ms # => 735
    # ```
    record Spring, response_seconds : Float64, damping_fraction : Float64 do
      # The settle band: the spring counts as settled once it stays within
      # this fraction of its target.
      SETTLE_EPSILON = 0.001

      # How many segments the CSS `linear()` curve has (it has one more stop).
      CSS_LINEAR_SEGMENTS = 20

      # The time step of the settle and fraction searches, in seconds.
      SEARCH_STEP = 0.0005

      # The search for the settle time starts here and walks back, in seconds.
      SEARCH_CEILING = 4.0

      # Returns the spring's mass, always 1.
      def mass : Float64
        1.0
      end

      # Returns the stiffness, (2π / response)², for `CASpringAnimation`.
      def stiffness : Float64
        angular_frequency ** 2
      end

      # Returns the damping coefficient, 4π × damping fraction / response,
      # for `CASpringAnimation`.
      def damping : Float64
        4.0 * Math::PI * damping_fraction / response_seconds
      end

      # Returns the bounce in SwiftUI and UIKit's duration / bounce form
      # (`UIView.animate(springDuration:bounce:)`): 1 − damping fraction.
      def bounce : Float64
        1.0 - damping_fraction
      end

      # Returns the response as a span.
      def response : Time::Span
        response_seconds.seconds
      end

      # Returns the position (0 at rest, 1 at the target) at *time_seconds*
      # for a spring released from rest.
      def position(time_seconds : Float64) : Float64
        w0 = angular_frequency
        zeta = damping_fraction
        if zeta >= 1.0
          1.0 - (1.0 + w0 * time_seconds) * Math.exp(-w0 * time_seconds)
        else
          wd = w0 * Math.sqrt(1.0 - zeta ** 2)
          1.0 - Math.exp(-zeta * w0 * time_seconds) * (Math.cos(wd * time_seconds) + (zeta * w0 / wd) * Math.sin(wd * time_seconds))
        end
      end

      # Returns the time, in seconds, after which the spring stays within
      # `SETTLE_EPSILON` of its target.
      def settle_seconds : Float64
        time = SEARCH_CEILING
        while time > 0 && (position(time) - 1.0).abs < SETTLE_EPSILON
          time -= SEARCH_STEP
        end
        time + SEARCH_STEP
      end

      # Returns the CSS duration in whole milliseconds.
      def settle_ms : Int32
        (settle_seconds * 1000).round.to_i
      end

      # Returns the time to settle as a span (the CSS duration).
      def settle_duration : Time::Span
        settle_ms.milliseconds
      end

      # Returns the time, in seconds, the spring takes to first reach
      # *fraction* of its travel (0.9 gives the "90 % of travel" figure).
      def seconds_to_reach(fraction : Float64) : Float64
        time = 0.0
        while position(time) < fraction
          time += SEARCH_STEP
        end
        time
      end

      # Returns the largest overshoot past the target, as a fraction
      # (0.006 means 0.6 %). A critically damped spring returns 0.
      def overshoot : Float64
        settle = settle_seconds
        peak = (0..2000).max_of { |index| position(settle * index / 2000.0) }
        Math.max(peak - 1.0, 0.0)
      end

      # Returns the sampled positions of the CSS `linear()` curve, from 0 to
      # 1, at even steps of the settle time. The last stop is exactly 1.
      def linear_stops : Array(Float64)
        settle = settle_seconds
        (0..CSS_LINEAR_SEGMENTS).map do |index|
          next 1.0 if index == CSS_LINEAR_SEGMENTS
          position(settle * index / CSS_LINEAR_SEGMENTS)
        end
      end

      # Returns the CSS `linear()` easing, each inner stop to three decimals.
      def css_linear : String
        stops = linear_stops.map_with_index do |value, index|
          if index == 0 || index == CSS_LINEAR_SEGMENTS
            MotionFormat.number(value.round(3))
          else
            "%.3f" % value
          end
        end
        "linear(#{stops.join(", ")})"
      end

      private def angular_frequency : Float64
        2.0 * Math::PI / response_seconds
      end
    end

    # Number formatting shared by the motion value types and generators.
    module MotionFormat
      extend self

      # Prints a number without trailing zeros: 1.0 → "1", 0.25 → "0.25".
      def number(value : Float64) : String
        return value.to_i.to_s if value == value.to_i.to_f
        ("%.6f" % value).rstrip('0').rstrip('.')
      end
    end
  end
end
