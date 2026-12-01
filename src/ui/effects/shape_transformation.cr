require "./busy_loop"

module UI
  module Effects
    {% if flag?(:macos) || flag?(:ios) %}
      # The `@_cdecl` entry points of the transformation
      # (`Sources/AssetPipelineSwiftKit/Effects/ShapeTransformation.swift`).
      # The spring is a response and a damping fraction, curves their four
      # cubic Bézier control points, times in seconds, all from the motion
      # tokens.
      @[Link(framework: "QuartzCore")]
      lib LibSwiftKitShapeTransformation
        fun apsk_effect_shape_transformation_attach(layer : Void*, pill_diameter : Float64, rest_corner_radius : Float64,
                                                    pops_on_success : Int32,
                                                    morph_response : Float64, morph_damping_fraction : Float64,
                                                    fade_seconds : Float64, rest_fade_seconds : Float64,
                                                    sx1 : Float64, sy1 : Float64, sx2 : Float64, sy2 : Float64,
                                                    ox1 : Float64, oy1 : Float64, ox2 : Float64, oy2 : Float64,
                                                    reduced_motion_seconds : Float64,
                                                    draw_response : Float64, draw_damping_fraction : Float64,
                                                    success_light : Float64*, success_dark : Float64*,
                                                    error_light : Float64*, error_dark : Float64*)
        # The shape the mask shows on *layer*: 0 the full button, 1 the
        # pill; -1 when none is attached.
        fun apsk_effect_shape_transformation_shape(layer : Void*) : Int32
        # The width of the mask's model path in points; -1 when none is
        # attached.
        fun apsk_effect_shape_transformation_mask_width(layer : Void*) : Float64
        # The glyph on the pill: 0 none, 1 the check, 2 the error mark; -1
        # when none is attached.
        fun apsk_effect_shape_transformation_glyph(layer : Void*) : Int32
        # One timing argument passed at attach (0 the morph's response, 1
        # its damping fraction, 2 the fade, 3 the fade back to rest, 4 the
        # Reduce Motion fade, 5 and 6 the check's draw-in spring); -1 when
        # none is attached.
        fun apsk_effect_shape_transformation_timing(layer : Void*, index : Int32) : Float64
      end
    {% end %}

    # One button turns into a round busy pill while its action runs, pops
    # into a check mark on success (or takes the error color and mark on a
    # failure), and grows back to the full button at rest: the catalog's
    # Transformations item (catalog and lane number 79).
    #
    # ```
    # UI::Button.new("Save") { save_document }.with_effect(UI::Effects::ShapeTransformation.new)
    # UI::Button.new("Pay", action: pay).with_effect(UI::Effects::ShapeTransformation.new(rest_corner_radius: 22.0))
    # ```
    #
    # The control keeps its size in every state: the view's frame never
    # animates, only the layer's mask, corner radius and contents move.
    #
    # Timing, all from the motion tokens:
    # - rest to busy (after the timing table's 80 ms `delay-busy`, held at
    #   least `hold-busy-min`): the shape closes from the full rounded
    #   rectangle to a centered circle as tall as the button on
    #   `spring-snappy`, while the label cross-fades to the spinner over
    #   `duration-fast` on `ease-standard`;
    # - busy to success: the circle takes the success color over
    #   `duration-fast` on `ease-out` and pops from 0.92 to 1 on
    #   `spring-snappy`, both in the success window; the check draws itself
    #   in on `spring-smooth`, the timing table's curve for the check;
    # - busy to error: the circle takes the error color with the error mark
    #   over `duration-fast` on `ease-out`, and the button's own error
    #   message shows under it;
    # - back to rest: after `hold-success` the shape opens on `spring-snappy`
    #   and the label cross-fades back over `duration-base` on
    #   `ease-standard`; after an error (on the next press) the fade takes
    #   `duration-fast`, inside the timing table's 200 ms maximum.
    #
    # The success and error colors are the design tokens' `success` and
    # `danger` roles, in the light and dark palettes (`--ap-color-success` and
    # `--ap-color-danger` on the web); natively the effect picks the one for
    # the appearance the app shows.
    #
    # Under Reduce Motion each shape change is the 100 ms cross-fade between
    # the full and the pill look, with no spring and no pop.
    struct ShapeTransformation < UI::Effect
      runs_on :render_server

      PILL_DIAMETER_RANGE      = 16.0..96.0
      REST_CORNER_RADIUS_RANGE = 0.0..48.0
      # The pill's diameter on the web when none is given: the button's
      # minimum height, the 44-point touch target the web renderer writes.
      WEB_DEFAULT_PILL_DIAMETER = 44.0

      # The pill's diameter in points; nil makes the circle as tall as the
      # button (natively its measured height, on the web its 44-point
      # minimum height).
      getter pill_diameter : Float64?
      # The corner radius of the full button at rest, in points.
      getter rest_corner_radius : Float64
      # Whether the circle pops from 0.92 to 1 on success.
      getter? pops_on_success : Bool
      # The motion tokens the native timing reads.
      getter motion : UI::Motion
      # The success color in the light and dark palettes.
      getter success_color_light : UI::DesignTokens::Color
      getter success_color_dark : UI::DesignTokens::Color
      # The error (`danger`) color in the light and dark palettes.
      getter error_color_light : UI::DesignTokens::Color
      getter error_color_dark : UI::DesignTokens::Color

      def initialize(@pill_diameter : Float64? = nil, @rest_corner_radius : Float64 = 8.0,
                     @pops_on_success : Bool = true, @motion : UI::Motion = UI::Motion.default,
                     tokens : UI::DesignTokens::Tokens = UI::DesignTokens::Tokens.default)
        @success_color_light = tokens.colors_light.success
        @success_color_dark = tokens.colors_dark.success
        @error_color_light = tokens.colors_light.danger
        @error_color_dark = tokens.colors_dark.danger
        if diameter = @pill_diameter
          unless PILL_DIAMETER_RANGE.includes?(diameter)
            raise InvalidOptionError.new("ShapeTransformation pill_diameter must be #{PILL_DIAMETER_RANGE.begin} to #{PILL_DIAMETER_RANGE.end} points, got #{diameter}")
          end
        end
        unless REST_CORNER_RADIUS_RANGE.includes?(@rest_corner_radius)
          raise InvalidOptionError.new("ShapeTransformation rest_corner_radius must be #{REST_CORNER_RADIUS_RANGE.begin} to #{REST_CORNER_RADIUS_RANGE.end} points, got #{@rest_corner_radius}")
        end
      end

      def web_attributes : UI::Effect::WebAttributes
        half = (pill_diameter || WEB_DEFAULT_PILL_DIAMETER) / 2
        UI::Effect::WebAttributes.new("shape-transformation", [
          UI::Effect::CustomProperty.new("--ap-morph-half", "#{half.round(2)}px"),
          UI::Effect::CustomProperty.new("--ap-morph-radius", "#{rest_corner_radius.round(2)}px"),
        ], [
          UI::Effect::DataAttribute.new("data-ap-morph-pop", pops_on_success? ? "pop" : "still"),
        ], pseudo_element: UI::Effect::PseudoElement::After, clips_host: true)
      end

      def attach_native(layer : Void*) : Nil
        {% if flag?(:macos) || flag?(:ios) %}
          spring = motion.spring_snappy
          draw = motion.spring_smooth
          # Locals, so each pointer below stays valid for the call.
          success_light = ShapeTransformation.components(success_color_light)
          success_dark = ShapeTransformation.components(success_color_dark)
          error_light = ShapeTransformation.components(error_color_light)
          error_dark = ShapeTransformation.components(error_color_dark)
          sx1, sy1, sx2, sy2 = motion.ease_standard.control_points
          ox1, oy1, ox2, oy2 = motion.ease_out.control_points
          # 0 asks Swift for a circle as tall as the button.
          diameter = pill_diameter || 0.0
          LibSwiftKitShapeTransformation.apsk_effect_shape_transformation_attach(layer, diameter, rest_corner_radius,
            pops_on_success? ? 1 : 0,
            spring.response_seconds, spring.damping_fraction,
            motion.duration_fast.total_seconds, motion.duration_base.total_seconds,
            sx1, sy1, sx2, sy2, ox1, oy1, ox2, oy2,
            motion.duration_reduced_motion.total_seconds,
            draw.response_seconds, draw.damping_fraction,
            success_light.to_unsafe, success_dark.to_unsafe,
            error_light.to_unsafe, error_dark.to_unsafe)
        {% end %}
      end

      # The four sRGB components (red, green, blue, alpha) of *color*, as the
      # Swift entry point reads them.
      protected def self.components(color : UI::DesignTokens::Color) : StaticArray(Float64, 4)
        StaticArray[color.r, color.g, color.b, color.alpha]
      end

      def reduced_motion_form : UI::Effect::ReducedMotionForm
        UI::Effect::ReducedMotionForm::CrossFade
      end

      def linux_fallback : UI::Effect::LinuxFallback
        UI::Effect::LinuxFallback.new(
          static_look: "the button keeps its shape; the spinner, check mark and error mark show in the label's place",
          gtk_technique: "a GtkSnapshot rounded clip whose width and radius move on an AdwSpringAnimation, with the label in a GtkStack cross-fade")
      end
    end
  end
end
