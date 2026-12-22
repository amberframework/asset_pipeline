# Defines `UI::View`, the abstract base for every cross-platform view, plus the
# `RenderContext` and `RenderError` types used by the platform-visitor renderers.

require "./effect"
require "./patch_event"
require "./layout"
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

  # A named action an assistive technology can run on a view, beside its
  # main one (VoiceOver's actions rotor, for example).
  #
  # ```
  # row.accessibility_actions = [UI::AccessibilityAction.new("Archive") { archive(message) }]
  # ```
  #
  # AppKit: an `NSAccessibilityCustomAction` on the native view. Web: the
  # action names in `data-ax-actions`, and the element takes keyboard focus.
  #
  # The block runs on the main thread, as AppKit calls it, and should only
  # change state (post a message, mark a row). Slow work, such as a database
  # write, belongs in a fiber or worker the block starts, so the screen
  # never waits on it. A mounted screen that rebuilds the view with a new
  # block keeps the native action and runs the new block.
  class AccessibilityAction
    getter name : String
    getter callback : Proc(Nil)

    def initialize(@name : String, &block : -> Nil)
      @callback = block
    end

    def self.new(name : String, callback : Proc(Nil)) : AccessibilityAction
      new(name) { callback.call }
    end

    # Runs the action.
    def call : Nil
      @callback.call
    end

    # Two actions match when they have the same name and the same block. A
    # freshly built block never matches, as with every callback input of a
    # mounted view.
    def ==(other : AccessibilityAction) : Bool
      name == other.name && callback == other.callback
    end

    # Hashes what `==` compares.
    def hash(hasher)
      hasher = name.hash(hasher)
      callback.hash(hasher)
    end
  end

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

  # Raised when a surface value is built outside its range.
  class SurfaceCraftError < ArgumentError
  end

  # A color named by its job in the theme (`UI::DesignTokens`), in an app's
  # own palette. On the web it follows light and dark appearance through the
  # token's CSS variable. On AppKit it is resolved for the appearance in
  # effect when the view is mounted; a screen built again after an
  # appearance change picks up the new color.
  enum ColorRole
    BrandPrimary
    BrandAccent
    SurfaceCanvas
    SurfaceElevated
    SurfacePanel
    SurfaceSunken
    SurfaceInverse
    TextPrimary
    TextInverse
    Warning

    # The role as a design-token name: `:surface_panel`.
    def token_name : Symbol
      case self
      in BrandPrimary    then :brand_primary
      in BrandAccent     then :brand_accent
      in SurfaceCanvas   then :surface_canvas
      in SurfaceElevated then :surface_elevated
      in SurfacePanel    then :surface_panel
      in SurfaceSunken   then :surface_sunken
      in SurfaceInverse  then :surface_inverse
      in TextPrimary     then :text_primary
      in TextInverse     then :text_inverse
      in Warning         then :warning
      end
    end
  end

  # A surface color: an exact color, or a role the theme resolves.
  alias SurfaceColor = Color | ColorRole

  # One color at one place along a gradient, from 0 (start) to 1 (end).
  record GradientStop,
    stop_color : SurfaceColor,
    stop_position : Float64

  # A fill that runs from one color to the next along a straight line.
  # *gradient_angle* is in degrees as CSS counts them: 0 runs bottom to top,
  # 90 runs left to right, 180 runs top to bottom.
  #
  # ```
  # panel.linear_gradient = UI::LinearGradient.new([
  #   UI::GradientStop.new(UI::ColorRole::SurfaceElevated, 0.0),
  #   UI::GradientStop.new(UI::ColorRole::SurfacePanel, 1.0),
  # ], gradient_angle: 180.0)
  # ```
  struct LinearGradient
    getter list_of_stops : Array(GradientStop)
    getter gradient_angle : Float64

    def initialize(@list_of_stops : Array(GradientStop), @gradient_angle : Float64 = 0.0)
      raise SurfaceCraftError.new("A linear gradient requires at least two stops") if @list_of_stops.size < 2
      previous_position = -1.0
      @list_of_stops.each do |stop|
        unless stop.stop_position >= 0.0 && stop.stop_position <= 1.0
          raise SurfaceCraftError.new("Gradient stop positions must be between 0 and 1")
        end
        if stop.stop_position < previous_position
          raise SurfaceCraftError.new("Gradient stop positions must be in ascending order")
        end
        previous_position = stop.stop_position
      end
    end
  end

  # A shadow cast outside a view's shape. Offsets are in points; a positive
  # *offset_y* moves the shadow down.
  record DropShadow,
    shadow_color : SurfaceColor,
    offset_x : Float64 = 0.0,
    offset_y : Float64 = 0.0,
    blur_radius : Float64 = 0.0

  # A shadow cast inside a view's shape, from its edge inward. A positive
  # *offset_y* shades the top edge, a negative one the bottom edge.
  record InnerShadow,
    shadow_color : SurfaceColor,
    offset_x : Float64 = 0.0,
    offset_y : Float64 = 0.0,
    blur_radius : Float64 = 0.0

  # The fill and shadows of a surface as one value, to build once and set on
  # several views with `UI::View#surface_style=`.
  record SurfaceStyle,
    background_fill_color : SurfaceColor? = nil,
    linear_gradient : LinearGradient? = nil,
    list_of_inner_shadows : Array(InnerShadow) = [] of InnerShadow,
    list_of_drop_shadows : Array(DropShadow) = [] of DropShadow

  # The silhouette of a `UI::Form` section's tab, the folder-like header a
  # section draws when `Form#add_section` is given a *tab_shape*.
  #
  # - `Angled`: square on the left, its right edge slanting down to the panel.
  # - `Rounded`: rounded top corners.
  # - `Notched`: every corner cut off at 45 degrees.
  # - `Flush`: no tab; the header sits inside the panel over a hairline.
  enum TabShape
    Angled
    Rounded
    Notched
    Flush
  end

  # The look of a `UI::Toggle`. `Native` is the platform switch; the others
  # are drawn switches colored by the toggle's `track_color`, `knob_color`,
  # `on_color` and `lamp_color`.
  #
  # - `Pill`: a capsule track with a round knob; the track takes the on
  #   color while on.
  # - `Rocker`: a rectangular track with a square knob marked I or O.
  # - `Slide`: a slim track with a square knob and a lamp that lights while on.
  # - `LampPill`: a pill with a lamp beside the knob that lights while on.
  enum ToggleAppearance
    Native
    Pill
    Rocker
    Slide
    LampPill
  end

  # The look of a `UI::ColorSwatchPicker`.
  #
  # - `SwatchButton`: a button with the chosen swatch, a chevron and an
  #   eyedropper; a click opens the palette.
  # - `SwatchRow`: every swatch in a row, the chosen one ringed.
  # - `NamedPopup`: a button with the chosen color's name; a click opens the
  #   palette.
  # - `BezelLamp`: the chosen swatch set in a square bezel; a click opens the
  #   palette.
  enum ColorSwatchPickerStyle
    SwatchButton
    SwatchRow
    NamedPopup
    BezelLamp
  end

  # A named color choice in a `UI::ColorSwatchPicker`.
  record ColorSwatch,
    color_name : String,
    swatch_color : SurfaceColor

  # How a view answers the pointer, on top of the control's own look. None
  # leaves the platform's behavior unchanged.
  #
  # - `Sink`: the view moves down one point while it is pressed.
  # - `Lift`: the view rises two points over a soft shadow while the
  #   pointer is over it.
  # - `Edge`: a two-point accent bar shows along the leading edge while the
  #   pointer is over the view, and for a focus preview.
  #
  # Each also lays a faint tint over the view while the pointer is over it
  # (unless a button shows its own `hovered_surface_style`). Under Reduce
  # Motion the view does not move.
  enum InteractionFeedback
    None
    Sink
    Lift
    Edge
  end

  # A forced interaction phase, for component previews and review
  # workbenches: the view shows its hover, pressed or focus look whatever
  # the pointer and keyboard do. None keeps the live behavior.
  enum PreviewState
    None
    Hover
    Pressed
    Focus
  end

  # Semantic stack and grid spacing. The active design tokens resolve these
  # to logical points at render time.
  enum Gap : UInt8
    None
    Tight
    Small
    Regular
    Roomy
    Wide
    Section
  end

  # Abstract base class for all UI views.
  #
  # Crystal prohibits recursive structs, so View must be a class.
  # VStack/HStack/ZStack children arrays contain View references,
  # creating a recursive type relationship.
  abstract class View
    # :nodoc:
    NO_SKIPPED_INPUTS = Tuple.new

    # Select a semantic component treatment without specifying any visual
    # constants. Automatic preserves the platform's original appearance.
    enum Presentation : UInt8
      Automatic
      Display
      Heading
      Title
      Brand
      Eyebrow
      Subtitle
      Caption
      Identifier
      Accent
      Success
      Warning
      Destructive
      Status
      PositiveStatus
      Field
      Panel
      Empty
      Summary
      Selected
      Sidebar
      Navigation
      Toolbar
      Content
      Sheet
      Dialog
      Profile
      Portrait
      Thumbnail
      Emblem
      LargeEmblem
      SignIn
      Hero
      Compact
      Detail
    end

    getter presentation : Presentation = Presentation::Automatic
    getter spacing_step : Gap?
    property? expand_vertical : Bool = false

    # Applies the selected role and returns this view for composition.
    def styled(@presentation : Presentation) : self
      case presentation
      when .navigation? then @id ||= "navigation"
      when .sidebar?    then @id ||= "sidebar"
      when .toolbar?    then @id ||= "toolbar"
      end
      self
    end

    # Requests a step in the active brand's spacing scale.
    def gap(@spacing_step : Gap) : self
      self
    end

    # Names a view for accessibility, event routing and native inspection.
    def identified(@id : String, @accessibility_label : String? = nil) : self
      self
    end

    # Optional identifier for this view, used for lookup and testing
    property id : String? = nil

    # Accessibility label read by screen readers
    property accessibility_label : String? = nil

    # Extra help a screen reader speaks after the label. AppKit:
    # `accessibilityHelp`. Web: `aria-description`.
    property accessibility_hint : String? = nil

    # What kind of thing this view is to an assistive technology, for
    # example `:button`, `:separator`, `:group` or `:none`. nil keeps the
    # role the native control or the HTML element has by itself.
    property accessibility_role : Symbol? = nil

    # Takes this view and everything inside it out of the accessibility
    # tree, for decoration a screen reader should pass over. `:none` as a
    # role removes only the view's own role; this removes the subtree.
    property accessibility_hidden : Bool = false

    # Whether this view and everything inside it are out of the
    # accessibility tree. See `accessibility_hidden`.
    def accessibility_hidden? : Bool
      @accessibility_hidden
    end

    # Nil until the list is read or set, so a view with no traits allocates
    # none (a screen built again on each tap builds hundreds of views). The
    # same holds for the named actions and the two shadow lists.
    @accessibility_traits : Array(Symbol)? = nil

    # States an assistive technology reports: `:selected`, `:not_enabled`
    # (which also disables a native control), and on the web
    # `:updates_frequently`, `:is_busy`, `:is_required`, `:is_invalid`.
    # Reading it makes the list; renderers ask `has_accessibility_traits?`
    # or `has_accessibility_trait?` instead.
    def accessibility_traits : Array(Symbol)
      @accessibility_traits ||= [] of Symbol
    end

    def accessibility_traits=(list : Array(Symbol)) : Array(Symbol)
      @accessibility_traits = list
    end

    # Whether the view states any trait, without making the list.
    def has_accessibility_traits? : Bool
      list_of_traits = @accessibility_traits
      !list_of_traits.nil? && !list_of_traits.empty?
    end

    # Whether the view states *trait*, without making the list.
    def has_accessibility_trait?(trait : Symbol) : Bool
      list_of_traits = @accessibility_traits
      !list_of_traits.nil? && list_of_traits.includes?(trait)
    end

    # The name UI tests find this view by. On AppKit it becomes the
    # accessibility identifier and wins over `test_id`; on the web it is the
    # `data-accessibility-id` attribute beside `data-testid`.
    property accessibility_identifier : String? = nil

    @accessibility_actions : Array(AccessibilityAction)? = nil

    # Named actions beside the view's main one. See `UI::AccessibilityAction`.
    # Reading it makes the list; renderers ask `has_accessibility_actions?`
    # first.
    def accessibility_actions : Array(AccessibilityAction)
      @accessibility_actions ||= [] of AccessibilityAction
    end

    def accessibility_actions=(list : Array(AccessibilityAction)) : Array(AccessibilityAction)
      @accessibility_actions = list
    end

    # Whether the view has any named action, without making the list.
    def has_accessibility_actions? : Bool
      list_of_actions = @accessibility_actions
      !list_of_actions.nil? && !list_of_actions.empty?
    end

    # Whether an assistive technology and the keyboard stop on this view.
    # nil keeps the view's own default (`default_focusable`).
    property focusable : Bool? = nil

    # Whether this kind of view takes focus when `focusable` is not set.
    def default_focusable : Bool
      false
    end

    # `focusable` when set, or else the view's default.
    def effective_focusable : Bool
      is_focusable = @focusable
      is_focusable.nil? ? default_focusable : is_focusable
    end

    # The role this kind of view has when `accessibility_role` is not set.
    def default_accessibility_role : Symbol?
      nil
    end

    # `accessibility_role` when set, or else the view's default. Renderers
    # read this.
    def effective_accessibility_role : Symbol?
      @accessibility_role || default_accessibility_role
    end

    # A key that runs this view's main action. See `UI::KeyboardShortcut`.
    property keyboard_shortcut : KeyboardShortcut? = nil

    # Chainable shortcut for setting `keyboard_shortcut`. Returns self.
    def with_keyboard_shortcut(key : String | Symbol, modifiers : Array(Symbol) = [] of Symbol) : self
      @keyboard_shortcut = KeyboardShortcut.new(key, modifiers)
      self
    end

    # The fill behind the view's content: an exact color or a theme role.
    # Drawn above `background` when both are set.
    property background_fill_color : SurfaceColor? = nil

    # A gradient fill, drawn above `background_fill_color`.
    property linear_gradient : LinearGradient? = nil

    @list_of_inner_shadows : Array(InnerShadow)? = nil
    @list_of_drop_shadows : Array(DropShadow)? = nil

    # Shadows cast inside the view's shape, first one on top.
    def list_of_inner_shadows : Array(InnerShadow)
      @list_of_inner_shadows ||= [] of InnerShadow
    end

    def list_of_inner_shadows=(list : Array(InnerShadow)) : Array(InnerShadow)
      @list_of_inner_shadows = list
    end

    # Shadows cast outside the view's shape, first one on top.
    def list_of_drop_shadows : Array(DropShadow)
      @list_of_drop_shadows ||= [] of DropShadow
    end

    def list_of_drop_shadows=(list : Array(DropShadow)) : Array(DropShadow)
      @list_of_drop_shadows = list
    end

    # Sets the fill and shadows from one `UI::SurfaceStyle`.
    def surface_style=(style : SurfaceStyle) : SurfaceStyle
      @background_fill_color = style.background_fill_color
      @linear_gradient = style.linear_gradient
      # Copies: one style set on several views shares no list with them.
      @list_of_inner_shadows = style.list_of_inner_shadows.dup
      @list_of_drop_shadows = style.list_of_drop_shadows.dup
      style
    end

    # Whether *other* sets the same surface fill, gradient and shadows. A
    # list never made counts as empty.
    def surface_style_matches?(other : View) : Bool
      @background_fill_color == other.background_fill_color &&
        @linear_gradient == other.linear_gradient &&
        ViewInputs.same?(@list_of_inner_shadows, other.@list_of_inner_shadows) &&
        ViewInputs.same?(@list_of_drop_shadows, other.@list_of_drop_shadows)
    end

    # Whether the view sets any surface fill or shadow.
    def has_surface_style? : Bool
      list_of_inner_shadows = @list_of_inner_shadows
      list_of_drop_shadows = @list_of_drop_shadows
      !@background_fill_color.nil? || !@linear_gradient.nil? ||
        (!list_of_inner_shadows.nil? && !list_of_inner_shadows.empty?) ||
        (!list_of_drop_shadows.nil? && !list_of_drop_shadows.empty?)
    end

    # Opt-in hover and press response (`UI::InteractionFeedback`). The
    # default leaves native and web behavior unchanged.
    property interaction_feedback : InteractionFeedback = InteractionFeedback::None

    # Forces the shown interaction phase for component previews
    # (`UI::PreviewState`). None keeps platform event handling and focus
    # behavior unchanged.
    property preview_state : PreviewState = PreviewState::None

    # Whether the view answers hover and press with a look of its own: an
    # interaction feedback, a preview state, or (on a button) a hovered or
    # pressed surface style.
    def has_interaction_states? : Bool
      !@interaction_feedback.none? || !@preview_state.none?
    end

    # :nodoc:
    # Whether *other* sets the same interaction inputs: the look
    # (`interaction_look_matches?`) and the faces
    # (`interaction_faces_match?`).
    def interaction_states_match?(other : View) : Bool
      interaction_look_matches?(other) && interaction_faces_match?(other)
    end

    # Whether *other* sets the same feedback and preview state. A patch that
    # changes only these updates the mounted look in place.
    def interaction_look_matches?(other : View) : Bool
      @interaction_feedback == other.interaction_feedback && @preview_state == other.preview_state
    end

    # Whether *other* draws the same hovered and pressed faces. Only a
    # button has faces, so any other view matches.
    def interaction_faces_match?(other : View) : Bool
      true
    end

    # Whether the interaction look must rest because the app disabled the
    # control. Views that can be disabled answer with their `disabled`.
    def disabled_for_interaction? : Bool
      false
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

    # The width-to-height ratio this view keeps, so its space is reserved
    # before its content loads (see `UI::AspectRatio`). Nil lets the content
    # size the view.
    property aspect_ratio : UI::AspectRatio? = nil

    # Whether this view takes taps and clicks or passes them to the view
    # beneath it (see `UI::HitTesting`).
    property hit_testing : UI::HitTesting = UI::HitTesting::Interactive

    # Chainable: keeps this view at *width* to *height* (for example 16 by 9).
    # Returns self.
    def aspect_ratio(width : Number, height : Number) : self
      @aspect_ratio = UI::AspectRatio.new(width, height)
      self
    end

    # Chainable: lets taps and clicks pass through this view and everything in
    # it to the view beneath, for a decorative overlay. On macOS this takes
    # effect when the view is a direct child of a `UI::ZStack` (see
    # `UI::HitTesting`). Returns self.
    def pass_hits_through : self
      @hit_testing = UI::HitTesting::PassThrough
      self
    end

    # Whether a `UI::ZStack` stretches this view to fill it, whatever the
    # stack's alignment. True by default: containers and content views with
    # no natural size of their own (stacks, grids, scroll views, cards, maps,
    # web views, video players, lists, tabs, navigation) fill, as they did
    # before and as they do in SwiftUI. A view with a natural size (a label,
    # a button or other control, an image, a sized shape) returns false,
    # keeps that size and is placed by the stack's alignment. An explicit
    # width or height still wins.
    def fills_overlay? : Bool
      true
    end

    # Whether this view carries a layout utility the AppKit and UIKit
    # renderers apply to its native view (`UI::Layout::NativeHost`).
    def has_native_layout_utilities? : Bool
      !@aspect_ratio.nil? || @hit_testing.pass_through?
    end

    # :nodoc:
    # Gives this view the layout utilities of *source*. A view that renders
    # through a fallback view calls it on the fallback, with
    # `adopt_effects_from`.
    def adopt_layout_utilities_from(source : View) : Nil
      @aspect_ratio = source.aspect_ratio
      @hit_testing = source.hit_testing
    end

    # Chainable shortcut for `self.root_fill = true`. Returns self.
    def fill_screen! : self
      @root_fill = true
      self
    end

    # Whether this view takes the width its stack has to give.
    #
    # In an `HStack` it grows along the row and takes the space the other
    # children leave (a text field beside a fixed-size button). In a `VStack`
    # it is as wide as the stack, inside the stack's padding (a full-width
    # band, footer or card). In a `VStack`, a width limit of the view's own
    # (`minimum_width` or `maximum_width`) wins over it; in an `HStack` the
    # view still grows within that limit.
    #
    # AppKit: a low horizontal hugging priority, the row's Fill distribution,
    # and for a `VStack` child a width equal to the stack's. Web: `flex: 1 1 0%`
    # in a row, `align-self: stretch` in a column.
    property fill_horizontal : Bool = false

    # Whether this view takes the width its stack has to give. See
    # `fill_horizontal`.
    def fill_horizontal? : Bool
      @fill_horizontal
    end

    # Chainable shortcut for `self.fill_horizontal = true`. Returns self.
    #
    # The name keeps the one apps already call; it sets an input and never
    # raises, unlike most `!` methods.
    def grow! : self
      @fill_horizontal = true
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

    # Returns true when any public display input differs from *previous*,
    # without allocating change records or stringified values.
    def has_patch_changes?(previous : View) : Bool
      {% begin %}
        prior = previous.as?({{@type}})
        return false unless prior
        {% for key in %w(text label value is_on selected_index title disabled badge error_message url source image_source placeholder message segments presentation hidden background foreground_color corner_radius text_color background_fill_color accessibility_label accessibility_hint accessibility_traits spacing_step spacing alignment style glyph emphasis icon symbol folded is_presented shows_sidebar shows_navigation_bar) %}
          {% if @type.instance_vars.map(&.name.stringify).includes?(key) %}
            return true if @{{key.id}} != prior.@{{key.id}}
          {% end %}
        {% end %}
        false
      {% end %}
    end

    # Compares public display inputs only. Never send callbacks, private
    # runtime state, form tokens or password values over the wire.
    def patch_changes(previous : View) : Array(PatchEvent::Change)?
      {% begin %}
        prior = previous.as?({{@type}})
        return unless prior
        changes = nil
        {% for key in %w(text label value is_on selected_index title disabled badge error_message url source image_source placeholder message segments presentation hidden background foreground_color corner_radius text_color background_fill_color accessibility_label accessibility_hint accessibility_traits spacing_step spacing alignment style glyph emphasis icon symbol folded is_presented shows_sidebar shows_navigation_bar) %}
          {% if @type.instance_vars.map(&.name.stringify).includes?(key) %}
            if @{{key.id}} != prior.@{{key.id}}
              {% if key == "text" && @type == UI::SecureField %}
                change = PatchEvent::Change.new("text", nil, nil)
              {% elsif key == "text" && @type == UI::TextField %}
                change = PatchEvent::Change.new("text", prior.secure_entry ? nil : prior.text, secure_entry ? nil : text)
              {% else %}
                change = PatchEvent::Change.new({{key}}, prior.@{{key.id}}.try(&.to_s), @{{key.id}}.try(&.to_s))
              {% end %}
              (changes ||= [] of PatchEvent::Change) << change
            end
          {% end %}
        {% end %}
        changes
      {% end %}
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

    # A list a view never made (nil) matches an empty one: reading a list
    # makes it, so one of two equal views may hold `[]` where the other
    # holds nil.
    def self.same?(value : Nil, other : Array) : Bool
      other.empty?
    end

    def self.same?(value : Array, other : Nil) : Bool
      value.empty?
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
