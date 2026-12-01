# Shared pieces of the surface effects (BUILD_PLAN C5): the option error and
# the color and number forms their web attributes use.

module UI
  module Effects
    # Raised when an effect is built with an option outside its range.
    class InvalidOptionError < ArgumentError
    end

    # *color* as a CSS `rgb()` value with alpha, for an effect's custom
    # property.
    def self.css_rgb(color : UI::Color) : String
      "rgb(#{(color.r * 255).round.to_i} #{(color.g * 255).round.to_i} #{(color.b * 255).round.to_i} / #{color.a.round(3)})"
    end

    # *points* as a CSS pixel length, without a trailing `.0`.
    def self.css_px(points : Float64) : String
      rounded = points.round(2)
      rounded == rounded.to_i ? "#{rounded.to_i}px" : "#{rounded}px"
    end
  end
end
