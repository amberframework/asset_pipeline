require "../../spec_helper"
require "../../../../src/ui"

describe UI::DeclaresTextContent do
  describe "#resolved_text_content_type" do
    it "is plain text on every text input the app leaves alone" do
      [
        UI::TextField.new.as(UI::DeclaresTextContent),
        UI::SearchField.new.as(UI::DeclaresTextContent),
        UI::TextEditor.new.as(UI::DeclaresTextContent),
        UI::TextArea.new.as(UI::DeclaresTextContent),
        UI::ComboBox.new.as(UI::DeclaresTextContent),
      ].each do |view|
        view.text_content_type.should be_nil
        view.resolved_text_content_type.should eq(UI::TextContentType::Plain)
      end
    end

    it "is plain text on a secure field until the app asks for password AutoFill" do
      UI::SecureField.new.resolved_text_content_type.should eq(UI::TextContentType::Plain)
      field = UI::TextField.new
      field.secure_entry = true
      field.keyboard_type = UI::KeyboardType::EmailAddress
      field.resolved_text_content_type.should eq(UI::TextContentType::Plain)
    end

    it "follows the keyboard type on a text field" do
      {
        UI::KeyboardType::Default      => UI::TextContentType::Plain,
        UI::KeyboardType::EmailAddress => UI::TextContentType::EmailAddress,
        UI::KeyboardType::URL          => UI::TextContentType::URL,
        UI::KeyboardType::PhonePad     => UI::TextContentType::TelephoneNumber,
        UI::KeyboardType::NumberPad    => UI::TextContentType::Plain,
      }.each do |keyboard_type, kind|
        field = UI::TextField.new
        field.keyboard_type = keyboard_type
        field.resolved_text_content_type.should eq(kind)
      end
    end

    it "keeps the type the app sets over what the other properties imply" do
      field = UI::TextField.new
      field.keyboard_type = UI::KeyboardType::EmailAddress
      field.text_content_type = UI::TextContentType::Username
      field.resolved_text_content_type.should eq(UI::TextContentType::Username)

      secure = UI::SecureField.new
      secure.text_content_type = UI::TextContentType::OneTimeCode
      secure.resolved_text_content_type.should eq(UI::TextContentType::OneTimeCode)
    end
  end
end
