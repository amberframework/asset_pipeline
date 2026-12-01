# The SwiftKit entry points of the expressive slider (effect survey row 62,
# BUILD_PLAN C6c): `Sources/AssetPipelineSwiftKit/AppKitLeaves/AppKitExpressiveSlider.swift`.

{% if flag?(:macos) %}
  module UI::Native
    # :nodoc:
    # Springs are a response and a damping fraction, curves their four cubic
    # Bezier control points, times in seconds, all from the motion tokens
    # (`UI::Motion`).
    @[Link(framework: "QuartzCore")]
    lib LibSwiftKitExpressiveSlider
      # Builds the slider; writes a +1 retained state through *out_state*
      # and returns a +1 retained view.
      fun apsk_make_expressive_slider(value : Float64, minimum : Float64, maximum : Float64, step : Float64,
                                      label : UInt8*, name : UInt8*, is_disabled : Int32, action_token : UInt64,
                                      press_in_response : Float64, press_in_damping_fraction : Float64,
                                      snap_response : Float64, snap_damping_fraction : Float64,
                                      revert_response : Float64, revert_damping_fraction : Float64,
                                      release_seconds : Float64, revert_window_seconds : Float64,
                                      reduced_motion_seconds : Float64,
                                      ease_out_x1 : Float64, ease_out_y1 : Float64, ease_out_x2 : Float64, ease_out_y2 : Float64,
                                      ease_standard_x1 : Float64, ease_standard_y1 : Float64, ease_standard_x2 : Float64, ease_standard_y2 : Float64,
                                      out_state : Void**) : Void*
      # Commits *value* as a release would: 1 committed, -1 refused, 0 when
      # *view* is another kind of view (`TapLatencyProbe::EffectRow::DriveStatus`).
      fun apsk_expressive_slider_commit(view : Void*, value : Float64) : Int32
      # The slider's value, or NaN for another kind of view.
      fun apsk_expressive_slider_value(view : Void*) : Float64
      # The handle's width (4 at rest, 2 while pressed), or -1.
      fun apsk_expressive_slider_handle_width(view : Void*) : Float64
      # The handle's center x where it ends (its model layer), or -1.
      fun apsk_expressive_slider_handle_model_x(view : Void*) : Float64
      # The handle's center x as drawn now (its presentation layer), or -1.
      fun apsk_expressive_slider_handle_presented_x(view : Void*) : Float64
    end
  end
{% end %}
