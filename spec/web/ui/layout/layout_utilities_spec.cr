require "../../spec_helper"
require "../../../../src/ui"

# The layout utilities of BUILD_PLAN wave C2 on `UI::View` and the web
# renderer: aspect ratio (row 13), hit testing (46), whitespace (44), image
# load priority (28), counter styles (52), the scrollbar gutter (20) and the
# control base rules (07, 20). The native half is in
# spec/native_macos/layout_utilities_spec.cr and the Swift package's
# LayoutUtilitiesTests.

private def render(view : UI::View) : String
  UI::Web::Renderer.new.render(view)
end

describe UI::AspectRatio do
  describe "#to_css" do
    it "writes whole terms without a decimal point" do
      UI::AspectRatio.new(16, 9).to_css.should eq("16 / 9")
      UI::AspectRatio::SQUARE.to_css.should eq("1 / 1")
      UI::AspectRatio.new(1.85, 1).to_css.should eq("1.85 / 1")
    end
  end

  describe "#ratio" do
    it "is width divided by height" do
      UI::AspectRatio::VIDEO.ratio.should be_close(1.7778, 0.0001)
    end
  end

  describe ".new" do
    it "rejects a zero, negative or infinite term" do
      expect_raises(ArgumentError, /finite and greater than 0/) { UI::AspectRatio.new(0, 9) }
      expect_raises(ArgumentError, /finite and greater than 0/) { UI::AspectRatio.new(16, -1) }
      expect_raises(ArgumentError, /finite and greater than 0/) { UI::AspectRatio.new(Float64::INFINITY, 1) }
    end
  end
end

describe UI::Whitespace do
  describe "#apply" do
    text = "  Name:    Ada\r\n\tRole:  Admin  \n"

    it "collapses every run to one space and trims" do
      UI::Whitespace::Collapse.apply(text).should eq("Name: Ada Role: Admin")
    end

    it "keeps everything for preserve, with Windows breaks as one break" do
      UI::Whitespace::Preserve.apply(text).should eq("  Name:    Ada\n\tRole:  Admin  \n")
    end

    it "keeps line breaks and collapses spaces for preserve-breaks" do
      UI::Whitespace::PreserveBreaks.apply(text).should eq("Name: Ada\nRole: Admin\n")
    end

    it "keeps spaces and turns breaks into spaces for preserve-spaces" do
      UI::Whitespace::PreserveSpaces.apply(text).should eq("  Name:    Ada \tRole:  Admin   ")
    end

    it "collapses only spaces, tabs and line breaks, as CSS does" do
      UI::Whitespace::Collapse.apply("10\u00A0kg  x").should eq("10\u00A0kg x")
      UI::Whitespace::Collapse.apply("a \u3000b").should eq("a \u3000b")
      UI::Whitespace::Collapse.apply("a\fb").should eq("a\fb")
      UI::Whitespace::Collapse.apply("\u00A0a ").should eq("\u00A0a")
    end

    it "treats a lone carriage return as a space in every mode" do
      UI::Whitespace::Preserve.apply("a\rb").should eq("a b")
      UI::Whitespace::PreserveSpaces.apply("a\rb").should eq("a b")
      UI::Whitespace::Collapse.apply("a \r b").should eq("a b")
    end
  end

  describe "#css_value" do
    it "is the white-space-collapse keyword" do
      UI::Whitespace::PreserveBreaks.css_value.should eq("preserve-breaks")
      UI::Whitespace::Collapse.css_value.should eq("collapse")
    end
  end
end

