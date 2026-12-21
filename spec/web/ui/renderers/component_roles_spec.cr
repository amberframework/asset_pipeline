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

    it "lets an explicit appearance on the root override the system's" do
      renderer = UI::Web::Renderer.new
      renderer.design_tokens = UI::DesignTokens::Tokens.default.with_brand(UI::DesignTokens::Amber.new)
      css = renderer.inject_theme_css
      css.should contain(":root[data-ap-theme=light]{--ap-ui-canvas:#")
      dark = css.split(":root[data-ap-theme=dark]{").last
      dark.should contain("--ap-ui-card:#231c18")
      css.should contain(":root[data-ap-theme=dark] [data-ap-view=Image]{content:var(--ap-dark-source,normal)}")
    end
    context "at the boundary" do
      it "writes both appearances for a one-role palette" do
        renderer = UI::Web::Renderer.new
        renderer.design_tokens = UI::DesignTokens::Tokens.default.copy_with(component_palette: {"ink" => {"111111", "ffffff"}})
        css = renderer.inject_theme_css
        css.should contain(":root[data-ap-theme=light]{--ap-ui-ink:#111111;}")
        css.should contain(":root[data-ap-theme=dark]{--ap-ui-ink:#ffffff;}")
      end
    end
    context "just past the boundary" do
      it "writes no appearance rules without component roles" do
        UI::Web::Renderer.new.inject_theme_css.should_not contain(":root[data-ap-theme=")
      end
    end
  end

  describe "TabView with the brand" do
    it "draws each tab's icon above its label" do
      renderer = UI::Web::Renderer.new
      renderer.design_tokens = UI::DesignTokens::Tokens.default.with_brand(UI::DesignTokens::Amber.new)
      tabs = [UI::TabView::Tab.new("All pets", "paw", UI::Label.new("List")), UI::TabView::Tab.new("Adopted", "heart", UI::Label.new("List"))]
      html = renderer.render(UI::TabView.new(tabs, 0))
      html.should contain(%(<div style="flex: 1; text-align: center; padding: 4px; cursor: pointer; color: var(--ap-color-brand-primary); font-weight: 600" role="tab" aria-selected="true"><svg aria-hidden="true" width="16" height="16" viewBox="0 0 24 24"><use href="ap-icons.svg#ap-icon-paw"/></svg><span>All pets</span>))
      html.should contain("ap-icon-heart")
    end
    context "at the boundary" do
      it "draws a tab without an icon as its label alone" do
        renderer = UI::Web::Renderer.new
        renderer.design_tokens = UI::DesignTokens::Tokens.default.with_brand(UI::DesignTokens::Amber.new)
        html = renderer.render(UI::TabView.new([UI::TabView::Tab.new("All pets", nil, UI::Label.new("List"))], 0))
        html.should_not contain("<svg")
      end
    end
    context "just past the boundary" do
      it "draws no icon without the brand's component roles" do
        tabs = [UI::TabView::Tab.new("All pets", "paw", UI::Label.new("List"))]
        UI::Web::Renderer.new.render(UI::TabView.new(tabs, 0)).should_not contain("ap-icon-paw")
      end
    end
  end

  describe "a captioned field" do
    it "hides a stepper's own label under a field caption, panel or not" do
      renderer = UI::Web::Renderer.new
      renderer.design_tokens = UI::DesignTokens::Tokens.default.with_brand(UI::DesignTokens::Amber.new)
      css = renderer.inject_theme_css
      css.should contain("[data-ap-view=VStack]:has(>[data-ap-view=HStack]>[data-ap-role=Caption])>[data-ap-view=Stepper]>span:first-child")
      css.should contain("[data-ap-view=VStack]:has(>[data-ap-view=HStack]>[data-ap-role=Caption])>[data-ap-view=Slider]>span:first-child")
    end
  end

  describe "the wide navigation bar" do
    it "runs the full width and lets the sheet fit its content" do
      renderer = UI::Web::Renderer.new
      renderer.design_tokens = UI::DesignTokens::Tokens.default.with_brand(UI::DesignTokens::Amber.new)
      css = renderer.inject_theme_css
      css.should contain("html:has(.am-split-view[data-ap-role=Navigation]){scrollbar-gutter:auto}")
      css.should contain("border-right:0!important")
      css.should contain("[data-ap-role=Navigation] [data-ap-role=Sheet]{min-height:0;")
    end
  end

  describe "#on_view_rendered" do
    it "hands each view its element after the element has its id" do
      renderer = UI::Web::Renderer.new
      list_of_ids = [] of String
      renderer.on_view_rendered = ->(view : UI::View, element : Components::Elements::HTMLElement) do
        if id = view.id
          list_of_ids << id if element["id"] == id
          element.set_attribute("data-live", "tap")
        end
        nil
      end
      stack = UI::VStack.new << UI::Button.new("Save") { }.identified("save", "Save") << UI::Label.new("Mochi")
      html = renderer.render(stack.identified("form"))
      list_of_ids.sort.should eq(["form", "save"])
      html.should contain(%(id="save"))
      html.should contain(%(data-live="tap"))
    end
    context "at the boundary" do
      it "calls the hook for a view without an id" do
        renderer = UI::Web::Renderer.new
        count = 0_u8
        renderer.on_view_rendered = ->(_view : UI::View, _element : Components::Elements::HTMLElement) { count += 1; nil }
        renderer.render(UI::Label.new("Mochi"))
        count.should eq(1_u8)
      end
    end
    context "just past the boundary" do
      it "leaves the output unchanged without a hook" do
        renderer = UI::Web::Renderer.new
        html = renderer.render(UI::Button.new("Save") { }.identified("save"))
        html.should_not contain("data-live")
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
