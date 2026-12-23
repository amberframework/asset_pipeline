# Static text label with semantic typography and accessibility metadata.
# Part of the asset_pipeline cross-platform UI::View catalog.

require "uri"
require "../view"
require "../icon"
require "../theme"
{% if flag?(:macos) || flag?(:ios) %}
  require "../native/swiftkit_bridge"
{% end %}

# Top-level namespace for the asset_pipeline cross-platform UI system.
module UI
  # Raised when a label's tracking or line height is set outside its range.
  class TypographyError < ArgumentError
  end

  # A read-only text label.
  #
  # Displays a single or multi-line string with configurable font,
  # color, alignment, and line limit.
  class Label < View
    # Keeps its natural size in a `UI::ZStack` (`View#fills_overlay?`).
    def fills_overlay? : Bool
      false
    end

    # The text content to display
    #
    # Setting `text` after the renderer has emitted the SwiftUI hosting
    # view propagates through the SwiftKit bridge: the matching
    # `APSKLabelState.text` `@Published` field updates and SwiftUI
    # re-renders the hosted `Text` without a tree rebuild. Setters issued
    # before the view has been rendered are simply stored on the property;
    # the next render seeds the reactive state from the new value.
    getter text : String

    def text=(new_text : String) : String
      @text = new_text
      {% if flag?(:macos) || flag?(:ios) %}
        if sh = @swiftkit_state_handle
          shown_text = displayed_text
          LibSwiftKitBridge.apsk_label_set_text(sh, shown_text.to_unsafe)
        end
      {% end %}
      new_text
    end

    # Font specification for the label text
    property font : Font = Font.new

    # Uses the native brand's display face and size. An explicit point
    # size wins. Without a full brand, the system text style is unchanged.
    property? display_font : Bool = false

    # Text color (brand / explicit RGBA override). Only consulted when
    # `text_color_role` is nil — otherwise the role resolves to the
    # appearance-tracking system color and this RGBA is ignored.
    property text_color : Color = Color.new(r: 0.0, g: 0.0, b: 0.0)

    # Semantic Apple label-color role. When set, the AppKit / UIKit renderer
    # resolves to `NSColor.labelColor` / `UIColor.labelColor` (and secondary
    # / tertiary / quaternary variants) at render time, tracking appearance
    # automatically. Default is `LabelRole::Primary` — the beauty-by-default
    # HIG render. A host that wants a brand color sets `text_color_role = nil`
    # and sets `text_color` to the brand RGBA. Web / Android renderers ignore
    # this field.
    property text_color_role : LabelRole? = LabelRole::Primary

    # Text alignment within the label bounds
    property text_alignment : Alignment = Alignment::Leading

    # Maximum number of lines (0 means unlimited)
    property number_of_lines : Int32 = 0

    # Preferred wrapping width for native multi-line layout engines.
    #
    # UIKit's UILabel uses this to compute a stable multi-line intrinsic
    # content size when it is inside exact-width containers like UI::Card.
    # Other renderers may ignore it.
    property preferred_max_layout_width : Float64? = nil

    # Phase 6.11 — strikethrough toggle. Renderers map to:
    #   SwiftUI / UIKit / AppKit : `.strikethrough(true)`
    #   Web                       : `text-decoration: line-through`
    # Default `false` keeps existing labels visually unchanged. The
    # Voyager Todos screen sets this `true` on a row's title label when
    # the underlying todo is `completed`.
    property strikethrough : Bool = false

    # How runs of spaces and line breaks in `text` are treated (see
    # `UI::Whitespace`). Nil keeps each platform's own default: the web
    # collapses them and native text views keep them.
    property whitespace : UI::Whitespace? = nil

    # Letter tracking in points: extra space added after every character,
    # the Apple convention of `NSAttributedString.Key.kern` and SwiftUI's
    # `.tracking(_:)`. Positive values open the text up, negative values
    # tighten it, and `0.0` (the default) leaves the font's own spacing. The
    # text stays one string, so VoiceOver reads it as a word and wrapping
    # and truncation keep working. Typographic specs give tracking in em;
    # convert with the font size:
    #
    # ```
    # overline = UI::Label.new("STANDING BY")
    # overline.font = UI::Font.new(size: 11.0)
    # overline.tracking = overline.font.size * 0.12 # 0.12 em = 1.32 pt
    # ```
    #
    # macOS draws it as kerning, the web as CSS `letter-spacing` in px.
    # Raises `UI::TypographyError` for a value outside
    # `-MAXIMUM_TRACKING_PT..MAXIMUM_TRACKING_PT` or not finite.
    getter tracking : Float64 = 0.0

    # The most tracking, either way, a label takes, in points.
    MAXIMUM_TRACKING_PT = 1_000.0

    # The tallest line height a label takes, in points.
    MAXIMUM_LINE_HEIGHT_PT = 10_000.0

    def tracking=(points : Float64) : Float64
      unless points.finite? && points.abs <= MAXIMUM_TRACKING_PT
        raise TypographyError.new("Tracking must be a finite number of points from -#{MAXIMUM_TRACKING_PT} to #{MAXIMUM_TRACKING_PT}")
      end
      @tracking = points
    end

    # The distance in points from one line's baseline to the next; nil (the
    # default) keeps the font's natural line pitch. macOS adds the difference
    # from the font's natural line height as line spacing, so a value at or
    # below the natural height keeps the natural pitch; the web emits CSS
    # `line-height` in px.
    #
    # ```
    # caption = UI::Label.new("Saved to /Users/example/Documents/report.txt")
    # caption.font = UI::Font.new(size: 12.0)
    # caption.line_height = 16.0
    # ```
    #
    # Raises `UI::TypographyError` for a value that is not above zero, is
    # above `MAXIMUM_LINE_HEIGHT_PT` or is not finite.
    getter line_height : Float64? = nil

    def line_height=(points : Float64?) : Float64?
      if points && !(points.finite? && points > 0.0 && points <= MAXIMUM_LINE_HEIGHT_PT)
        raise TypographyError.new("Line height must be a finite number of points above zero and at most #{MAXIMUM_LINE_HEIGHT_PT}")
      end
      @line_height = points
    end

    # Link text drawn inline right after `text`, underlined in
    # `trailing_link_color`, so a paragraph can end in a link that wraps
    # with it. nil (the default) or empty text draws no link.
    #
    # ```
    # helper = UI::Label.new("Choose where results are saved.")
    # helper.trailing_link_text = "How saving works"
    # helper.on_trailing_link_tap = -> { show_saving_help }
    # ```
    #
    # macOS draws it inside the SwiftUI text, so VoiceOver reads it as a
    # link in the paragraph. The web emits an `<a>` when
    # `trailing_link_destination` is set and an underlined `<span>`
    # otherwise.
    property trailing_link_text : String? = nil

    # Called on the main thread when the trailing link is clicked on macOS.
    # It takes precedence over `trailing_link_url`. A screen update that
    # passes a new block keeps the mounted label and calls the new block.
    property on_trailing_link_tap : Proc(Nil)? = nil

    # The link schemes a trailing link may go to, lowercase.
    TRAILING_LINK_SCHEMES = {"http", "https", "mailto"}

    # Where the trailing link goes when no `on_trailing_link_tap` is set
    # (the system opens it on macOS and iOS), and its `href` on the web,
    # exactly as set; `trailing_link_destination` is what the renderers use.
    getter trailing_link_url : String? = nil

    # The destination `trailing_link_url=` accepted, or nil.
    getter trailing_link_destination : String? = nil

    # Sets `trailing_link_url` and parses it once into
    # `trailing_link_destination`. Only an `http`, `https` or `mailto`
    # URL is a destination: the scheme is matched case-insensitively after
    # surrounding whitespace is trimmed, and the trimmed URL is used. Any
    # other URL (`javascript:`, `data:`, `file:`, text with no scheme,
    # malformed input), nil or empty has no destination: the label still
    # draws the link text and still calls `on_trailing_link_tap`, but the
    # web draws a `<span>` with no `href` and macOS and iOS open nothing.
    #
    # ```
    # label.trailing_link_url = "https://example.com/saving"
    # label.trailing_link_destination # => "https://example.com/saving"
    # label.trailing_link_url = "javascript:alert(1)"
    # label.trailing_link_destination # => nil
    # ```
    def trailing_link_url=(url : String?) : String?
      @trailing_link_destination = Label.allowed_link_destination(url)
      @trailing_link_url = url
    end

    # *url* trimmed when it parses with a scheme in `TRAILING_LINK_SCHEMES`,
    # else nil, also when `URI.parse` refuses it: a port that is not a
    # number raises `URI::Error`, and one too large for the parser's
    # integer raises `OverflowError` (Crystal 1.22).
    def self.allowed_link_destination(url : String?) : String?
      return nil unless url
      trimmed_url = url.strip
      scheme = URI.parse(trimmed_url).scheme
      return nil unless scheme
      trimmed_url if TRAILING_LINK_SCHEMES.any? { |allowed| scheme.compare(allowed, case_insensitive: true) == 0 }
    rescue URI::Error | OverflowError
      nil
    end

    # The trailing link's ink and underline; nil (the default) draws it in
    # the label's own ink, never the accent color, so it reads as part of
    # the paragraph.
    property trailing_link_color : Color? = nil

    # Whether a trailing link is drawn after the text.
    def has_a_trailing_link? : Bool
      link_text = @trailing_link_text
      !link_text.nil? && !link_text.empty?
    end

    # The text as every platform draws it: `text` with `whitespace` applied.
    def displayed_text : String
      if rule = @whitespace
        rule.apply(@text)
      else
        @text
      end
    end

    # Leading template icon and optional emphasized end of the label.
    property glyph : Icon::Glyph?
    # Appends emphasized text after the main label.
    property emphasis : String?

    # Creates a label with an optional leading glyph and trailing emphasis.
    def initialize(@text : String, *, @glyph : Icon::Glyph? = nil, @emphasis : String? = nil)
    end

    def accept(visitor : PlatformVisitor)
      visitor.visit(self)
    end
  end
end
