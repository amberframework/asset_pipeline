require "../../../spec_helper"
require "../../../../../src/components/css/config/css_config"
require "../../../../../src/components/css/engine/css_rule"
require "../../../../../src/components/css/engine/css_parser"
require "../../../../../src/components/css/component_css_registry"

private def utility(class_name : String) : Hash(String, String)?
  Components::CSS::Engine::Parser.parse_utility(class_name, Components::CSS::Config.new)
end

describe Components::CSS::Engine::Parser do
  describe ".parse_utility" do
    # HTML Living Standard §2.3.7 (space-separated tokens). A utility
    # consumes one entire class token, including any prefix modifiers.
    it "rejects an empty token and a newline on either side of a utility" do
      utility("").should be_nil
      {"m-2", "mt-2", "pl-2", "text-center", "border-2", "z-0", "opacity-0",
       "rotate--1", "outline-2", "place-self-end", "line-clamp-1", "aspect-[1/2]",
       "whitespace-normal", "list-disc"}.each do |token|
        utility(token).should_not be_nil
        utility("#{token}\n").should be_nil
        utility("\n#{token}").should be_nil
      end
    end

    it "rejects a long newline-terminated token within a fixed allocation budget" do
      config = Components::CSS::Config.new
      token = "#{"x" * 65536}:rotate-2\n"
      Components::CSS::Engine::Parser.parse_utility(token, config).should be_nil
      before = GC.stats.total_bytes
      16_u8.times { Components::CSS::Engine::Parser.parse_utility(token, config) }
      (GC.stats.total_bytes - before).should be < 65536_u64
    end

    it "clamps to 3 lines for line-clamp-3" do
      utility("line-clamp-3").try(&.["-webkit-line-clamp"]).should eq("3")
    end

    # No upper bound: the count is kept as text and never parsed.
    context "at the boundary: line-clamp-1, and a count past Int32::MAX with no upper bound" do
      it "clamps to 1 line for line-clamp-1" do
        utility("line-clamp-1").try(&.["-webkit-line-clamp"]).should eq("1")
      end

      it "takes a count past Int32::MAX as text, since it is never parsed" do
        utility("line-clamp-99999999999").try(&.["-webkit-line-clamp"]).should eq("99999999999")
      end
    end

    context "just past the boundary: line-clamp-0, a leading zero, and an empty count" do
      it "returns nil for line-clamp-0, a leading zero and an empty count" do
        utility("line-clamp-0").should be_nil
        utility("line-clamp-01").should be_nil
        utility("line-clamp-").should be_nil
      end
    end

    it "maps a 16 by 9 ratio" do
      utility("aspect-[16/9]").should eq({"aspect-ratio" => "16 / 9"})
    end

    context "at the boundary: aspect-[W/H] with whole and decimal sides, including zero" do
      it "accepts whole and decimal sides, including zero" do
        utility("aspect-[16/9]").should eq({"aspect-ratio" => "16 / 9"})
        utility("aspect-[1.5/0]").should eq({"aspect-ratio" => "1.5 / 0"})
      end
    end

    context "just past the boundary: aspect-[W/H] with a signed, an empty and a dot-led side" do
      it "returns nil for a signed, an empty and a dot-led side" do
        {"aspect-[-1/1]", "aspect-[/1]", "aspect-[.5/1]"}.each { |class_name| utility(class_name).should be_nil }
      end
    end

    it "maps z-10" do
      utility("z-10").should eq({"z-index" => "10"})
    end

    context "at the boundary: z-N at each configured step from 0 to 50, and auto" do
      it "accepts each configured step from 0 to 50 and auto" do
        {"auto", "0", "10", "20", "30", "40", "50"}.each { |step| utility("z-#{step}").should eq({"z-index" => step}) }
      end
    end

    context "just past the boundary: z-N steps outside the configured set" do
      it "returns nil one step outside the configured set" do
        {"z-5", "z-60", "z--10", "z-"}.each { |class_name| utility(class_name).should be_nil }
      end
    end

    it "maps opacity-50" do
      utility("opacity-50").should eq({"opacity" => "0.5"})
    end

    context "at the boundary: opacity-0 and opacity-100" do
      it "maps the edges 0 and 100" do
        utility("opacity-0").should eq({"opacity" => "0"})
        utility("opacity-100").should eq({"opacity" => "1"})
      end
    end

    context "just past the boundary: opacity--1, opacity-101, and an unconfigured step" do
      it "returns nil for -1, 101 and a step outside the configured set" do
        utility("opacity--1").should be_nil
        utility("opacity-101").should be_nil
        utility("opacity-15").should be_nil
      end
    end

    it "gives a 2px width for border-2" do
      utility("border-2").should eq({"border-width" => "2px"})
    end

    # No upper bound: the width is kept as text and never parsed.
    context "at the boundary: border-0, and a width past Int32::MAX with no upper bound" do
      it "gives a width for border-0" do
        utility("border-0").should eq({"border-width" => "0px"})
      end

      it "takes a width past Int32::MAX as text, since it is never parsed" do
        utility("border-99999999999").should eq({"border-width" => "99999999999px"})
      end
    end

    context "just past the boundary: a signed, an empty, and a newline-terminated border-N" do
      it "returns nil for a signed width, which is looked up as a color" do
        utility("border--1").should be_nil
      end

      it "returns nil for an empty width and a width followed by a newline" do
        utility("border-").should be_nil
        utility("border-2\n").should be_nil
        utility("border-red-500\n").should be_nil
      end
    end

    it "maps scale-150 to a factor of 1.5" do
      utility("scale-150").should eq({"transform" => "scale(1.5)"})
    end

    # No business upper bound: the largest accepted N is the largest that still parses as a Float64.
    context "at the boundary: scale-0, and 1e308 written out" do
      it "accepts scale-0" do
        utility("scale-0").should eq({"transform" => "scale(0.0)"})
      end

      it "accepts the 309-digit 1e308, the last power of ten below Float64::MAX" do
        utility("scale-1#{"0" * 308}").should eq({"transform" => "scale(1.0e+306)"})
      end
    end

    context "just past the boundary: a signed, a fractional, an empty, a newline-bearing and a past-Float64::MAX scale-N" do
      it "returns nil for a signed, a fractional and an empty scale" do
        {"scale--1", "scale-1.5", "scale-"}.each { |class_name| utility(class_name).should be_nil }
      end

      it "returns nil for a scale with a newline after or before it (#206)" do
        {"scale-2\n", "\nscale-2"}.each { |class_name| utility(class_name).should be_nil }
      end

      it "returns nil for 2e308 written out, past Float64::MAX, instead of raising" do
        utility("scale-2#{"0" * 308}").should be_nil
      end
    end

    it "maps rotate-45" do
      utility("rotate-45").should eq({"transform" => "rotate(45deg)"})
    end

    # No lower or upper bound: the degrees are kept as text and never parsed.
    context "at the boundary: rotate-0 and whole degrees past Int32 on either side, with no lower or upper bound" do
      it "accepts rotate-0 and a signed whole rotation" do
        utility("rotate-0").should eq({"transform" => "rotate(0deg)"})
        utility("rotate--45").should eq({"transform" => "rotate(-45deg)"})
      end

      it "keeps degrees past Int32::MAX and Int32::MIN as text" do
        utility("rotate-99999999999").should eq({"transform" => "rotate(99999999999deg)"})
        utility("rotate--99999999999").should eq({"transform" => "rotate(-99999999999deg)"})
      end
    end

    context "just past the boundary: a fractional and an empty rotate-N" do
      it "returns nil for a fractional and an empty rotation" do
        utility("rotate-1.5").should be_nil
        utility("rotate-").should be_nil
      end
    end

    it "keeps the rotation for a hover modifier and rejects a newline on either side" do
      utility("hover:rotate-2").should eq({"transform" => "rotate(2deg)"})
      utility("\nhover:rotate-2").should be_nil
      utility("hover:rotate-2\n").should be_nil
    end
  end
end

describe Components::CSS::ComponentCSSRegistry do
  describe ".scoped" do
    it "returns the CSS unchanged without a scope" do
      Components::CSS::ComponentCSSRegistry.scoped(".a{}", nil).should eq(".a{}")
    end

    context "at the boundary: a one-character selector" do
      it "wraps the CSS for a one-character selector" do
        Components::CSS::ComponentCSSRegistry.scoped("p{}", "a").should eq("@scope (a) {\np{}\n}")
      end
    end

    context "just past the boundary: an empty, a blank and a brace-bearing scope" do
      it "refuses an empty, a blank and a brace-bearing scope" do
        {"", " ", ".a{", ".a}"}.each do |scope_root|
          expect_raises(ArgumentError, /\Acomponent_css scope must be a CSS selector, got #{Regex.escape(scope_root.inspect)}/) do
            Components::CSS::ComponentCSSRegistry.scoped("p{}", scope_root)
          end
        end
      end
    end
  end
end
