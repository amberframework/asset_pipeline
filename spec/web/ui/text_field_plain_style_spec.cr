require "spec"
require "../../../src/ui"

# `UI::TextFieldStyle::Plain` and `UI::TextField#placeholder_color`: the
# inputs and what the web renderer emits. The AppKit side is in
# spec/native_macos/text_field_plain_style_spec.cr.
describe UI::TextField, "plain style and placeholder color" do
  it "keeps the platform's field and placeholder by default" do
    field = UI::TextField.new("Name")
    field.style.should eq(UI::TextFieldStyle::Automatic)
    field.placeholder_color.should be_nil
  end

  it "counts the style and the placeholder color as view inputs" do
    first = UI::TextField.new("Name")
    second = UI::TextField.new("Name")
    first.native_inputs_match?(second).should be_true
    second.style = UI::TextFieldStyle::Plain
    first.native_inputs_match?(second).should be_false
    first.style = UI::TextFieldStyle::Plain
    second.placeholder_color = UI::Color.new(r: 0.5, g: 0.5, b: 0.5)
    first.native_inputs_match?(second).should be_false
  end
end

describe UI::Web::Renderer, "plain text field" do
  it "leaves an automatic field its own chrome" do
    html = UI::Web::Renderer.new.render(UI::TextField.new("Name"))
    html.should_not contain("background: transparent")
    html.should_not contain("data-ap-placeholder-color")
  end

  it "takes the chrome off a plain field" do
    field = UI::TextField.new("Name")
    field.style = UI::TextFieldStyle::Plain
    html = UI::Web::Renderer.new.render(field)
    html.should contain("border: none; background: transparent")
    html.should_not contain("outline: none")
  end

  it "hands the placeholder color to the stylesheet's placeholder rule" do
    field = UI::TextField.new("Name")
    field.placeholder_color = UI::Color.new(r: 0.5, g: 0.5, b: 0.5, a: 1.0)
    html = UI::Web::Renderer.new.render(field)
    html.should contain("data-ap-placeholder-color")
    html.should contain("--ap-placeholder-color: rgba(128, 128, 128, 1.0)")
  end

  it "ships the placeholder rule the custom property feeds" do
    css = File.read(File.join(__DIR__, "../../../public/css/ap-effects.css"))
    css.should contain("[data-ap-placeholder-color]::placeholder")
    css.should contain("color: var(--ap-placeholder-color)")
  end
end
