require "spec"
require "../../../src/ui"

# A label's tracking, line height and trailing link: the inputs and their
# ranges, what the populator sends to native, and what the web renderer
# emits. The AppKit side is in spec/native_macos/label_text_craft_spec.cr.

# Records what the populator sends, by setter.
private class LabelTextCraftSender < UI::Native::Populator::Sender
  getter numbers = {} of Symbol => Float64
  getter strings = {} of Symbol => String
  getter colors = {} of Symbol => UI::Color

  def set_color(target : String, setter : Symbol, color : UI::Color?)
    colors[setter] = color if color
  end

  def set_number(target : String, setter : Symbol, value : Float64?)
    numbers[setter] = value if value
  end

  def set_bool(target : String, setter : Symbol, value : Bool?)
  end

  def set_string(target : String, setter : Symbol, value : String?)
    strings[setter] = value if value
  end
end

describe UI::Label do
  it "keeps the font's spacing and pitch and draws no link by default" do
    label = UI::Label.new("Saved")
    label.tracking.should eq(0.0)
    label.line_height.should be_nil
    label.has_a_trailing_link?.should be_false
  end

  it "takes any finite tracking, negative and zero included, and refuses one that is not" do
    label = UI::Label.new("Saved")
    label.tracking = -0.5
    label.tracking.should eq(-0.5)
    label.tracking = 0.0
    label.tracking.should eq(0.0)
    expect_raises(UI::TypographyError, "finite") { label.tracking = Float64::NAN }
    expect_raises(UI::TypographyError, "finite") { label.tracking = Float64::INFINITY }
    expect_raises(UI::TypographyError, "finite") { label.tracking = -Float64::INFINITY }
    label.tracking.should eq(0.0)
  end

  it "takes tracking out to the limit either way and refuses one step past it" do
    label = UI::Label.new("Saved")
    label.tracking = UI::Label::MAXIMUM_TRACKING_PT
    UI::Web::Renderer.new.render(label).should contain("letter-spacing: 1000px")
    label.tracking = -UI::Label::MAXIMUM_TRACKING_PT
    UI::Web::Renderer.new.render(label).should contain("letter-spacing: -1000px")
    expect_raises(UI::TypographyError, "from -1000.0 to 1000.0") { label.tracking = 1_000.5 }
    expect_raises(UI::TypographyError, "from -1000.0 to 1000.0") { label.tracking = -1_000.5 }
    expect_raises(UI::TypographyError) { label.tracking = 3.0e9 }
    label.tracking.should eq(-1_000.0)
  end

  it "takes a line height up to the limit and refuses one step past it" do
    label = UI::Label.new("Saved")
    label.line_height = UI::Label::MAXIMUM_LINE_HEIGHT_PT
    UI::Web::Renderer.new.render(label).should contain("line-height: 10000px")
    expect_raises(UI::TypographyError, "at most 10000.0") { label.line_height = 10_000.5 }
    expect_raises(UI::TypographyError) { label.line_height = 3.0e9 }
    label.line_height.should eq(10_000.0)
  end

  it "takes a line height just above zero and nil, and refuses zero, below and not finite" do
    label = UI::Label.new("Saved")
    label.line_height = 0.01
    label.line_height.should eq(0.01)
    label.line_height = nil
    label.line_height.should be_nil
    expect_raises(UI::TypographyError, "above zero") { label.line_height = 0.0 }
    expect_raises(UI::TypographyError, "above zero") { label.line_height = -1.0 }
    expect_raises(UI::TypographyError, "above zero") { label.line_height = Float64::INFINITY }
    expect_raises(UI::TypographyError, "above zero") { label.line_height = Float64::NAN }
    label.line_height.should be_nil
  end

  it "sends tracking, line height and the link to native only when set" do
    plain = LabelTextCraftSender.new
    UI::Native::Populator.populate_label("l", UI::Label.new("Saved"), plain)
    plain.numbers.has_key?(:setTracking).should be_false
    plain.numbers.has_key?(:setLineHeight).should be_false
    plain.strings.has_key?(:setTrailingLinkText).should be_false

    label = UI::Label.new("Choose where results are saved.")
    label.tracking = 1.32
    label.line_height = 16.0
    label.trailing_link_text = "How saving works"
    label.trailing_link_url = "https://example.com/saving"
    label.trailing_link_color = UI::Color.new(r: 0.1, g: 0.2, b: 0.3)
    crafted = LabelTextCraftSender.new
    UI::Native::Populator.populate_label("l", label, crafted)
    crafted.numbers[:setTracking].should eq(1.32)
    crafted.numbers[:setLineHeight].should eq(16.0)
    crafted.strings[:setTrailingLinkText].should eq("How saving works")
    crafted.strings[:setTrailingLinkUrl].should eq("https://example.com/saving")
    crafted.colors[:setTrailingLinkColor].should eq(UI::Color.new(r: 0.1, g: 0.2, b: 0.3))
  end

  it "emits letter spacing and line height on the web" do
    label = UI::Label.new("STANDING BY")
    label.tracking = 1.5
    label.line_height = 16.0
    html = UI::Web::Renderer.new.render(label)
    html.should contain("letter-spacing: 1.5px")
    html.should contain("line-height: 16px")
    UI::Web::Renderer.new.render(UI::Label.new("Plain")).should_not contain("letter-spacing")
  end

  it "ends the paragraph in a link: an anchor with a URL, an underlined span without" do
    with_url = UI::Label.new("Choose where results are saved.")
    with_url.trailing_link_text = "How saving works"
    with_url.trailing_link_url = "https://example.com/saving"
    html = UI::Web::Renderer.new.render(with_url)
    html.should contain(%(<a href="https://example.com/saving" data-ap-trailing-link="true" style="color: inherit; text-decoration: underline">How saving works</a>))
    html.should contain("Choose where results are saved. <a")

    without_url = UI::Label.new("Choose where results are saved.")
    without_url.trailing_link_text = "How saving works"
    without_url.trailing_link_color = UI::Color.new(r: 1.0, g: 0.0, b: 0.0)
    span = UI::Web::Renderer.new.render(without_url)
    span.should contain(%(<span data-ap-trailing-link="true" style="color: rgba(255, 0, 0, 1.0); text-decoration: underline">How saving works</span>))
  end

  it "draws a link for one character of link text and none for empty text" do
    one = UI::Label.new("Read more.")
    one.trailing_link_text = "x"
    one.has_a_trailing_link?.should be_true
    UI::Web::Renderer.new.render(one).should contain(%(data-ap-trailing-link="true"))

    empty = UI::Label.new("Read more.")
    empty.trailing_link_text = ""
    empty.on_trailing_link_tap = -> { }
    empty.has_a_trailing_link?.should be_false
    UI::Web::Renderer.new.render(empty).should_not contain("data-ap-trailing-link")
    sender = LabelTextCraftSender.new
    UI::Native::Populator.populate_label("l", empty, sender)
    sender.strings.has_key?(:setTrailingLinkText).should be_false
  end

  it "treats an empty URL as no destination and passes any other string on as the href" do
    empty_url = UI::Label.new("Read more.")
    empty_url.trailing_link_text = "Docs"
    empty_url.trailing_link_url = ""
    empty_url.trailing_link_destination.should be_nil
    UI::Web::Renderer.new.render(empty_url).should contain("<span data-ap-trailing-link")
    sender = LabelTextCraftSender.new
    UI::Native::Populator.populate_label("l", empty_url, sender)
    sender.strings.has_key?(:setTrailingLinkUrl).should be_false

    odd_url = UI::Label.new("Read more.")
    odd_url.trailing_link_text = "Docs"
    odd_url.trailing_link_url = "not a url"
    UI::Web::Renderer.new.render(odd_url).should contain(%(<a href="not a url"))
  end

  it "starts with the link, no space, when the text is empty" do
    label = UI::Label.new("")
    label.trailing_link_text = "Docs"
    UI::Web::Renderer.new.render(label).should contain(%("><span data-ap-trailing-link))
  end
end
