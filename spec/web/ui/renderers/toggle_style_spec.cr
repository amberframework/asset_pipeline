require "spec"
require "../../../../src/ui"
require "../../../../src/ui/renderers/web_renderer"

private def render_toggle(style : UI::ToggleStyle) : String
  toggle = UI::Toggle.new("Wi-Fi")
  toggle.style = style
  renderer = UI::Web::Renderer.new
  toggle.accept(renderer)
  renderer.output
end

describe "UI::Web::Renderer toggle styles" do
  it "draws the switch track for the default Switch style" do
    render_toggle(UI::ToggleStyle::Switch).should contain("appearance: none; width: 42px; height: 24px")
  end

  it "draws System as the same switch: the platform switch on the web" do
    render_toggle(UI::ToggleStyle::System).should eq(render_toggle(UI::ToggleStyle::Switch))
  end

  it "leaves Checkbox as the browser's checkbox" do
    render_toggle(UI::ToggleStyle::Checkbox).should_not contain("appearance: none")
  end
end
