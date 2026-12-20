require "spec"
require "../../src/ui"

describe "UI::Native::AppleControls" do
  describe "#visit" do
    {% if flag?(:macos) %}
      it "mounts each public child once and releases each callback with the root" do
        renderer = UI::AppKit::Renderer.new
        renderer.design_tokens = UI::DesignTokens::Tokens.default.with_brand(UI::DesignTokens::Amber.new)
        before = UI::CallbackRegistry.size
        form = UI::VStack.new(alignment: :fill)
        form << UI::TextField.new("Name") { |_| }
        form << UI::SecureField.new("Password") { |_| }
        form << UI::SearchField.new("Find") { |_| }
        form << UI::TextArea.new("Notes") { |_| }
        form << UI::SegmentedControl.new(["One", "Two"], 1) { |_| }
        form << UI::Slider.new(1, 3, 2) { |_| }.tap { |slider| slider.knob_icon = :crystal }
        form << UI::Stepper.new(1, 2, 1) { |_| }
        form << UI::Toggle.new("Selected", true) { |_| }
        form << UI::Button.new("Save") { }
        form << UI::IconButton.new("add") { }
        form << UI::Skeleton.new
        sheet = UI::Card.new(form, folded: true).identified("form", "Test") { }
        native = renderer.render(sheet)
        native.handle.label.should eq("UI::Card")
        native.children.first.children.size.should eq(form.children.size)
        UI::CallbackRegistry.size.should eq(before + 11)
        native.teardown!
        native.torn_down?.should be_true
        UI::CallbackRegistry.size.should eq(before)
        native.teardown!
        UI::CallbackRegistry.size.should eq(before)
      end

      context "at the boundary" do
        it "renders one visible child without requiring an action" do
          renderer = UI::AppKit::Renderer.new
          renderer.design_tokens = UI::DesignTokens::Tokens.default.with_brand(UI::DesignTokens::Amber.new)
          native = renderer.render(UI::VStack.new << UI::Label.new("Only child"))
          native.children.map(&.handle.label).should eq(["UI::Label"])
          native.teardown!
        end
      end

      context "just past the boundary" do
        it "never registers callbacks for hidden children" do
          renderer = UI::AppKit::Renderer.new
          renderer.design_tokens = UI::DesignTokens::Tokens.default.with_brand(UI::DesignTokens::Amber.new)
          before = UI::CallbackRegistry.size
          button = UI::Button.new("Hidden") { }
          button.hidden = true
          native = renderer.render(UI::HStack.new << button)
          native.children.should be_empty
          UI::CallbackRegistry.size.should_not be > before
          native.teardown!
        end
      end
    {% end %}
  end
end
