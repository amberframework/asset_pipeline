# ControlShapesScene — the native scene of the C6b catalog entries (BUILD_PLAN
# C6b): the split button, connected buttons, lit button, expressive switch,
# gliding indicator and press squeeze, rendered by the real AppKit renderer
# so the capture tool (scripts/effects_capture/capture_control_shapes.cr)
# can record each one at rest, pressed and after a selection, light and dark.

require "../view"

module UI
  module ValidationScenes
    # The control-shape catalog scene. Plain Crystal class: call `.build`.
    #
    # ```
    # tree = UI::ValidationScenes::ControlShapesScene.new.build
    # renderer.render(tree)
    # ```
    class ControlShapesScene
      # The `test_id` of each section (its accessibility identifier on
      # AppKit), which the capture tool crops to.
      LIST_OF_SECTION_IDS = {"effect-16-split-button", "effect-17-connected", "effect-36-lit-button",
                             "effect-47-expressive-switch", "effect-55-gliding", "effect-56-press-squeeze"}

      def build : View
        root = VStack.new(spacing: 28.0, alignment: Alignment::Leading)
        root.padding = EdgeInsets.new(top: 32.0, trailing: 32.0, bottom: 32.0, leading: 32.0)

        first_row = HStack.new(spacing: 56.0, alignment: Alignment::Top)
        first_row << section("Split button", split_button, "effect-16-split-button")
        first_row << section("Connected buttons", segmented(["Day", "Week", "Month"], 1, :connected), "effect-17-connected")
        root << first_row.as(View)

        second_row = HStack.new(spacing: 56.0, alignment: Alignment::Top)
        second_row << section("Lit button", lit_buttons, "effect-36-lit-button")
        second_row << section("Expressive switch", switches, "effect-47-expressive-switch")
        root << second_row.as(View)

        third_row = HStack.new(spacing: 56.0, alignment: Alignment::Top)
        third_row << section("Gliding indicator", segmented(["Monthly", "Yearly", "Team"], 0, :gliding), "effect-55-gliding")
        third_row << section("Press squeeze", squeeze_buttons, "effect-56-press-squeeze")
        root << third_row.as(View)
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

      private def split_button : View
        split = SplitButton.new("Save") { }
        split.add_item("Save as…") { }
        split.add_item("Export") { }
        split.test_id = "control-split"
        split
      end

      private def segmented(list_of_segments : Array(String), selected : Int32, style : SegmentedControlStyle) : View
        control = SegmentedControl.new(list_of_segments, selected) { |_| }
        control.style = style
        control.test_id = "control-#{style.to_s.downcase}"
        control
      end

      private def lit_buttons : View
        row = HStack.new(spacing: 24.0, alignment: Alignment::Center)
        row << Button.new("Get started").tap(&.test_id=("control-lit")).with_effect(UI::Effects::LitButton.new).as(View)
        row << Button.new("Upgrade").with_effect(UI::Effects::LitButton.new(color: UI::Color.new(r: 0.357, g: 0.357, b: 0.941))).as(View)
        row
      end

      private def switches : View
        column = VStack.new(spacing: 10.0, alignment: Alignment::Leading)
        {"Wi-Fi" => true, "Bluetooth" => false}.each do |label, is_on|
          toggle = Toggle.new(label, is_on)
          toggle.style = ToggleStyle::Expressive
          toggle.test_id = "control-switch-#{label.downcase}"
          column << toggle.as(View)
        end
        column
      end

      private def squeeze_buttons : View
        row = HStack.new(spacing: 24.0, alignment: Alignment::Center)
        row << Button.new("Send").tap(&.test_id=("control-squeeze")).with_effect(UI::Effects::PressSqueeze.new).as(View)
        row << Button.new("Hold to record").with_effect(UI::Effects::PressSqueeze.new(scale: 0.94)).as(View)
        row
      end
    end
  end
end
