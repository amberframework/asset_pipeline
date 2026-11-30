# Increment / decrement stepper for adjusting a discrete numeric value.
# Part of the asset_pipeline cross-platform UI::View catalog.

require "../view"

# Top-level namespace for the asset_pipeline cross-platform UI system.
module UI
  # Stepper — Increment / decrement stepper for adjusting a discrete numeric value.
  #
  # The value rolls like the wheels of a lock when it changes (the catalog's
  # stepper): plus rolls the digits up and minus rolls them down, and the
  # new digit leans in from the side of the button pressed. `roll_direction`
  # holds the roll always up or always down instead:
  #
  # ```
  # UI::Stepper.new(0.0, 99.0, 9.0).tap(&.roll_direction=(UI::Effects::DigitRoll::Direction::Up))
  # ```
  #
  # Web: a minus button, the value and a plus button, run by `ap-controls.js`.
  # macOS: an `NSStepper` with the rolling value beside it. iOS: SwiftUI's
  # `Stepper` with the value rolling through `contentTransition(.numericText)`.
  class Stepper < View
    # Keeps its natural size in a `UI::ZStack` (`View#fills_overlay?`).
    def fills_overlay? : Bool
      false
    end

    property value : Float64 = 0.0
    property minimum : Float64 = 0.0
    property maximum : Float64 = 100.0
    property step_value : Float64 = 1.0
    property label : String = ""
    property wraps : Bool = false
    property on_change : Proc(Float64, Nil)? = nil
    # Which way the value's digits roll when it changes. `FollowChange`
    # (the default) follows the button pressed.
    property roll_direction : Effects::DigitRoll::Direction = Effects::DigitRoll::Direction::FollowChange
    # The accessible names of the web stepper's minus and plus buttons;
    # set them in the app's language.
    property decrement_label : String = "Decrease"
    property increment_label : String = "Increase"

    def initialize(@minimum : Float64 = 0.0, @maximum : Float64 = 100.0, @value : Float64 = 0.0)
    end

    def initialize(@minimum : Float64, @maximum : Float64, @value : Float64 = 0.0, &block : Float64 -> Nil)
      @on_change = block
    end

    def increment
      new_val = @value + @step_value
      if new_val > @maximum
        @value = @wraps ? @minimum : @maximum
      else
        @value = new_val
      end
    end

    def decrement
      new_val = @value - @step_value
      if new_val < @minimum
        @value = @wraps ? @maximum : @minimum
      else
        @value = new_val
      end
    end

    # The decimal places the step needs: 0 for whole steps, up to 3.
    def decimal_places : Int32
      places = 0
      scaled = @step_value
      while places < 3 && (scaled.round - scaled).abs > 1e-9
        places += 1
        scaled *= 10
      end
      places
    end

    # The value as the stepper shows it: `9` for whole steps, `2.5` for a
    # step of 0.5. The native steppers format it the same way.
    def formatted_value : String
      formatted(@value)
    end

    # *number* as the stepper shows its value.
    def formatted(number : Float64) : String
      places = decimal_places
      places == 0 ? number.round.to_i64.to_s : number.format(delimiter: "", decimal_places: places)
    end

    def accept(visitor : PlatformVisitor)
      visitor.visit(self)
    end
  end
end
