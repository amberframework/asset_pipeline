# How the AppKit and UIKit renderers wire a control's tap, flip or typing to
# Crystal: an `action:` (off the main thread, with the native pending/busy/
# outcome phases) when the control has one, otherwise its instant `on_tap` /
# `on_change` block. Each wiring is a `UI::ControlBinding`, so a patch
# (`UI::MountedScreen`) can point the native control at a newer view.

{% if flag?(:macos) || flag?(:ios) %}
  require "./callback_registry"
  require "./native_view"
  require "./swiftkit_bridge"
  require "../form_state"

  module UI::Native
    # :nodoc:
    module ActionWiring
      # Raised when a control with an `action:` renders through a SwiftKit
      # archive whose state object has no action phase.
      class MissingActionPhaseError < UI::RenderError
      end

      # The binding for a button's tap; nil when nothing answers it.
      def self.tap_binding(view : UI::Button | UI::IconButton) : TapBinding?
        TapBinding.new(view) if TapBinding.answers_taps?(view)
      end

      # The binding for a toggle's flip; nil when nothing answers it.
      def self.change_binding(view : UI::Toggle) : ChangeBinding?
        ChangeBinding.new(view) if ChangeBinding.answers_flips?(view)
      end

      # C6c row 62: expressive slider. The binding for a slider release; nil
      # when nothing answers it.
      def self.slider_binding(view : UI::Slider) : SliderReleaseBinding?
        SliderReleaseBinding.new(view) if SliderReleaseBinding.answers_releases?(view)
      end

      # The binding for a stepper's steps; nil when nothing answers them.
      def self.step_binding(view : UI::Stepper) : StepBinding?
        StepBinding.new(view) if StepBinding.answers_steps?(view)
      end

      # The binding for a text field's typing; nil when nothing answers it.
      # Building it registers the field's name with the current
      # `UI::FormState` (`UI::FormStateRendererHook.wrap_text_handler`).
      def self.text_binding(view : UI::TextField) : TextBinding?
        if text_handler = UI::FormStateRendererHook.wrap_text_handler(view)
          TextBinding.new(view, text_handler)
        end
      end

      # Turns the native action phases on for a rendered control that has an
      # `action:`; a control without one keeps firing on every tap.
      def self.enable_phases(view : UI::Button | UI::IconButton | UI::Toggle | UI::Slider, state_handle : Void*) : Nil
        return unless view.has_an_action?
        if LibSwiftKitBridge.apsk_action_enable(state_handle) != 0
          # Rendered again while its action runs: show busy and the outcome.
          view.show_running_action_on(state_handle)
          return
        end
        raise MissingActionPhaseError.new("#{view.class}: its native state carries no action phase (SwiftKit archive older than the Crystal sources?)")
      end
    end

    # :nodoc:
    # A button's or icon button's tap: its `action:`, or else its `on_tap`.
    class TapBinding < UI::ControlBinding
      getter token : UInt64 = 0_u64

      def self.answers_taps?(view : UI::AnswersTaps) : Bool
        view.has_an_action? || !view.on_tap.nil?
      end

      # A module type: a union of the two view classes would widen to `UI::View`.
      @view : UI::AnswersTaps

      def initialize(@view : UI::AnswersTaps)
        @token = UI::CallbackRegistry.register_action { fire }
      end

      def rebind(view : UI::View) : Bool
        if view.is_a?(UI::Button)
          rebind_control(view)
        elsif view.is_a?(UI::IconButton)
          rebind_control(view)
        else
          false
        end
      end

      private def rebind_control(view : UI::Button | UI::IconButton) : Bool
        return false unless view.class == @view.class
        return false unless view.has_an_action? == @view.has_an_action? && TapBinding.answers_taps?(view)
        @view = view
        true
      end

      private def fire : Nil
        view = @view
        if view.has_an_action?
          view.run_action_for_tap
        elsif tap_handler = view.on_tap
          tap_handler.call
        end
      end
    end

    # :nodoc:
    # A toggle's flip: its `action_builder:`, or else its `on_change`.
    class ChangeBinding < UI::ControlBinding
      getter token : UInt64 = 0_u64

      def self.answers_flips?(view : UI::Toggle) : Bool
        view.has_an_action? || !view.on_change.nil?
      end

      # The value the switch last reported, or nil before the first flip and
      # after a patch set the value.
      getter last_reported_value : Bool? = nil

      @view : UI::Toggle

      def initialize(@view : UI::Toggle)
        @token = UI::CallbackRegistry.register_action_with_value { |value| fire(value != 0.0) }
      end

      def rebind(view : UI::View) : Bool
        if view.is_a?(UI::Toggle)
          return false unless view.has_an_action? == @view.has_an_action? && ChangeBinding.answers_flips?(view)
          @view = view
          true
        else
          false
        end
      end

      # Called after a patch set the switch's value: it shows that value now.
      def forget_reported_value : Nil
        @last_reported_value = nil
      end

      private def fire(is_on : Bool) : Nil
        @last_reported_value = is_on
        view = @view
        if view.has_an_action?
          view.run_action_for_change(is_on)
        elsif change_handler = view.on_change
          change_handler.call(is_on)
        end
      end
    end

    # :nodoc:
    # A text field's typing. Remembers the last text the field reported, so
    # a patch can tell a screen that echoes the typed text back (leave the
    # field alone) from one that sets new text.
    class TextBinding < UI::ControlBinding
      getter token : UInt64 = 0_u64

      # The text the native field last reported, or nil before the first
      # keystroke.
      getter last_reported_text : String? = nil

      @view : UI::TextField
      @text_handler : Proc(String, Nil)

      def initialize(@view : UI::TextField, @text_handler : Proc(String, Nil))
        @token = UI::CallbackRegistry.register_string(->(text : String) { fire(text) })
      end

      def rebind(view : UI::View) : Bool
        if view.is_a?(UI::TextField)
          text_handler = UI::FormStateRendererHook.wrap_text_handler(view)
          return false unless text_handler
          @view = view
          @text_handler = text_handler
          true
        else
          false
        end
      end

      private def fire(text : String) : Nil
        @last_reported_text = text
        @text_handler.call(text)
      end
    end

    # :nodoc:
    # C6c row 62: expressive slider. A slider release: its `action_builder:`,
    # or else its `on_change`. The native slider reports once, when the
    # person lets go.
    class SliderReleaseBinding < UI::ControlBinding
      getter token : UInt64 = 0_u64

      def self.answers_releases?(view : UI::Slider) : Bool
        view.has_an_action? || !view.on_change.nil?
      end

      # The value the slider last reported, or nil before the first release
      # and after a patch set the value.
      getter last_reported_value : Float64? = nil

      @view : UI::Slider

      def initialize(@view : UI::Slider)
        @token = UI::CallbackRegistry.register_action_with_value { |value| fire(value) }
      end

      def rebind(view : UI::View) : Bool
        if view.is_a?(UI::Slider)
          return false unless view.has_an_action? == @view.has_an_action? && SliderReleaseBinding.answers_releases?(view)
          @view = view
          true
        else
          false
        end
      end

      # Called after a patch set the slider's value: it shows that value now.
      def forget_reported_value : Nil
        @last_reported_value = nil
      end

      private def fire(value : Float64) : Nil
        @last_reported_value = value
        view = @view
        if view.has_an_action?
          view.run_action_for_change(value)
        elsif change_handler = view.on_change
          change_handler.call(value)
        end
      end
    end

    # :nodoc:
    # A stepper's steps: its `on_change` with the new value. A patch points
    # it at the newer view, so the mounted stepper (and its rolling value)
    # stays on screen while the screen renders again after each step.
    class StepBinding < UI::ControlBinding
      getter token : UInt64 = 0_u64

      def self.answers_steps?(view : UI::Stepper) : Bool
        !view.on_change.nil?
      end

      # The value the stepper last reported, or nil before the first step
      # and after a patch set the value.
      getter last_reported_value : Float64? = nil

      @view : UI::Stepper

      def initialize(@view : UI::Stepper)
        @token = UI::CallbackRegistry.register_action_with_value { |value| fire(value) }
      end

      def rebind(view : UI::View) : Bool
        if view.is_a?(UI::Stepper)
          return false unless StepBinding.answers_steps?(view)
          @view = view
          true
        else
          false
        end
      end

      # Called after a patch set the stepper's value: it shows that value now.
      def forget_reported_value : Nil
        @last_reported_value = nil
      end

      private def fire(value : Float64) : Nil
        @last_reported_value = value
        if change_handler = @view.on_change
          change_handler.call(value)
        end
      end
    end
  end
{% end %}
