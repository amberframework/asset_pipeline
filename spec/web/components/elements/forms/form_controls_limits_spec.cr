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

private def build_progress(maximum : String?) : Components::Elements::Progress
  Components::Elements::Progress.new.set_attribute("max", maximum)
end

describe Components::Elements::Progress do
  describe "#set_attribute" do
    context "at the boundary: value" do
      it "keeps zero, a fraction and the largest finite decimal value" do
        {"0", ".5", %(17976931348623157#{"0" * 292})}.each do |value|
          Components::Elements::Progress.new(value: value)["value"].should eq(value)
        end
        Components::Elements::Progress.new["value"].should be_nil
      end
    end

    context "just past the boundary: value" do
      it "refuses a negative value, a trailing dot, an empty value and overflow" do
        {"-1", "1.", "", %(17976931348623159#{"0" * 292}), "9" * 4096}.each do |value|
          expect_raises(ArgumentError, /\Avalue must be a number\z/) { Components::Elements::Progress.new(value: value) }
        end
      end
    end

    context "at the boundary: max" do
      it "renders the smallest and largest positive finite Float64 values" do
        {"5e-324", "1.7976931348623157e308"}.each do |maximum|
          build_progress(maximum).render.should eq(%(<progress max="#{maximum}"></progress>))
        end
      end

      it "preserves fractions and signed exponents" do
        {".5", "1", "0.25", ".1E+2", "1e-2"}.each do |maximum|
          build_progress(maximum)["max"].should eq(maximum)
        end
      end

      it "leaves max absent for the HTML default of 1" do
        build_progress(nil).render.should eq("<progress></progress>")
      end
    end

    context "just past the boundary: max" do
      {"0", "-0", ".0", "0.00", "0e2", "-1", "1e-324", "1.7976931348623159e308", "NaN", "Infinity", "-Infinity", "", "1.", "+1", "1\n", "1e"}.each do |maximum|
        it "refuses #{maximum.inspect} with the progress limit" do
          expect_raises(ArgumentError, /\A<progress> max must be a finite number greater than zero\z/) do
            build_progress(maximum)
          end
        end
      end

      it "applies the same maximum to mixed-case attribute names" do
        expect_raises(ArgumentError, /\A<progress> max must be a finite number greater than zero\z/) do
          Components::Elements::Progress.new.set_attribute("Max", "0")
        end
      end

      it "reports the progress limit for an overflowing decimal" do
        expect_raises(ArgumentError, /\A<progress> max must be a finite number greater than zero\z/) do
          build_progress("9" * 4096)
        end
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