describe UI::CounterStyle do
  describe "#representation" do
    it "writes the simplified formal numerals (CSS Counter Styles 7.1.3)" do
      style = UI::CounterStyle::SimpChineseFormal
      {
        0 => "零", 1 => "壹", 3 => "叁", 10 => "壹拾", 11 => "壹拾壹", 20 => "贰拾",
        101 => "壹佰零壹", 110 => "壹佰壹拾", 1001 => "壹仟零壹", 1010 => "壹仟零壹拾",
        9999 => "玖仟玖佰玖拾玖", -12 => "负壹拾贰",
      }.each { |value, expected| style.representation(value).should eq(expected) }
    end

    it "writes the traditional formal numerals" do
      UI::CounterStyle::TradChineseFormal.representation(12).should eq("壹拾貳")
      UI::CounterStyle::TradChineseFormal.representation(-3).should eq("負參")
    end

    it "drops the leading one from 10 to 19 in the informal styles only" do
      UI::CounterStyle::SimpChineseInformal.representation(12).should eq("十二")
      UI::CounterStyle::SimpChineseInformal.representation(20).should eq("二十")
      UI::CounterStyle::SimpChineseInformal.representation(112).should eq("一百一十二")
      UI::CounterStyle::TradChineseInformal.representation(10).should eq("十")
    end

    it "falls back to cjk-decimal outside -9999 to 9999" do
      UI::CounterStyle::SimpChineseFormal.representation(10_000).should eq("一〇〇〇〇")
      UI::CounterStyle::CjkDecimal.representation(2026).should eq("二〇二六")
    end

    it "formats the minimum integer without overflowing" do
      UI::CounterStyle::CjkDecimal.representation(Int32::MIN).should eq("-二一四七四八三六四八")
      UI::CounterStyle::SimpChineseFormal.representation(Int64::MIN).should start_with("-九二二")
    end
  end

  describe "#marker" do
    it "adds each style's suffix" do
      UI::CounterStyle::SimpChineseFormal.marker(4).should eq("肆、")
      UI::CounterStyle::Decimal.marker(4).should eq("4. ")
    end
  end

  describe "#css_value" do
    it "is the list-style-type keyword" do
      UI::CounterStyle::SimpChineseFormal.css_value.should eq("simp-chinese-formal")
      UI::CounterStyle::CjkDecimal.css_value.should eq("cjk-decimal")
    end
  end
end

describe UI::LoadPriority do
  it "maps each priority to fetchpriority, loading and URLSessionTask.priority" do
    UI::LoadPriority::High.fetch_priority_attribute.should eq("high")
    UI::LoadPriority::High.loading_attribute.should eq("eager")
    UI::LoadPriority::Low.fetch_priority_attribute.should eq("low")
    UI::LoadPriority::Low.loading_attribute.should eq("lazy")
    UI::LoadPriority::Automatic.fetch_priority_attribute.should be_nil
    UI::LoadPriority::High.url_session_priority.should eq(0.75_f32)
    UI::LoadPriority::Low.url_session_priority.should eq(0.25_f32)
  end
end

describe "UI::View layout utilities" do
  describe "#aspect_ratio" do
    it "is nil by default and chainable" do
      image = UI::Image.new("/a.jpg")
      image.aspect_ratio.should be_nil
      image.aspect_ratio(16, 9).should be(image)
      image.aspect_ratio.should eq(UI::AspectRatio::VIDEO)
    end
  end

  describe "#pass_hits_through" do
    it "turns hit testing to pass-through and returns self" do
      label = UI::Label.new("Special offer")
      label.hit_testing.interactive?.should be_true
      label.pass_hits_through.should be(label)
      label.hit_testing.pass_through?.should be_true
    end
  end

  describe "#fills_overlay?" do
    it "is true for containers and content views with no natural size" do
      [UI::VStack.new, UI::HStack.new, UI::ZStack.new, UI::Spacer.new, UI::MapView.new,
       UI::WebViewComponent.new, UI::Card.new].each { |view| fail "#{view.class} does not fill" unless view.fills_overlay? }
    end

    it "is false for every control, image and sized shape" do
      [UI::Label.new("Hi"), UI::Button.new("Go"), UI::Image.new("photo"), UI::AsyncImage.new,
       UI::Toggle.new("On"), UI::TextField.new, UI::Slider.new, UI::Rectangle.new].each do |view|
        fail "#{view.class} fills" if view.fills_overlay?
      end
      list_of_leaf_files = %w[label button icon_button link_button menu_button toggle_button image async_image
        toggle checkbox radio_group stepper segmented_control picker date_picker time_picker color_picker
        slider text_field secure_field search_field progress_view activity_indicator rectangle
        rounded_rectangle circle capsule canvas path_view divider gauge activity_ring activity_rings
        rating_indicator page_control combo_box]
      list_of_leaf_files.each do |name|
        source = File.read(File.join(__DIR__, "../../../../src/ui/views/#{name}.cr"))
        fail "#{name}.cr does not keep its natural size" unless source.includes?("def fills_overlay? : Bool\n      false\n")
      end
    end
  end

  describe "#has_native_layout_utilities?" do
    it "is true only for an aspect ratio or pass-through" do
      UI::Label.new("Plain").has_native_layout_utilities?.should be_false
      UI::Label.new("Ratio").aspect_ratio(1, 1).has_native_layout_utilities?.should be_true
      UI::Label.new("Ribbon").pass_hits_through.has_native_layout_utilities?.should be_true
    end
  end

  it "remounts a view whose layout utilities change" do
    UI::Label.new("A").aspect_ratio(1, 1).native_inputs_match?(UI::Label.new("A").aspect_ratio(1, 1)).should be_true
    UI::Label.new("A").aspect_ratio(1, 1).native_inputs_match?(UI::Label.new("A").aspect_ratio(4, 3)).should be_false
    UI::Label.new("A").native_inputs_match?(UI::Label.new("A").pass_hits_through).should be_false
  end

  it "reaches the fallback view of every view that renders through one" do
    list_of_fallback_views = [
      UI::Gauge.new(value: 40.0),
      UI::ActivityRing.new(value: 40.0),
      UI::ActivityRings.new(move: 0.5, exercise: 0.3, stand: 0.8),
      UI::Panel.new("Inspector", UI::Label.new("Body")),
      UI::OutlineView.new,
      UI::ColumnView.new,
      UI::TokenField.new(placeholder: "Add a tag"),
      UI::ImageWell.new(label: "Avatar"),
    ] of UI::View
    list_of_fallback_views.each do |view|
      view.aspect_ratio(4, 3).pass_hits_through
      html = render(view)
      fail "#{view.class} lost its aspect ratio" unless html.includes?("aspect-ratio: 4 / 3")
      fail "#{view.class} lost pass-through" unless html.includes?("pointer-events: none")
    end
  end
