require "../../../spec_helper"
require "../../../../../src/components/css/config/css_config"
require "../../../../../src/components/css/engine/css_rule"
require "../../../../../src/components/css/engine/css_parser"
require "../../../../../src/components/css/component_css_registry"

private def utility(class_name : String) : Hash(String, String)?
  Components::CSS::Engine::Parser.parse_utility(class_name, Components::CSS::Config.new)
end

describe Components::CSS::Engine::Parser do
  describe ".parse_utility line-clamp-N" do
    context "at the lower edge" do
      it "clamps to 1 line for line-clamp-1" do
        utility("line-clamp-1").try(&.["-webkit-line-clamp"]).should eq("1")
      end

      it "returns nil for line-clamp-0 and a leading zero" do
        utility("line-clamp-0").should be_nil
        utility("line-clamp-01").should be_nil
      end
    end

    it "takes a count past Int32::MAX as text, since it is never parsed" do
      utility("line-clamp-99999999999").try(&.["-webkit-line-clamp"]).should eq("99999999999")
    end
  end

  describe ".parse_utility aspect-[W/H]" do
    it "accepts whole and decimal sides, including zero" do
      utility("aspect-[16/9]").should eq({"aspect-ratio" => "16 / 9"})
      utility("aspect-[1.5/0]").should eq({"aspect-ratio" => "1.5 / 0"})
    end

    it "returns nil for a signed, an empty and a dot-led side" do
      {"aspect-[-1/1]", "aspect-[/1]", "aspect-[.5/1]"}.each { |class_name| utility(class_name).should be_nil }
    end
  end

  describe ".parse_utility z-N" do
    it "accepts each configured step from 0 to 50 and auto" do
      {"auto", "0", "10", "20", "30", "40", "50"}.each { |step| utility("z-#{step}").should eq({"z-index" => step}) }
    end

    it "returns nil one step outside the configured set" do
      {"z-5", "z-60", "z--10"}.each { |class_name| utility(class_name).should be_nil }
    end
  end

  describe ".parse_utility opacity-N" do
    it "maps the edges 0 and 100" do
      utility("opacity-0").should eq({"opacity" => "0"})
      utility("opacity-100").should eq({"opacity" => "1"})
    end

    it "returns nil for 101 and a step outside the configured set" do
      utility("opacity-101").should be_nil
      utility("opacity-15").should be_nil
    end
  end

  describe ".parse_utility border-N" do
    it "gives a width for border-0 and border-2" do
      utility("border-0").should eq({"border-width" => "0px"})
      utility("border-2").should eq({"border-width" => "2px"})
    end

    it "returns nil for a signed width, which is looked up as a color" do
      utility("border--1").should be_nil
    end
  end

  describe ".parse_utility scale-N and rotate-N" do
    it "accepts scale-0 and refuses a signed scale" do
      utility("scale-0").should eq({"transform" => "scale(0.0)"})
      utility("scale--1").should be_nil
    end

    it "accepts a signed whole rotation and refuses a fractional one" do
      utility("rotate--45").should eq({"transform" => "rotate(-45deg)"})
      utility("rotate-1.5").should be_nil
    end
  end
end

describe Components::CSS::ComponentCSSRegistry do
  describe ".scoped" do
    it "returns the CSS unchanged without a scope" do
      Components::CSS::ComponentCSSRegistry.scoped(".a{}", nil).should eq(".a{}")
    end

    it "wraps the CSS for a one-character selector" do
      Components::CSS::ComponentCSSRegistry.scoped("p{}", "a").should eq("@scope (a) {\np{}\n}")
    end

    it "refuses an empty, a blank and a brace-bearing scope" do
      {"", " ", ".a{", ".a}"}.each do |scope_root|
        expect_raises(ArgumentError, /component_css scope must be a CSS selector, got #{Regex.escape(scope_root.inspect)}/) do
          Components::CSS::ComponentCSSRegistry.scoped("p{}", scope_root)
        end
      end
    end
  end
end
