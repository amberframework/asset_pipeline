require "../../../spec_helper"
require "../../../../../src/components/elements/grouping/lists"

describe Components::Elements::Ol do
  describe "#type" do
    it "keeps a lowercase roman type" do
      Components::Elements::Ol.new(type: "i")["type"].should eq("i")
    end

    context "at the boundary: each of the five type keywords" do
      it "accepts each of 1, a, A, i and I" do
        {"1", "a", "A", "i", "I"}.each { |type| Components::Elements::Ol.new(type: type)["type"].should eq(type) }
      end
    end

    context "just past the boundary: a value outside the set, and empty" do
      it "refuses a value outside the set" do
        expect_raises(ArgumentError, /\AInvalid ol type: b\z/) { Components::Elements::Ol.new(type: "b") }
        expect_raises(ArgumentError, /\AInvalid ol type: 2\z/) { Components::Elements::Ol.new(type: "2") }
      end

      it "refuses an empty type" do
        expect_raises(ArgumentError, /\AInvalid ol type: \z/) { Components::Elements::Ol.new(type: "") }
      end
    end
  end

  describe "#start" do
    it "keeps a start of 3" do
      Components::Elements::Ol.new(start: "3")["start"].should eq("3")
    end

    # No lower or upper bound: start is matched as digits and never parsed.
    context "at the boundary: negative, zero and past Int32::MAX, with no lower or upper bound" do
      it "accepts negative, zero and values past Int32::MAX, since it is matched and not parsed" do
        {"-1", "0", "99999999999", "-99999999999"}.each { |start| Components::Elements::Ol.new(start: start)["start"].should eq(start) }
      end
    end

    context "just past the boundary: a plus sign, a decimal and empty" do
      it "refuses an explicit plus sign, a decimal and an empty value" do
        {"+1", "1.5", ""}.each do |start|
          expect_raises(ArgumentError, /\Astart attribute must be an integer\z/) { Components::Elements::Ol.new(start: start) }
        end
      end

      it "refuses a start of 1 followed by a newline" do
        expect_raises(ArgumentError, /\Astart attribute must be an integer\z/) { Components::Elements::Ol.new(start: "1\n") }
      end
    end
  end
end

describe Components::Elements::Li do
  describe "#value" do
    it "keeps a value of 3" do
      Components::Elements::Li.new(value: "3")["value"].should eq("3")
    end

    # No lower or upper bound: value is matched as digits and never parsed.
    context "at the boundary: negative, zero and past Int32::MAX, with no lower or upper bound" do
      it "accepts negative, zero and values past Int32::MAX" do
        {"-1", "0", "99999999999", "-99999999999"}.each { |value| Components::Elements::Li.new(value: value)["value"].should eq(value) }
      end
    end

    context "just past the boundary: a plus sign, a decimal and empty" do
      it "refuses an explicit plus sign, a decimal and an empty value" do
        {"+1", "1.5", ""}.each do |value|
          expect_raises(ArgumentError, /\Avalue attribute must be an integer\z/) { Components::Elements::Li.new(value: value) }
        end
      end

      it "refuses a value of 1 followed by a newline" do
        expect_raises(ArgumentError, /\Avalue attribute must be an integer\z/) { Components::Elements::Li.new(value: "1\n") }
      end
    end
  end
end
