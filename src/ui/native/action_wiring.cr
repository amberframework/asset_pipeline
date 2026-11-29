# How the AppKit and UIKit renderers wire a control's tap or flip to Crystal:
# an `action:` (off the main thread, with the native pending/busy/outcome
# phases) when the control has one, otherwise its instant `on_tap` /
# `on_change` block.

{% if flag?(:macos) || flag?(:ios) %}
  require "./callback_registry"
  require "./swiftkit_bridge"

  module UI::Native
    # :nodoc:
    module ActionWiring
      # Raised when a control with an `action:` renders through a SwiftKit
      # archive whose state object has no action phase.
      class MissingActionPhaseError < UI::RenderError
      end

      # The callback token for a button's tap; 0 when nothing answers it.
      def self.tap_token(view : UI::Button | UI::IconButton) : UInt64
        if view.has_an_action?
          UI::CallbackRegistry.register_action { view.run_action_for_tap }
        elsif tap_handler = view.on_tap
          UI::CallbackRegistry.register_action(&tap_handler)
        else
          0_u64
        end
      end

      # The callback token for a toggle's flip; 0 when nothing answers it.
      def self.change_token(view : UI::Toggle) : UInt64
        if view.has_an_action?
          UI::CallbackRegistry.register_action_with_value { |value| view.run_action_for_change(value != 0.0) }
        elsif change_handler = view.on_change
          UI::CallbackRegistry.register_action_with_value { |value| change_handler.call(value != 0.0) }
        else
          0_u64
        end
      end

      # Turns the native action phases on for a rendered control that has an
      # `action:`; a control without one keeps firing on every tap. On macOS
      # it also pins the control's hosting view (*native_view*) to its size
      # (`apsk_action_pin_size`).
      def self.enable_phases(view : UI::Button | UI::IconButton | UI::Toggle, state_handle : Void*, native_view : Void*) : Nil
        return unless view.has_an_action?
        if LibSwiftKitBridge.apsk_action_enable(state_handle) != 0
          {% if flag?(:macos) %}
            LibSwiftKitBridge.apsk_action_pin_size(state_handle, native_view)
          {% end %}
          # Rendered again while its action runs: show busy and the outcome.
          view.show_running_action_on(state_handle)
          return
        end
        raise MissingActionPhaseError.new("#{view.class}: its native state carries no action phase (SwiftKit archive older than the Crystal sources?)")
      end
    end
  end
{% end %}
