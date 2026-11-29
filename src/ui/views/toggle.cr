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
    property on_change : Proc(Bool, Nil)? = nil

    # Builds the action a flip runs off the main thread, from the new value
    # (`on_change` is not called when this is set).
    property action : Proc(Bool, Action)? = nil

    @value_before_action : Bool = false

    # Whether the toggle is non-interactive (grayed out).
    # Maps to NSButton setEnabled:NO (AppKit) and UISwitch setEnabled:NO (UIKit).
    property disabled : Bool = false

    def initialize(@label : String = "", @is_on : Bool = false)
    end

    def initialize(@label : String = "", @is_on : Bool = false, &block : Bool -> Nil)
      @on_change = block
    end

    # A toggle whose flips run the action *action* builds from the new value.
    def initialize(@label : String, @is_on : Bool, *, @action : Proc(Bool, Action), @on_outcome : Proc(ActionOutcome, Nil)? = nil)
    end

    def accept(visitor : PlatformVisitor)
      visitor.visit(self)
    end

    # Answers a flip the native toggle reported (main thread): records the
    # new value and starts the action built from it.
    def run_action_for_change(new_value : Bool) : Nil
      builder = @action
      return unless builder
      return if running_an_action?
      @value_before_action = @is_on
      @is_on = new_value # the native switch already shows it
      action = begin
        builder.call(new_value)
      rescue error
        ReportActionBuildFailure.new(PerformActionOffMainThread.failure_for("UI::Toggle action builder", error).message)
      end
      start_action(action)
    end

    private def show_outcome(outcome : ActionOutcome) : Nil
      self.is_on = @value_before_action if outcome.is_a?(ActionOutcome::Failure)
    end
  end
end
