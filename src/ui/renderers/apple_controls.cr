require "../design_tokens/apple_theme"
require "../native/native_view"
require "../native/swiftkit_bridge"

# Shared implementation of the two Apple visitors. Each call mounts one
# native control. Child pointers come from the ordinary renderer traversal,
# and each child keeps its native handle and registered callbacks.
module UI::Native::AppleControls
  # Native controls share property conversion, child ownership and callbacks.
  # Each platform visitor opts in with super only when the brand supplies
  # component roles. Otherwise its ordinary renderer is unchanged.
  def visit(view : UI::Skeleton) : Nil
    return super unless @design_tokens.component_palette
    mount_control(view, {style: view.shape.to_s, minimum: view.width, maximum: view.displayed_height})
  end

  def visit(view : UI::Label) : Nil
    mount_control(view, {text: view.text, icon: view.glyph.try { |icon| UI::Icon.new(icon).sprite_name }, emphasis: view.emphasis, alignment: view.text_alignment.to_s})
  end

  def visit(view : UI::Button) : Nil
    mount_control(view, {text: view.label, icon: view.symbol, style: view.style.to_s, destructive: view.role == :destructive, disabled: view.disabled, badge: view.badge}, token: tap_token(view.on_tap))
  end

  def visit(view : UI::VStack) : Nil
    mount_stack(view)
  end

  def visit(view : UI::HStack) : Nil
    mount_stack(view)
  end

  def visit(view : UI::ZStack) : Nil
    mount_stack(view)
  end

  def visit(view : UI::Image) : Nil
    mount_control(view, {image: view.source})
  end

  def visit(view : UI::TextField) : Nil
    mount_editor(view)
  end

  def visit(view : UI::ScrollView) : Nil
    mount_control(view, {vertical: view.scroll_vertical}, children_of(view.content))
  end

  def visit(view : UI::Spacer) : Nil
    mount_control(view, {minimum: view.min_length})
  end

  def visit(view : UI::Toggle) : Nil
    mount_toggle(view)
  end

  def visit(view : UI::Slider) : Nil
    mount_range(view)
  end

  def visit(view : UI::NavigationStack) : Nil
    mount_control(view, {text: view.title, bar: view.shows_navigation_bar}, children_of(view.current_view))
  end

  def visit(view : UI::TabView) : Nil
    mount_tabs(view)
  end

  def visit(view : UI::IconButton) : Nil
    mount_control(view, {text: view.label, icon: view.icon, disabled: view.disabled}, token: tap_token(view.on_tap))
  end

  def visit(view : UI::SecureField) : Nil
    mount_editor(view)
  end

  def visit(view : UI::Stepper) : Nil
    mount_range(view)
  end

  def visit(view : UI::SegmentedControl) : Nil
    mount_control(view, {labels: view.segments, icons: view.segment_icons.map { |icon| UI::Icon.new(icon).sprite_name }, index: view.selected_index}, token: change_token(view.on_change))
  end

  def visit(view : UI::SearchField) : Nil
    mount_editor(view)
  end

  def visit(view : UI::TextArea) : Nil
    mount_editor(view)
  end

  def visit(view : UI::Grid) : Nil
    mount_control(view, {columns: view.column_count, spacing: view.column_spacing, rowSpacing: view.row_spacing}, view.children.flatten)
  end

  def visit(view : UI::NavigationSplitView) : Nil
    mount_control(view, {sidebar: view.shows_sidebar, minimum: view.sidebar_width}, [view.shows_sidebar ? view.sidebar : nil, view.content, view.detail].compact)
  end

  def visit(view : UI::Sheet) : Nil
    mount_control(view, {visible: view.is_presented}, children_of(view.content), tap_token(view.on_dismiss))
  end

  def visit(view : UI::ConfirmationDialog) : Nil
    mount_control(view, {visible: view.is_presented, text: view.title, message: view.message, destructive: view.confirm_style == :destructive, labels: [view.cancel_label, view.confirm_label]}, token: tap_token(view.on_confirm), secondary: tap_token(view.on_cancel))
  end

  def visit(view : UI::Card) : Nil
    mount_control(view, {folded: view.folded?, text: view.title}, children_of(view.content), tap_token(view.on_tap))
  end

  def visit(view : UI::Divider) : Nil
    mount_control(view, {vertical: view.orientation == :vertical})
  end

  def visit(view : UI::Avatar) : Nil
    mount_control(view, {image: view.image_source, text: view.initials, minimum: view.diameter})
  end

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
