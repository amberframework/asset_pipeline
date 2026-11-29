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
        # Attaches the probe effect, which draws nothing. Specs and the
        # tap-latency lane use it to measure the seam on its own.
        fun apsk_effect_probe_attach(layer : Void*, effect_name : UInt8*)
      end
    {% end %}

    # Applies a view's effects to its rendered native view. The AppKit and
    # UIKit renderers call this once per view, last in
    # `apply_common_properties`, on the main thread.
    module NativeHost
      # Attaches every effect in *view* to the layer behind *native_view*.
      # A view with no effects costs one emptiness check.
      def self.apply_effects(native_view : Void*, view : UI::View) : Nil
        list_of_effects = view.list_of_effects
        return if list_of_effects.empty?
        {% if flag?(:macos) || flag?(:ios) %}
          layer = LibSwiftKitEffects.apsk_effect_host_layer(native_view)
          return if layer.null?
          list_of_effects.each { |effect| effect.attach_native(layer) }
        {% end %}
      end
    end
  end
end
