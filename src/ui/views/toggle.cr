# On / off toggle switch with optional label.
# Part of the asset_pipeline cross-platform UI::View catalog.

require "../view"
require "../action"
{% if flag?(:macos) || flag?(:ios) %}
  require "../native/swiftkit_bridge"
{% end %}

# Top-level namespace for the asset_pipeline cross-platform UI system.
module UI
  # Toggle — On / off toggle switch with optional label.
  #
  # A flip is answered by either `on_change` (main thread, instant) or
  # `action`, which builds a `UI::Action` from the new value and runs it off
  # the main thread. While that action runs, the toggle shows busy after
  # 100 ms and further flips are put back; after `ActionOutcome::Failure`
  # the toggle returns to its previous value and shows the message.
  class Toggle < View
    # Keeps its natural size in a `UI::ZStack` (`View#fills_overlay?`).
    def fills_overlay? : Bool
      false
    end

    include RunsActions

    getter is_on : Bool = false

    # Reactive setter — programmatically flips a rendered SwiftUI Toggle
    # without firing the `on_change` callback (Crystal initiated the
    # mutation; firing the proc back at Crystal would loop). See
    # `apsk_toggle_set_value` (Swift `@_cdecl`) for the SwiftKit-side
    # implementation.
    def is_on=(new_value : Bool) : Bool
      @is_on = new_value
      {% if flag?(:macos) || flag?(:ios) %}
        if sh = @swiftkit_state_handle
          LibSwiftKitBridge.apsk_toggle_set_value(sh, new_value ? 1 : 0)
        end
      {% end %}
      new_value
    end

    property label : String = ""
    property style : ToggleStyle = ToggleStyle::Switch
    property tint_color : Color? = nil

    # The toggle's look. `Native` keeps the platform switch; the others draw
    # a switch colored by the four colors below (see `UI::ToggleAppearance`).
    #
    # ```
    # switch = UI::Toggle.new("Sync", true)
    # switch.appearance = UI::ToggleAppearance::Pill
    # switch.track_color = UI::ColorRole::SurfaceSunken
    # switch.on_color = UI::ColorRole::BrandPrimary
    # ```
    property appearance : ToggleAppearance = ToggleAppearance::Native
    # The track while off; nil uses the theme's sunken surface.
    property track_color : SurfaceColor? = nil
    # The knob; nil uses the theme's panel surface.
    property knob_color : SurfaceColor? = nil
    # The track (Pill) or the knob (Rocker) or the lamp (Slide) while on;
    # nil uses the theme's brand color.
    property on_color : SurfaceColor? = nil
    # The lamp of a `LampPill` while on; nil uses the theme's warning color.
    property lamp_color : SurfaceColor? = nil

    property on_change : Proc(Bool, Nil)? = nil

    # Builds the action a flip runs off the main thread, from the new value
    # (`on_change` is not called when this is set).
    property action_builder : Proc(Bool, Action)? = nil

    @[RuntimeState]
    @value_before_action : Bool = false

    # Whether the toggle is non-interactive (grayed out).
    # Maps to NSButton setEnabled:NO (AppKit) and UISwitch setEnabled:NO (UIKit).
    property disabled : Bool = false

    def disabled_for_interaction? : Bool
      @disabled
    end

    def initialize(@label : String = "", @is_on : Bool = false)
    end

    def initialize(@label : String = "", @is_on : Bool = false, &block : Bool -> Nil)
      @on_change = block
    end

    # A toggle whose flips run the action *action_builder* builds from the
    # new value:
    #
    # ```
    # UI::Toggle.new("Sync", sync_on, action_builder: Proc(Bool, UI::Action).new { |is_on| Sync::SaveSetting.new(is_on) })
    # ```
    def initialize(@label : String, @is_on : Bool, *, @action_builder : Proc(Bool, Action), @on_outcome : Proc(ActionOutcome, Nil)? = nil)
    end

    # Whether a flip runs an action (`action_builder`) rather than `on_change`.
    def has_an_action? : Bool
      !@action_builder.nil?
    end

    def accept(visitor : PlatformVisitor)
      visitor.visit(self)
    end

    # Answers a flip the native toggle reported (main thread): records the
    # new value and starts the action built from it.
    def run_action_for_change(new_value : Bool) : Nil
      builder = @action_builder
      return unless builder
      if running_an_action?
        # A toggle rendered again after the first flip: it shows busy too,
        # and its switch goes back to the value the running action keeps.
        show_running_action_on(@swiftkit_state_handle)
        self.is_on = @is_on
        return
      end
      @value_before_action = @is_on
      @is_on = new_value # the native switch already shows it
      action = begin
        builder.call(new_value)
      rescue error
        ReportActionBuildFailure.new(PerformActionOffMainThread.failure_for("UI::Toggle action builder", error).message)
      end
      start_action(action)
    end

    private def show_outcome(outcome : ActionOutcome, list_of_states : Array(Void*)) : Nil
      return unless outcome.is_a?(ActionOutcome::Failure)
      @is_on = @value_before_action
      # Through the states the action holds, which stay alive until this
      # returns, not through `swiftkit_state_handle`, which a rebuild may
      # have released.
      {% if flag?(:macos) || flag?(:ios) %}
        list_of_states.each { |state_handle| LibSwiftKitBridge.apsk_toggle_set_value(state_handle, @is_on ? 1 : 0) }
      {% end %}
    end
  end
end
