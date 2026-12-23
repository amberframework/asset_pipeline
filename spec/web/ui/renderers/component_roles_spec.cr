require "../../spec_helper"
require "../../../../src/ui"

describe UI::View do
  it "keeps both role codes unsigned and allows vertical expansion to be cleared" do
    UI::Gap::Section.value.should be_a(UInt8)
    UI::View::Presentation::Detail.value.should be_a(UInt8)
    view = UI::Card.new
    view.expand_vertical?.should be_false
    view.expand_vertical = true
    view.expand_vertical?.should be_true
    view.expand_vertical = false
    view.expand_vertical?.should be_false
  end

  describe "#styled" do
    it "keeps the receiver and applies a type role" do
      label = UI::Label.new("Title")
      label.styled(:heading).should be(label)
      label.presentation.heading?.should be_true
    end
    context "at the boundary" do
      it "accepts the final presentation role" do
        UI::Card.new.styled(UI::View::Presentation.values.last).presentation.detail?.should be_true
      end
    end
    context "just past the boundary" do
      it "refuses an unknown role" do
        UI::View::Presentation.parse?("Details").should be_nil
      end
    end
  end
  describe "#gap" do
    it "uses the selected spacing token" do
      row = UI::HStack.new.gap(:regular)
      row.spacing_step.should eq(UI::Gap::Regular)
    end
    context "at the boundary" do
      it "accepts the largest spacing step" do
        UI::Grid.new.gap(:section).spacing_step.should eq(UI::Gap.values.last)
      end
    end
    context "just past the boundary" do
      it "does not invent a step when unset or unknown" do
        UI::Grid.new.spacing_step.should be_nil
        UI::Gap.from_value?(UI::Gap.values.size).should be_nil
      end
    end
  end
  describe "#identified" do
    it "retains an accessible name alongside the view identity" do
      item = UI::Card.new.identified("card", "Mochi")
      item.id.should eq("card")
      item.accessibility_label.should eq("Mochi")
    end
    context "at the boundary" do
      it "requires only the identifier" do
        UI::Label.new("Mochi").identified("a").id.should eq("a")
      end
    end
    context "just past the boundary" do
      it "does not supply an implicit identifier" do
        UI::Card.new.id.should be_nil
      end
    end
  end
end

describe UI::Card do
  describe "#identified" do
    it "invokes a card action once for a press" do
      presses = 0_u8
      card = UI::Card.new.identified("pet", "Pet") { presses += 1 }
      presses.should eq(0)
      card.on_tap.try(&.call)
      presses.should eq(1)
    end
    context "at the boundary" do
      it "accepts a card without a child" do
        UI::Card.new.identified("id", "Empty") { }.on_tap.should_not be_nil
      end
    end
    context "just past the boundary" do
      it "does not invent an action for an ordinary card" do
        UI::Card.new.identified("id").on_tap.should be_nil
      end
    end
  end
end

describe UI::Web::Renderer do
  describe "#inject_theme_css" do
    it "emits both paper and ember from the selected brand" do
      renderer = UI::Web::Renderer.new
      renderer.design_tokens = UI::DesignTokens::Tokens.default.with_brand(UI::DesignTokens::Amber.new)
      css = renderer.inject_theme_css
      css.should contain("--ap-ui-card:#fffdf9")
      css.should contain("--ap-ui-card:#231c18")
    end
    context "at the boundary" do
      it "emits only the supplied roles for a one-role palette" do
        renderer = UI::Web::Renderer.new
        renderer.design_tokens = UI::DesignTokens::Tokens.default.copy_with(component_palette: {"ink" => {"111111", "ffffff"}})
        renderer.inject_theme_css.should contain("--ap-ui-ink:#111111")
      end
    end
    context "just past the boundary" do
      it "does not change the document when component roles are absent" do
        UI::Web::Renderer.new.inject_theme_css.should_not contain("--ap-ui-card")
      end
    end
  end
end

