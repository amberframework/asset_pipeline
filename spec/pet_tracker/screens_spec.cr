require "spec"
require "../../samples/pet_tracker/screens"

private def audit(node : UI::Native::Paper)
  node.children.each do |c|
    unless c.x >= -0.01 && c.y >= -0.01 && c.x + c.w <= node.w + 0.01 && (node.kind == "scroll" || c.y + c.h <= node.h + 0.01)
      raise "#{node.kind} #{node.w}x#{node.h} has #{c.kind} #{c.action} at #{c.x} #{c.y} #{c.w} #{c.h}"
    end
    audit(c)
  end
end

describe PetTracker::Screens do
  describe "#build" do
    %w[01 02 03 04 05a 05b 06 07a 07b].each do |chapter|
      it "contains chapter #{chapter} at standard and large sizes" do
        store = PetTracker::Store.new(chapter)
        [{375, 667, 20, 0}, {393, 852, 59, 34}, {402, 874, 62, 34}, {440, 956, 62, 34}, {900, 640, 0, 0}, {1280, 820, 0, 0}, {1440, 900, 0, 0}].each do |w, h, top, bottom|
          [false, true].each do |large|
            audit(PetTracker::Screens.new(store, w < 600, large, top.to_f, bottom.to_f).build(w.to_f, h.to_f))
          end
        end
      end
    end
  end
end

describe UI::Native::Paper do
  describe "#segments" do
    context "at the boundary" do
      it "places the thumb on the last item and lays out a switch, stepper and crystal thumb" do
        v = UI::Native::Paper.new("panel", 0, 0, 250, 250)
        v.segments(%w[One Two], %w[paw home], %w[first last], 1, 0, 250, 52).children.find(&.kind.==("selection")).try(&.x).should eq(125)
        v.toggle("toggle", false, 0, 52).children.last.x.should eq(3)
        v.toggle("toggle", true, 0, 100).children.last.x.should eq(24)
        v.stepper(99_u8, 145).children[1].text.should eq("99")
        v.slider(12_u8, 196, "knob").children.last.icon.should eq("knob")
        audit(v)
      end
    end

    context "just past the boundary" do
      it "refuses past-end, absent and invalid controls" do
        v = UI::Native::Paper.new("panel", 0, 0, 250, 250)
        expect_raises(ArgumentError) { v.segments(%w[One], %w[paw], %w[first], 1, 0, 250, 52) }
        expect_raises(ArgumentError) { v.segments([] of String, [] of String, [] of String, 0, 0, 250, 52) }
        expect_raises(ArgumentError) { v.slider(13_u8, 0, "knob") }
        expect_raises(ArgumentError) { v.slider(1_u8, 0, "") }
        expect_raises(ArgumentError) { v.stepper(100_u8, 0) }
        expect_raises(ArgumentError) { UI::Native::Paper.new("card", 0, 0, 0, 100) }
      end
    end
  end
end
