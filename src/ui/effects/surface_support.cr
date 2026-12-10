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
        # The same four pieces for one face of the surface (*face*: 0
        # resting, 1 hovered, 2 pressed). A hovered or pressed face is drawn
        # beside the resting face and starts hidden; `UI::Button`'s
        # `hovered_surface_style` and `pressed_surface_style` draw here.
        fun apsk_surface_face_set_fill(layer : Void*, face : Int32, color : Void*)
        fun apsk_surface_face_set_gradient(layer : Void*, face : Int32, list_of_colors : Void**, list_of_positions : Float64*,
                                           count : Int32, angle_degrees : Float64)
        fun apsk_surface_face_add_drop_shadow(layer : Void*, face : Int32, color : Void*, offset_x : Float64, offset_y : Float64, blur_radius : Float64)
        fun apsk_surface_face_add_inner_shadow(layer : Void*, face : Int32, color : Void*, offset_x : Float64, offset_y : Float64, blur_radius : Float64)
        # How many layers one face draws with; 0 when it has none. Specs use it.
        fun apsk_surface_face_drawn_layer_count(layer : Void*, face : Int32) : Int32
        {% if flag?(:macos) %}
          # Attaches a view's hover, press and preview look
          # (`APSKSurfaceInteraction.swift`) to the layer that holds its
          # surface faces: *feedback* and *preview_state* are the values of
          # `UI::InteractionFeedback` and `UI::PreviewState`.
          fun apsk_surface_interaction_attach(layer : Void*, feedback : Int32, preview_state : Int32, is_disabled : Int32)
          # Takes the look off *layer* and shows its resting face.
          fun apsk_surface_interaction_detach(layer : Void*)
          # The control was enabled or disabled; a disabled one rests.
          fun apsk_surface_interaction_set_disabled(layer : Void*, is_disabled : Int32)
          # Spec hooks: set the pointer flags the look follows, read what it
          # shows (7 values, see the Swift entry point), and whether a face
          # shows.
          fun apsk_surface_interaction_simulate(layer : Void*, is_hovered : Int32, is_pressed : Int32)
          fun apsk_surface_interaction_probe(layer : Void*, values : Float64*) : Int32
          fun apsk_surface_face_is_shown(layer : Void*, face : Int32) : Int32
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

    # A view's hover, press and preview looks on AppKit
    # (`UI::View#interaction_feedback`, `#preview_state`, and a button's
    # hovered and pressed surface styles), drawn by
    # `APSKSurfaceInteraction.swift` on the layer that holds the view's
    # surface faces. The renderers reach it after a view's visit
    # (`UI::Effect::NativeRendererHook`) and when a patch sets new surface
    # values (`UI::AppKit::Renderer#restyle_surface`). UIKit has no hover
    # and draws none of it yet.
    module SurfaceInteraction
      # Attaches *view*'s look to *native_view*'s layer and has it follow
      # the control (hover from a tracking area, pressed, focus and disabled
      # from *state_handle* when the control has one), or takes an earlier
      # look off when *view* sets none.
      def self.attach(native_view : Void*, view : UI::View, state_handle : Void* = Pointer(Void).null) : Nil
        {% if flag?(:macos) %}
          layer = UI::Effect::LibSwiftKitEffects.apsk_effect_host_layer(native_view)
          return if layer.null?
          unless view.has_interaction_states?
            LibSwiftKitSurface.apsk_surface_interaction_detach(layer)
            return
          end
          LibSwiftKitSurface.apsk_surface_interaction_attach(layer, view.interaction_feedback.value,
            view.preview_state.value, disabled?(view) ? 1 : 0)
          UI::Effect::LibSwiftKitEffects.apsk_effect_observe_control(native_view, layer, state_handle)
        {% end %}
      end

      # Tells the look on *native_view* that the control was enabled or
      # disabled; a disabled control rests.
      def self.update_disabled(native_view : Void*, is_disabled : Bool) : Nil
        {% if flag?(:macos) %}
          layer = UI::Effect::LibSwiftKitEffects.apsk_effect_host_layer(native_view)
          return if layer.null?
          LibSwiftKitSurface.apsk_surface_interaction_set_disabled(layer, is_disabled ? 1 : 0)
        {% end %}
      end

      # Whether the control is disabled, for the kinds of view that can be.
      def self.disabled?(view : UI::View) : Bool
        if view.is_a?(UI::Button) || view.is_a?(UI::Toggle)
          view.disabled
        else
          false
        end
      end
    end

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