describe UI::Motion do
  describe "#native_seconds" do
    it "exports the Amber button holds and spring without overriding the app's choices" do
      tokens = UI::DesignTokens::Tokens.default.with_brand(UI::DesignTokens::Amber.new)
      motion = UI::Motion.for(tokens)
      motion.native_seconds["busy"].should eq(motion.hold_busy_min.total_seconds)
      motion.native_seconds["busy"].should eq(0.55)
      motion.native_seconds["success"].should eq(0.8)
      motion.native_seconds["step"].should eq(0.045)
      motion.native_seconds["smooth"].should eq(0.28)
      motion.native_seconds["reduced"].should eq(0.15)
      changed = motion.scale.copy_with(hold_busy_min_ms: 701, hold_success_ms: 899, duration_slow_ms: 312)
      clock = UI::Motion.new(changed).native_seconds
      clock["busy"].should eq(0.701)
      clock["success"].should eq(0.899)
      clock["push"].should eq(0.312)
    end

    context "at the boundary" do
      it "exports zero and the last representable duration without truncating" do
        scale = UI::Motion.default.scale.copy_with(duration_sheet_ms: UInt16::MAX, duration_theme_ms: 0_u16)
        clock = UI::Motion.new(scale).native_seconds
        clock["sheet"].should eq(65.535)
        clock["theme"].should eq(0.0)
        UI::Motion.new(scale.copy_with(duration_theme_ms: UInt16::MAX)).native_seconds["theme"].should eq(65.535)
      end
    end

    context "just past the boundary" do
      it "rejects one more millisecond and omits unknown gestures" do
        expect_raises(OverflowError, "Arithmetic overflow") { UI::Motion.default.scale.copy_with(duration_theme_ms: -1.to_u16) }
        expect_raises(OverflowError, "Arithmetic overflow") { UI::Motion.default.scale.copy_with(duration_theme_ms: 65_536.to_u16) }
        expect_raises(OverflowError, "Arithmetic overflow") { UI::Motion.default.scale.copy_with(duration_sheet_ms: 65536.to_u16) }
        UI::Motion.default.native_seconds["missing"]?.should be_nil
      end
    end
  end
end

private def branded_renderer : UI::Web::Renderer
  renderer = UI::Web::Renderer.new
  renderer.design_tokens = UI::DesignTokens::Tokens.default.with_brand(UI::DesignTokens::Amber.new)
  renderer
end

