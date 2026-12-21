require "spec"
require "../../../../src/ui"

private class ControlIconSender < UI::Native::Populator::Sender
  getter icons = [] of String

  def set_color(target : String, setter : Symbol, color : UI::Color?)
  end

  def set_number(target : String, setter : Symbol, value : Float64?)
  end

  def set_bool(target : String, setter : Symbol, value : Bool?)
  end

  def set_string(target : String, setter : Symbol, value : String?)
    icons << value if value && setter.in?(:setKnobIcon, :setLabelIcon)
  end

  def set_string_array(target : String, setter : Symbol, values : Array(String))
    icons.concat(values) if setter == :setSegmentIcons
  end
end

describe UI::Native::Populator do
  describe ".populate_segmented_control" do
    it "pairs each accessible choice with its vector, in order" do
      view = UI::SegmentedControl.new(%w(Repair Build Inspect))
      view.segment_icons = [UI::Icon::Glyph::Wrench, UI::Icon::Glyph::Hammer, UI::Icon::Glyph::Search]
      sender = ControlIconSender.new
      UI::Native::Populator.populate_segmented_control("type", view, sender)
      sender.icons.should eq(%w(wrench hammer search))
    end

    context "at the boundary" do
      it "allows a single icon and no icons" do
        view = UI::SegmentedControl.new(["Repair"])
        sender = ControlIconSender.new
        UI::Native::Populator.populate_segmented_control("type", view, sender)
        sender.icons.should be_empty
        view.segment_icons = [UI::Icon::Glyph::Wrench]
        UI::Native::Populator.populate_segmented_control("type", view, sender)
        sender.icons.should eq(["wrench"])
      end
    end

    context "just past the boundary" do
      it "rejects one too many or too few without sending a partial choice" do
        view = UI::SegmentedControl.new(%w(Repair Inspect))
        sender = ControlIconSender.new
        {1, 3}.each do |count|
          view.segment_icons = Array.new(count, UI::Icon::Glyph::Search)
          expect_raises(ArgumentError, "Expected one icon per segment") do
            UI::Native::Populator.populate_segmented_control("type", view, sender)
          end
          sender.icons.should be_empty
        end
      end
    end
  end

  describe ".populate_slider" do
    it "passes a crystal knob at maximum without changing the value" do
      slider = UI::Slider.new(0.0, 10.0, 10.0)
      slider.knob_icon = :crystal
      sender = ControlIconSender.new
      UI::Native::Populator.populate_slider("slider", slider, sender)
      sender.icons.should eq(["crystal"])
      slider.value.should eq(10.0)
    end

    context "at the boundary" do
      it "accepts the first glyph at minimum" do
        slider = UI::Slider.new(0.0, 10.0, 0.0)
        slider.knob_icon = :add
        sender = ControlIconSender.new
        UI::Native::Populator.populate_slider("slider", slider, sender)
        sender.icons.should eq(["add"])
      end
    end

    context "just past the boundary" do
      it "sends no icon when cleared" do
        slider = UI::Slider.new(0.0, 10.0, 0.0)
        slider.knob_icon = :crystal
        slider.knob_icon = nil
        sender = ControlIconSender.new
        UI::Native::Populator.populate_slider("slider", slider, sender)
        sender.icons.includes?("crystal").should be_false
      end
    end
  end

  describe ".populate_stepper" do
    it "pairs crew with people" do
      stepper = UI::Stepper.new
      stepper.label_icon = :people
      sender = ControlIconSender.new
      UI::Native::Populator.populate_stepper("stepper", stepper, sender)
      sender.icons.should eq(["people"])
    end

    context "at the boundary" do
      it "accepts the last glyph" do
        stepper = UI::Stepper.new
        stepper.label_icon = UI::Icon::Glyph.values.last
        sender = ControlIconSender.new
        UI::Native::Populator.populate_stepper("stepper", stepper, sender)
        sender.icons.should eq(["lock"])
      end
    end

    context "just past the boundary" do
      it "has no implicit icon" do
        sender = ControlIconSender.new
        UI::Native::Populator.populate_stepper("stepper", UI::Stepper.new, sender)
        sender.icons.includes?("people").should be_false
      end
    end
  end
end
