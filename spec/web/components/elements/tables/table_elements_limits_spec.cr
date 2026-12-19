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

# These pin today's limits, which are wider than the HTML Living Standard's
# (colspan 1 to 1000, rowspan 0 to 65534, span 1 to 1000); issue #199 tracks
# the change, and these specs flip when it lands.
describe "table cell spans" do
  {"colspan", "rowspan"}.each do |name|
    describe "##{name}" do
      it "keeps a two-cell span on td and th" do
        cell_values_of(name, "2").should eq(["2", "2"])
      end

      context "at the boundary: 1 and Int32::MAX" do
        it "accepts 1 on td and th" do
          cell_values_of(name, "1").should eq(["1", "1"])
        end

        it "accepts Int32::MAX" do
          cell_values_of(name, Int32::MAX.to_s).should eq(["2147483647", "2147483647"])
        end
      end

      context "just past the boundary: 0, -1, Int32::MAX + 1 and empty" do
        it "refuses 0 with the at-least-1 error" do
          expect_raises(ArgumentError, /\A#{name} must be at least 1\z/) { Components::Elements::Td.new.set_attribute(name, "0") }
          expect_raises(ArgumentError, /\A#{name} must be at least 1\z/) { Components::Elements::Th.new.set_attribute(name, "0") }
        end

        it "refuses -1 with the positive-integer error" do
          expect_raises(ArgumentError, /\A#{name} must be a positive integer\z/) { Components::Elements::Td.new.set_attribute(name, "-1") }
          expect_raises(ArgumentError, /\A#{name} must be a positive integer\z/) { Components::Elements::Th.new.set_attribute(name, "-1") }
        end

        it "refuses Int32::MAX + 1 with the Int32 parse error" do
          expect_raises(ArgumentError, /Invalid Int32/) { Components::Elements::Td.new.set_attribute(name, "2147483648") }
          expect_raises(ArgumentError, /Invalid Int32/) { Components::Elements::Th.new.set_attribute(name, "2147483648") }
        end

        it "refuses an empty value with the positive-integer error" do
          expect_raises(ArgumentError, /\A#{name} must be a positive integer\z/) { Components::Elements::Td.new.set_attribute(name, "") }
          expect_raises(ArgumentError, /\A#{name} must be a positive integer\z/) { Components::Elements::Th.new.set_attribute(name, "") }
        end

        it "refuses 1 followed by a newline with the positive-integer error" do
          expect_raises(ArgumentError, /\A#{name} must be a positive integer\z/) { Components::Elements::Td.new.set_attribute(name, "1\n") }
          expect_raises(ArgumentError, /\A#{name} must be a positive integer\z/) { Components::Elements::Th.new.set_attribute(name, "1\n") }
        end
      end
    end
  end
end

describe Components::Elements::Th do
  describe "#scope" do
    it "keeps a row scope" do
      Components::Elements::Th.new(scope: "row")["scope"].should eq("row")
    end

    context "at the boundary: each of the four scope keywords" do
      it "accepts each of row, col, rowgroup and colgroup" do
        {"row", "col", "rowgroup", "colgroup"}.each do |scope|
          Components::Elements::Th.new(scope: scope)["scope"].should eq(scope)
        end
      end
    end

    context "just past the boundary: a value outside the set, or empty" do
      it "refuses a value outside the set, compared case-sensitively" do
        expect_raises(ArgumentError, /\AInvalid scope value: Row\z/) { Components::Elements::Th.new(scope: "Row") }
        expect_raises(ArgumentError, /\AInvalid scope value: cell\z/) { Components::Elements::Th.new(scope: "cell") }
      end

      it "refuses an empty scope" do
        expect_raises(ArgumentError, /\AInvalid scope value: \z/) { Components::Elements::Th.new(scope: "") }
      end
    end
  end
end

describe "column spans" do
  describe "#span" do
    it "keeps a two-column span on colgroup and col" do
      column_spans_of("2").should eq(["2", "2"])
    end

    context "at the boundary: 1 and Int32::MAX" do
      it "accepts 1 on colgroup and col" do
        column_spans_of("1").should eq(["1", "1"])
      end

      it "accepts Int32::MAX" do
        column_spans_of(Int32::MAX.to_s).should eq(["2147483647", "2147483647"])
      end
    end

    context "just past the boundary: 0, -1, Int32::MAX + 1 and empty" do
      it "refuses 0 and -1" do
        expect_raises(ArgumentError, /\Aspan must be at least 1\z/) { Components::Elements::Colgroup.new(span: "0") }
        expect_raises(ArgumentError, /\Aspan must be at least 1\z/) { Components::Elements::Col.new(span: "0") }
        expect_raises(ArgumentError, /\Aspan must be a positive integer\z/) { Components::Elements::Colgroup.new(span: "-1") }
        expect_raises(ArgumentError, /\Aspan must be a positive integer\z/) { Components::Elements::Col.new(span: "-1") }
      end

      it "refuses Int32::MAX + 1 with the Int32 parse error" do
        expect_raises(ArgumentError, /Invalid Int32/) { Components::Elements::Colgroup.new(span: "2147483648") }
        expect_raises(ArgumentError, /Invalid Int32/) { Components::Elements::Col.new(span: "2147483648") }
      end

      it "refuses an empty span with the positive-integer error" do
        expect_raises(ArgumentError, /\Aspan must be a positive integer\z/) { Components::Elements::Colgroup.new(span: "") }
        expect_raises(ArgumentError, /\Aspan must be a positive integer\z/) { Components::Elements::Col.new(span: "") }
      end

      it "refuses a span of 1 followed by a newline with the positive-integer error" do
        expect_raises(ArgumentError, /\Aspan must be a positive integer\z/) { Components::Elements::Colgroup.new(span: "1\n") }
        expect_raises(ArgumentError, /\Aspan must be a positive integer\z/) { Components::Elements::Col.new(span: "1\n") }
      end
    end
  end
end
