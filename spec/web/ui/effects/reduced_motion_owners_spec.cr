require "../../spec_helper"
require "../../../../src/ui"
require "../../../../src/components/css/config/css_config"
require "../../../../src/components/css/engine/css_rule"
require "../../../../src/components/css/engine/css_parser"
require "../../../../src/components/css/engine/css_generator"

# Elements whose own stylesheet gives them a 100 ms Reduce Motion
# cross-fade must be owners of a reduced-motion form in the base layer's
# kill switch (css_generator.cr), or its 0.01 ms rule cuts the fade. Each
# element here is matched against the owner list the generator writes.
module ReducedMotionOwnersSpecSupport
  # The owner selectors from the base layer's Reduce Motion block.
  def self.list_of_owner_selectors : Array(String)
    output = Components::CSS::Engine::Generator.new(Components::CSS::Config.new).generate
    opening = output.index!("@media (prefers-reduced-motion: reduce)")
    start = output.index!(":is(", opening) + ":is(".size
    finish = output.index!("),", start)
    output[start...finish].split(", ")
  end

  # The attributes of the first start tag in *html* that *tag_pattern* finds.
  def self.attributes_of(html : String, tag_pattern : Regex) : Hash(String, String)
    tag = html[tag_pattern]? || raise "no tag matches #{tag_pattern.source}"
    tag.scan(/([\w-]+)="([^"]*)"/).to_h { |match| {match[1], match[2]} }
  end

  # Whether an element with *attributes* matches one of the owner selectors
  # that name the element itself (`[attr]` or `[attr~="value"]`).
  def self.owner?(attributes : Hash(String, String)) : Bool
    list_of_owner_selectors.any? do |selector|
      if match = selector.match(/\A\[([\w-]+)(?:~="([^"]+)")?\]\z/)
        value = attributes[match[1]]?
        word = match[2]?
        value && (word.nil? || value.split(' ').includes?(word))
      else
        false
      end
    end
  end

  def self.render(view : UI::View) : String
    UI::Web::Renderer.new.render(view)
  end
end

describe "owners of a reduced-motion form in the base layer" do
  it "finds the element-level owner selectors in the generated CSS" do
    ReducedMotionOwnersSpecSupport.list_of_owner_selectors.should contain("[data-ap-icon-draw]")
    ReducedMotionOwnersSpecSupport.list_of_owner_selectors.should contain("[data-ap-effect]")
  end

  it "makes C3's drawn check mark an owner, so its 100 ms cross-fade runs" do
    html = ReducedMotionOwnersSpecSupport.render(UI::Checkbox.new("Email me updates", true))
    attributes = ReducedMotionOwnersSpecSupport.attributes_of(html, /<path [^>]*>/)
    attributes["d"].should eq("M6 12.5l4 4L18 8")
    ReducedMotionOwnersSpecSupport.owner?(attributes).should be_true
  end

  it "makes C6a's tooltip bubble an owner, so its 100 ms cross-fade runs" do
    tip = UI::Tooltip.new("Rated 4.9")
    tip.content = UI::Button.new("4.9")
    html = ReducedMotionOwnersSpecSupport.render(tip)
    attributes = ReducedMotionOwnersSpecSupport.attributes_of(html, /<span [^>]*class="ap-tooltip"[^>]*>/)
    attributes["role"].should eq("tooltip")
    ReducedMotionOwnersSpecSupport.owner?(attributes).should be_true
  end

  it "makes C6a's sheet an owner, so its 100 ms cross-fade runs" do
    sheet = UI::Sheet.new(UI::Label.new("Sign in"))
    sheet.is_presented = true
    html = ReducedMotionOwnersSpecSupport.render(sheet)
    attributes = ReducedMotionOwnersSpecSupport.attributes_of(html, /<div [^>]*class="ap-sheet"[^>]*>/)
    ReducedMotionOwnersSpecSupport.owner?(attributes).should be_true
  end
end
