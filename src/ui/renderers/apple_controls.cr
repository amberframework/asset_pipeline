require "../design_tokens/apple_theme"
require "../native/native_view"
require "../native/swiftkit_bridge"

# Shared implementation of the two Apple visitors. Each call mounts one
# native control. Child pointers come from the ordinary renderer traversal,
# and each child keeps its native handle and registered callbacks.
module UI::Native::AppleControls
  private def mount_control(view : UI::View, properties : NamedTuple, children = [] of UI::View, token = 0_u64, secondary = 0_u64) : Nil
    natives = [] of UI::NativeView
    children.each do |child|
      next if child.hidden
      native = render_detached(child) || raise UI::RenderError.new("Child produced no native handle")
      natives << native
    end
    pointers = natives.map(&.handle.ptr!)
    description = {
      kind: view.class.name.split("::").last, role: view.presentation.to_s,
      identity: view.id, name: view.accessibility_label, hint: view.accessibility_hint,
      gap: view.spacing_step.try(&.value), flexible: view.expand_vertical,
      fill: view.fill_horizontal,
    }.merge(properties).to_json
    ptr = LibSwiftKitBridge.apsk_brand_control(description.to_unsafe, pointers.to_unsafe, pointers.size.to_u32, token, secondary)
    raise UI::RenderError.new("SwiftKit rejected #{view.class}") if ptr.null?
    native = UI::NativeView.new(UI::ObjC.owned(ptr, label: view.class.name), natives)
    native.track_callback_id(token) unless token.zero?
    native.track_callback_id(secondary) unless secondary.zero?
    push_native(native)
  rescue ex
    natives.try(&.each(&.teardown!))
    UI::CallbackRegistry.unregister(token) unless token.zero?
    UI::CallbackRegistry.unregister(secondary) unless secondary.zero?
    raise ex
  end

  private def tap_token(action : Proc(Nil)?) : UInt64
    action ? UI::CallbackRegistry.register(action) : 0_u64
  end

  private def change_token(action : Proc(Int32, Nil)?) : UInt64
    action ? UI::CallbackRegistry.register_action_with_value { |value| action.call(value.to_i) } : 0_u64
  end

  private def children_of(content : UI::View?) : Array(UI::View)
    content ? [content] of UI::View : [] of UI::View
  end

  private def mount_stack(view : UI::HStack | UI::VStack | UI::ZStack) : Nil
    spacing = view.is_a?(UI::ZStack) ? 0.0 : view.spacing
    mount_control(view, {alignment: view.alignment.to_s, spacing: spacing, equal: view.is_a?(UI::HStack) && view.fill_equally?}, view.children)
  end

  private def mount_editor(view : UI::TextField | UI::SecureField | UI::SearchField | UI::TextArea) : Nil
    token = view.on_change.try { |callback| UI::CallbackRegistry.register_string(callback) } || 0_u64
    if view.is_a?(UI::TextArea)
      limit = view.character_limit
      helper = view.helper_text
    end
    error = view.error_message if view.is_a?(UI::TextField)
    mount_control(view, {text: view.text, placeholder: view.placeholder, limit: limit, message: helper, error: error}, token: token)
  end

  private def mount_range(view : UI::Stepper | UI::Slider) : Nil
    token = view.on_change.try { |callback| UI::CallbackRegistry.register_float(callback) } || 0_u64
    if view.is_a?(UI::Slider)
      step = view.step
      ticks = view.tick_labels
      knob = view.knob_icon.try { |icon| UI::Icon.new(icon).sprite_name }
    else
      step = view.step_value
    end
    mount_control(view, {text: view.label, value: view.value, minimum: view.minimum, maximum: view.maximum, step: step, icon: knob, labels: ticks}, token: token)
  end

  private def mount_tabs(view : UI::TabView) : Nil
    labels = view.tabs.map(&.label)
    icons = view.tabs.map { |tab| tab.icon || "" }
    mount_control(view, {labels: labels, icons: icons, index: view.selected_index}, children_of(view.current_content), change_token(view.on_change))
  end

  private def mount_toggle(view : UI::Toggle) : Nil
    token = 0_u64
    if callback = view.on_change
      token = UI::CallbackRegistry.register_action_with_value { |value| callback.call(value != 0) }
    end
    mount_control(view, {text: view.label, checked: view.is_on, disabled: view.disabled}, token: token)
  end
end
