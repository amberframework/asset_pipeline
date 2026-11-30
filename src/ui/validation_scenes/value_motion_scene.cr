# ValueMotionScene — the native scene of the value roll and stroke draw
# effects (BUILD_PLAN C3), rendered by the real AppKit renderer so the
# window-server capture tool (scripts/effects_capture/capture_value_motion_scene.cr)
# can record each one in each state it changes, light and dark: the
# stepper's roll both ways and held down, the drawn check mark in, out and
# reverted after a failed action, and a price label that rolls.

require "../view"
require "../action"

module UI
  module ValidationScenes
    # Plain Crystal class: call `.build` for the view tree.
    #
    # ```
    # tree = UI::ValidationScenes::ValueMotionScene.new.build
    # renderer.render(tree)
    # ```
    class ValueMotionScene
      # The `test_id` of each section (its accessibility identifier on
      # AppKit), which the capture tool crops to.
      LIST_OF_SECTION_IDS = {"value-stepper", "value-check", "value-price"}

      # The controls the capture tool presses, by `test_id`.
      STEPPER_ID      = "stepper-guests"
      HELD_STEPPER_ID = "stepper-held-down"
      EMAIL_CHECK_ID  = "check-email"
      SHARE_CHECK_ID  = "check-share"
      PRICE_ID        = "price-starter"

      # An action that waits until the capture tool lets it go: the tool
      # shows its failure itself, at a known moment, then closes
      # `capture_finished` so the worker ends.
      class WaitsForTheCaptureTool < Action
        def initialize(@capture_finished : Channel(Nil))
        end

        def perform : ActionOutcome
          @capture_finished.receive?
          ActionOutcome::Failure.new("Could not reach the server")
        end
      end

      # Closed by the capture tool when it is done with the scene.
      getter capture_finished = Channel(Nil).new

      def build : View
        root = VStack.new(spacing: 28.0, alignment: Alignment::Leading)
        root.padding = EdgeInsets.new(top: 32.0, trailing: 32.0, bottom: 32.0, leading: 32.0)
        root << section("Stepper value roll", steppers, "value-stepper")
        root << section("Drawn check mark", checkboxes, "value-check")
        root << section("Rolling price", price, "value-price")
        root
      end

      private def section(title : String, demo : View, demo_id : String) : View
        column = VStack.new(spacing: 12.0, alignment: Alignment::Leading)
        heading = Label.new(title)
        heading.font = Font.new(size: 13.0, weight: :semibold)
        column << heading.as(View)
        column << demo
        column.test_id = demo_id
        column
      end

      private def steppers : View
        column = VStack.new(spacing: 10.0, alignment: Alignment::Leading)
        guests = Stepper.new(0.0, 99.0, 9.0) { |_value| }
        guests.label = "Guests"
        guests.test_id = STEPPER_ID
        column << guests.as(View)
        held = Stepper.new(0.0, 99.0, 9.0) { |_value| }
        held.label = "Always down"
        held.roll_direction = Effects::DigitRoll::Direction::Down
        held.test_id = HELD_STEPPER_ID
        column << held.as(View)
        column
      end

      private def checkboxes : View
        column = VStack.new(spacing: 8.0, alignment: Alignment::Leading)
        email = Toggle.new("Email me updates", false) { |_is_on| }
        email.style = ToggleStyle::Checkbox
        email.test_id = EMAIL_CHECK_ID
        column << email.as(View)
        share = Toggle.new("Share with the team", false, action_builder: ->(_is_on : Bool) { WaitsForTheCaptureTool.new(capture_finished).as(Action) })
        share.style = ToggleStyle::Checkbox
        share.test_id = SHARE_CHECK_ID
        column << share.as(View)
        locked = Toggle.new("Locked by your admin", true)
        locked.style = ToggleStyle::Checkbox
        locked.disabled = true
        column << locked.as(View)
        column
      end

      private def price : View
        label = Label.new("$45").with_effect(Effects::DigitRoll.new)
        label.font = Font.new(size: 34.0, weight: :bold)
        label.test_id = PRICE_ID
        label
      end
    end
  end
end
