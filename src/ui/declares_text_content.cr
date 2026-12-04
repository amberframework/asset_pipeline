# The text content declaration every text input shares.
# Part of the asset_pipeline cross-platform UI::View catalog.

require "./view"

module UI
  # A text input that declares what it holds (`UI::TextContentType`), for
  # the platform's AutoFill. Included by `UI::TextField`, `UI::SecureField`,
  # `UI::SearchField`, `UI::TextEditor`, `UI::TextArea` and `UI::ComboBox`.
  #
  # ```
  # field = UI::SecureField.new("New password")
  # field.text_content_type = UI::TextContentType::NewPassword
  # field.resolved_text_content_type # => UI::TextContentType::NewPassword
  # ```
  module DeclaresTextContent
    # What the app says the input holds, or nil to let the input's other
    # properties say: a text field's email, URL or phone keyboard implies
    # that kind, and everything else is plain text.
    property text_content_type : TextContentType? = nil

    # What the renderers declare to the platform: `text_content_type` when
    # the app set it, otherwise what the input's other properties imply.
    def resolved_text_content_type : TextContentType
      text_content_type || implied_text_content_type
    end

    # What the input holds when the app has not said: plain text unless an
    # including view knows better.
    private def implied_text_content_type : TextContentType
      TextContentType::Plain
    end
  end
end
