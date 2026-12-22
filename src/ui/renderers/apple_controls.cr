require "../design_tokens/apple_theme"
require "../patch_diff"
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
    mount_control(view)
  end

  {% for type in [UI::Label, UI::Button, UI::VStack, UI::HStack, UI::ZStack, UI::Image, UI::TextField, UI::ScrollView, UI::Spacer, UI::Toggle, UI::Slider, UI::NavigationStack, UI::TabView, UI::IconButton, UI::SecureField, UI::Stepper, UI::SegmentedControl, UI::SearchField, UI::TextArea, UI::Grid, UI::NavigationSplitView, UI::Sheet, UI::ConfirmationDialog, UI::Card, UI::Divider, UI::Avatar] %}
    # Mounts one branded component through the shared visitor.
    def visit(view : {{ type }}) : Nil
      mount_control(view)
    end
  {% end %}

  private def mount_control(view : UI::View) : Nil
    inputs = UI::Native::AppleControlInputs.describe(view)
    natives = [] of UI::NativeView
    inputs.list_of_children.each do |child|
      native = render_detached(child) || raise UI::RenderError.new("Child produced no native handle")
      natives << native
    end
    binding = UI::Native::AppleControlBinding.new(view, inputs)
    pointers = natives.map(&.handle.ptr!)
    ptr = LibSwiftKitBridge.apsk_brand_control(inputs.properties.to_unsafe, pointers.to_unsafe, pointers.size.to_u32, binding.token, binding.secondary)
    raise UI::RenderError.new("SwiftKit rejected #{view.class}") if ptr.null?
    native = UI::NativeView.new(UI::ObjC.owned(ptr, label: view.class.name), natives)
    native.attach_control_binding(binding)
    native.track_callback_id(binding.secondary) unless binding.secondary.zero?
    push_native(native)
  rescue ex
    natives.try(&.each(&.teardown!))
    if binding
      UI::CallbackRegistry.unregister(binding.token) unless binding.token.zero?
      UI::CallbackRegistry.unregister(binding.secondary) unless binding.secondary.zero?
    end
    raise ex
  end
end

