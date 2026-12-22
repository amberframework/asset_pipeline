# Single-line plain-text input field.
# Part of the asset_pipeline cross-platform UI::View catalog.

require "../view"
require "../declares_text_content"

# Top-level namespace for the asset_pipeline cross-platform UI system.
module UI
  # How a `UI::TextField` draws itself.
  #
  # ```
  # field = UI::TextField.new("Email")
  # field.style = UI::TextFieldStyle::FloatingLabel
  # ```
  enum TextFieldStyle
    # The platform's own text field, with its placeholder inside it.
    Automatic
    # The floating label field (survey row 11): an inset field with a soft
    # tonal fill, rounded top corners and a 1-point bottom rule. The
    # placeholder is the label: it rests inside the field at body size, and
    # on focus it floats up and scales to 75 % while a 2-point accent
    # underline grows out from the center. The label stays up while the
    # field holds text. Drawn with layers on macOS and with CSS on the web.
    FloatingLabel
    # The platform's field with no border, bezel or background of its own,
    # for an app that draws the field's surface around it. The text, the
    # caret, the selection, the placeholder and the keyboard focus ring are
    # the platform's.
    Plain
  end

  # An editable single-line text input field.
  #
  # Provides placeholder text, secure entry mode for passwords,
  # keyboard type hints, and a change callback.
  class TextField < View
    include DeclaresTextContent

    # Keeps its natural size in a `UI::ZStack` (`View#fills_overlay?`).
    def fills_overlay? : Bool
      false
    end

    # Current text value
    property text : String = ""

    # Placeholder text shown when empty
    property placeholder : String = ""

    # The color of the placeholder text; nil keeps the platform's own. Pick
    # one that holds at least 3:1 contrast against the field's surface. On
    # the web the color reaches the placeholder through the
    # `[data-ap-placeholder-color]::placeholder` rule in
    # `public/css/ap-effects.css`, so the page loads that stylesheet.
    property placeholder_color : Color? = nil

    # Name attribute for web POST submission. When non-nil and the
    # field renders into a `<form>` (UI::Form), the web renderer emits
    # `name="..."` so the browser includes this field in the form-encoded
    # body. Native renderers ignore this property — they collect field
    # values via FormState in Phase 8B/8C.
    property name : String? = nil

    # Font for the text field content
    property font : Font = Font.new

    # Text color
    property text_color : Color = Color.new(r: 0.0, g: 0.0, b: 0.0)

    # Whether input is obscured (password entry)
    property secure_entry : Bool = false

    # Keyboard type hint for platform input method
    property keyboard_type : KeyboardType = KeyboardType::Default

    # How the field draws itself; `TextFieldStyle::Automatic` by default.
    # With `TextFieldStyle::FloatingLabel` the placeholder is the label.
    property style : TextFieldStyle = TextFieldStyle::Automatic

    # The validation message the floating label field shows under itself,
    # or nil while the text is valid. While it is set, the underline and the
    # label take the error color; the message is the input's
    # `aria-describedby` on the web and its accessibility help on macOS.
    # It never changes what the person typed.
    #
    # ```
    # field.error_message = "Enter an email address, like name@example.com"
    # ```
    property error_message : String? = nil

    # Whether the field refuses input. A disabled field draws at half
    # opacity.
    property? disabled : Bool = false

    # Callback invoked when the text value changes.
    # Receives the new text string.
    property on_change : Proc(String, Nil)? = nil

    # Construct a TextField. `text:` pre-populates the value (useful
    # when re-rendering a form after a failed submit). `name:` sets the
    # HTML form-input name for web POST submission.
    def initialize(@placeholder : String = "", *, @name : String? = nil, @text : String = "")
      @id = @name.presence
    end

    # Convenience constructor with a change handler block.
    def initialize(@placeholder : String = "", *, @name : String? = nil, @text : String = "", &block : String -> Nil)
      @id = @name.presence
      @on_change = block
    end

    # An email, URL or phone keyboard says what the field holds; a secure
    # field and anything else is plain text. A declared password turns on
    # AppKit's password AutoFill panel (a new window on every focus-in), so
    # it is something the app asks for with `text_content_type`.
    private def implied_text_content_type : TextContentType
      return TextContentType::Plain if secure_entry
      case keyboard_type
      when .email_address? then TextContentType::EmailAddress
      when .url?           then TextContentType::URL
      when .phone_pad?     then TextContentType::TelephoneNumber
      else                      TextContentType::Plain
      end
    end

    def accept(visitor : PlatformVisitor)
      visitor.visit(self)
    end
  end
end
