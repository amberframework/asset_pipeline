# The pointer shape a control shows, per state (survey row 15, in its
# modern form: system cursors only, no image cursors).

require "../effect"

module UI
  module Effects
    # Shows a system pointer over the control that matches what a click
    # will do: the cursor the effect names while the control is at rest,
    # hovered, pressed or focused; "not allowed" while it is disabled; and
    # the busy pointer while its action runs (web `progress`; macOS keeps
    # the arrow, as AppKit has no public busy arrow).
    #
    # The window server draws the pointer, so no frame of motion runs on the
    # main thread: the cursor changes once per state change.
    #
    # - Web: CSS `cursor` keyed off `[data-ap-effect~="state-cursor"]`,
    #   `:disabled` and `[data-ap-state="busy"]`, from `--ap-cursor`.
    # - macOS: an `NSCursor` set from a cursor-update tracking area on the host view, switched
    #   by the state hooks (`apply(state:)`).
    # - iOS: iPadOS pointer only; the system pointer effect is left as is.
    # - Linux: `gtk_widget_set_cursor` with the named cursor, documented.
    #
    # ```
    # UI::LinkButton.new("Pricing", url: "/pricing").with_effect(UI::Effects::StateCursor.new)
    # UI::Button.new("Drag").with_effect(UI::Effects::StateCursor.new(cursor: :grab))
    # ```
    struct StateCursor < UI::Effect
      runs_on :render_server

      # The pointer shape at rest. Each maps to a CSS keyword and an
      # `NSCursor`.
      enum Cursor
        # The arrow (`default`, `NSCursor.arrow`).
        Arrow
        # The pointing hand of a link (`pointer`, `NSCursor.pointingHand`).
        PointingHand
        # The text caret (`text`, `NSCursor.iBeam`).
        IBeam
        # The open hand (`grab`, `NSCursor.openHand`).
        Grab
        # The cross hair (`crosshair`, `NSCursor.crosshair`).
        Crosshair

        # The CSS `cursor` keyword.
        def css_keyword : String
          case self
          in .arrow?         then "default"
          in .pointing_hand? then "pointer"
          in .i_beam?        then "text"
          in .grab?          then "grab"
          in .crosshair?     then "crosshair"
          end
        end
      end

      {% if flag?(:macos) %}
        lib LibStateCursorEffect
          # Attaches the cursor effect to *layer*; *cursor* is a `Cursor`
          # raw value.
          fun apsk_effect_state_cursor_attach(layer : Void*, cursor : Int32)
        end
      {% end %}

      getter cursor : Cursor

      def initialize(@cursor : Cursor = Cursor::PointingHand)
      end

      def web_attributes : UI::Effect::WebAttributes
        UI::Effect::WebAttributes.new("state-cursor", [
          UI::Effect::CustomProperty.new("--ap-cursor", cursor.css_keyword),
        ])
      end

      def attach_native(layer : Void*) : Nil
        {% if flag?(:macos) %}
          LibStateCursorEffect.apsk_effect_state_cursor_attach(layer, cursor.value)
        {% end %}
      end

      def reduced_motion_form : UI::Effect::ReducedMotionForm
        # A pointer shape has no motion; it changes at once either way, and
        # the control's own motion follows Reduce Motion as usual.
        UI::Effect::ReducedMotionForm::Unchanged
      end

      def linux_fallback : UI::Effect::LinuxFallback
        UI::Effect::LinuxFallback.new(
          static_look: "the platform's default pointer",
          gtk_technique: "gtk_widget_set_cursor_from_name with the CSS cursor name, switched on the state flags")
      end
    end
  end
end
