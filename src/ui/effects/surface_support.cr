# Shared pieces of the surface effects (BUILD_PLAN C5): the option error, the
# color and number forms their web attributes use, and the SwiftKit entry
# points that draw a view's surface style.

module UI
  module Effects
    {% if flag?(:macos) || flag?(:ios) %}
      # The `@_cdecl` entry points of a view's surface style
      # (`Sources/AssetPipelineSwiftKit/Effects/SurfaceStyle.swift`): the
      # fill, gradient and shadows behind `UI::View#background_fill_color`,
      # `#linear_gradient`, `#list_of_drop_shadows` and
      # `#list_of_inner_shadows`. They share their gradient and shadow
      # drawing with the lit button (`APSKSurfaceDrawing.swift`). *layer* is
      # the view's CALayer and every color a CGColor.
      @[Link(framework: "QuartzCore")]
      lib LibSwiftKitSurface
        fun apsk_surface_set_fill(layer : Void*, color : Void*)
        # *count* colors at *count* positions (0 to 1) along a line at
        # *angle_degrees*, counted as CSS does.
        fun apsk_surface_set_gradient(layer : Void*, list_of_colors : Void**, list_of_positions : Float64*,
                                      count : Int32, angle_degrees : Float64)
        # Offsets in points on screen (+y down); *blur_radius* as CSS counts it.
        fun apsk_surface_add_drop_shadow(layer : Void*, color : Void*, offset_x : Float64, offset_y : Float64, blur_radius : Float64)
        fun apsk_surface_add_inner_shadow(layer : Void*, color : Void*, offset_x : Float64, offset_y : Float64, blur_radius : Float64)
        # How many layers the surface style on *layer* draws with (fill,
        # gradient, one per shadow); 0 when it has none. Specs use it.
        fun apsk_surface_drawn_layer_count(layer : Void*) : Int32
        # Takes every piece of the surface style on *layer* off, for a patch
        # that sets new surface values.
        fun apsk_surface_clear(layer : Void*)
        # Cuts *layer* to a `UI::TabShape` outline, numbered as the enum
        # numbers it (`APSKTabOutline.swift`); Flush takes no mask.
        fun apsk_surface_set_tab_outline(layer : Void*, kind : Int32)
        # The tab outline kind on *layer*, or -1 when it has none. Specs use it.
        fun apsk_surface_tab_outline_kind(layer : Void*) : Int32
        {% if flag?(:macos) %}
          # The view to draw a surface on for a control (+1, consumed): the
          # control itself when it draws nothing of its own, else a backing
          # view that holds it. Returns +1.
          fun apsk_surface_host_for_view(view : Void*) : Void*
          # 1 when a surface can be drawn on the view itself, so a patch can
          # set new surface values on it in place.
          fun apsk_surface_can_host(view : Void*) : Int32
          # The control a backing view holds, or the view itself when it is
          # not a backing view. Not retained.
          fun apsk_surface_content_view(view : Void*) : Void*
        {% end %}
      end
    {% end %}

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
