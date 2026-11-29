require "../../spec_helper"
require "../../../../src/components/css/config/css_config"
require "../../../../src/components/css/engine/css_rule"
require "../../../../src/components/css/engine/css_parser"
require "../../../../src/components/css/engine/css_generator"
require "../../../../src/components/css/class_registry"
require "../../../../src/components/css/component_css_registry"
require "../../../../src/components"

# The layout utility classes of BUILD_PLAN wave C2 (survey rows 07, 13, 20,
# 35, 38, 44, 46, 52, 67), and `component_css scope:` (row 38).

private def declarations_for(class_name : String) : Hash(String, String)
  result = Components::CSS::Engine::Parser.parse_utility(class_name, Components::CSS::Config.new)
  fail "#{class_name} is not a utility" unless result
  result
end

private def generated_css_for(class_name : String) : String
  Components::CSS::ClassRegistry.instance.register_class(class_name)
  Components::CSS::Engine::Generator.new(Components::CSS::Config.new).generate
end

module LayoutUtilitiesSpec
  class ScopedCard < Components::StatelessComponent
    component_css <<-CSS, scope: ".layout-spec-card"
      .button { color: red; }
      CSS

    def render_content : String
      ""
    end
  end

  class UnscopedCard < Components::StatelessComponent
    component_css <<-CSS
      .layout-spec-plain { color: blue; }
      CSS

    def render_content : String
      ""
    end
  end
end

describe "Layout utility classes (BUILD_PLAN C2)" do
  before_each do
    Components::CSS::ClassRegistry.instance.clear
  end

  describe "centering (row 67)" do
    it "sets place-items, place-content and place-self" do
      declarations_for("place-items-center").should eq({"place-items" => "center"})
      declarations_for("place-content-between").should eq({"place-content" => "space-between"})
      declarations_for("place-content-center").should eq({"place-content" => "center"})
      declarations_for("place-self-end").should eq({"place-self" => "end"})
    end

    it "centers anything with two classes, grid and place-items-center" do
      css = generated_css_for("place-items-center")
      css.should contain(".place-items-center")
      css.should contain("place-items: center")
      declarations_for("grid").should eq({"display" => "grid"})
    end
  end

  describe "line clamp (row 35)" do
    it "clamps to N lines with the prefixed box every current browser supports" do
      declarations_for("line-clamp-3").should eq({
        "overflow"           => "hidden",
        "display"            => "-webkit-box",
        "-webkit-box-orient" => "vertical",
        "-webkit-line-clamp" => "3",
      })
    end

    it "is not a utility for line-clamp-0" do
      Components::CSS::Engine::Parser.parse_utility("line-clamp-0", Components::CSS::Config.new).should be_nil
    end

    it "removes the clamp with line-clamp-none" do
      declarations_for("line-clamp-none")["-webkit-line-clamp"].should eq("unset")
    end
  end

  describe "aspect ratio (row 13)" do
    it "reserves square, video and arbitrary ratios" do
      declarations_for("aspect-square").should eq({"aspect-ratio" => "1 / 1"})
      declarations_for("aspect-video").should eq({"aspect-ratio" => "16 / 9"})
      declarations_for("aspect-[4/3]").should eq({"aspect-ratio" => "4 / 3"})
      declarations_for("aspect-[1.85/1]").should eq({"aspect-ratio" => "1.85 / 1"})
      declarations_for("aspect-auto").should eq({"aspect-ratio" => "auto"})
    end

    it "escapes the arbitrary ratio's selector" do
      css = generated_css_for("aspect-[4/3]")
      css.should contain("aspect-ratio: 4 / 3")
      css.should contain(%q(.aspect-\[4\/3\]))
    end

    it "is not a utility for a malformed ratio" do
      Components::CSS::Engine::Parser.parse_utility("aspect-[wide]", Components::CSS::Config.new).should be_nil
    end
  end

  describe "scrollbar gutter (row 20)" do
    it "reserves the scrollbar's width on one or both edges" do
      declarations_for("scrollbar-gutter-stable").should eq({"scrollbar-gutter" => "stable"})
      declarations_for("scrollbar-gutter-both").should eq({"scrollbar-gutter" => "stable both-edges"})
      declarations_for("scrollbar-gutter-auto").should eq({"scrollbar-gutter" => "auto"})
    end
  end

  describe "pointer events (row 46)" do
    it "lets clicks through a decorative overlay" do
      declarations_for("pointer-events-none").should eq({"pointer-events" => "none"})
      declarations_for("pointer-events-auto").should eq({"pointer-events" => "auto"})
    end
  end

  describe "user select (row 07)" do
    it "writes the -webkit- prefix Safari needs beside user-select" do
      declarations_for("select-none").should eq({"-webkit-user-select" => "none", "user-select" => "none"})
      declarations_for("select-text").should eq({"-webkit-user-select" => "text", "user-select" => "text"})
    end
  end

  describe "whitespace (row 44)" do
    it "sets white-space and white-space-collapse" do
      declarations_for("whitespace-pre-wrap").should eq({"white-space" => "pre-wrap"})
      declarations_for("whitespace-collapse-preserve-breaks").should eq({"white-space-collapse" => "preserve-breaks"})
      declarations_for("whitespace-collapse-preserve").should eq({"white-space-collapse" => "preserve"})
    end
  end

  describe "list counter styles (row 52)" do
    it "numbers a list with the Chinese formal numerals" do
      declarations_for("list-simp-chinese-formal").should eq({"list-style-type" => "simp-chinese-formal"})
      declarations_for("list-trad-chinese-formal").should eq({"list-style-type" => "trad-chinese-formal"})
      declarations_for("list-decimal").should eq({"list-style-type" => "decimal"})
    end
  end
end

describe "component_css scope: (row 38)" do
  it "wraps a scoped component's rules in @scope with its root selector" do
    css = LayoutUtilitiesSpec::ScopedCard.component_css_string
    css.should start_with("@scope (.layout-spec-card) {\n")
    css.should contain(".button { color: red; }")
    css.should end_with("\n}")
  end

  it "leaves a component without scope: unchanged" do
    LayoutUtilitiesSpec::UnscopedCard.component_css_string.should_not contain("@scope")
  end

  it "rejects a scope that is not a selector" do
    expect_raises(ArgumentError, /must be a CSS selector/) do
      Components::CSS::ComponentCSSRegistry.scoped(".a {}", "  ")
    end
    expect_raises(ArgumentError, /must be a CSS selector/) do
      Components::CSS::ComponentCSSRegistry.scoped(".a {}", ".x } body {")
    end
  end
end
