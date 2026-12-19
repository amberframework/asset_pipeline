require "../../../spec_helper"
require "../../../../../src/components/elements/tables/table_elements"

# The value *name* keeps on a td and on a th after it is set to *value*.
private def cell_values_of(name : String, value : String) : Array(String?)
  [Components::Elements::Td.new.set_attribute(name, value)[name], Components::Elements::Th.new.set_attribute(name, value)[name]]
end

# The span a colgroup and a col keep after it is set to *value*.
private def column_spans_of(value : String) : Array(String?)
  [Components::Elements::Colgroup.new.set_attribute("span", value)["span"], Components::Elements::Col.new.set_attribute("span", value)["span"]]
end

describe "table cell spans" do
  {"colspan", "rowspan"}.each do |name|
    describe "##{name}" do
      context "at the lower edge" do
        it "accepts 1 on td and th" do
          cell_values_of(name, "1").should eq(["1", "1"])
        end

        it "refuses 0 with the at-least-1 error" do
          expect_raises(ArgumentError, /#{name} must be at least 1/) { Components::Elements::Td.new.set_attribute(name, "0") }
          expect_raises(ArgumentError, /#{name} must be at least 1/) { Components::Elements::Th.new.set_attribute(name, "0") }
        end

        it "refuses -1 with the positive-integer error" do
          expect_raises(ArgumentError, /#{name} must be a positive integer/) { Components::Elements::Td.new.set_attribute(name, "-1") }
          expect_raises(ArgumentError, /#{name} must be a positive integer/) { Components::Elements::Th.new.set_attribute(name, "-1") }
        end
      end

      context "at the upper edge" do
        it "accepts Int32::MAX" do
          cell_values_of(name, Int32::MAX.to_s).should eq(["2147483647", "2147483647"])
        end

        it "refuses Int32::MAX + 1 with the Int32 parse error" do
          expect_raises(ArgumentError, /Invalid Int32/) { Components::Elements::Td.new.set_attribute(name, "2147483648") }
          expect_raises(ArgumentError, /Invalid Int32/) { Components::Elements::Th.new.set_attribute(name, "2147483648") }
        end
      end
    end
  end
end

describe Components::Elements::Th do
  describe "#scope" do
    it "accepts each of row, col, rowgroup and colgroup" do
      {"row", "col", "rowgroup", "colgroup"}.each do |scope|
        Components::Elements::Th.new(scope: scope)["scope"].should eq(scope)
      end
    end

    it "refuses a value outside the set, compared case-sensitively" do
      expect_raises(ArgumentError, /Invalid scope value: Row/) { Components::Elements::Th.new(scope: "Row") }
      expect_raises(ArgumentError, /Invalid scope value: cell/) { Components::Elements::Th.new(scope: "cell") }
    end
  end
end

describe "column spans" do
  describe "#span" do
    context "at the lower edge" do
      it "accepts 1 on colgroup and col" do
        column_spans_of("1").should eq(["1", "1"])
      end

      it "refuses 0 and -1" do
        expect_raises(ArgumentError, /span must be at least 1/) { Components::Elements::Colgroup.new(span: "0") }
        expect_raises(ArgumentError, /span must be at least 1/) { Components::Elements::Col.new(span: "0") }
        expect_raises(ArgumentError, /span must be a positive integer/) { Components::Elements::Colgroup.new(span: "-1") }
        expect_raises(ArgumentError, /span must be a positive integer/) { Components::Elements::Col.new(span: "-1") }
      end
    end

    context "at the upper edge" do
      it "accepts Int32::MAX and refuses Int32::MAX + 1" do
        column_spans_of(Int32::MAX.to_s).should eq(["2147483647", "2147483647"])
        expect_raises(ArgumentError, /Invalid Int32/) { Components::Elements::Colgroup.new(span: "2147483648") }
        expect_raises(ArgumentError, /Invalid Int32/) { Components::Elements::Col.new(span: "2147483648") }
      end
    end
  end
end
