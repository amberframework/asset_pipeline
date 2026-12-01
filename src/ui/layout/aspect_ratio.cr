module UI
  # The width-to-height ratio a view keeps, so its space is reserved before
  # its content (an image, a video, a chart) has loaded and the layout does
  # not jump when it arrives.
  #
  # ```
  # UI::AsyncImage.new("https://example.com/hero.jpg").aspect_ratio(16, 9)
  # image.aspect_ratio = UI::AspectRatio::SQUARE
  # ```
  #
  # - Web: `aspect-ratio: 16 / 9`.
  # - macOS and iOS: one Auto Layout constraint at priority 999
  #   (`UI::Layout::NativeHost`): width equal to height times the ratio, or,
  #   when the view pins one dimension (`minimum_width == maximum_width`),
  #   the other pinned to the size the ratio gives; none when the view pins
  #   both, as the web ignores `aspect-ratio` when width and height are both set.
  # - Linux (GTK 4, documented): `GtkAspectFrame` with the same ratio.
  struct AspectRatio
    # The ratio's width term, for example 16 in 16:9.
    getter width : Float64
    # The ratio's height term, for example 9 in 16:9.
    getter height : Float64

    # Raises `ArgumentError` unless both terms are finite and greater than 0.
    def initialize(width : Number, height : Number)
      @width = width.to_f64
      @height = height.to_f64
      unless @width.finite? && @height.finite? && @width > 0.0 && @height > 0.0
        raise ArgumentError.new("UI::AspectRatio terms must be finite and greater than 0 (got #{width} by #{height})")
      end
    end

    # A square, 1:1.
    SQUARE = new(1, 1)

    # Widescreen video, 16:9.
    VIDEO = new(16, 9)

    # Width divided by height.
    def ratio : Float64
      width / height
    end

    # The CSS `aspect-ratio` value, for example `"16 / 9"`.
    def to_css : String
      "#{AspectRatio.format_term(width)} / #{AspectRatio.format_term(height)}"
    end

    # :nodoc:
    def self.format_term(term : Float64) : String
      term == term.round ? term.to_i64.to_s : term.to_s
    end
  end
end