# Both visitors and the mounted diff use the exact same projection. A grid
# mounts flat cells, a tab mounts just its current body, and hidden children
# occupy no native slot.
struct UI::Native::AppleControlInputs
  getter properties : String
  getter list_of_children : Array(UI::View)

  @native_slots : Array(UInt32?)?

  # Pairs the encoded options with the visible children in mount order.
  def initialize(@properties : String, @list_of_children : Array(UI::View))
    if @list_of_children.any?(&.hidden)
      visible = [] of UI::View
      @native_slots = @list_of_children.map do |child|
        next if child.hidden
        slot = visible.size.to_u32
        visible << child
        slot
      end
      @list_of_children = visible
    end
  end

  # True when one or more logical children were omitted as hidden slots.
  def has_hidden_children? : Bool
    !@native_slots.nil?
  end

  # Maps a logical patch path to a mounted child. Hidden slots have no handle.
  def native_index(index : UInt32) : UInt32?
    if slots = @native_slots
      slots[index]? if index < slots.size
    elsif index < @list_of_children.size
      index
    end
  end

  # Projects the native properties and visible children of one node.
  def self.describe(view : UI::View) : self
    case view
    when UI::Skeleton
      describe_control(ComponentOptions.new(view, style: view.shape.to_s, minimum: view.width, maximum: view.displayed_height))
    when UI::Label
      describe_control(ComponentOptions.new(view, text: view.displayed_text, icon: view.glyph.try { |icon| UI::Icon.new(icon).sprite_name }, emphasis: view.emphasis, alignment: view.text_alignment.to_s))
    when UI::Image
      describe_control(ComponentOptions.new(view, image: view.source))
    when UI::Avatar
      describe_control(ComponentOptions.new(view, image: view.image_source, text: view.initials, minimum: view.diameter))
    when UI::Spacer
      describe_control(ComponentOptions.new(view, minimum: view.min_length))
    when UI::Divider
      describe_control(ComponentOptions.new(view, vertical: view.orientation == :vertical))
    when UI::Button
      describe_control(ComponentOptions.new(view, text: view.label, icon: view.symbol, style: view.style.to_s, destructive: view.role == :destructive, disabled: view.disabled, badge: view.badge))
    when UI::IconButton
      describe_control(ComponentOptions.new(view, text: view.label, icon: view.icon, disabled: view.disabled))
    else
      describe_input(view)
    end
  end

  private def self.describe_input(view : UI::View) : self
    case view
    when UI::TextField
      describe_editor(view)
    when UI::SecureField
      describe_editor(view)
    when UI::TextArea
      describe_editor(view)
    when UI::SearchField
      describe_editor(view)
    when UI::SegmentedControl
      unless view.segment_icons.empty?
        raise ArgumentError.new("Expected one icon per segment") unless view.segment_icons.size == view.segments.size
        icons = view.segment_icons.map { |icon| UI::Icon.new(icon).sprite_name }
      end
      describe_control(ComponentOptions.new(view, labels: view.segments, icons: icons, index: view.selected_index.to_u16))
    when UI::Slider
      describe_range(view)
    when UI::Stepper
      describe_range(view)
    when UI::Toggle
      describe_toggle(view)
    when UI::ConfirmationDialog
      describe_control(ComponentOptions.new(view, visible: view.is_presented, text: view.title, message: view.message, destructive: view.confirm_style == :destructive, labels: [view.cancel_label, view.confirm_label]))
    else
      describe_container(view)
    end
  end

  private def self.describe_container(view : UI::View) : self
    case view
    when UI::VStack
      describe_stack(view)
    when UI::HStack
      describe_stack(view)
    when UI::ZStack
      describe_stack(view)
    when UI::ScrollView
      describe_control(ComponentOptions.new(view, vertical: view.scroll_vertical), UI::PatchDiff.children(view))
    when UI::Sheet
      describe_control(ComponentOptions.new(view, visible: view.is_presented), UI::PatchDiff.children(view))
    when UI::TabView
      describe_tabs(view)
    when UI::NavigationStack
      describe_control(ComponentOptions.new(view, text: view.title, bar: view.shows_navigation_bar), UI::PatchDiff.children(view))
    when UI::NavigationSplitView
      describe_control(ComponentOptions.new(view, sidebar: view.shows_sidebar, minimum: view.sidebar_width), UI::PatchDiff.children(view))
    when UI::Grid
      describe_control(ComponentOptions.new(view, columns: view.column_count.to_u8, spacing: view.column_spacing, row_spacing: view.row_spacing), UI::PatchDiff.children(view))
    when UI::Card
      describe_control(ComponentOptions.new(view, folded: view.folded?, text: view.title), UI::PatchDiff.children(view))
    else
      raise UI::RenderError.new("Unsupported Apple control #{view.class}")
    end
  end

  # Keeps one wire format for every native control. Missing optional fields
  # let Swift distinguish an unset value from an empty string or false.
  @[JSON::Serializable::Options(emit_null: false)]
  private struct ComponentOptions
    include JSON::Serializable

    @kind : String
    @role : String
    @identity : String?
    @[JSON::Field(key: "name")]
    @accessibility_label : String?
    @hint : String?
    @gap : UInt8?
    @flexible : Bool
    @fill : Bool
    @[JSON::Field(key: "rowSpacing")]
    @row_spacing : Float64?

    def initialize(view : UI::View, *,
                   @text : String? = nil, @icon : String? = nil, @image : String? = nil,
                   @badge : String? = nil, @emphasis : String? = nil, @style : String? = nil,
                   @placeholder : String? = nil, @error : String? = nil, @message : String? = nil,
                   @alignment : String? = nil, @labels : Array(String)? = nil, @icons : Array(String)? = nil,
                   @columns : UInt8? = nil, @index : UInt16? = nil, @limit : UInt16? = nil,
                   @folded : Bool? = nil, @checked : Bool? = nil, @equal : Bool? = nil,
                   @visible : Bool? = nil, @bar : Bool? = nil, @vertical : Bool? = nil,
                   @sidebar : Bool? = nil, @disabled : Bool? = nil, @destructive : Bool? = nil,
                   @minimum : Float64? = nil, @maximum : Float64? = nil, @step : Float64? = nil,
                   @value : Float64? = nil, @spacing : Float64? = nil, @row_spacing : Float64? = nil)
      @kind = view.class.name.split("::").last
      @role = view.presentation.to_s
      @identity = view.id
      @accessibility_label = view.accessibility_label
      @hint = view.accessibility_hint
      if gap = view.spacing_step
        @gap = gap.value
      end
      @flexible = view.expand_vertical?
      @fill = view.fill_horizontal
    end
  end

  private def self.describe_control(properties : ComponentOptions, children : Array(UI::View) = [] of UI::View) : self
    new(properties.to_json, children)
  end

  private def self.describe_stack(view : UI::HStack | UI::VStack | UI::ZStack) : self
    spacing = view.is_a?(UI::ZStack) ? 0.0 : view.spacing
    describe_control(ComponentOptions.new(view, alignment: view.alignment.to_s, spacing: spacing, equal: view.is_a?(UI::HStack) && view.fill_equally?), UI::PatchDiff.children(view))
  end

  private def self.describe_editor(view : UI::TextField | UI::SecureField | UI::SearchField | UI::TextArea) : self
    if view.is_a?(UI::TextArea)
      limit = view.character_limit
      helper = view.helper_text
    end
    error = view.error_message if view.is_a?(UI::TextField)
    describe_control(ComponentOptions.new(view, text: view.text, placeholder: view.placeholder, limit: limit, message: helper, error: error))
  end

  private def self.describe_range(view : UI::Stepper | UI::Slider) : self
    if view.is_a?(UI::Slider)
      step = view.step
      ticks = view.tick_labels
      knob = view.knob_icon.try { |icon| UI::Icon.new(icon).sprite_name }
    else
      step = view.step_value
    end
    describe_control(ComponentOptions.new(view, text: view.label, value: view.value, minimum: view.minimum, maximum: view.maximum, step: step, icon: knob, labels: ticks))
  end

  private def self.describe_tabs(view : UI::TabView) : self
    labels = view.tabs.map(&.label)
    icons = view.tabs.map { |tab| tab.icon || "" }
    describe_control(ComponentOptions.new(view, labels: labels, icons: icons, index: view.selected_index.to_u16), UI::PatchDiff.children(view))
  end

  private def self.describe_toggle(view : UI::Toggle) : self
    describe_control(ComponentOptions.new(view, text: view.label, checked: view.is_on, disabled: view.disabled))
  end
