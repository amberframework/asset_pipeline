require "../../spec_helper"
require "../../../../src/components/variants/component_variant"

private def variant_with(name : String, value : String) : Components::Variants::ComponentVariant
  case name
  when "tone"     then Components::Variants::ComponentVariant.new("btn", tone: value)
  when "emphasis" then Components::Variants::ComponentVariant.new("btn", emphasis: value)
  when "size"     then Components::Variants::ComponentVariant.new("btn", size: value)
  else                 Components::Variants::ComponentVariant.new("btn", state: value)
  end
end

describe Components::Variants::ComponentVariant do
  {
    {"tone", Components::Variants::VALID_TONES, "Brand"},
    {"emphasis", Components::Variants::VALID_EMPHASIS, "filled"},
    {"size", Components::Variants::VALID_SIZES, "xl"},
    {"state", Components::Variants::VALID_STATES, "focus"},
  }.each do |name, list_of_allowed_values, refused_value|
    describe "##{name}" do
      it "accepts every value in its set" do
        list_of_allowed_values.each { |value| variant_with(name, value).classes.should contain("btn") }
      end

      it "refuses a value outside its set and names the set" do
        expect_raises(ArgumentError, /Invalid #{name} '#{refused_value}'. Expected one of: #{Regex.escape(list_of_allowed_values.join(", "))}/) do
          variant_with(name, refused_value)
        end
      end
    end
  end

  it "has the set sizes the classes are built from" do
    {Components::Variants::VALID_TONES.size, Components::Variants::VALID_EMPHASIS.size,
     Components::Variants::VALID_SIZES.size, Components::Variants::VALID_STATES.size}.should eq({6, 4, 3, 8})
  end
end
