require "spec"
require "../../src/ui"

# Every text input the AppKit renderer builds declares a content type, so
# AppKit's password AutoFill heuristic never runs on its focus (an untyped
# field builds a new suggestion window on every focus-in on macOS 26.5 and
# 27.2.1). Each
# input renders through the real renderer; the read-back finds the editable
# NSTextField or NSTextView inside it and names the type it declares.
{% if flag?(:macos) %}
  module TextContentSpec
    alias TextContent = UI::Native::LibSwiftKitTextContent

    def self.declared_kind(view : UI::View) : Int32
      native = UI::AppKit::Renderer.new.full_remount(view)
      TextContent.apsk_text_content_kind(native.handle.ptr!)
    end

    # One of each text input, at its defaults.
    def self.list_of_text_inputs : Array(UI::View)
      [
        UI::TextField.new("Notes").as(UI::View),
        UI::SearchField.new.as(UI::View),
        UI::TextEditor.new.as(UI::View),
        UI::TextArea.new.as(UI::View),
        UI::ComboBox.new(options: ["One", "Two"]).as(UI::View),
        UI::TokenField.new(placeholder: "Add a person").as(UI::View),
      ]
    end
  end

  describe UI::AppKit::Renderer, "text content" do
    it "declares plain text on every text input the app leaves alone" do
      TextContentSpec.list_of_text_inputs.each do |view|
        TextContentSpec.declared_kind(view).should eq(UI::TextContentType::Plain.value)
      end
    end

    it "declares plain text on a secure field until the app asks for password AutoFill" do
      TextContentSpec.declared_kind(UI::SecureField.new("Password")).should eq(UI::TextContentType::Plain.value)
      field = UI::TextField.new("Password")
      field.secure_entry = true
      field.keyboard_type = UI::KeyboardType::EmailAddress
      TextContentSpec.declared_kind(field).should eq(UI::TextContentType::Plain.value)
      field.text_content_type = UI::TextContentType::Password
      TextContentSpec.declared_kind(field).should eq(UI::TextContentType::Password.value)
    end

    it "keeps the content type the app sets on each text input" do
      [
        {UI::TextField.new("Username"), UI::TextContentType::Username},
        {UI::SecureField.new("Password"), UI::TextContentType::NewPassword},
        {UI::TextField.new("Code"), UI::TextContentType::OneTimeCode},
        {UI::SearchField.new, UI::TextContentType::EmailAddress},
        {UI::TextEditor.new, UI::TextContentType::URL},
        {UI::TextArea.new, UI::TextContentType::TelephoneNumber},
        {UI::ComboBox.new, UI::TextContentType::Username},
        {UI::TokenField.new(placeholder: "To"), UI::TextContentType::EmailAddress},
      ].each do |view, kind|
        view.as(UI::DeclaresTextContent).text_content_type = kind
        TextContentSpec.declared_kind(view.as(UI::View)).should eq(kind.value)
      end
    end

    it "mounts a text field as a plain AppKit text field, as a hand-written form does" do
      [false, true].each do |secure|
        field = UI::TextField.new("Email")
        field.secure_entry = secure
        native = UI::AppKit::Renderer.new.full_remount(field)
        LibSwiftKitAppKitLeaves.apsk_view_is_appkit_leaf(native.handle.ptr!).should eq(1)
        native.handle.label.should eq(secure ? "NSSecureTextField" : "NSTextField")
      end
    end

    it "keeps the SwiftUI field for padding, a border or a shadow, which the AppKit field does not draw" do
      padded = UI::TextField.new("Email")
      padded.padding = UI::EdgeInsets.new(top: 4.0, leading: 8.0, bottom: 4.0, trailing: 8.0)
      bordered = UI::TextField.new("Email")
      bordered.border_width = 1.0
      shadowed = UI::TextField.new("Email")
      shadowed.shadow_radius = 3.0
      [padded, bordered, shadowed].each do |field|
        native = UI::AppKit::Renderer.new.full_remount(field)
        LibSwiftKitAppKitLeaves.apsk_view_is_appkit_leaf(native.handle.ptr!).should eq(0)
        native.handle.label.should eq("NSHostingView[TextField]")
      end
    end

    it "reads back an email keyboard as an email address" do
      field = UI::TextField.new("Email")
      field.keyboard_type = UI::KeyboardType::EmailAddress
      TextContentSpec.declared_kind(field).should eq(UI::TextContentType::EmailAddress.value)
    end
  end
{% end %}
