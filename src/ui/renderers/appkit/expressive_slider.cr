# The AppKit renderer's expressive slider (effect survey row 62, BUILD_PLAN
# C6c): a layer-drawn `NSControl` whose release runs the slider's action
# once, with the native action phases (busy, error, revert).

{% if flag?(:macos) %}
  require "../../native/expressive_slider_bridge"

  class UI::AppKit::Renderer
    private def visit_expressive_slider(view : UI::Slider) : Nil
      binding = UI::Native::ActionWiring.slider_binding(view)
      action_token = binding ? binding.token : 0_u64
      motion = UI::Motion.for(@design_tokens)
      press_in = motion.spring_interactive
      snap = motion.spring_snappy
      revert = motion.spring_smooth
      name = view.accessibility_label || view.label
      out_x1, out_y1, out_x2, out_y2 = motion.ease_out.control_points
      standard_x1, standard_y1, standard_x2, standard_y2 = motion.ease_standard.control_points

      state_slot = Pointer(Void).null
      ptr = UI::Native::LibSwiftKitExpressiveSlider.apsk_make_expressive_slider(
        view.value, view.minimum, view.maximum, view.step,
        view.label.to_unsafe, name.to_unsafe, view.disabled? ? 1 : 0, action_token,
        press_in.response_seconds, press_in.damping_fraction,
        snap.response_seconds, snap.damping_fraction,
        revert.response_seconds, revert.damping_fraction,
        motion.duration_fast.total_seconds, motion.duration_slow.total_seconds,
        motion.duration_reduced_motion.total_seconds,
        out_x1, out_y1, out_x2, out_y2, standard_x1, standard_y1, standard_x2, standard_y2,
        pointerof(state_slot))
      handle = ObjC.owned(ptr, label: "NSView[ExpressiveSlider]")
      unless state_slot.null?
        handle.state_handle = state_slot
        view.swiftkit_state_handle = state_slot
        UI::Native::ActionWiring.enable_phases(view, state_slot)
      end
      native = NativeView.new(handle)
      native.attach_control_binding(binding)
      push_native(native)
    end
  end
{% end %}