end

# Swift keeps one token for the control's lifetime. Each patch redirects it
# to the newest closure, including a card moved by a filter.
class UI::Native::AppleControlBinding < UI::ControlBinding
  getter token : UInt64 = 0_u64
  getter secondary : UInt64 = 0_u64
  property inputs : UI::Native::AppleControlInputs

  # Binds the control’s active callbacks to native tokens.
  def initialize(@view : UI::View, @inputs : UI::Native::AppleControlInputs)
    view = @view
    case view
    when UI::Button, UI::IconButton, UI::Card, UI::Sheet, UI::ConfirmationDialog
      @token = UI::CallbackRegistry.register { tap } if interactive?(view)
      if view.is_a?(UI::ConfirmationDialog) && view.on_cancel
        @secondary = UI::CallbackRegistry.register { cancel }
      end
    when UI::TextField, UI::SecureField, UI::TextArea, UI::SearchField
      @token = UI::CallbackRegistry.register_string(Proc(String, Nil).new { |value| edit(value) }) if view.on_change
    when UI::Slider, UI::Stepper, UI::Toggle, UI::TabView, UI::SegmentedControl
      @token = UI::CallbackRegistry.register_float(Proc(Float64, Nil).new { |value| change(value) }) if view.on_change
    end
  end

  # Checks both callback slots without redirecting the live token.
  def can_rebind?(view : UI::View) : Bool
    return false unless @view.class == view.class && interactive?(view) == !token.zero?
    return false if view.is_a?(UI::ConfirmationDialog) && view.on_cancel.nil? != secondary.zero?
    true
  end

  # Redirects an existing token only when both callback slots match.
  def rebind(view : UI::View) : Bool
    return false unless can_rebind?(view)
    @view = view
    true
  end

  private def interactive?(view : UI::View) : Bool
    case view
    when UI::Button, UI::IconButton, UI::Card
      !view.on_tap.nil?
    when UI::Sheet
      !view.on_dismiss.nil?
    when UI::ConfirmationDialog
      !view.on_confirm.nil?
    when UI::TextField, UI::SecureField, UI::TextArea, UI::SearchField, UI::Slider, UI::Stepper, UI::Toggle, UI::TabView, UI::SegmentedControl
      !view.on_change.nil?
    else
      false
    end
  end

  private def tap : Nil
    case view = @view
    when UI::Button, UI::IconButton, UI::Card
      view.on_tap.try(&.call)
    when UI::Sheet
      view.on_dismiss.try(&.call)
    when UI::ConfirmationDialog
      view.on_confirm.try(&.call)
    end
  end

  private def cancel : Nil
    view = @view
    view.on_cancel.try(&.call) if view.is_a?(UI::ConfirmationDialog)
  end

  private def edit(value : String) : Nil
    case view = @view
    when UI::TextField, UI::SecureField, UI::TextArea, UI::SearchField
      view.on_change.try(&.call(value))
    end
  end

  private def change(value : Float64) : Nil
    case view = @view
    when UI::Toggle
      view.on_change.try(&.call(value != 0))
    when UI::Slider, UI::Stepper
      view.on_change.try(&.call(value))
    when UI::SegmentedControl, UI::TabView
      return unless value.finite? && value >= 0 && value <= Int32::MAX
      view.on_change.try(&.call(value.to_i))
    end
  end
end
