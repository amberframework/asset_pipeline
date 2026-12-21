require "../../spec_helper"
require "../../../../src/ui"

describe UI::View do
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
      end
    end

    context "just past the boundary" do
      it "rejects one more millisecond and omits unknown gestures" do
        expect_raises(OverflowError, "Arithmetic overflow") { UI::Motion.default.scale.copy_with(duration_sheet_ms: 65536.to_u16) }
        UI::Motion.default.native_seconds["missing"]?.should be_nil
      end
    end
  end
end
