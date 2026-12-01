# The AppKit renderer's floating label text field (BUILD_PLAN C6c, survey
# row 11): `UI::TextField` with `style: FloatingLabel` mounts
# `AppKitLeaves/AppKitFloatingLabelField.swift`, an NSView with a plain
# NSTextField for the text and layers for the box, the label and the
# underline.

{% if flag?(:macos) %}
  module UI::Native
    # The `@_cdecl` entry points of the floating label field. Each takes the
    # view a make call returned. The drive and set-error calls return an
    # `APSKDriveStatus` (1 changed, 0 another kind of view, -1 unchanged).
    @[Link(framework: "AppKit")]
    lib LibSwiftKitFloatingLabelField
      # How many numbers the timing array holds: focus in (seconds, then the
      # curve's x1, y1, x2, y2), focus out (the same five), the error colors
      # (the same five), the disabled fade (the same five), and the Reduce
      # Motion fade in seconds.
      TIMING_VALUE_COUNT = 21
      # How many numbers `apsk_floating_label_field_state` writes.
      STATE_VALUE_COUNT = 5

      # Returns a +1 retained view; each edit fires *action_token* (0 for
      # none) with the new text. *error_message* is NULL while the text is
      # valid.
      fun apsk_make_appkit_floating_label_field(label : UInt8*, text : UInt8*, error_message : UInt8*,
                                                is_secure : Int32, is_disabled : Int32, action_token : UInt64,
                                                timings : Float64*, accessibility_label : UInt8*,
                                                content_kind : Int32) : Void*
      # Moves the focus into the field (*focused* 1) or out of it (0), as the
      # person would.
      fun apsk_floating_label_field_drive_focus(view : Void*, focused : Int32) : Int32
      # Shows *message* under the field; NULL or "" clears it.
      fun apsk_floating_label_field_set_error(view : Void*, message : UInt8*) : Int32
      # Writes label floated (0 or 1), the underline's model x scale, focused
      # (0 or 1), in error (0 or 1) and the label's model scale into *out*.
      # Returns 0 when the view is not a floating label field.
      fun apsk_floating_label_field_state(view : Void*, out : Float64*) : Int32
      # Reads back the timings the field was made with into *out*
      # (TIMING_VALUE_COUNT numbers). Returns 0 for another kind of view.
      fun apsk_floating_label_field_timing(view : Void*, out : Float64*) : Int32
      # The content kind the field declares to AppKit (see
      # `floating_label_content_kind`), or -1 for another kind of view.
      fun apsk_floating_label_field_content_kind(view : Void*) : Int32
    end

    # What a floating label field holds, as the Swift field's
    # `APSKTextContentKind` raw values; AppKit reads it as the text field's
    # content type.
    enum FloatingLabelContentKind : Int32
      Undeclared      = 0
      EmailAddress    = 1
      URL             = 2
      TelephoneNumber = 3
    end
  end

  class UI::AppKit::Renderer
    # C6c row 11: the floating label field. The text value and the change
    # binding work as they do on the default field (`ActionWiring.text_binding`).
    private def visit_floating_label_field(view : UI::TextField) : Nil
      control_binding = UI::Native::ActionWiring.text_binding(view)
      action_token = control_binding ? control_binding.token : 0_u64
      timings = floating_label_timings(UI::Motion.for(@design_tokens))
      error_message = view.error_message
      error_pointer = error_message ? error_message.to_unsafe : Pointer(UInt8).null
      name = view.accessibility_label || ""
      ptr = UI::Native::LibSwiftKitFloatingLabelField.apsk_make_appkit_floating_label_field(
        view.placeholder.to_unsafe, view.text.to_unsafe, error_pointer,
        view.secure_entry ? 1 : 0, view.disabled? ? 1 : 0, action_token,
        timings.to_unsafe, name.to_unsafe, floating_label_content_kind(view).value,
      )
      handle = ObjC.owned(ptr, label: "NSView[FloatingLabelField]")
      native = NativeView.new(handle)
      native.attach_control_binding(control_binding)
      apply_common_properties(ptr, view)
      push_native(native)
    end

    # What the field holds, as the Swift field's `APSKTextContentKind` raw
    # value: AppKit reads it as the text field's content type. A field that
    # declares none is left to AppKit's AutoFill heuristic, which builds a
    # new suggestion window on every focus-in (about 8 ms more main-thread
    # work each time on macOS 27); a declared kind skips it. A secure field is
    # always a password, whatever this returns.
    private def floating_label_content_kind(view : UI::TextField) : UI::Native::FloatingLabelContentKind
      keyboard_type = view.keyboard_type
      if keyboard_type.email_address?
        UI::Native::FloatingLabelContentKind::EmailAddress
      elsif keyboard_type.url?
        UI::Native::FloatingLabelContentKind::URL
      elsif keyboard_type.phone_pad?
        UI::Native::FloatingLabelContentKind::TelephoneNumber
      else
        UI::Native::FloatingLabelContentKind::Undeclared
      end
    end

    # The timing array the Swift field reads, from the motion tokens: focus
    # in on `ease-out` over `duration-fast`, focus out on `ease-standard`
    # over `duration-instant`, the error colors on `ease-out` over
    # `duration-fast`, the disabled fade on `ease-standard` over
    # `duration-fast`, and the Reduce Motion cross-fade.
    private def floating_label_timings(motion : UI::Motion) : Array(Float64)
      list_of_values = [] of Float64
      {
        {motion.duration_fast, motion.ease_out},
        {motion.duration_instant, motion.ease_standard},
        {motion.duration_fast, motion.ease_out},
        {motion.duration_fast, motion.ease_standard},
      }.each do |duration, curve|
        list_of_values.push(duration.total_seconds, curve.x1, curve.y1, curve.x2, curve.y2)
      end
      list_of_values << motion.duration_reduced_motion.total_seconds
      list_of_values
    end
  end
{% end %}
