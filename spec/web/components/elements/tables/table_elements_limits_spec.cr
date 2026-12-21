require "../../../spec_helper"
require "../../../../../src/components/elements/tables/table_elements"

private def table_elements_for(name : String) : Array(Components::Elements::HTMLElement)
  if name == "span"
    [Components::Elements::Colgroup.new, Components::Elements::Col.new] of Components::Elements::HTMLElement
  else
    [Components::Elements::Td.new, Components::Elements::Th.new] of Components::Elements::HTMLElement
  end
end

# HTML Living Standard §§4.9.3, 4.9.4, 4.9.11 and §2.3.4.2.
# The zero row span extends to the end of the row group.
describe "table spans" do
  {"colspan", "rowspan", "span"}.each do |name|
    describe "##{name}" do
      row = name == "rowspan"
      maximum = row ? "65534" : "1000"
      outside = row ? "65535" : "1001"
      syntax = row ? "rowspan must be a non-negative integer" : "#{name} must be a positive integer"

      it "keeps a span of two" do
        table_elements_for(name).each { |element| element.set_attribute(name, "2")[name].should eq("2") }
      end

      it "keeps repeated span updates within a fixed allocation budget" do
        table_elements_for(name).each do |element|
          element.set_attribute(name, maximum)
          before = GC.stats.total_bytes
          32_u8.times { element.set_attribute(name, maximum) }
          (GC.stats.total_bytes - before).should be < 131072_u64
          element[name].should eq(maximum)
        end
      end

      context "at the boundary of each span" do
        it "keeps the lower and upper edges, including leading zeros" do
          table_elements_for(name).each do |element|
            element.set_attribute(name, nil)[name].should be_nil
            {row ? "0" : "1", "1", "2", maximum, "#{"0" * 32}#{maximum}"}.each do |value|
              element.set_attribute(name, value)[name].should eq(value)
            end
          end
        end
      end

      context "just past the boundary of each span" do
        it "refuses the first out-of-range values and overflow before replacing a span" do
          table_elements_for(name).each do |element|
            element.set_attribute(name, "2")
            {outside, "65536", "2147483647", "2147483648", "9" * 256}.each do |value|
              error = expect_raises(ArgumentError) { element.set_attribute(name, value) }
              error.message.should eq("#{name} must be at most #{maximum}")
              element[name].should eq("2")
            end
            unless row
              error = expect_raises(ArgumentError) { element.set_attribute(name, "0") }
              error.message.should eq("#{name} must be at least 1")
            end
            {"-1", "+1", "1.0", "", "1\n", " 1", "١"}.each do |value|
              error = expect_raises(ArgumentError) { element.set_attribute(name, value) }
              error.message.should eq(syntax)
              element[name].should eq("2")
            end
          end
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
