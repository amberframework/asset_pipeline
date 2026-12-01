# Layout-time math that mirrors CSS `round()` and `mod()` (BUILD_PLAN wave
# C7, survey row 54). The web writes the CSS functions into its tokens and
# utilities; native renderers call these at layout time, so both platforms
# land on the same numbers.

module UI
  module LayoutMath
    # CSS `round(nearest, value, step)`: the multiple of *step* nearest to
    # *value*; a value exactly halfway rounds up (toward +infinity), as CSS
    # does.
    #
    # ```
    # UI::LayoutMath.round_to_step(17.3, 2.0) # => 18.0
    # ```
    def self.round_to_step(value : Float64, step : Float64) : Float64
      raise ArgumentError.new("step must be greater than 0") unless step > 0.0
      (value / step + 0.5).floor * step
    end

    # CSS `mod(index, count)`: the remainder takes the sign of *count*, so
    # the cycle never goes negative.
    #
    # ```
    # UI::LayoutMath.cycle_index(7, 6)  # => 1
    # UI::LayoutMath.cycle_index(-1, 6) # => 5
    # ```
    def self.cycle_index(index : Int32, count : Int32) : Int32
      raise ArgumentError.new("count must be at least 1") if count < 1
      index % count
    end

    # The hue in degrees for item *index* when a palette cycles through
    # *count* evenly spaced hues: `mod(var(--i), count) * (360deg / count)`.
    def self.cycle_hue_degrees(index : Int32, count : Int32) : Float64
      cycle_index(index, count) * (360.0 / count)
    end

    # The sRGB color of CSS `hsl(hue saturation lightness)`, with saturation
    # and lightness from 0.0 to 1.0, so a native palette cycle matches the
    # web one.
    def self.hsl_color(hue_degrees : Float64, saturation : Float64, lightness : Float64) : UI::Color
      chroma = (1.0 - (2.0 * lightness - 1.0).abs) * saturation
      sector = (hue_degrees % 360.0) / 60.0
      second = chroma * (1.0 - ((sector % 2.0) - 1.0).abs)
      red, green, blue = case sector.floor.to_i
                         when 0 then {chroma, second, 0.0}
                         when 1 then {second, chroma, 0.0}
                         when 2 then {0.0, chroma, second}
                         when 3 then {0.0, second, chroma}
                         when 4 then {second, 0.0, chroma}
                         else        {chroma, 0.0, second}
                         end
      lift = lightness - chroma / 2.0
      UI::Color.new(r: red + lift, g: green + lift, b: blue + lift)
    end
  end
end
