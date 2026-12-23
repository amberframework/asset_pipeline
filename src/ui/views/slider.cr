# Continuous-value slider control with configurable range and step.
# Part of the asset_pipeline cross-platform UI::View catalog.

require "../view"
require "../icon"
require "../action"
{% if flag?(:macos) || flag?(:ios) %}
  require "../native/swiftkit_bridge"
{% end %}

# Top-level namespace for the asset_pipeline cross-platform UI system.
module UI
  # How a `UI::Slider` is drawn.
  #
  # ```
  # slider = UI::Slider.new(0.0, 100.0, 60.0)
  # slider.style = UI::SliderStyle::Expressive
  # ```
  enum SliderStyle
    # The platform's own slider (SwiftUI's on Apple platforms, the browser's
    # range input on the web).
    Automatic
    # The Material 3 Expressive slider (effect survey row 62): a 16-point
    # track cut in two by a tall, thin handle with a 6-point gap on each
    # side, and a stop dot near the far end. The handle narrows while held,
    # follows the pointer one to one, snaps onto a step on `spring-snappy`
    # and, after a failed action, springs back to the old value on
    # `spring-smooth`.
    Expressive
  end

  # Slider — Continuous-value slider control with configurable range and step.
  #
  # A change is answered by either `on_change` (main thread, instant) or
  # `action_builder`, which builds a `UI::Action` from the new value and runs
  # it off the main thread, once, when the person lets go. After
  # `ActionOutcome::Failure` the slider returns to the value it had before
  # the drag and shows the message.
  #
  # Actions run on the expressive style (`SliderStyle::Expressive`), which
  # carries the busy, error and revert looks: a slider given an
  # `action_builder` is drawn in that style, and setting
  # `SliderStyle::Automatic` on it raises `ArgumentError`.
  class Slider < View
    # Optional vector thumb for a standard Apple slider, such as `:crystal`.
    property knob_icon : UI::Icon::Glyph? = nil
    # Evenly spaced, optional annotations. They do not affect snapping.
    property tick_labels : Array(String) = [] of String

    include RunsActions

    # Keeps its natural size in a `UI::ZStack` (`View#fills_overlay?`).
    def fills_overlay? : Bool
      false
    end

    getter value : Float64 = 0.0

    # Reactive setter — programmatically drag a rendered SwiftUI Slider
    # without firing the `on_change` callback (Crystal-initiated mutation
    # would otherwise loop). See `apsk_slider_set_value` for the
    # SwiftKit-side implementation.
    def value=(new_value : Float64) : Float64
      @value = new_value
      {% if flag?(:macos) || flag?(:ios) %}
        if sh = @swiftkit_state_handle
          LibSwiftKitBridge.apsk_slider_set_value(sh, new_value)
        end
      {% end %}
      new_value
    end

    property minimum : Float64 = 0.0
    property maximum : Float64 = 1.0
    property step : Float64 = 0.0 # 0 = continuous
    property label : String = ""
    property tint_color : Color? = nil
    property on_change : Proc(Float64, Nil)? = nil
    # Whether the slider is non-interactive (drawn at half opacity).
    property? disabled : Bool = false

    # How the slider is drawn; `SliderStyle::Automatic` keeps the platform's
    # own slider. A slider with an action is always expressive.
    #
    # ```
    # volume = UI::Slider.new(0.0, 100.0, 60.0)
    # volume.style = UI::SliderStyle::Expressive
    # ```
    getter style : SliderStyle = SliderStyle::Automatic

    # Sets how the slider is drawn. Raises `ArgumentError` for
    # `SliderStyle::Automatic` on a slider with an action, which only the
    # expressive style runs.
    def style=(new_style : SliderStyle) : SliderStyle
      if new_style.automatic? && has_an_action?
        raise ArgumentError.new("UI::Slider: a slider with an action_builder runs it in the expressive style; SliderStyle::Automatic has no busy, error or revert look")
      end
      @style = new_style
    end

    # Builds the action a release runs off the main thread, from the new
    # value (`on_change` is not called when this is set).
    getter action_builder : Proc(Float64, Action)? = nil

    # Sets the action a release runs; a slider with an action is drawn in the
    # expressive style.
    def action_builder=(builder : Proc(Float64, Action)?) : Proc(Float64, Action)?
      @style = SliderStyle::Expressive if builder
      @action_builder = builder
    end

    @[RuntimeState]
    @value_before_action : Float64 = 0.0

    def initialize(@minimum : Float64 = 0.0, @maximum : Float64 = 1.0, @value : Float64 = 0.0)
    end

    def initialize(@minimum : Float64 = 0.0, @maximum : Float64 = 1.0, @value : Float64 = 0.0, &block : Float64 -> Nil)
      @on_change = block
    end

    # A slider whose releases run the action *action_builder* builds from
    # the new value, drawn in the expressive style:
    #
    # ```
    # UI::Slider.new(0.0, 100.0, volume, action_builder: Proc(Float64, UI::Action).new { |level| Audio::SaveVolume.new(level) })
    # ```
    def initialize(@minimum : Float64, @maximum : Float64, @value : Float64, *, @action_builder : Proc(Float64, Action), @on_outcome : Proc(ActionOutcome, Nil)? = nil)
      @style = SliderStyle::Expressive
    end

    # Whether a release runs an action (`action_builder`) rather than
    # `on_change`.
    def has_an_action? : Bool
      !@action_builder.nil?
    end

    def accept(visitor : PlatformVisitor)
      visitor.visit(self)
    end

    # Answers a release the native slider reported (main thread): records
    # the new value and starts the action built from it.
    def run_action_for_change(new_value : Float64) : Nil
      builder = @action_builder
      return unless builder
      if running_an_action?
        show_running_action_on(@swiftkit_state_handle)
        self.value = @value
        return
      end
      @value_before_action = @value
      @value = new_value # the native slider already shows it
      action = begin
        builder.call(new_value)
      rescue error
        ReportActionBuildFailure.new(PerformActionOffMainThread.failure_for("UI::Slider action builder", error).message)
      end
      start_action(action)
    end

    private def show_outcome(outcome : ActionOutcome, list_of_states : Array(Void*)) : Nil
      return unless outcome.is_a?(ActionOutcome::Failure)
      @value = @value_before_action
      # Through the states the action holds, which stay alive until this
      # returns, as `UI::Toggle` does.
      {% if flag?(:macos) || flag?(:ios) %}
        list_of_states.each { |state_handle| LibSwiftKitBridge.apsk_slider_set_value(state_handle, @value) }
      {% end %}
    end
  end
end
