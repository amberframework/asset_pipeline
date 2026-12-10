require "spec"
require "../../../src/ui"

# The accessibility inputs every view takes beside `accessibility_label`:
# hint, role, hidden, traits, identifier, named actions and focusable. Pure
# Crystal and the web renderer; the AppKit side is in
# spec/native_macos/accessibility_properties_spec.cr.
describe "UI::View accessibility properties" do
  it "starts with none set" do
    label = UI::Label.new("Inbox")
    label.accessibility_hint.should be_nil
    label.accessibility_role.should be_nil
    label.effective_accessibility_role.should be_nil
    label.accessibility_hidden.should be_false
    label.accessibility_traits.should be_empty
    label.accessibility_identifier.should be_nil
    label.accessibility_actions.should be_empty
    label.focusable.should be_nil
    label.effective_focusable.should be_false
  end

  it "prefers an explicit role and an explicit focusable choice" do
    label = UI::Label.new("Inbox")
    label.accessibility_role = :header
    label.focusable = true
    label.effective_accessibility_role.should eq(:header)
    label.effective_focusable.should be_true
  end

  it "counts a changed identifier, hint, role, hidden flag or trait as a changed input" do
    plain = UI::Label.new("Inbox")
    named = UI::Label.new("Inbox")
    named.accessibility_identifier = "inbox_title"
    plain.native_inputs_match?(named).should be_false

    hinted = UI::Label.new("Inbox")
    hinted.accessibility_hint = "Your unread threads"
    plain.native_inputs_match?(hinted).should be_false

    grouped = UI::Label.new("Inbox")
    grouped.accessibility_role = :group
    plain.native_inputs_match?(grouped).should be_false

    hidden = UI::Label.new("Inbox")
    hidden.accessibility_hidden = true
    plain.native_inputs_match?(hidden).should be_false

    disabled = UI::Label.new("Inbox")
    disabled.accessibility_traits = [:not_enabled]
    plain.native_inputs_match?(disabled).should be_false
  end

  it "matches two views built with the same accessibility inputs" do
    first = UI::Label.new("Inbox")
    first.accessibility_identifier = "inbox_title"
    first.accessibility_traits = [:selected]
    second = UI::Label.new("Inbox")
    second.accessibility_identifier = "inbox_title"
    second.accessibility_traits = [:selected]
    first.native_inputs_match?(second).should be_true
  end

  it "matches named actions by name and block" do
    archive = -> { }
    first = UI::Label.new("Message")
    first.accessibility_actions = [UI::AccessibilityAction.new("Archive", &archive)]
    second = UI::Label.new("Message")
    second.accessibility_actions = [UI::AccessibilityAction.new("Archive", &archive)]
    first.native_inputs_match?(second).should be_true

    renamed = UI::Label.new("Message")
    renamed.accessibility_actions = [UI::AccessibilityAction.new("Delete", &archive)]
    first.native_inputs_match?(renamed).should be_false
  end

  it "runs a named action's block" do
    run_count = 0
    action = UI::AccessibilityAction.new("Archive") { run_count += 1 }
    action.call
    run_count.should eq(1)
  end
end

describe UI::Web::Renderer, "accessibility attributes" do
  it "emits nothing for a view with none set" do
    html = UI::Web::Renderer.new.render(UI::Label.new("Inbox"))
    html.should_not contain("aria-description")
    html.should_not contain("aria-hidden")
    html.should_not contain("data-accessibility-id")
    html.should_not contain("data-ax-actions")
    html.should_not contain("tabindex")
    html.should_not contain("role=")
  end

  it "emits the hint, the role, the identifier and the hidden flag" do
    label = UI::Label.new("Inbox")
    label.accessibility_hint = "Your unread threads"
    label.accessibility_role = :list_item
    label.accessibility_identifier = "inbox_title"
    label.accessibility_hidden = true
    html = UI::Web::Renderer.new.render(label)
    html.should contain("aria-description=\"Your unread threads\"")
    html.should contain("role=\"listitem\"")
    html.should contain("data-accessibility-id=\"inbox_title\"")
    html.should contain("aria-hidden=\"true\"")
  end

  it "keeps the test identifier beside the accessibility identifier" do
    label = UI::Label.new("Inbox")
    label.test_id = "inbox_test"
    label.accessibility_identifier = "inbox_title"
    html = UI::Web::Renderer.new.render(label)
    html.should contain("data-testid=\"inbox_test\"")
    html.should contain("data-accessibility-id=\"inbox_title\"")
  end

  it "states each trait" do
    label = UI::Label.new("Inbox")
    label.accessibility_traits = [:selected, :not_enabled, :updates_frequently, :is_busy, :is_required, :is_invalid]
    html = UI::Web::Renderer.new.render(label)
    html.should contain("aria-selected=\"true\"")
    html.should contain("aria-disabled=\"true\"")
    html.should contain("aria-live=\"polite\"")
    html.should contain("aria-busy=\"true\"")
    html.should contain("aria-required=\"true\"")
    html.should contain("aria-invalid=\"true\"")
    html.should_not contain(" disabled=\"disabled\"")
  end

  it "disables a form control that is not enabled" do
    button = UI::Button.new("Send")
    button.accessibility_traits = [:not_enabled]
    html = UI::Web::Renderer.new.render(button)
    html.should contain("aria-disabled=\"true\"")
    html.should contain(" disabled=\"disabled\"")
  end

  it "answers accessibility_hidden? as accessibility_hidden" do
    label = UI::Label.new("Divider")
    label.accessibility_hidden?.should be_false
    label.accessibility_hidden = true
    label.accessibility_hidden?.should be_true
  end

  it "names the actions and makes their view reachable by keyboard" do
    label = UI::Label.new("Message")
    label.accessibility_actions = [
      UI::AccessibilityAction.new("Archive") { },
      UI::AccessibilityAction.new("Move, then mark read") { },
    ]
    html = UI::Web::Renderer.new.render(label)
    html.should contain("data-ax-actions=\"Archive,Move%2C then mark read\"")
    html.should contain("data-ax-action-count=\"2\"")
    html.should contain("tabindex=\"0\"")
  end

  it "adds a view to keyboard focus when asked" do
    label = UI::Label.new("Inbox")
    label.focusable = true
    UI::Web::Renderer.new.render(label).should contain("tabindex=\"0\"")
  end
end
