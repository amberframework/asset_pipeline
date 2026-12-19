require "../../../spec_helper"
require "../../../../../src/components/elements/grouping/lists"

describe Components::Elements::Ol do
  describe "#type" do
    it "accepts each of 1, a, A, i and I" do
      {"1", "a", "A", "i", "I"}.each { |type| Components::Elements::Ol.new(type: type)["type"].should eq(type) }
    end

    it "refuses a value outside the set" do
      expect_raises(ArgumentError, /Invalid ol type: b/) { Components::Elements::Ol.new(type: "b") }
      expect_raises(ArgumentError, /Invalid ol type: 2/) { Components::Elements::Ol.new(type: "2") }
    end
  end

  describe "#start" do
    it "accepts negative, zero and values past Int32::MAX, since it is matched and not parsed" do
      {"-1", "0", "99999999999"}.each { |start| Components::Elements::Ol.new(start: start)["start"].should eq(start) }
    end

    it "refuses an explicit plus sign, a decimal and an empty value" do
      {"+1", "1.5", ""}.each do |start|
        expect_raises(ArgumentError, /start attribute must be an integer/) { Components::Elements::Ol.new(start: start) }
      end
    end
  end
end

describe Components::Elements::Li do
  describe "#value" do
    it "accepts negative, zero and values past Int32::MAX" do
      {"-1", "0", "99999999999"}.each { |value| Components::Elements::Li.new(value: value)["value"].should eq(value) }
    end

    it "refuses an explicit plus sign, a decimal and an empty value" do
      {"+1", "1.5", ""}.each do |value|
        expect_raises(ArgumentError, /value attribute must be an integer/) { Components::Elements::Li.new(value: value) }
      end
    end
  end
end
