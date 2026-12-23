require "spec"
require "../../../samples/initiative-cross-platform-ui-demo/app"

describe InitiativeDemo::SignInScreen do
  it "acknowledges one local submission without changing another screen or the other actions" do
    screen = InitiativeDemo.build_screen("demo-sign-in")
    other = InitiativeDemo.build_screen("demo-sign-in")
    fail "Expected sign-in columns" unless screen.is_a?(UI::VStack) && other.is_a?(UI::VStack)

    submit = screen.children.select(UI::Button).find { |button| button.test_id == "demo-sign-in-submit" }
    fail "Missing submit button" unless submit
    subtitle = screen.children.select(UI::Label).find { |label| label.text == "Sign in to continue" }
    fail "Missing sign-in prompt" unless subtitle
    submit.disabled.should be_false
    submit.style.should eq(UI::ButtonStyle::Prominent)
    activate = submit.on_tap
    fail "Sign in has no action" unless activate

    activate.call
    subtitle.text.should eq("Signed in to the demo")
    submit.disabled.should be_true
    screen.children.select(UI::LinkButton).first.opens_in_browser.should be_false
    other.children.select(UI::Button).first.disabled.should be_false
    other.children.select(UI::Label).any? { |label| label.text == "Sign in to continue" }.should be_true
  end
end
