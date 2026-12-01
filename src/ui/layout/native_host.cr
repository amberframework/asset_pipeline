# The native half of the layout utilities: the AppKit and UIKit renderers
# apply a view's aspect ratio and hit testing to its native view after each
# visit (`UI::Effect::NativeRendererHook`), so every view type is covered with
# no change to its visit. The SwiftKit side is
# `Sources/AssetPipelineSwiftKit/Layout/APSKLayoutUtilities.swift`.

module UI
  module Layout
    {% if flag?(:macos) || flag?(:ios) %}
      # The `@_cdecl` entry points of `APSKLayoutUtilities.swift`.
      @[Link(framework: "Foundation")]
      lib LibSwiftKitLayout
        # Keeps *view* at *ratio* (width divided by height) with one
        # priority-999 constraint (none when *view* already pins both its
        # width and height); a second call replaces the first.
        fun apsk_layout_set_aspect_ratio(view : Void*, ratio : Float64)
        # The ratio last set on *view*, or 0 when it has none.
        fun apsk_layout_aspect_ratio(view : Void*) : Float64
        # 1 lets taps and clicks pass through *view*; 0 restores them.
        fun apsk_layout_set_passes_hits_through(view : Void*, passes : Int32)
        # 1 when *view* passes taps and clicks through.
        fun apsk_layout_passes_hits_through(view : Void*) : Int32
        # A new, +1 retained view for a `UI::ZStack` that lays its children out
        # by *alignment* (a `UI::Alignment` value); on macOS it also skips
        # pass-through children when it finds the view under the pointer.
        fun apsk_layout_make_overlay_stack(alignment : Int32) : Void*
        # Marks *view* (1) to fill the overlay stack it sits in, whatever the
        # stack's alignment (`UI::View#fills_overlay?`), and places it again.
        fun apsk_layout_set_fills_overlay(view : Void*, fills : Int32)
        # Starts loading *url* into the image view at *priority* (0 to 1); the
        # request and the decode run off the main thread, and the image is
        # set on the main queue.
        fun apsk_layout_load_async_image(view : Void*, url : UInt8*, priority : Float32)
      end
    {% end %}

    # Applies a view's layout utilities to its rendered native view, once per
    # view, on the main thread.
    module NativeHost
      # Applies *view*'s aspect ratio and hit testing to *native_view*. A view
      # with neither costs one check.
      def self.apply(native_view : Void*, view : UI::View) : Nil
        return unless view.has_native_layout_utilities?
        {% if flag?(:macos) || flag?(:ios) %}
          if ratio = view.aspect_ratio
            LibSwiftKitLayout.apsk_layout_set_aspect_ratio(native_view, ratio.ratio)
          end
          if view.hit_testing.pass_through?
            LibSwiftKitLayout.apsk_layout_set_passes_hits_through(native_view, 1)
          end
        {% end %}
      end
    end
  end
end
