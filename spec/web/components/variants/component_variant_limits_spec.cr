require "../../spec_helper"
require "../../../../src/components/variants/component_variant"

private def variant_with(name : String, value : String) : Components::Variants::ComponentVariant
  case name
  when "tone"     then Components::Variants::ComponentVariant.new("btn", tone: value)
  when "emphasis" then Components::Variants::ComponentVariant.new("btn", emphasis: value)
  when "size"     then Components::Variants::ComponentVariant.new("btn", size: value)
  when "state"    then Components::Variants::ComponentVariant.new("btn", state: value)
  else                 raise ArgumentError.new("variant_with: unknown axis #{name}")
  end
end

# The class a value adds on its axis; the default state adds none.
private def variant_class_for(name : String, value : String) : String?
  name == "state" && value == "default" ? nil : "btn--#{value}"
end

describe Components::Variants::ComponentVariant do
  {
    {"tone", Components::Variants::VALID_TONES, "Brand"},
    {"emphasis", Components::Variants::VALID_EMPHASIS, "filled"},
    {"size", Components::Variants::VALID_SIZES, "xl"},
    {"state", Components::Variants::VALID_STATES, "focus"},
  }.each do |name, list_of_allowed_values, refused_value|
    describe "##{name}" do
      it "builds the class of the first value in its set" do
        first_value = list_of_allowed_values.first
        if variant_class = variant_class_for(name, first_value)
          variant_with(name, first_value).classes.split(' ').should contain(variant_class)
        else
          variant_with(name, first_value).classes.split(' ').size.should eq(4)
        end
      end

      context "at the boundary: every value in its set" do
        it "accepts every value in its set and adds its class" do
          list_of_allowed_values.each do |value|
            list_of_classes = variant_with(name, value).classes.split(' ')
            if variant_class = variant_class_for(name, value)
              list_of_classes.should contain(variant_class)
            else
              list_of_classes.any?(&.starts_with?("btn--#{value}")).should be_false
            end
          end
        end
      end

      context "just past the boundary: a value outside its set, and empty" do
        it "refuses a value outside its set and names the set" do
          expect_raises(ArgumentError, /\AInvalid #{name} '#{refused_value}'\. Expected one of: #{Regex.escape(list_of_allowed_values.join(", "))}\z/) do
            variant_with(name, refused_value)
          end
        end

        it "refuses an empty value and names the set" do
          expect_raises(ArgumentError, /\AInvalid #{name} ''\. Expected one of: #{Regex.escape(list_of_allowed_values.join(", "))}\z/) do
            variant_with(name, "")
          end
        end
      end
    end
  end

  it "has the set sizes the classes are built from" do
    {Components::Variants::VALID_TONES.size, Components::Variants::VALID_EMPHASIS.size,
     Components::Variants::VALID_SIZES.size, Components::Variants::VALID_STATES.size}.should eq({6, 4, 3, 8})
  end
end
