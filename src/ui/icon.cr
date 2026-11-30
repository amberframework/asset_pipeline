# The shipped icon set, named from Crystal. The icon list is generated from
# public/icons/ap-icons.svg (see src/ui/icons/generator.cr).

require "./icons/glyphs"

module UI
  # One icon from the asset_pipeline icon set, outline or filled.
  #
  # `UI::Icon.named` takes a `Glyph`, and a symbol autocasts to it, so a
  # misspelled icon name fails the build:
  #
  # ```
  # icon = UI::Icon.named(:chevron_down)
  # icon.sprite_id                           # => "ap-icon-chevron-down"
  # icon.sprite_href("/assets/ap-icons.svg") # => "/assets/ap-icons.svg#ap-icon-chevron-down"
  # UI::Icon.named(:heart_eyes)              # compile error: no such Glyph member
  # ```
  struct Icon
    # The sprite's symbol id prefix.
    SPRITE_ID_PREFIX = "ap-icon-"

    # Where an app serves the sprite by default: copy
    # public/icons/ap-icons.svg into the app's public/assets/.
    DEFAULT_SPRITE_URL = "/assets/ap-icons.svg"

    getter glyph : Glyph
    getter? filled : Bool

    def initialize(@glyph : Glyph, *, @filled : Bool = false)
    end

    # The icon for *glyph*; pass `filled: true` for the filled variant.
    def self.named(glyph : Glyph, *, filled : Bool = false) : Icon
      new(glyph, filled: filled)
    end

    # The same icon in its filled variant.
    def as_filled : Icon
      Icon.new(@glyph, filled: true)
    end

    # The icon's name in the sprite and in Swift's `APSKIconName`, for
    # example `chevron-down`.
    def sprite_name : String
      @glyph.to_s.underscore.gsub('_', '-')
    end

    # The sprite's symbol id, for example `ap-icon-chevron-down`.
    def sprite_id : String
      "#{SPRITE_ID_PREFIX}#{sprite_name}"
    end

    # The `<use href>` value for this icon in the sprite at *sprite_url*.
    def sprite_href(sprite_url : String = DEFAULT_SPRITE_URL) : String
      "#{sprite_url}##{sprite_id}"
    end
  end
end
