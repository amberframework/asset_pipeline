# Defines `UI::View`, the abstract base for every cross-platform view, plus the
# `RenderContext` and `RenderError` types used by the platform-visitor renderers.

require "./effect"
require "./design_tokens/corner_shape"

module UI
  # Phase 6.11 iter-3 — Raised by a platform visitor when a child view
  # cannot be rendered to its native handle. The previous behavior emitted
  # a silent empty placeholder which masked bugs (notably the iOS
  # `SwipeActionRow` content path during the swipe-reveal refactor). The
  # explicit exception surfaces the failure immediately during development
  # and lets call sites that genuinely need a recoverable path opt in via
  # a `begin/rescue` of their own.
  class RenderError < Exception
  end

  # Phase 8A — Renderer-scoped per-request context threaded through
  # `UI::Web::Renderer#render(view, render_context:)`. Carries values
  # the web visit methods need but that don't belong on the view tree
  # itself (e.g. the CSRF token for `UI::Form`'s hidden-input
  # injection).
  #
  # Lives in the core `UI` namespace (rather than the Amber integration
  # file) so the web renderer can read it without requiring the Amber
  # integration to be loaded. Apps not using Amber simply pass a fresh
  # `RenderContext.empty` or omit the argument.
  struct RenderContext
    getter csrf_token : String?

    def initialize(@csrf_token : String? = nil)
    end

    def self.empty : RenderContext
      new(csrf_token: nil)
    end
  end

  # Alignment options for stack layouts
  enum Alignment
    Leading
    Center
    Trailing
    Top
    Bottom
    Fill
  end

  # Content mode for image display
  enum ContentMode
    Fit
    Fill
    Stretch
  end

  # Keyboard type hint for text fields
  enum KeyboardType
    Default
    EmailAddress
    NumberPad
    PhonePad
    URL
  end

  # What a text input holds, for the platform's AutoFill. Set it on a text
  # input (`UI::DeclaresTextContent`) when the app wants AutoFill for the
  # field: a username, a password, a one-time code. A field that leaves it
  # unset holds plain text (a text field's email, URL or phone keyboard
  # implies that kind; a secure field stays plain), which turns AutoFill off
  # on macOS. iOS leaves a plain field to
  # UIKit; the web and Android renderers do not read this property yet.
  #
  # On macOS a text input that declares nothing pays AppKit's password
  # AutoFill heuristic on every focus-in (a new suggestion window each time),
  # so the native renderers always declare one of these.
  #
  # ```
  # field = UI::TextField.new("Username")
  # field.text_content_type = UI::TextContentType::Username
  # ```
  #
  # The values are the Swift kit's `APSKTextContentKind` raw values.
  enum TextContentType
    # Ordinary text: no AutoFill.
    Plain           = 0
    EmailAddress    = 1
    URL             = 2
    TelephoneNumber = 3
    Username        = 4
    # The account's current password.
    Password = 5
    # A password being chosen, for which the platform may suggest a strong one.
    NewPassword = 6
    # A code sent by message or email for this sign-in.
    OneTimeCode = 7
  end

  # Style for toggle/switch controls
  enum ToggleStyle
    # The platform switch. On macOS it is drawn with layers in the system
    # switch's look (AppKitDrawnSwitch.swift): macOS 26 and 27's NSSwitch
    # is SwiftUI-hosted and lays out again on every scroll step.
    Switch
    Checkbox # Standard checkbox
    # The Material 3 style switch with three thumb sizes (survey row 47): a
    # small quiet thumb when off, a larger thumb with a check mark when on,
    # and a still larger one while pressed. Drawn with layers on macOS; the
    # SwiftUI facade and iOS keep the system switch.
    Expressive
    # The platform's own switch control: AppKit's `NSSwitch` on macOS, where
    # `Switch` mounts the layer-drawn switch. Elsewhere it is `Switch`.
    System
  end

  # Style for segmented controls.
  enum SegmentedControlStyle
    # The platform's own segmented control.
    Automatic
    # A row of buttons cut from one pill (survey row 17): the selected one
    # morphs into its own pill, and the pressed one's inner corners tighten.
    Connected
    # One pill indicator behind the selected item that glides to the next
    # selection (survey row 55).
    Gliding
  end

  # Style for picker controls
  enum PickerStyle
    Wheel     # Spinning wheel picker
    Segmented # Segmented control inline
    Menu      # Dropdown/popup menu
    Inline    # Expanded inline
  end

  # Mode for date/time pickers
  enum DatePickerMode
    Date        # Date only
    Time        # Time only
    DateAndTime # Both date and time
  end

  # Style for progress indicators
  enum ProgressStyle
    Linear   # Horizontal progress bar
    Circular # Spinning circular progress
  end

  # Style for list views
  enum ListStyle
    Plain        # No grouping, no separators between sections
    Inset        # Rounded group sections with insets
    Grouped      # Grouped with section headers
    InsetGrouped # Rounded grouped sections
    Sidebar      # macOS-style sidebar list
  end

  # Layout mode for list/collection views
  enum ListLayout
    List # Vertical row layout (default; maps to UITableView / NSTableView semantics)
    Grid # Multi-column grid layout (maps to UICollectionView / NSCollectionView semantics)
  end

  # Marks an instance variable of a view that is not an input to its native
  # view: runtime state (a running action, a native handle).
  # `UI::MountedScreen` never compares it when it patches a mounted screen.
  annotation RuntimeState
  end

  # Value type representing an RGBA color
  record Color,
    r : Float64,
    g : Float64,
    b : Float64,
    a : Float64 = 1.0

  # Value type representing a font specification
  record Font,
    family : String = "system",
    size : Float64 = 17.0,
    weight : Symbol = :regular,
    italic : Bool = false

  # Value type representing edge insets (padding/margins)
  record EdgeInsets,
    top : Float64 = 0.0,
    trailing : Float64 = 0.0,
    bottom : Float64 = 0.0,
    leading : Float64 = 0.0

  # A key, with optional modifiers, that runs a view's main action.
  #
  # ```
  # save_button.keyboard_shortcut = UI::KeyboardShortcut.new(:return)
  # close_button.keyboard_shortcut = UI::KeyboardShortcut.new("w", [:command])
  # ```
  #
  # The key is one character, or a named key: `:return`, `:escape`, `:tab`,
  # `:space`, `:delete`. Modifiers: `:command`, `:shift`, `:option`, `:control`.
  #
  # `:cmd` and `:alt` are accepted as other names for `:command` and
  # `:option`; any other symbol is ignored.
  #
  # AppKit: honored on a `UI::Button` only, as the key equivalent of a
  # plain button or SwiftUI's `.keyboardShortcut` on the facade; a stack or
  # plain view logs it as ignored, and other controls ignore it. Web: `data-keyboard-shortcut` on any view, and
  # `accesskey` for a one-character key.
  struct KeyboardShortcut
    getter key : String
    getter modifiers : Array(Symbol)

    def initialize(key : String | Symbol, @modifiers : Array(Symbol) = [] of Symbol)
      @key = key.to_s
    end

    # The shortcut written out, modifiers first: "Shift+Command+s".
    def canonical : String
      list_of_parts = [] of String
      list_of_parts << "Control" if @modifiers.includes?(:control)
      list_of_parts << "Option" if @modifiers.includes?(:option) || @modifiers.includes?(:alt)
      list_of_parts << "Shift" if @modifiers.includes?(:shift)
      list_of_parts << "Command" if @modifiers.includes?(:command) || @modifiers.includes?(:cmd)
      list_of_parts << @key
      list_of_parts.join("+")
    end

    # The key when it is one character, for an HTML `accesskey`.
    def accesskey_char : String?
      @key.size == 1 ? @key : nil
    end

    # The modifier flags as UIKit and AppKit number them.
    def uikit_modifier_mask : UInt64
      mask = 0_u64
      mask |= (1_u64 << 17) if @modifiers.includes?(:shift)
      mask |= (1_u64 << 18) if @modifiers.includes?(:control)
      mask |= (1_u64 << 19) if @modifiers.includes?(:option) || @modifiers.includes?(:alt)
      mask |= (1_u64 << 20) if @modifiers.includes?(:command) || @modifiers.includes?(:cmd)
      mask
    end

    # :ditto:
    def appkit_modifier_mask : UInt64
      uikit_modifier_mask
    end

    # The string AppKit takes as a key equivalent: the character itself, or
    # the character a named key types.
    def appkit_key_equivalent : String
      case @key
      when "return", "enter"     then "\r"
      when "escape"              then "\e"
      when "tab"                 then "\t"
      when "space"               then " "
      when "delete", "backspace" then "\u{8}"
      else                            @key
      end
    end
  end

  # Abstract base class for all UI views.
  #
  # Crystal prohibits recursive structs, so View must be a class.
  # VStack/HStack/ZStack children arrays contain View references,
  # creating a recursive type relationship.
  abstract class View
    # :nodoc:
    NO_SKIPPED_INPUTS = Tuple.new

    # Optional identifier for this view, used for lookup and testing
    property id : String? = nil

    # Accessibility label read by screen readers
    property accessibility_label : String? = nil

    # A key that runs this view's main action. See `UI::KeyboardShortcut`.
    property keyboard_shortcut : KeyboardShortcut? = nil

    # Chainable shortcut for setting `keyboard_shortcut`. Returns self.
    def with_keyboard_shortcut(key : String | Symbol, modifiers : Array(Symbol) = [] of Symbol) : self
      @keyboard_shortcut = KeyboardShortcut.new(key, modifiers)
      self
    end

    # Padding around the view content
    property padding : EdgeInsets = EdgeInsets.new

    # Background color, nil means transparent/inherited
    property background : Color? = nil

    # Whether the view is hidden from display
    property hidden : Bool = false

    # Opacity from 0.0 (fully transparent) to 1.0 (fully opaque)
    property opacity : Float64 = 1.0

    # Shape modifiers
    property corner_radius : Float64 = 0.0
    # How this view's rounded corners meet their edges; nil follows the
    # app-wide `UI::DesignTokens::Tokens#corner_shape` (squircle by default).
    property corner_shape : CornerShape? = nil
    property clip_to_bounds : Bool = false

    # Shadow modifier
    property shadow_radius : Float64 = 0.0
    property shadow_color : Color? = nil
    property shadow_offset_x : Float64 = 0.0
    property shadow_offset_y : Float64 = 0.0

    # Border modifier
    property border_width : Float64 = 0.0
    property border_color : Color? = nil

    # Blur modifier
    property blur_radius : Float64 = 0.0

    # Size constraints
    property minimum_width : Float64? = nil
    property minimum_height : Float64? = nil
    property maximum_width : Float64? = nil
    property maximum_height : Float64? = nil

    # Fluid (responsive) size constraints. When set, the web renderer emits a
    # `width: clamp(min, ideal, max)` (resp. `height:`) declaration instead of
    # the literal `minimum_*` / `maximum_*` pair. Native renderers will adopt
    # platform-idiomatic size class translations in later phases.
    property fluid_width : UI::Fluid? = nil
    property fluid_height : UI::Fluid? = nil

    # Container query name. When set, the web renderer emits
    # `container-type: inline-size; container-name: <name>` on the element so
    # nested `@container <name> (...)` blocks resolve against this view's box
    # rather than the viewport.
    property container_query_name : String? = nil

    # Test identifier for automated UI testing, maps to native test attributes
    property test_id : String? = nil

    # Phase 6.10 Rem 4 (Item 2D) — root-fill flag.
    #
    # When `true`, the renderer treats this view as a full-screen root
    # and:
    #   - iOS / macOS: pins the view's width to the device screen width
    #     and lets its height grow to the screen height (or scroll if
    #     content exceeds it). Replaces the brittle hardcoded
    #     `content_width = 340.0` pattern.
    #   - Web: emits `min-height: 100dvh` + `width: 100%` (CSS dvh
    #     respects mobile address-bar resizing).
    #
    # Set via `view.root_fill = true` or the chainable shortcut
    # `view.fill_screen!` (returns self for chaining).
    #
    # The renderer-side honoring is best-effort — a `root_fill` view
    # nested deep inside another stack is still constrained by its
    # parent's bounds. The intent is the OUTER root of an iOS / macOS
    # screen.
    property root_fill : Bool = false

    # Chainable shortcut for `self.root_fill = true`. Returns self.
    def fill_screen! : self
      @root_fill = true
      self
    end

    # The visual effects applied to this view (see `UI::Effect`). Nil until
    # the first `with_effect`, so a view with no effects allocates nothing.
    @list_of_effects : Array(UI::Effect)? = nil

    # Chainable: applies *effect* to this view and returns self. A view holds
    # one effect of each type, so adding a second of the same type replaces the
    # first in its place.
    #
    # ```
    # UI::Button.new("Save").with_effect(UI::Effects::SweepingShimmer.new)
    # ```
    def with_effect(effect : UI::Effect) : self
      list_of_effects = @list_of_effects ||= [] of UI::Effect
      if index = list_of_effects.index { |existing| existing.class == effect.class }
        list_of_effects[index] = effect
      else
        list_of_effects << effect
      end
      self
    end

    # Whether any effect is applied to this view.
    def has_effects? : Bool
      list_of_effects = @list_of_effects
      !list_of_effects.nil? && !list_of_effects.empty?
    end

    # Yields each effect applied to this view, in the order it was added.
    def each_effect(& : UI::Effect ->) : Nil
      @list_of_effects.try &.each { |effect| yield effect }
    end

    # A copy of the effects applied to this view, in the order they were
    # added. Change them with `with_effect`.
    def list_of_effects : Array(UI::Effect)
      @list_of_effects.try(&.dup) || [] of UI::Effect
    end

    # :nodoc:
    # Gives this view the effects of *source*. A view that renders through a
    # fallback view calls it on the fallback, so the effects reach the
    # fallback's native view and element.
    def adopt_effects_from(source : View) : Nil
      source.each_effect { |effect| with_effect(effect) }
    end

    # SwiftKit reactive-state opaque pointer (Phase 3 Remediation 4).
    #
    # Populated by the AppKit / UIKit renderer's visit method for views
    # that participate in the reactive surface (today: `UI::Label`,
    # `UI::Button`, `UI::Toggle`, `UI::Slider`). It mirrors the same
    # pointer held on the underlying `NativeHandle` so Crystal-side widget
    # mutators (e.g. `UI::Label#text=`) can dispatch through
    # `LibSwiftKitBridge.apsk_*_set_*` without having to thread the
    # `NativeHandle` back to user code. Nil for views that haven't been
    # rendered yet, weren't rendered by a SwiftKit renderer (Web /
    # Android), or aren't reactive widgets.
    #
    # Lifetime: the pointer is +1 retained on the Swift side. The
    # `NativeHandle.release!` path drops the retain via
    # `apsk_state_release`; the View doesn't need to participate.
    @[RuntimeState]
    property swiftkit_state_handle : Pointer(Void)? = nil

    # Chainable setter: set a fluid horizontal size. Accepts CSS-compatible
    # strings (e.g. `"60vw"`, `"20rem"`) or numeric pixel values, which are
    # emitted as `Npx`. Returns `self` so calls can be chained.
    def fluid_width(min : String | Number, ideal : String | Number, max : String | Number) : self
      @fluid_width = UI::Fluid.new(
        min: coerce_fluid_size(min),
        ideal: coerce_fluid_size(ideal),
        max: coerce_fluid_size(max),
      )
      self
    end

    # Chainable setter: set a fluid vertical size. See `fluid_width`.
    def fluid_height(min : String | Number, ideal : String | Number, max : String | Number) : self
      @fluid_height = UI::Fluid.new(
        min: coerce_fluid_size(min),
        ideal: coerce_fluid_size(ideal),
        max: coerce_fluid_size(max),
      )
      self
    end

    # Chainable setter: mark this view as a container-query root. Renderers
    # that support container queries emit `container-type: inline-size` and
    # `container-name: <name>` on this element so descendant rules of the
    # form `@container <name> (min-width: ...)` resolve against this box.
    def container_query(name : String) : self
      @container_query_name = name
      self
    end

    # Whether *other* would render the same native view as this view: the same
    # class and equal inputs, child views compared the same way, all the way
    # down. Callbacks (blocks, actions) count as inputs and compare by identity,
    # so a freshly built block never matches. Instance variables marked
    # `@[UI::RuntimeState]` and those named in *except* are skipped; a container
    # that patches its own children passes `except: {"children"}`.
    def native_inputs_match?(other : View, except list_of_skipped_inputs : Tuple = NO_SKIPPED_INPUTS) : Bool
      {% begin %}
      same_kind = other.as?({{@type}})
      return false unless same_kind && other.class == self.class
      {% for ivar in @type.instance_vars %}
        {% unless ivar.annotation(::UI::RuntimeState) %}
          return false unless ViewInputs.same_unless_skipped?(@{{ivar.id}}, same_kind.@{{ivar.id}}, {{ivar.name.stringify}}, list_of_skipped_inputs)
        {% end %}
      {% end %}
      {% end %}
      true
    end

    # Copies the native state handles of *previous* (the view this one replaces
    # on a mounted screen, with matching inputs) onto this view and every view
    # below it, so the reactive setters of the new views reach the mounted
    # native views.
    def adopt_native_state_from(previous : View) : Nil
      {% begin %}
      same_kind = previous.as?({{@type}})
      return unless same_kind && previous.class == self.class
      @swiftkit_state_handle = same_kind.swiftkit_state_handle
      {% for ivar in @type.instance_vars %}
        {% unless ivar.annotation(::UI::RuntimeState) %}
          ViewInputs.adopt_native_state(@{{ivar.id}}, same_kind.@{{ivar.id}})
        {% end %}
      {% end %}
      {% end %}
    end

    # Accept a platform visitor for rendering dispatch.
    # Each concrete view type calls `visitor.visit(self)`.
    abstract def accept(visitor : PlatformVisitor)

    # Coerce a fluid size argument into its CSS string form. Numbers are
    # treated as pixel values; strings pass through unchanged.
    private def coerce_fluid_size(value : String | Number) : String
      case value
      when Number then "#{value}px"
      else             value.to_s
      end
    end
  end
