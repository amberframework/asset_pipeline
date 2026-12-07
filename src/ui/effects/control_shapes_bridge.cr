# The SwiftKit entry points of the control-shape effects (BUILD_PLAN C6b).

module UI
  module Effects
    {% if flag?(:macos) || flag?(:ios) %}
      # The `@_cdecl` entry points of the control-shape effects
      # (`Sources/AssetPipelineSwiftKit/Effects/PressSqueeze.swift` and
      # `LitButton.swift`). Springs are a response and a damping fraction,
      # curves their four cubic Bézier control points, times in seconds,
      # all from the motion tokens.
      @[Link(framework: "QuartzCore")]
      lib LibSwiftKitControlShapes
        fun apsk_effect_press_squeeze_attach(layer : Void*, scale : Float64,
                                             press_in_response : Float64, press_in_damping_fraction : Float64,
                                             release_response : Float64, release_damping_fraction : Float64,
                                             reduced_motion_seconds : Float64)
        fun apsk_effect_lit_button_attach(layer : Void*,
                                          has_color : Int32, r : Float64, g : Float64, b : Float64, a : Float64,
                                          corner_radius : Float64,
                                          press_in_response : Float64, press_in_damping_fraction : Float64,
                                          release_response : Float64, release_damping_fraction : Float64,
                                          release_fade_seconds : Float64, x1 : Float64, y1 : Float64, x2 : Float64, y2 : Float64,
                                          reduced_motion_seconds : Float64)
        # The press squeeze's current scale on *layer* (the model value: 1
        # at rest), or -1 when none is attached. Specs and the gates use it.
        fun apsk_effect_press_squeeze_scale(layer : Void*) : Float64
        # 1 when the lit button on *layer* shows its pressed look, 0 when
        # it shows its rest look, -1 when none is attached.
        fun apsk_effect_lit_button_is_pressed(layer : Void*) : Int32
        # How many numbers each timing read-back writes.
        LIT_BUTTON_TIMING_VALUE_COUNT    = 10
        PRESS_SQUEEZE_TIMING_VALUE_COUNT =  6
        # Reads back the lit button's timings into *out*, in the attach
        # call's order (press-in spring, release spring, release fade seconds
        # and curve, Reduce Motion seconds). Returns the count written, or 0
        # when none is attached. Specs use it.
        fun apsk_effect_lit_button_timing(layer : Void*, out : Float64*) : Int32
        # Reads back the press squeeze's scale and timings into *out*, in the
        # attach call's order. Returns the count written, or 0 when none is
        # attached. Specs use it.
        fun apsk_effect_press_squeeze_timing(layer : Void*, out : Float64*) : Int32
      end
    {% end %}
  end
end
