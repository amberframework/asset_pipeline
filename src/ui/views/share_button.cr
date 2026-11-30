# A button that opens the platform's own share sheet for a link.
# Part of the asset_pipeline cross-platform UI::View catalog.

require "../view"
require "./button"

module UI
  # ShareButton hands a link to the platform's share sheet (survey row 19)
  # instead of drawing a share menu of its own.
  #
  # - Web: the Web Share API (`navigator.share`) from the click. Where the
  #   browser has no share sheet (desktop Firefox, most Linux desktops), the
  #   link is copied to the clipboard and the button says `copied_label`.
  # - macOS: `NSSharingServicePicker`, shown from the button.
  # - iOS: `UIActivityViewController`, shown from the button.
  # - Linux (no GTK renderer yet): the XDG desktop portal, or copy-link.
  #
  # States (design guide, section 1): pressed on press; busy while the share
  # sheet is open; success (`shared_label` or `copied_label`) for
  # `hold-success` once the person shares or the link is copied. Closing the
  # sheet without sharing returns to rest with no error color, because
  # canceling is not a failure. A clipboard that refuses the copy shows the
  # error state.
  #
  # ```
  # share = UI::ShareButton.new("https://example.com/invoices/2041", title: "Invoice 2041")
  # share.accessibility_label = "Share invoice 2041"
  # ```
  class ShareButton < View
    # The link to share.
    property url : String

    # The button's text.
    property label : String

    # The title the share sheet shows above the link, when the platform
    # shows one.
    property title : String? = nil

    # The text shared with the link, when the platform takes text.
    property text : String? = nil

    # What the button says after the person shares.
    property shared_label : String = "Shared"

    # What the button says after the link is copied (the fallback).
    property copied_label : String = "Link copied"

    def initialize(@url : String, @label : String = "Share", @title : String? = nil)
    end

    # A plain button with the same label, for renderers with no visit of
    # their own.
    def fallback_view : View
      button = Button.new(label)
      button.id = id
      button.accessibility_label = accessibility_label
      button.adopt_effects_from(self)
      button
    end

    def accept(visitor : PlatformVisitor)
      visitor.visit(self)
    end
  end
end
