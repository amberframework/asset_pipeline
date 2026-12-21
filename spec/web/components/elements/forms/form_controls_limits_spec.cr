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

# HTML Living Standard §4.10.13 and §2.3.4.3. Value may be zero,
# while the maximum must be strictly positive.
describe Components::Elements::Progress do
  describe "#max" do
    it "keeps an explicit maximum and leaves a missing maximum absent" do
      progress = Components::Elements::Progress.new
      progress.set_attribute("max", nil)["max"].should be_nil
      progress.set_attribute("max", "1")["max"].should eq("1")
    end

    context "at the boundary of a positive maximum" do
      it "accepts positive fractions, exponents and a large finite decimal" do
        {".5", "0.25", "1e-2", "1E+2", "1#{"0" * 308}"}.each do |value|
          Components::Elements::Progress.new(max: value)["max"].should eq(value)
        end
      end

      it "preserves the spelling of the smallest positive Float64 maximum" do
        minimum = Float64::MIN_SUBNORMAL.to_s
        Components::Elements::Progress.new.set_attribute("max", minimum)["max"].should eq(minimum)
      end
    end

    context "just past the boundary of a positive maximum" do
      it "refuses zero and negative maxima and keeps the previous maximum" do
        progress = Components::Elements::Progress.new(max: "1")
        {"0", "00", ".0", "-0", "0.0", "0e2", "-1", "-.5"}.each do |value|
          expect_raises(ArgumentError, /\Amax must be greater than zero\z/) { progress.set_attribute("max", value) }
          progress["max"].should eq("1")
        end
      end

      it "refuses malformed and out-of-range numbers" do
        {"", "1.", "1\n", "+1", "1e", "1_0", "2#{"0" * 308}", "NaN", "Infinity"}.each do |value|
          expect_raises(ArgumentError, /\Amax must be a number\z/) { Components::Elements::Progress.new(max: value) }
        end
      end

      it "keeps the largest finite Float64 maximum when the replacement overflows" do
        progress = Components::Elements::Progress.new
        maximum = Float64::MAX.to_s
        progress.set_attribute("max", maximum)["max"].should eq(maximum)
        expect_raises(ArgumentError, /\Amax must be a number\z/) { progress.set_attribute("max", "1.7976931348623159e308") }
        progress["max"].should eq(maximum)
      end
    end
  end

  describe "#value" do
    it "keeps a fractional value" do
      Components::Elements::Progress.new(value: "0.25")["value"].should eq("0.25")
    end

    context "at the boundary of a nonnegative value" do
      it "keeps zero, a bare fraction and a large finite decimal" do
        {"0", ".5", "1#{"0" * 308}"}.each do |value|
          Components::Elements::Progress.new(value: value)["value"].should eq(value)
        end
      end
    end

    context "just past the boundary of a nonnegative value" do
      it "preserves the syntax and numeric overflow errors" do
        {"-1", "1.", "", "1\n"}.each do |value|
          expect_raises(ArgumentError, /\Avalue must be a number\z/) { Components::Elements::Progress.new(value: value) }
        end
        expect_raises(ArgumentError, /\AInvalid Float64: /) { Components::Elements::Progress.new(value: "2#{"0" * 308}") }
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
