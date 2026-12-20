# Multi-line plain-text input field.
# Part of the asset_pipeline cross-platform UI::View catalog.

require "../view"
require "../declares_text_content"

# Top-level namespace for the asset_pipeline cross-platform UI system.
module UI
  # TextArea — Multi-line plain-text input field.
  class TextArea < View
    include DeclaresTextContent

    property text : String = ""
    property placeholder : String = ""
    property font : Font = Font.new
    property text_color : Color = Color.new(r: 0.0, g: 0.0, b: 0.0)
    property is_editable : Bool = true
    property is_scrollable : Bool = true
    # Maximum user-perceived characters. Nil leaves the editor unbounded.
    property character_limit : UInt16?
    # Optional context below the editor, beside the live character count.
    property helper_text : String?
    property line_limit : Int32? = nil
    property on_change : Proc(String, Nil)? = nil

    def initialize(@placeholder : String = "")
    end

    def initialize(@placeholder : String = "", &block : String -> Nil)
      @on_change = block
    end

    def accept(visitor : PlatformVisitor)
      visitor.visit(self)
    end
  end
end
