# What every AppKit text input declares about the text it holds
# (`UI::TextContentType`). The SwiftUI facades and the Swift kit's AppKit
# leaves declare it in Swift (`Modifiers/TextContent.swift`); the inputs the
# renderer builds itself (NSComboBox) declare it through these entry points.
# An input that declares nothing pays AppKit's password AutoFill heuristic
# on every focus-in, so every input declares one.

{% if flag?(:macos) %}
  module UI::Native
    @[Link(framework: "AppKit")]
    lib LibSwiftKitTextContent
      # Declares the `UI::TextContentType` value *kind* on the NSTextField
      # or NSTextView *view* points at. Returns 1, or 0 for another kind of
      # view.
      fun apsk_declare_text_content(view : Void*, kind : Int32) : Int32
      # The `UI::TextContentType` value the first editable text input at or
      # under *view* declares; UNDECLARED when it declares no content type,
      # UNNAMED for one the enum does not name, NO_TEXT_INPUT when there is
      # no editable text input there.
      fun apsk_text_content_kind(view : Void*) : Int32

      NO_TEXT_INPUT = -1
      UNDECLARED    = -2
      UNNAMED       = -3
    end
  end

  class UI::AppKit::Renderer
    # Declares what *view* holds on the AppKit text input *pointer*.
    private def declare_text_content(pointer : Void*, view : UI::DeclaresTextContent) : Nil
      UI::Native::LibSwiftKitTextContent.apsk_declare_text_content(pointer, view.resolved_text_content_type.value)
    end
  end
{% end %}
