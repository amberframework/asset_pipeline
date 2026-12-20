require "../../spec_helper"
require "../../../../samples/initiative-cross-platform-ui-demo/app"
require "../../../../src/ui/renderers/web_renderer"

describe InitiativeDemo::WebRenderer do
  describe "#visit" do
    it "names the controls in Cascade settings without labeling their generic wrappers" do
      html = InitiativeDemo::WebRenderer.new.render(InitiativeDemo.build_screen("demo-settings"))
      html.should match(/<input type="checkbox"[^>]*aria-label="Notifications toggle"/)
      html.should match(/<input type="range"[^>]*aria-label="Volume slider"/)
      html.should match(/<input type="color"[^>]*aria-label="Accent color picker"/)
      html.should match(/<div role="listbox"[^>]*aria-label="Locale picker"[^>]*><div role="option"/)
      html.scan(/role="option"/).size.should eq(4)
      html.should_not contain(%(role="combobox"))
      html.should_not match(/<div [^>]*aria-label="(Notifications toggle|Volume slider|Accent color picker|Locale picker)"[^>]*data-testid/)
    end

    context "at the boundary: one visible character or a selected option" do
      it "uses the visible label unless an explicit name takes precedence" do
        toggle = UI::Toggle.new("X")
        renderer = InitiativeDemo::WebRenderer.new
        renderer.render(toggle).should match(/<input [^>]*aria-label="X"/)
        toggle.accessibility_label = "Y"
        renderer.render(toggle).should match(/<input [^>]*aria-label="Y"/)
        toggle.accessibility_label = " "
        renderer.render(toggle).should match(/<input [^>]*aria-label="X"/)
      end

      it "names the menu separately from its trigger and leaves the host unnamed" do
        menu = UI::ContextMenuWithWebFallback.new(trigger: UI::Button.new("Open"))
        menu.add_item("Edit")
        menu.accessibility_label = "Actions"
        html = InitiativeDemo::WebRenderer.new.render(menu)
        html.should match(/<ul [^>]*role="menu"[^>]*aria-label="Actions"/)
        html.should_not match(/<div [^>]*aria-label="Actions"/)
        html.should contain(%(role="menuitem"))
      end

      it "tracks the selected option at either end of the list" do
        picker = UI::Picker.new(["First", "Last"])
        picker.label = "Language"
        renderer = InitiativeDemo::WebRenderer.new
        first = renderer.render(picker)
        first.should match(/role="listbox"[^>]*aria-label="Language"/)
        first.should contain(%(aria-selected="true"><span>First))
        picker.selected_index = 1
        last = renderer.render(picker)
        last.should contain(%(aria-selected="false"><span>First))
        last.should contain(%(aria-selected="true"><span>Last))
      end
    end

    context "just past the boundary: missing text or no matching option" do
      it "omits blank names without inventing labels" do
        slider = UI::Slider.new
        slider.accessibility_label = " "
        renderer = InitiativeDemo::WebRenderer.new
        renderer.render(slider).should_not contain("aria-label")
        renderer.render(UI::ColorPicker.new).should_not contain("aria-label")
        renderer.render(UI::ContextMenuWithWebFallback.new).should_not contain("aria-label=")
      end

      it "marks no option selected before, after or without the list" do
        picker = UI::Picker.new(["Only"], -1)
        renderer = InitiativeDemo::WebRenderer.new
        renderer.render(picker).should contain(%(aria-selected="false"))
        picker.selected_index = 1
        renderer.render(picker).should_not contain(%(aria-selected="true"))
        picker.options.clear
        picker.accessibility_label = "Choices"
        empty = renderer.render(picker)
        empty.should match(/role="group"[^>]*aria-label="Choices"/)
        empty.should_not contain(%(role="option"))
        empty.should_not contain(%(role="combobox"))
      end
    end
  end

  it "keeps light Cascade link, tab and segmented text at WCAG AA contrast" do
    colors = InitiativeDemo.brand_tokens.colors_light
    minimum = UI::DesignTokens::ColorMath::TEXT_CONTRAST_MINIMUM
    UI::DesignTokens::ColorMath.contrast_ratio(colors.brand_primary, colors.surface_canvas).should be >= minimum
    UI::DesignTokens::ColorMath.contrast_ratio(colors.text_inverse, colors.brand_primary).should be >= minimum
  end
end
