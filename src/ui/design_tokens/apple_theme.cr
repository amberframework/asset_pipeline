require "json"
require "../design_tokens"

module UI::DesignTokens
  # Immutable input for a native mount. Color components are sRGB. All
  # dimensions cross the bridge in points, including each shadow layer.
  struct AppleTheme
    include JSON::Serializable

    record Paint, r : Float64, g : Float64, b : Float64, a : Float64 do
      include JSON::Serializable

      def initialize(color : Color)
        initialize(color.r, color.g, color.b, color.alpha)
      end
    end

    record Shadow, x : Float64, y : Float64, blur : Float64, color : Paint do
      include JSON::Serializable

      def initialize(layer : ShadowLevel)
        initialize(layer.offset_x * 16, layer.offset_y * 16, layer.blur * 16, Paint.new(layer.color))
      end
    end

    struct Palette
      include JSON::Serializable

      getter canvas : Paint
      getter panel : Paint
      getter raised : Paint
      getter field : Paint
      getter ink : Paint
      getter secondary : Paint
      getter muted : Paint
      getter inverse : Paint
      getter link : Paint
      getter line : Paint
      getter border : Paint
      getter error : Paint
      getter focus : Paint?
      getter primary : Paint?
      getter pressed : Paint?
      getter selection : Paint?

      def initialize(theme : ThemeColors)
        palette = theme.palette
        @canvas = Paint.new(palette.surface_canvas)
        @panel = Paint.new(palette.surface_panel)
        @raised = Paint.new(palette.surface_elevated)
        @field = Paint.new(palette.surface_sunken)
        @ink = Paint.new(palette.text_primary)
        @secondary = Paint.new(palette.text_secondary)
        @muted = Paint.new(palette.text_muted)
        @inverse = Paint.new(palette.text_inverse)
        @link = Paint.new(palette.text_link)
        @line = Paint.new(palette.border_subtle)
        @border = Paint.new(palette.border_default)
        @error = Paint.new(palette.danger)
        @focus = Paint.new(palette.border_focus) unless palette.border_focus.system_accent?
        @primary = Paint.new(palette.brand_primary) unless palette.brand_primary.system_accent?
        @pressed = Paint.new(palette.brand_primary_active) unless palette.brand_primary_active.system_accent?
        if selection = theme.selection_background
          @selection = Paint.new(selection)
        end
      end
    end

    getter light : Palette
    getter dark : Palette
    getter interface_face : String
    getter display_face : String
    getter body_size : Float64
    getter display_size : Float64
    getter field_radius : Float64
    getter card_radius : Float64
    getter surface_radius : Float64
    getter inset : Float64
    getter gap : Float64
    getter padding : Float64
    getter raised : Array(Shadow)
    getter floating : Array(Shadow)
    getter overlay : Array(Shadow)

    # Returns nil for the native system treatment, including tint-only brands.
    def self.for(tokens : Tokens) : self?
      new(tokens) if tokens.native_surfaces?
    end

    private def initialize(tokens : Tokens)
      @light = Palette.new(ThemeColors.for(tokens, :light))
      @dark = Palette.new(ThemeColors.for(tokens, :dark))
      @interface_face = tokens.type.family_sans
      @display_face = tokens.type.family_display
      @body_size = tokens.type.body.size * 16
      @display_size = tokens.type.display.size * 16
      @field_radius = tokens.radius.sm * 16
      @card_radius = tokens.radius.card * 16
      @surface_radius = tokens.radius.lg * 16
      @inset = tokens.spacing.x5 * 16
      @gap = tokens.spacing.x2 * 16
      @padding = tokens.spacing.x3 * 16
      @raised = tokens.shadow.raised.map { |layer| Shadow.new(layer) }
      @floating = tokens.shadow.floating.map { |layer| Shadow.new(layer) }
      @overlay = tokens.shadow.overlay.map { |layer| Shadow.new(layer) }
    end
  end
end
