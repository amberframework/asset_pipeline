require "../spec_helper"
require "../../../src/components/html_number"

describe Components::HTMLNumber do
  describe ".positive_float?" do
    it "accepts a plain decimal" do
      Components::HTMLNumber.positive_float?("1.5").should be_true
    end

    context "at the boundary: the smallest and largest positive finite Float64, and HTML spellings" do
      it "accepts each" do
        {"5e-324", "1.7976931348623157e308", ".5", "1E+2", "1e-2"}.each do |value|
          Components::HTMLNumber.positive_float?(value).should be_true
        end
      end
    end

    context "just past the boundary: zero, negatives, overflow, underflow and non-HTML spellings" do
      it "refuses each" do
        {"0", "-0", "0e2", "-1", "1e-324", "1.7976931348623159e308", "NaN", "Infinity", "", "1.", "+1", "1\n", "1e", "0x10"}.each do |value|
          Components::HTMLNumber.positive_float?(value).should be_false
        end
      end
    end
  end

  describe ".non_negative_float?" do
    it "accepts a plain decimal" do
      Components::HTMLNumber.non_negative_float?("2.5").should be_true
    end

    context "at the boundary: zero and the largest finite Float64" do
      it "accepts each" do
        {"0", ".0", "0e2", "1.7976931348623157e308"}.each do |value|
          Components::HTMLNumber.non_negative_float?(value).should be_true
        end
      end
    end

    context "just past the boundary: a negative, overflow and non-HTML spellings" do
      it "refuses each" do
        {"-0", "-1", "1.7976931348623159e308", "NaN", "", "1.", "+1", "1\n"}.each do |value|
          Components::HTMLNumber.non_negative_float?(value).should be_false
        end
      end
    end
  end
end
