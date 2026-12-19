require "../../../spec_helper"
require "../../../../../src/components/elements/tables/table_elements"

private def build_table_cell(tag : String, attribute : String, value : String?) : Components::Elements::Td | Components::Elements::Th
  cell = tag == "td" ? Components::Elements::Td.new : Components::Elements::Th.new
  cell.set_attribute(attribute, value)
end

private def build_table_column(tag : String, value : String?, attribute : String = "span") : Components::Elements::Colgroup | Components::Elements::Col
  column = tag == "col" ? Components::Elements::Col.new : Components::Elements::Colgroup.new
  column.set_attribute(attribute, value)
end

{"td", "th"}.each do |tag|
  describe "<#{tag}>" do
    describe "#set_attribute" do
      it "keeps a two-column, two-row span" do
        build_table_cell(tag, "colspan", "2")["colspan"].should eq("2")
        build_table_cell(tag, "rowspan", "2")["rowspan"].should eq("2")
      end

      context "at the boundary: colspan" do
        it "renders 1 through 1000 columns and preserves leading zeros" do
          {"1", "1000", "0001"}.each do |value|
            build_table_cell(tag, "colspan", value).render.should eq(%(<#{tag} colspan="#{value}"></#{tag}>))
          end
        end

        it "omits a missing colspan" do
          build_table_cell(tag, "colspan", nil).render.should eq("<#{tag}></#{tag}>")
        end
      end

      context "just past the boundary: colspan" do
        {"0", "1001", "-1", "", "1.5", "+1", "1\n", "NaN", "Infinity", "2147483647", "2147483648"}.each do |value|
          it "refuses #{value.inspect} with the cell's column limit" do
            {"colspan", "COLSPAN"}.each do |attribute|
              expect_raises(ArgumentError, /\A<#{tag}> colspan must be a positive integer from 1 to 1000\z/) do
                build_table_cell(tag, attribute, value)
              end
            end
          end
        end
      end

      context "at the boundary: rowspan" do
        it "renders 0 for the rest of the row group and accepts up to 65534 rows" do
          {"0", "00", "1", "65534"}.each do |value|
            build_table_cell(tag, "rowspan", value).render.should eq(%(<#{tag} rowspan="#{value}"></#{tag}>))
          end
        end

        it "omits a missing rowspan" do
          build_table_cell(tag, "rowspan", nil).render.should eq("<#{tag}></#{tag}>")
        end
      end

      context "just past the boundary: rowspan" do
        {"-1", "65535", "", "1.5", "+1", "1\n", "NaN", "Infinity", "2147483647", "2147483648"}.each do |value|
          it "refuses #{value.inspect} with the cell's row limit" do
            {"rowspan", "ROWSPAN"}.each do |attribute|
              expect_raises(ArgumentError, /\A<#{tag}> rowspan must be an integer from 0 to 65534\z/) do
                build_table_cell(tag, attribute, value)
              end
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

{"colgroup", "col"}.each do |tag|
  describe "<#{tag}>" do
    describe "#set_attribute" do
      it "keeps a two-column span" do
        build_table_column(tag, "2")["span"].should eq("2")
      end

      context "at the boundary: span" do
        it "accepts 1 through 1000 columns and preserves leading zeros" do
          {"1", "1000", "0001"}.each do |value|
            build_table_column(tag, value).render.should contain(%(<#{tag} span="#{value}">))
          end
        end

        it "omits a missing span" do
          build_table_column(tag, nil)["span"].should be_nil
        end
      end

      context "just past the boundary: span" do
        {"0", "1001", "-1", "", "1.5", "+1", "1\n", "NaN", "Infinity", "2147483647", "2147483648"}.each do |value|
          it "refuses #{value.inspect} with the element's span limit" do
            {"span", "SPAN"}.each do |attribute|
              expect_raises(ArgumentError, /\A<#{tag}> span must be a positive integer from 1 to 1000\z/) do
                build_table_column(tag, value, attribute)
              end
            end
          end
        end
      end
    end
  end
end
