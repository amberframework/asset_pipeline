require "../../../spec_helper"
require "../../../../../src/components/elements/forms/form_controls"

describe Components::Elements::Textarea do
  {"rows", "cols"}.each do |name|
    describe "##{name}" do
      it "keeps a value of 4" do
        Components::Elements::Textarea.new.set_attribute(name, "4")[name].should eq("4")
      end

      context "at the boundary: 1 and Int32::MAX" do
        it "accepts 1" do
          Components::Elements::Textarea.new.set_attribute(name, "1")[name].should eq("1")
        end

        it "accepts Int32::MAX" do
          Components::Elements::Textarea.new.set_attribute(name, Int32::MAX.to_s)[name].should eq("2147483647")
        end
      end

      context "just past the boundary: 0, -1, Int32::MAX + 1 and empty" do
        it "refuses 0 with the at-least-1 error and -1 with the positive-integer error" do
          expect_raises(ArgumentError, /\A#{name} must be at least 1\z/) { Components::Elements::Textarea.new.set_attribute(name, "0") }
          expect_raises(ArgumentError, /\A#{name} must be a positive integer\z/) { Components::Elements::Textarea.new.set_attribute(name, "-1") }
        end

        it "refuses Int32::MAX + 1 with the Int32 parse error" do
          expect_raises(ArgumentError, /Invalid Int32/) { Components::Elements::Textarea.new.set_attribute(name, "2147483648") }
        end

        it "refuses an empty value with the positive-integer error" do
          expect_raises(ArgumentError, /\A#{name} must be a positive integer\z/) { Components::Elements::Textarea.new.set_attribute(name, "") }
        end

        it "refuses 1 followed by a newline with the positive-integer error" do
          expect_raises(ArgumentError, /\A#{name} must be a positive integer\z/) { Components::Elements::Textarea.new.set_attribute(name, "1\n") }
        end
      end
    end
  end

  describe "#wrap" do
    it "keeps a soft wrap" do
      Components::Elements::Textarea.new.set_attribute("wrap", "soft")["wrap"].should eq("soft")
    end

    context "at the boundary: each of the two wrap keywords" do
      it "accepts soft and hard" do
        {"soft", "hard"}.each { |wrap| Components::Elements::Textarea.new.set_attribute("wrap", wrap)["wrap"].should eq(wrap) }
      end
    end

    context "just past the boundary: a value outside the set, or empty" do
      it "refuses a value outside the set" do
        expect_raises(ArgumentError, /\AInvalid wrap value: off\z/) { Components::Elements::Textarea.new.set_attribute("wrap", "off") }
      end

      it "refuses an empty wrap" do
        expect_raises(ArgumentError, /\AInvalid wrap value: \z/) { Components::Elements::Textarea.new.set_attribute("wrap", "") }
      end
    end
  end
end

describe Components::Elements::Select do
  describe "#size" do
    it "keeps a size of 4" do
      Components::Elements::Select.new(size: "4")["size"].should eq("4")
    end

    context "at the boundary: 1, and a size past Int32::MAX" do
      it "accepts 1" do
        Components::Elements::Select.new(size: "1")["size"].should eq("1")
      end

      it "accepts a size past Int32::MAX, since it is never parsed as a number (no upper bound)" do
        Components::Elements::Select.new(size: "99999999999")["size"].should eq("99999999999")
      end
    end

    context "just past the boundary: 0, -1, empty, and a trailing newline" do
      it "refuses 0 and 00 with the at-least-1 error" do
        expect_raises(ArgumentError, /\Asize must be at least 1\z/) { Components::Elements::Select.new(size: "0") }
        expect_raises(ArgumentError, /\Asize must be at least 1\z/) { Components::Elements::Select.new(size: "00") }
      end

      it "refuses 0 and 1 followed by a newline with the positive-integer error" do
        expect_raises(ArgumentError, /\Asize must be a positive integer\z/) { Components::Elements::Select.new(size: "0\n") }
        expect_raises(ArgumentError, /\Asize must be a positive integer\z/) { Components::Elements::Select.new(size: "1\n") }
      end

      it "refuses -1 with the positive-integer error" do
        expect_raises(ArgumentError, /\Asize must be a positive integer\z/) { Components::Elements::Select.new(size: "-1") }
      end

      it "refuses an empty size with the positive-integer error" do
        expect_raises(ArgumentError, /\Asize must be a positive integer\z/) { Components::Elements::Select.new(size: "") }
      end
    end
  end
end

# max="0" is accepted today, although the HTML Living Standard (4.10.13)
# requires max greater than zero; issue #199 tracks the change.
describe Components::Elements::Progress do
  {"value", "max"}.each do |name|
    describe "##{name}" do
      it "keeps a value of 0.25" do
        Components::Elements::Progress.new.set_attribute(name, "0.25")[name].should eq("0.25")
      end

      context "at the boundary: 0, a bare fraction, and 1e308 below Float64::MAX" do
        it "accepts 0 and a fraction without a leading digit" do
          Components::Elements::Progress.new.set_attribute(name, "0")[name].should eq("0")
          Components::Elements::Progress.new.set_attribute(name, ".5")[name].should eq(".5")
        end

        it "accepts 1e308 written out, which still parses as a Float64" do
          largest = "1#{"0" * 308}"
          Components::Elements::Progress.new.set_attribute(name, largest)[name].should eq(largest)
        end
      end

      context "just past the boundary: -1, a trailing dot, empty, and 2e308 past Float64::MAX" do
        it "refuses -1 with the must-be-a-number error, before the non-negative check" do
          expect_raises(ArgumentError, /\A#{name} must be a number\z/) { Components::Elements::Progress.new.set_attribute(name, "-1") }
        end

        it "refuses a trailing dot and an empty value" do
          expect_raises(ArgumentError, /\A#{name} must be a number\z/) { Components::Elements::Progress.new.set_attribute(name, "1.") }
          expect_raises(ArgumentError, /\A#{name} must be a number\z/) { Components::Elements::Progress.new.set_attribute(name, "") }
        end

        it "refuses 1 followed by a newline with the must-be-a-number error" do
          expect_raises(ArgumentError, /\A#{name} must be a number\z/) { Components::Elements::Progress.new.set_attribute(name, "1\n") }
        end

        it "refuses 2e308 written out, past Float64::MAX, with the Float64 parse error" do
          expect_raises(ArgumentError, /\AInvalid Float64: /) { Components::Elements::Progress.new.set_attribute(name, "2#{"0" * 308}") }
        end
      end
    end
  end
end

describe Components::Elements::Meter do
  {"value", "min", "max", "low", "high", "optimum"}.each do |name|
    describe "##{name}" do
      it "keeps a value of 0.5" do
        Components::Elements::Meter.new.set_attribute(name, "0.5")[name].should eq("0.5")
      end

      # No lower or upper bound: any signed decimal is kept as text, however large.
      context "at the boundary: signed decimals with no lower or upper bound" do
        it "accepts a negative fraction" do
          Components::Elements::Meter.new.set_attribute(name, "-1.5")[name].should eq("-1.5")
        end

        it "accepts 400-digit values on either side of zero, past Float64::MAX" do
          huge = "9" * 400
          Components::Elements::Meter.new.set_attribute(name, huge)[name].should eq(huge)
          Components::Elements::Meter.new.set_attribute(name, "-#{huge}")[name].should eq("-#{huge}")
        end
      end

      context "just past the boundary: a bare sign, a trailing dot, a doubled sign, and empty" do
        it "refuses a bare sign, a trailing dot, a doubled sign and an empty value" do
          {"-", "1.", "--1", ""}.each do |value|
            expect_raises(ArgumentError, /\A#{name} must be a number\z/) { Components::Elements::Meter.new.set_attribute(name, value) }
          end
        end

        it "refuses a meter value of 1 followed by a newline with the must-be-a-number error" do
          expect_raises(ArgumentError, /\A#{name} must be a number\z/) { Components::Elements::Meter.new.set_attribute(name, "1\n") }
        end
      end
    end
  end
end

describe Components::Elements::Optgroup do
  describe "#label" do
    it "keeps a label" do
      Components::Elements::Optgroup.new(label: "Fruit")["label"].should eq("Fruit")
    end

    # No upper bound: a label is display text of any length.
    context "at the boundary: a one-character label, with no upper bound" do
      it "accepts a one-character label" do
        Components::Elements::Optgroup.new(label: "A")["label"].should eq("A")
      end
    end

    context "just past the boundary: an empty label" do
      it "refuses an empty label" do
        expect_raises(ArgumentError, /\Aoptgroup requires a label attribute\z/) { Components::Elements::Optgroup.new(label: "") }
      end
    end
  end
end