end

module UI
  # :nodoc:
  # How `View#native_inputs_match?` and `View#adopt_native_state_from` treat
  # each kind of instance variable.
  module ViewInputs
    def self.same?(value : View, other : View) : Bool
      value.native_inputs_match?(other)
    end

    def self.same?(value : Array, other : Array) : Bool
      return false unless value.size == other.size
      value.each_with_index do |element, index|
        return false unless same?(element, other[index])
      end
      true
    end

    def self.same?(value, other) : Bool
      value == other
    end

    # Whether the input *name* matches or is skipped. A child view or an
    # array is compared only when it is not skipped (a container's children
    # are patched on their own). A plain value is compared first: equal
    # values, nearly every input of a patched row, need no look at the
    # skip list (a tap compares about 60 inputs on each of 27 buttons).
    def self.same_unless_skipped?(value : View | Array, other, name : String, list_of_skipped_inputs : Tuple) : Bool
      list_of_skipped_inputs.includes?(name) || same?(value, other)
    end

    def self.same_unless_skipped?(value, other, name : String, list_of_skipped_inputs : Tuple) : Bool
      same?(value, other) || list_of_skipped_inputs.includes?(name)
    end

    def self.adopt_native_state(value : View, previous : View) : Nil
      value.adopt_native_state_from(previous)
    end

    def self.adopt_native_state(value : Array, previous : Array) : Nil
      return unless value.size == previous.size
      value.each_with_index { |element, index| adopt_native_state(element, previous[index]) }
    end

    def self.adopt_native_state(value, previous) : Nil
    end
  end
end
