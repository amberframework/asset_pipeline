module UI
  module Effects
    # Rolls the characters of a label that change, like the wheels of a
    # combination lock or an odometer: a price that rolls to its new value
    # when the billing period changes (survey rows 09 and 32), a counter, a
    # balance. `UI::Stepper` rolls its value the same way on its own.
    #
    # ```
    # price = UI::Label.new("$45").with_effect(UI::Effects::DigitRoll.new)
    # price.text = "$36" # the price went down, so both digits roll down
    # ```
    #
    # Each changed character leaves upward or downward and its successor
    # arrives from the other side, on `spring-snappy` (418 ms to settle,
    # 153 ms to 90 % of its travel). Characters are matched from the right,
    # so 9 to 10 rolls the ones and adds a tens wheel. The text stays real:
    # screen readers read the label, and only its drawing rolls.
    #
    # Reduce Motion: the changed characters cross-fade over 100 ms.
    struct DigitRoll < UI::Effect
      runs_on :render_server

      # Which way changed characters roll. The raw values are shared with
      # SwiftKit's `APSKDigitRollDirection`.
      enum Direction
        # Up when the change goes up (a larger number, the plus button),
        # down when it goes down.
        FollowChange = 0
        # Always up, like an odometer.
        Up = 1
        # Always down.
        Down = 2

        # The value the web runtime reads from `--ap-roll-direction`.
        def css_keyword : String
          case self
          when Up   then "up"
          when Down then "down"
          else           "follow"
          end
        end
      end

      getter direction : Direction
      getter motion : UI::Motion

      def initialize(@direction : Direction = Direction::FollowChange, @motion : UI::Motion = UI::Motion.default)
      end

      # Runs the block with every digit roll, a label's or a stepper's value,
      # showing its new text at once, with no motion. A list that reuses a
      # row view for another row (`MountedScreen#patch_row`) shows that row's
      # values at once rather than rolling from the old row's. A patch of a
      # row on screen still rolls. Main thread only.
      def self.show_changes_at_once(& : -> T) : T forall T
        {% if flag?(:macos) || flag?(:ios) %}
          LibSwiftKitValueMotion.apsk_value_motion_begin_showing_changes_at_once
          begin
            yield
          ensure
            LibSwiftKitValueMotion.apsk_value_motion_end_showing_changes_at_once
          end
        {% else %}
          yield
        {% end %}
      end

      # Starts every roll whose label or stepper value changed since the
      # last start, now, inside the Core Animation transaction that carries
      # the caller's own changes. `MountedScreen#update` calls it at the end
      # of a patch, so each label rolls once, to the last text the patch
      # gave it, and a tap commits the patch and its rolls together. A
      # change made outside a patch rolls from SwiftKit's run-loop observer.
      # Main thread only.
      def self.start_pending_rolls : Nil
        {% if flag?(:macos) || flag?(:ios) %}
          LibSwiftKitValueMotion.apsk_value_motion_start_pending_rolls
        {% end %}
      end

      def web_attributes : UI::Effect::WebAttributes
        UI::Effect::WebAttributes.new("digit-roll", [
          UI::Effect::CustomProperty.new("--ap-roll-direction", direction.css_keyword),
        ])
      end

      def attach_native(layer : Void*) : Nil
        {% if flag?(:macos) || flag?(:ios) %}
          spring = motion.spring_snappy
          LibSwiftKitValueMotion.apsk_effect_digit_roll_attach(layer, direction.value, spring.response_seconds, spring.damping_fraction)
        {% end %}
      end

      def reduced_motion_form : UI::Effect::ReducedMotionForm
        UI::Effect::ReducedMotionForm::CrossFade
      end

      def linux_fallback : UI::Effect::LinuxFallback
        UI::Effect::LinuxFallback.new(
          static_look: "the label's new text, shown at once",
          gtk_technique: "one GtkLabel per character in a clipped box, each offset by an AdwSpringAnimation")
      end
    end

    {% if flag?(:macos) || flag?(:ios) %}
      # The SwiftKit entry points of the value effects
      # (`Effects/DigitRoll.swift`).
      @[Link(framework: "QuartzCore")]
      @[Link(framework: "CoreText")]
      lib LibSwiftKitValueMotion
        # Attaches the digit roll to *layer*. *direction* is a
        # `UI::Effects::DigitRoll::Direction` value; the spring is given as
        # its response in seconds and its damping fraction.
        fun apsk_effect_digit_roll_attach(layer : Void*, direction : Int32, response : Float64, damping_fraction : Float64)
        # Starts and ends a stretch in which every digit roll (a label's, a
        # stepper's value) shows its new text at once, with no motion.
        # Stretches nest.
        fun apsk_value_motion_begin_showing_changes_at_once
        fun apsk_value_motion_end_showing_changes_at_once
        # Starts the rolls whose text changed since the last start, in the
        # current Core Animation transaction.
        fun apsk_value_motion_start_pending_rolls
      end
    {% end %}
  end
end