end

describe "UI::Web::Renderer layout utilities" do
  it "writes aspect-ratio on any view" do
    render(UI::VStack.new.aspect_ratio(16, 9)).should contain("aspect-ratio: 16 / 9")
    render(UI::VStack.new).should_not contain("aspect-ratio")
  end

  it "writes pointer-events: none for a pass-through view only" do
    render(UI::Label.new("Ribbon").pass_hits_through).should contain("pointer-events: none")
    render(UI::Label.new("Plain")).should_not contain("pointer-events")
  end

  it "lets a decorative ZStack overlay pass clicks to the button beneath" do
    stack = UI::ZStack.new
    stack << UI::Button.new("Buy")
    stack << UI::Label.new("Special offer").pass_hits_through
    html = render(stack)
    html.should match(/<span[^>]*pointer-events: none[^>]*>Special offer/)
    html.should_not match(/<button[^>]*pointer-events: none/)
  end

  describe "Label whitespace" do
    it "draws the transformed text with the matching white-space-collapse" do
      label = UI::Label.new("Name:    Ada\nRole:   Admin")
      label.whitespace = UI::Whitespace::PreserveBreaks
      html = render(label)
      html.should contain("Name: Ada\nRole: Admin")
      html.should contain("white-space: pre-wrap; white-space-collapse: preserve-breaks")
    end

    it "uses white-space: normal for collapse" do
      label = UI::Label.new("a   b")
      label.whitespace = UI::Whitespace::Collapse
      html = render(label)
      html.should contain(">a b<")
      html.should contain("white-space: normal; white-space-collapse: collapse")
    end

    it "leaves a label with no rule as before" do
      html = render(UI::Label.new("a   b"))
      html.should contain(">a   b<")
      html.should_not contain("white-space")
    end
  end

  describe "Image load priority" do
    it "marks the hero image fetchpriority=high and eager" do
      hero = UI::Image.new("/hero.jpg")
      hero.load_priority = UI::LoadPriority::High
      html = render(hero)
      html.should contain(%(fetchpriority="high"))
      html.should contain(%(loading="eager"))
    end

    it "writes nothing for the automatic default" do
      html = render(UI::Image.new("/thumb.jpg"))
      html.should_not contain("fetchpriority")
      html.should_not contain("loading=")
    end

    it "keeps an async image's lazy load by default and replaces it when set" do
      render(UI::AsyncImage.new("https://example.com/a.jpg")).should contain(%(loading="lazy"))
      hero = UI::AsyncImage.new("https://example.com/hero.jpg")
      hero.load_priority = UI::LoadPriority::High
      html = render(hero)
      html.should contain(%(fetchpriority="high"))
      html.should contain(%(loading="eager"))
      html.should_not contain(%(loading="lazy"))
    end

    it "fills an async image's reserved ratio" do
      html = render(UI::AsyncImage.new("https://example.com/a.jpg").aspect_ratio(16, 9))
      html.should contain("aspect-ratio: 16 / 9")
      html.should contain("width: 100%; height: 100%")
    end
  end

  describe "ScrollView scrollbar gutter" do
    it "reserves the gutter on a vertical scroller" do
      render(UI::ScrollView.new(UI::Label.new("Body"))).should contain("scrollbar-gutter: stable")
    end

    it "does not reserve one on a horizontal scroller" do
      scroll = UI::ScrollView.new(UI::Label.new("Body"))
      scroll.scroll_vertical = false
      scroll.scroll_horizontal = true
      render(scroll).should_not contain("scrollbar-gutter")
    end
  end

  describe "#inject_theme_css" do
    css = UI::Web::Renderer.new.inject_theme_css

    it "makes control labels and drag handles unselectable, and keeps inputs selectable" do
      css.should contain(%(button, [role="button"], [role="switch"], [role="tab"], [role="menuitem"], [role="option"], summary, label, [data-ap-drag-handle] { -webkit-user-select: none; user-select: none; }))
      css.should contain("input, textarea, [contenteditable] { -webkit-user-select: text; user-select: text; }")
    end

    it "reserves the page scrollbar's width" do
      css.should contain("html { scrollbar-gutter: stable; }")
    end

    it "states the layer order before its base layer, so base stays above reset" do
      order = css.index("@layer reset, tokens, base, components, utilities;").not_nil!
      order.should be < css.index("@layer base {").not_nil!
    end

    it "puts the base rules in @layer base, so utilities and components override them" do
      base_layer = css[/@layer base \{\n  html \{.*?\n\}/m]?
      base_layer.should_not be_nil
      base_layer.not_nil!.should contain("html { scrollbar-gutter: stable; }")
      base_layer.not_nil!.should contain("user-select: none")
      css.scan(/scrollbar-gutter: stable/).size.should eq(1)
    end
  end

  describe "ZStack children" do
    it "stretches a container child to fill the cell and leaves a label at its natural size" do
      stack = UI::ZStack.new
      stack << UI::VStack.new
      stack << UI::Label.new("Centered")
      html = UI::Web::Renderer.new.render(stack)
      html.scan(/place-self: stretch/).size.should eq(1)
      html.should match(/<div[^>]*grid-area: 1 \/ 1; place-self: stretch/)
    end

    it "adds nothing to the children of a Fill stack, which already stretches them" do
      stack = UI::ZStack.new(UI::Alignment::Fill)
      stack << UI::VStack.new
      UI::Web::Renderer.new.render(stack).should_not contain("place-self")
    end
  end
end

describe "Layout/ Swift folder" do
  it "holds no per-frame callback, so the layout utilities add no work per frame" do
    directory = File.expand_path("../../../../swift/AssetPipelineSwiftKit/Sources/AssetPipelineSwiftKit/Layout", __DIR__)
    check = UI::Effect::StructuralCheck.new(directory)
    Dir.glob(File.join(directory, "*.swift")).should_not be_empty
    check.list_of_findings.map(&.to_s).should eq([] of String)
  end
end

describe UI::AspectRatio do
  describe ".new" do
    it "keeps a 16:9 ratio" do
      ratio = UI::AspectRatio.new(16.0, 9.0)
      {ratio.width, ratio.height}.should eq({16.0, 9.0})
    end

    context "at the boundary: the smallest positive float and Float64::MAX as either term" do
      it "accepts each edge" do
        UI::AspectRatio.new(0.0.next_float, 1.0).width.should eq(0.0.next_float)
        UI::AspectRatio.new(1.0, 0.0.next_float).height.should eq(0.0.next_float)
        UI::AspectRatio.new(Float64::MAX, 1.0).width.should eq(Float64::MAX)
        UI::AspectRatio.new(1.0, Float64::MAX).height.should eq(Float64::MAX)
      end
    end

    context "just past the boundary: 0, infinity and NaN" do
      it "refuses each with ArgumentError" do
        [{0.0, 1.0}, {1.0, 0.0}, {1.0, Float64::INFINITY}, {Float64::NAN, 1.0}].each do |(width, height)|
          expect_raises(ArgumentError, /terms must be finite and greater than 0/) { UI::AspectRatio.new(width, height) }
        end
      end
    end
  end
end

describe UI::CounterStyle do
  describe "#representation" do
    it "writes a Chinese numeral" do
      UI::CounterStyle::SimpChineseInformal.representation(3).should eq("三")
    end

    context "at the boundary: -9999 and 9999" do
      it "writes Chinese numerals at both ends" do
        style = UI::CounterStyle::SimpChineseInformal
        style.representation(9_999).should eq("九千九百九十九")
        style.representation(-9_999).should eq("负九千九百九十九")
      end
    end

    context "just past the boundary: -10000 and 10000" do
      it "falls back to cjk-decimal digits" do
        style = UI::CounterStyle::SimpChineseInformal
        style.representation(10_000).should_not contain("万")
        style.representation(10_000).should eq("一〇〇〇〇")
        style.representation(-10_000).should eq("-一〇〇〇〇")
      end
    end
  end
end
