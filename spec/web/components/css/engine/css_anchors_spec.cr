require "../../../spec_helper"
require "../../../../../src/components/css/config/css_config"
require "../../../../../src/components/css/engine/css_parser"
require "../../../../../src/components/css/engine/css_rule"

private def parse_class(value : String) : Hash(String, String)?
  Components::CSS::Engine::Parser.parse_utility(value, Components::CSS::Config.new)
end

describe Components::CSS::Engine::Parser do
  describe ".parse_utility" do
    it "maps a complete border width to pixels" do
      parse_class("border-2").should eq({"border-width" => "2px"})
    end

    context "just past the boundary: a newline after a numeric suffix" do
      it "refuses a border width followed by a line feed" do
        parse_class("border-2\n").should be_nil
      end
    end

    context "at the boundary: one complete utility after modifiers" do
      it "keeps a prefixed utility and rejects an empty base class" do
        parse_class("sm:hover:border-2").should eq({"border-width" => "2px"})
        parse_class("").should be_nil
        parse_class("sm:").should be_nil
        parse_class("sm:hover:border-2\n").should be_nil
      end
    end

    {
      {"margin and padding", %w[m-1 mx-1 my-1 mt-1 mr-1 mb-1 ml-1 p-1 px-1 py-1 pt-1 pr-1 pb-1 pl-1]},
      {"spacing and dimensions", %w[gap-1 w-1 h-1 min-w-1 min-h-1]},
      {"typography", %w[font-bold leading-normal tracking-wide text-sm]},
      {"colors", %w[bg-white text-white border-white ring-white accent-white caret-white]},
      {"border width and outlines", %w[border-2 outline-2 outline-offset-2]},
      {"optional suffixes", %w[rounded rounded-sm shadow shadow-sm transition transition-all]},
      {"configured steps", %w[opacity-100 z-50]},
      {"motion", %w[duration-fast ease-standard translate-y-1 -translate-y-1 scale-100 rotate--45]},
      {"logical spacing", %w[ms-1 me-1 ps-1 pe-1]},
      {"scroll spacing", %w[scroll-p-1 scroll-pt-1 scroll-pb-1 scroll-m-1 scroll-mt-1 scroll-mb-1]},
      {"placement", %w[place-items-center place-content-between place-self-auto]},
      {"line clamp and aspect ratio", ["line-clamp-1", "aspect-[16/9]"]},
      {"whitespace and list style", %w[whitespace-nowrap whitespace-collapse-preserve list-disc]},
    }.each do |family, list_of_values|
      context "just past the boundary: #{family}" do
        list_of_values.each do |value|
          it "accepts #{value} and refuses an extra newline on either side" do
            parse_class(value).should_not be_nil
            parse_class("#{value}\n").should be_nil
            parse_class("\n#{value}").should be_nil
          end
        end
      end
    end
  end
end

describe Components::CSS::Engine::Rule do
  describe "#set_attribute_selector" do
    it "adds an attribute to the selector" do
      rule = Components::CSS::Engine::Rule.new(".p-1")
      rule.set_attribute_selector("[hidden]").attribute_selector.should eq("[hidden]")
    end

    context "just past the boundary: an empty suffix" do
      it "leaves no previous attribute in the full selector" do
        rule = Components::CSS::Engine::Rule.new(".p-1")
        rule.set_attribute_selector("[hidden]").set_attribute_selector("")
        rule.full_selector.should_not contain("[hidden]")
        rule.full_selector.should eq(".p-1")
      end
    end

    context "at the boundary: a complete attribute selector" do
      it "preserves both the raw selector and the attribute builder" do
        rule = Components::CSS::Engine::Rule.new(".p-1")
        rule.set_attribute_selector("[hidden]").full_selector.should eq(".p-1[hidden]")
        rule.with_attribute("aria-checked", "true").full_selector.should eq(".p-1[aria-checked=\"true\"]")
      end
    end
  end

  describe "#matches_class?" do
    it "treats a literal dot in a class name as part of the name" do
      rule = Components::CSS::Engine::Rule.new(".p-0.5")
      rule.matches_class?("p-0.5").should be_true
      rule.matches_class?("p-0x5").should be_false
    end

    context "at the boundary: a complete selector or a class with a suffix" do
      it "keeps exact, pseudo, attribute, child and descendant matches" do
        {".p-1", ".p-1:hover", ".p-1[hidden]", ".p-1>p", ".p-1 p", ".p-1\np"}.each do |selector|
          Components::CSS::Engine::Rule.new(selector).matches_class?("p-1").should be_true
        end
      end
    end

    context "just past the boundary: an incomplete selector" do
      it "rejects a trailing newline, a partial class and an empty selector" do
        {".p-1\n", ".p-10", ""}.each do |selector|
          Components::CSS::Engine::Rule.new(selector).matches_class?("p-1").should be_false
        end
      end
    end
  end
end
