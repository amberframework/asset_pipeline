require "spec"
require "../../../src/ui"

# `UI::View#fill_horizontal`, `UI::HStack#fill_equally`, `#natural_widths` and
# `UI::ScrollView#fill_vertical`: the inputs, and what the web renderer emits.
# The AppKit side is in spec/native_macos/layout_fill_spec.cr.
describe "layout fill inputs" do
  it "start off" do
    UI::Label.new("Inbox").fill_horizontal.should be_false
    UI::HStack.new.fill_equally.should be_false
    UI::HStack.new.natural_widths?.should be_false
    UI::ScrollView.new.fill_vertical.should be_false
  end

  it "turn on with grow!" do
    label = UI::Label.new("Inbox")
    label.grow!.should be(label)
    label.fill_horizontal.should be_true
  end

  it "count as changed inputs" do
    UI::Label.new("Inbox").native_inputs_match?(UI::Label.new("Inbox").grow!).should be_false

    equal_row = UI::HStack.new
    equal_row.fill_equally = true
    UI::HStack.new.native_inputs_match?(equal_row).should be_false

    natural_row = UI::HStack.new
    natural_row.natural_widths = true
    UI::HStack.new.native_inputs_match?(natural_row).should be_false

    tall_scroll = UI::ScrollView.new
    tall_scroll.fill_vertical = true
    UI::ScrollView.new.native_inputs_match?(tall_scroll).should be_false
  end
end

describe UI::Web::Renderer, "layout fill" do
  it "grows a filling child along a row" do
    row = UI::HStack.new
    row << UI::Label.new("Search").grow!
    row << UI::Button.new("Go") { }
    html = UI::Web::Renderer.new.render(row)
    html.should contain("flex: 1 1 0%")
    html.should_not contain("align-self: stretch")
  end

  it "stretches a filling child across a column" do
    column = UI::VStack.new
    column << UI::Label.new("Footer").grow!
    html = UI::Web::Renderer.new.render(column)
    html.should contain("align-self: stretch")
  end

  it "emits neither for a view that does not fill" do
    column = UI::VStack.new
    column << UI::Label.new("Footer")
    html = UI::Web::Renderer.new.render(column)
    html.should_not contain("align-self: stretch")
  end
end
