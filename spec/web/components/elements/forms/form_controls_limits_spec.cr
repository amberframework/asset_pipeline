require "../../../spec_helper"
require "../../../../../src/components/elements/forms/form_controls"

describe Components::Elements::Textarea do
  {"rows", "cols"}.each do |name|
    describe "##{name}" do
      context "at the lower edge" do
        it "accepts 1" do
          Components::Elements::Textarea.new.set_attribute(name, "1")[name].should eq("1")
        end

        it "refuses 0 with the at-least-1 error and -1 with the positive-integer error" do
          expect_raises(ArgumentError, /#{name} must be at least 1/) { Components::Elements::Textarea.new.set_attribute(name, "0") }
          expect_raises(ArgumentError, /#{name} must be a positive integer/) { Components::Elements::Textarea.new.set_attribute(name, "-1") }
        end
      end

      context "at the upper edge" do
        it "accepts Int32::MAX and refuses Int32::MAX + 1 with the Int32 parse error" do
          Components::Elements::Textarea.new.set_attribute(name, Int32::MAX.to_s)[name].should eq("2147483647")
          expect_raises(ArgumentError, /Invalid Int32/) { Components::Elements::Textarea.new.set_attribute(name, "2147483648") }
        end
      end
    end
  end

  describe "#wrap" do
    it "accepts soft and hard" do
      {"soft", "hard"}.each { |wrap| Components::Elements::Textarea.new.set_attribute("wrap", wrap)["wrap"].should eq(wrap) }
    end

    it "refuses a value outside the set" do
      expect_raises(ArgumentError, /Invalid wrap value: off/) { Components::Elements::Textarea.new.set_attribute("wrap", "off") }
    end
  end
end

describe Components::Elements::Select do
  describe "#size" do
    context "at the lower edge" do
      it "accepts 1" do
        Components::Elements::Select.new(size: "1")["size"].should eq("1")
      end

      it "refuses -1 with the positive-integer error" do
        expect_raises(ArgumentError, /size must be a positive integer/) { Components::Elements::Select.new(size: "-1") }
      end

      it "refuses 0 and 00 with the at-least-1 error" do
        expect_raises(ArgumentError, /size must be at least 1/) { Components::Elements::Select.new(size: "0") }
        expect_raises(ArgumentError, /size must be at least 1/) { Components::Elements::Select.new(size: "00") }
      end
    end

    context "at the upper edge" do
      it "accepts a size past Int32::MAX, since it is never parsed as a number" do
        Components::Elements::Select.new(size: "99999999999")["size"].should eq("99999999999")
      end
    end
  end
end

describe Components::Elements::Progress do
  {"value", "max"}.each do |name|
    describe "##{name}" do
      context "at the lower edge" do
        it "accepts 0 and a fraction without a leading digit" do
          Components::Elements::Progress.new.set_attribute(name, "0")[name].should eq("0")
          Components::Elements::Progress.new.set_attribute(name, ".5")[name].should eq(".5")
        end

        it "refuses -1 with the must-be-a-number error, before the non-negative check" do
          expect_raises(ArgumentError, /#{name} must be a number/) { Components::Elements::Progress.new.set_attribute(name, "-1") }
        end
      end

      it "refuses a trailing dot and an empty value" do
        expect_raises(ArgumentError, /#{name} must be a number/) { Components::Elements::Progress.new.set_attribute(name, "1.") }
        expect_raises(ArgumentError, /#{name} must be a number/) { Components::Elements::Progress.new.set_attribute(name, "") }
      end
    end
  end
end

describe Components::Elements::Meter do
  {"value", "min", "max", "low", "high", "optimum"}.each do |name|
    describe "##{name}" do
      it "accepts a negative fraction" do
        Components::Elements::Meter.new.set_attribute(name, "-1.5")[name].should eq("-1.5")
      end

      it "refuses a bare sign, a trailing dot and a doubled sign" do
        {"-", "1.", "--1"}.each do |value|
          expect_raises(ArgumentError, /#{name} must be a number/) { Components::Elements::Meter.new.set_attribute(name, value) }
        end
      end
    end
  end
end

describe Components::Elements::Optgroup do
  describe "#label" do
    it "accepts a one-character label" do
      Components::Elements::Optgroup.new(label: "A")["label"].should eq("A")
    end

    it "refuses an empty label" do
      expect_raises(ArgumentError, /optgroup requires a label attribute/) { Components::Elements::Optgroup.new(label: "") }
    end
  end
end