describe UI::Web::Renderer do
  describe "#inject_theme_css" do
    it "normalizes exactly one leading hash in either color and skips default font stacks" do
      renderer = UI::Web::Renderer.new
      renderer.design_tokens = UI::DesignTokens::Tokens.default.copy_with(component_palette: {"a-Z9" => {"#fffdf9", "ABC123"}})
      css = renderer.inject_theme_css
      css.should contain(":root{--ap-ui-a-Z9:#fffdf9;}@media(prefers-color-scheme:dark){:root{--ap-ui-a-Z9:#ABC123;}}")
      css.should_not contain("@font-face")
    end

    context "at the boundary" do
      it "emits only single font tokens and draws the knob without a sample asset" do
        renderer = branded_renderer
        css = renderer.inject_theme_css
        css.should contain("url('Manrope-Variable.woff2')")
        css.should contain("url('Fraunces-Italic.woff2')")
        css.should_not contain("knob.svg")
        tokens = renderer.design_tokens
        ["", "A B", "A,B", "'A'", "../A"].each do |stack|
          renderer.design_tokens = tokens.copy_with(type: tokens.type.copy_with(family_sans: "A_2-B", family_display: stack))
          fonts = renderer.inject_theme_css
          fonts.should contain("url('A_2-B-Variable.woff2')")
          fonts.should_not contain("@font-face{font-family:Display")
        end
      end
    end

    context "just past the boundary" do
      it "rejects an empty or invalid role" do
        renderer = branded_renderer
        ["", "a_b", "ink;", "a\n"].each do |key|
          renderer.design_tokens = renderer.design_tokens.copy_with(component_palette: {key => {"123456", "abcdef"}})
          expect_raises(ArgumentError, "Invalid component palette key: #{key.inspect}") { renderer.inject_theme_css }
        end
      end

      it "rejects a missing, short, long, nonhex or double-prefixed color in either appearance" do
        renderer = branded_renderer
        ["", "abcde", "abcdef0", "##abcdef", "#abcdeg", "abcdef;"].each do |value|
          [{value, "abcdef"}, {"abcdef", value}].each do |pair|
            renderer.design_tokens = renderer.design_tokens.copy_with(component_palette: {"ink" => pair})
            expect_raises(ArgumentError, "Invalid component color for ink: #{value.inspect}") { renderer.inject_theme_css }
          end
        end
      end
    end
  end

  describe "#render" do
    it "associates a field with its alert and hides both together" do
      renderer = branded_renderer
      field = UI::TextField.new("Name")
      [nil, ""].each do |message|
        field.error_message = message
        renderer.render(field).should_not match(/data-ap-error|aria-invalid|aria-describedby|role="alert"/)
      end
      field.error_message = "<X>"
      html = renderer.render(field)
      html.should contain(%(data-ap-error=""))
      html.should contain(%(aria-invalid="true"))
      html.should contain(%(role="alert"))
      html.should contain("&lt;X&gt;</span>")
      id = html[/aria-describedby="([^"]+)"/, 1]? || fail("Missing description")
      html.should contain(%(id="#{id}"))
      html.should_not contain("display: none")
      field.hidden = true
      renderer.render(field).partition(">").first.should contain("display: none")
    end

    it "roots the sprite on nested routes and distinguishes destructive badges" do
      renderer = branded_renderer
      plain = renderer.render(UI::Button.new("Pets"))
      plain.should_not match(/data-ap-destructive|<span>|<use /)
      button = UI::Button.new("Delete", style: :prominent, role: :destructive, symbol: "trash")
      button.badge = "<1"
      html = renderer.render(button)
      html.should contain(%(href="/assets/ap-icons.svg#ap-icon-trash"))
      html.should contain(%(data-ap-style="Prominent"))
      html.should contain(%(data-ap-destructive=""))
      html.should contain("Delete<span>&lt;1</span>")
    end

    context "just past the boundary" do
      it "omits an empty legend and preserves the first and last tick labels" do
        renderer = branded_renderer
        slider = UI::Slider.new(1, 12, 1)
        renderer.render(slider).should_not contain("data-ap-legend")
        slider.tick_labels = ["<1", "12+"]
        renderer.render(slider).should contain(%(data-ap-legend=""><span>&lt;1</span><span>12+</span>))
      end
    end

    it "adds the warning and hint only when requested" do
      renderer = branded_renderer
      dialog = UI::ConfirmationDialog.new("Remove?")
      dialog.accessibility_hint = ""
      renderer.render(dialog).should_not match(/ap-icon-warning|data-ap-destructive|Remove\?<span>/)
      dialog.accessibility_hint = "<1"
      dialog.confirm_style = :destructive
      html = renderer.render(dialog)
      html.should contain("ap-icon-warning")
      html.should contain("data-ap-destructive")
      html.should contain("Remove?<span>&lt;1</span>")
    end

    context "at the boundary" do
      it "resolves each gap including zero and section and leaves an unset gap alone" do
        renderer = branded_renderer
        scale = renderer.design_tokens.spacing
        renderer.render(UI::HStack.new).should_not match(/gap: [0-9.]+rem/)
        spaces = [scale.x0, scale.x1, scale.x2, scale.x3, scale.x4, scale.x6, scale.x8]
        UI::Gap.values.each_with_index do |gap, index|
          renderer.render(UI::HStack.new.gap(gap)).should contain("gap: #{spaces[index]}rem")
        end
      end
    end
  end
end

describe UI::TextArea do
  it "counts composed accents, combining marks and joined emoji as graphemes" do
    area = UI::TextArea.new
    area.helper_text = "Notes"
    area.character_limit = 400_u16
    area.text = "é" * 198 + "e\u0301" * 201 + "👩🏽‍⚕️"
    renderer = branded_renderer
    page = renderer.render_document(area, "Notes")
    page.should contain("Notes<span>400 / 400</span>")
    page.should contain(%(data-ap-grapheme-limit="400"))
    page.should contain("Intl.Segmenter")
    area.text += "🐈"
    renderer.render(area).should contain("Notes<span>401 / 400</span>")
    area.character_limit = nil
    renderer.render_document(area, "Notes").should_not contain("Intl.Segmenter")
  end
end
