# Tappable button with HIG-conformant styling for primary, secondary, and tinted roles.
# Part of the asset_pipeline cross-platform UI::View catalog.

require "../view"
require "../action"
{% if flag?(:macos) || flag?(:ios) %}
  require "../native/swiftkit_bridge"
{% end %}

# Top-level namespace for the asset_pipeline cross-platform UI system.
module UI
  # Visual presentation style for UI::Button.
  #
  # Maps to UIButton.Configuration variants on iOS 15+ and to NSButton
  # bezel / fill attributes on macOS. HIG: "Use a consistent style to help
  # people understand which buttons perform primary versus secondary actions."
  #
  #   Default    — bordered system button. SwiftUI's `.bordered` on iOS /
  #                NSBezelStyleRounded. The standard interactive affordance
  #                for most secondary and utility actions.
  #   Prominent  — filled blue (or red when role == :destructive). Primary
  #                call-to-action per HIG: "Use a filled button for the most
  #                likely action in a view." UIButton.Configuration.filled() /
  #                NSButton with bezelColor = controlAccentColor.
  #   Tinted     — translucent tint fill, a softer alternative to Prominent
  #                for secondary CTAs. UIButton.Configuration.tinted() /
  #                NSButton with NSBezelStyleFlexiblePush.
  #   Bordered   — explicit bordered button (same as Default on most surfaces;
  #                use when you want to be explicit in code). Resolves
  #                identically to Default in both renderers.
  #   Borderless — no bezel; label text only. UIButton.Configuration.plain() /
  #                NSButton with isBordered = false. Use for low-prominence
  #                inline actions (e.g. "Learn more", "See details").
  enum ButtonStyle
    Default
    Prominent
    Tinted
    Bordered
    Borderless
  end

  # A tappable button with a text label.
  #
  # Two ways to answer a tap:
  #
  # * `action:` (the default for real work): a `UI::Action` whose `perform`
  #   runs off the main thread. The native button shows its pressed look,
  #   then busy after 100 ms (a spinner in place of the label), then the
  #   outcome: a check mark for `ActionOutcome::Success`, the message under
  #   the button for `ActionOutcome::Failure`. Taps while the action runs
  #   are dropped. `on_outcome` runs on the main thread afterward.
  # * `on_tap` (a block): runs on the main thread at once, for instant
  #   changes such as flipping a local flag. Keep it under 2 ms: no file,
  #   database or network calls.
  #
  # When both are set, `action` answers the tap. Buttons can be disabled to
  # prevent interaction.
  class Button < View
    # Keeps its natural size in a `UI::ZStack` (`View#fills_overlay?`).
    def fills_overlay? : Bool
      false
    end

    include RunsActions
    include AnswersTaps

    # HTML form-submission role for `UI::Button` on the web target.
    # Native renderers (AppKit / UIKit) ignore this property —
    # buttons are dispatched via `on_tap` on native.
    #
    # * `Button` — non-submitting; the default. Web emits `type="button"`.
    # * `Submit` — submits the enclosing `<form>`. Web emits `type="submit"`.
    # * `Reset`  — resets the enclosing `<form>`. Web emits `type="reset"`.
    #
    # `UI::Form` web-visit auto-promotes a single-button form's lone
    # Button from `Type::Button` to `Type::Submit`. Multi-button forms
    # MUST set `type: UI::Button::Type::Submit` explicitly on the
    # intended submitter — no surprising "last button wins" convention.
    enum Type
      Button
      Submit
      Reset
    end

    # The button's display label
    getter label : String

    # Sets the label; on a rendered button the native title changes in
    # place (reactive, no rebuild).
    def label=(new_label : String) : String
      @label = new_label
      {% if flag?(:macos) || flag?(:ios) %}
        if sh = @swiftkit_state_handle
          LibSwiftKitBridge.apsk_button_set_label(sh, new_label.to_unsafe)
        end
      {% end %}
      new_label
    end

    # Font for the button label
    property font : Font = Font.new

    # Foreground (label) color
    property foreground_color : Color = Color.new(r: 0.0, g: 0.478, b: 1.0)

    # Whether the button is disabled (non-interactive).
    #
    # Reactive: after the renderer has emitted the SwiftUI hosting view,
    # mutating this property propagates through the SwiftKit bridge so
    # SwiftUI re-renders the Button with `.disabled(true)` / `.disabled(false)`
    # without a tree rebuild. Setters issued before the view has been
    # rendered are plain property assignments — the next render seeds the
    # reactive state from the new value. Phase 6.11 added the reactive
    # path so the Voyager Todo editor can flip Save's disabled state as
    # the user types (blank title → disabled; non-blank → enabled) without
    # rebuilding the whole screen.
    getter disabled : Bool = false

    # Face the native button draws while the pointer is over it, in place of
    # its resting surface (`background_fill_color`, `linear_gradient`, inner
    # and drop shadows). `nil` keeps the resting face under a faint hover
    # tint.
    #
    # ```
    # save = UI::Button.new("Save", style: UI::ButtonStyle::Borderless) { save_meeting }
    # save.background_fill_color = UI::Color.new(r: 0.93, g: 0.91, b: 0.87)
    # save.corner_radius = 6.0
    # save.hovered_surface_style = UI::SurfaceStyle.new(
    #   background_fill_color: UI::Color.new(r: 0.96, g: 0.94, b: 0.9))
    # ```
    #
    # On AppKit the hovered and pressed faces are drawn once, beside the
    # resting face, when the button mounts; hover and press only show one
    # face and hide the others. It follows real pointer hover and
    # `preview_state` Hover; a disabled button always rests. The web
    # renderer ignores it.
    property hovered_surface_style : SurfaceStyle? = nil

    # Face the native button draws while it is pressed, in place of its
    # resting surface. `nil` keeps the resting face and, when the button has
    # one, shades it slightly. It follows a real press and `preview_state`
    # Pressed, like `hovered_surface_style`.
    property pressed_surface_style : SurfaceStyle? = nil

    def has_interaction_states? : Bool
      super || !@hovered_surface_style.nil? || !@pressed_surface_style.nil?
    end

    def interaction_faces_match?(other : View) : Bool
      other_button = other.as?(Button)
      return false unless other_button
      @hovered_surface_style == other_button.hovered_surface_style &&
        @pressed_surface_style == other_button.pressed_surface_style
    end

    def disabled_for_interaction? : Bool
      @disabled
    end

    def disabled=(new_value : Bool) : Bool
      @disabled = new_value
      {% if flag?(:macos) || flag?(:ios) %}
        if sh = @swiftkit_state_handle
          LibSwiftKitBridge.apsk_button_set_disabled(sh, new_value ? 1 : 0)
        end
      {% end %}
      new_value
    end

    # Callback invoked on the main thread when the button is tapped (see the
    # class comment; `action` takes precedence).
    property on_tap : Proc(Nil)? = nil

    # Work the button runs off the main thread when tapped (see the class
    # comment).
    property action : Action? = nil

    # Semantic role for the button. HIG-standard values:
    #   :default      — ordinary action (no special styling)
    #   :primary      — the main action of the screen. Without a style of its
    #                   own it is filled on iOS, like `ButtonStyle::Prominent`;
    #                   the other platforms draw it like :default
    #   :secondary    — an action beside the main one. Without a style of its
    #                   own it is bordered on iOS and macOS, like
    #                   `ButtonStyle::Bordered`
    #   :destructive  — action destroys data; renderers color the label red
    #   :cancel       — dismisses a presentation surface; renderers weight
    #                   the label Semibold per HIG
    #
    # A style the app sets always wins over the look of the role. Any other
    # name is drawn like :default.
    property role : Symbol = :default

    # The style the app chose, or `nil` when it chose none and the role may
    # pick the look (see `role`). An explicit `ButtonStyle::Default` counts as
    # chosen.
    getter chosen_style : ButtonStyle? = nil

    # Visual style, `ButtonStyle::Default` when the app chose none. See
    # ButtonStyle for full documentation. Default renders as a system bordered
    # button; override to Prominent for filled-blue primary CTAs or Borderless
    # for text-link style.
    def style : ButtonStyle
      @chosen_style || ButtonStyle::Default
    end

    # Chooses the visual style; `nil` leaves the look to the role again.
    def style=(new_style : ButtonStyle?) : ButtonStyle?
      @chosen_style = new_style
    end

    # Leading SF Symbol glyph name (macOS 11+ / iOS 13+). When non-nil the
    # renderers prepend an SF Symbol image to the button. Unknown symbol
    # names are silently skipped rather than crashing.
    property symbol : String? = nil

    # HTML form-submission role on the web target. See `UI::Button::Type`.
    # Defaults to `Type::Button` (non-submitting). Set explicitly on the
    # button intended to submit a `UI::Form` — multi-button forms do NOT
    # auto-promote; only single-button forms do (see `UI::Form`).
    property type : Type = Type::Button

    def initialize(@label : String, *, @role : Symbol = :default, style @chosen_style : ButtonStyle? = nil, @symbol : String? = nil, @type : Type = Type::Button)
    end

    # A button whose tap runs *action* off the main thread; *on_outcome*, when
    # given, runs on the main thread after the button shows the outcome.
    def initialize(@label : String, *, @action : Action, @on_outcome : Proc(ActionOutcome, Nil)? = nil, @role : Symbol = :default, style @chosen_style : ButtonStyle? = nil, @symbol : String? = nil, @type : Type = Type::Button)
    end

    # Convenience constructor that accepts a tap handler block
    def initialize(@label : String, *, @role : Symbol = :default, style @chosen_style : ButtonStyle? = nil, @symbol : String? = nil, @type : Type = Type::Button, &block : -> Nil)
      @on_tap = block
    end

    def accept(visitor : PlatformVisitor)
      visitor.visit(self)
    end

    # Whether a tap runs an `action` rather than `on_tap`.
    def has_an_action? : Bool
      !@action.nil?
    end

    # Answers a tap the native button reported: starts `action` off the main
    # thread, or does nothing while one is running. Renderers call it on the
    # main thread.
    def run_action_for_tap : Nil
      if action = @action
        start_action(action)
      end
    end

    # ---- Phase 3 Remediation 4 reactive overrides ----------------------
    #
    # Override the three setters that the SwiftKit bridge can mutate at
    # runtime so a property change after the renderer has emitted the
    # SwiftUI hosting view propagates to a SwiftUI re-render of just the
    # affected modifier. Setters issued before the view is rendered are
    # plain property assignments — the next render seeds reactive state
    # from the new value.
    #
    # `background` and `corner_radius` live on UI::View; the override
    # delegates to a single helper so all three call-sites stay
    # consistent.

    def background=(new_color : Color?) : Color?
      @background = new_color
      {% if flag?(:macos) || flag?(:ios) %}
        if sh = @swiftkit_state_handle
          if c = new_color
            LibSwiftKitBridge.apsk_button_set_background_color(sh, c.r, c.g, c.b, c.a)
          else
            LibSwiftKitBridge.apsk_button_clear_background_color(sh)
          end
        end
      {% end %}
      new_color
    end

    def foreground_color=(new_color : Color) : Color
      @foreground_color = new_color
      {% if flag?(:macos) || flag?(:ios) %}
        if sh = @swiftkit_state_handle
          LibSwiftKitBridge.apsk_button_set_foreground_color(
            sh, new_color.r, new_color.g, new_color.b, new_color.a,
          )
        end
      {% end %}
      new_color
    end

    def corner_radius=(new_radius : Float64) : Float64
      @corner_radius = new_radius
      {% if flag?(:macos) || flag?(:ios) %}
        if sh = @swiftkit_state_handle
          if new_radius == 0.0
            LibSwiftKitBridge.apsk_button_clear_corner_radius(sh)
          else
            LibSwiftKitBridge.apsk_button_set_corner_radius(sh, new_radius)
          end
        end
      {% end %}
      new_radius
    end
  end
end
