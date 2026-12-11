# Compact icon-only button used for toolbar and inline actions.
# Part of the asset_pipeline cross-platform UI::View catalog.

require "../view"
require "../action"
{% if flag?(:macos) || flag?(:ios) %}
  require "../native/swiftkit_bridge"
{% end %}

# Top-level namespace for the asset_pipeline cross-platform UI system.
module UI
  # A button that displays an icon (system symbol or image name) instead of text.
  #
  # Like `UI::Button`, it answers a tap with either an `action:` that runs
  # off the main thread (pressed, then busy after 100 ms, then the outcome)
  # or an instant `on_tap` block on the main thread.
  class IconButton < View
    # Keeps its natural size in a `UI::ZStack` (`View#fills_overlay?`).
    def fills_overlay? : Bool
      false
    end

    include RunsActions
    include AnswersTaps

    # Icon name (SF Symbol on Apple, material icon on Android, icon class on web)
    property icon : String

    # Optional text label displayed alongside or below the icon
    property label : String? = nil

    # Icon size in points
    property icon_size : Float64 = 24.0

    # Foreground/tint color
    property tint_color : Color = Color.new(r: 0.0, g: 0.478, b: 1.0)

    # Whether the button is disabled
    property disabled : Bool = false

    def disabled_for_interaction? : Bool
      @disabled
    end

    # Callback on tap, on the main thread (`action` takes precedence)
    property on_tap : Proc(Nil)? = nil

    # Work the button runs off the main thread when tapped
    property action : Action? = nil

    def initialize(@icon : String)
    end

    # An icon button whose tap runs *action* off the main thread.
    def initialize(@icon : String, *, @action : Action, @on_outcome : Proc(ActionOutcome, Nil)? = nil)
    end

    def initialize(@icon : String, &block : -> Nil)
      @on_tap = block
    end

    def accept(visitor : PlatformVisitor)
      visitor.visit(self)
    end

    # Whether a tap runs an `action` rather than `on_tap`.
    def has_an_action? : Bool
      !@action.nil?
    end

    # Answers a tap the native button reported (main thread).
    def run_action_for_tap : Nil
      if action = @action
        start_action(action)
      end
    end
  end
end
