# The native half of the effect seam: the one call the AppKit and UIKit
# renderers make for a view's effects, and the SwiftKit entry points every
# effect shares (`Sources/AssetPipelineSwiftKit/Effects/`).

module UI
  abstract struct Effect
    {% if flag?(:macos) || flag?(:ios) %}
      # The shared `@_cdecl` entry points of the SwiftKit effect host. Each
      # effect type declares its own attach entry point in its own `lib`.
      @[Link(framework: "QuartzCore")]
      lib LibSwiftKitEffects
        # The `CALayer` behind a rendered `NSView` or `UIView` (on AppKit it
        # turns on layer backing first). NULL when the view has no layer.
        fun apsk_effect_host_layer(view : Void*) : Void*
        # How many effects are attached to *layer*.
        fun apsk_effect_count(layer : Void*) : Int32
        # 1 when an effect named *effect_name* is attached to *layer*.
        fun apsk_effect_is_attached(layer : Void*, effect_name : UInt8*) : Int32
        # Sends a control state (an `APSKEffectState` raw value) to every
        # effect on *layer*.
        fun apsk_effect_apply_state(layer : Void*, state : Int32)
        # Detaches every effect on *layer*.
        fun apsk_effect_detach_all(layer : Void*)
        # Makes the effects on *layer* follow the control behind *view*:
        # hover from a tracking area on the view (macOS), and, when
        # *state_handle* is the control's state, pressed, focus, disabled
        # and the action phases. NULL *state_handle* sends hover only.
        fun apsk_effect_observe_control(view : Void*, layer : Void*, state_handle : Void*)
        # The state the effects on *layer* were last sent (a `ControlState`
        # value).
        fun apsk_effect_delivered_state(layer : Void*) : Int32
        # Attaches the probe effect, which draws nothing. Specs and the
        # tap-latency lane use it to measure the seam on its own.
        fun apsk_effect_probe_attach(layer : Void*, effect_name : UInt8*)
      end
    {% end %}

    # Applies a view's effects to its rendered native view. The AppKit and
    # UIKit renderers reach it through `UI::Effect::NativeRendererHook`, once
    # per view, after its visit has placed the native view, on the main thread.
    module NativeHost
      # Attaches every effect in *view* to the layer behind *native_view*,
      # then makes them follow the control's state: hover always (macOS),
      # and pressed, focus, disabled and the action phases when
      # *state_handle* is the control's state. A view with no effects costs
      # one emptiness check.
      def self.apply_effects(native_view : Void*, view : UI::View, state_handle : Void* = Pointer(Void).null) : Nil
        return unless view.has_effects?
        {% if flag?(:macos) || flag?(:ios) %}
          layer = LibSwiftKitEffects.apsk_effect_host_layer(native_view)
          return if layer.null?
          view.each_effect { |effect| effect.attach_native(layer) }
          LibSwiftKitEffects.apsk_effect_observe_control(native_view, layer, state_handle)
        {% end %}
      end

      # Sends *state* to the effects on *native_view*: the app's own word on
      # what the control shows, for a state the control does not report
      # itself (a view that shows busy for work elsewhere). The next change
      # the control reports sends the state it then resolves to.
      def self.send_state(native_view : UI::NativeView, state : ControlState) : Nil
        {% if flag?(:macos) || flag?(:ios) %}
          return unless native_view.handle.valid?
          layer = LibSwiftKitEffects.apsk_effect_host_layer(native_view.handle.ptr!)
          return if layer.null?
          LibSwiftKitEffects.apsk_effect_apply_state(layer, state.value)
        {% end %}
      end

      # The state the effects on *native_view* were last sent; `Rest` for a
      # view with no effects, and on platforms without native effects.
      def self.delivered_state(native_view : UI::NativeView) : ControlState
        {% if flag?(:macos) || flag?(:ios) %}
          return ControlState::Rest unless native_view.handle.valid?
          layer = LibSwiftKitEffects.apsk_effect_host_layer(native_view.handle.ptr!)
          return ControlState::Rest if layer.null?
          ControlState.from_value?(LibSwiftKitEffects.apsk_effect_delivered_state(layer)) || ControlState::Rest
        {% else %}
          ControlState::Rest
        {% end %}
      end
    end
  end
end
