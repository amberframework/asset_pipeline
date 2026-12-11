# Hooks the effect seam into the AppKit and UIKit renderers without touching
# their visit methods. Many visits build a SwiftUI-hosted control and never
# reach `apply_common_properties`, so the seam wraps every `visit` instead:
# after the visit has produced and placed its native view, that view's
# effects are attached to it. A visit added later (in this shard or in a
# phase 3 rebuild) is covered with no extra line. The same wrapper applies a
# view's layout utilities (`UI::Layout::NativeHost`: aspect ratio, hit
# testing) and its interaction looks (`UI::Effects::SurfaceInteraction`)
# before its effects.

module UI
  abstract struct Effect
    # Included by a native renderer whose visits place each produced
    # `NativeView` either as the last child of the parent on `@stack` or, at
    # the top level, as `@result`. Every `visit` overload the renderer defines
    # is wrapped once, at the end of compilation (`macro finished`): the
    # wrapper runs the visit (`previous_def`), finds the native view it
    # placed, and hands it to `UI::Effect::NativeHost.apply_effects`.
    #
    # A visit that renders the view through its fallback view (its body calls
    # `fallback_view`, as do the inherited `PlatformVisitor` visits, which are
    # never wrapped) is left unwrapped: the view copies its effects onto the
    # fallback, whose own visit attaches them, so they are attached once.
    module NativeRendererHook
      macro included
        macro finished
          \{% for visit_method in @type.methods.select { |method| method.name == "visit" && method.args.size == 1 && method.args.first.restriction && !method.body.stringify.includes?("fallback_view") } %}
            def visit(\{{ visit_method.args.first }})
              # A view with no effects, no native layout utilities and no
              # interaction looks runs its visit untouched.
              return previous_def unless \{{ visit_method.args.first.name }}.has_effects? || \{{ visit_method.args.first.name }}.has_native_layout_utilities? || \{{ visit_method.args.first.name }}.has_interaction_states?
              parent_before = @stack.last?
              child_count_before = parent_before ? parent_before.children.size : 0
              result_before = @result
              previous_def
              apply_to_visited(\{{ visit_method.args.first.name }}, parent_before, child_count_before, result_before)
            end
          \{% end %}

          # The native view the visit just placed: the parent's new last
          # child, or the new top-level result. Nil when the visit placed
          # none (a view that presents instead of embedding).
          private def apply_to_visited(view : ::UI::View, parent_before : ::UI::NativeView?, child_count_before : Int32, result_before : ::UI::NativeView?) : Nil
            placed_native = if parent_before
                              parent_before.children.last? if parent_before.children.size > child_count_before
                            else
                              placed_result = @result
                              placed_result unless placed_result.same?(result_before)
                            end
            return unless placed_native && placed_native.handle.valid?
            native_view = placed_native.handle.ptr!
            ::UI::Layout::NativeHost.apply(native_view, view)
            if view.has_interaction_states?
              ::UI::Effects::SurfaceInteraction.attach(native_view, view, placed_native.handle.state_handle || Pointer(Void).null)
            end
            ::UI::Effect::NativeHost.apply_effects(native_view, view, placed_native.handle.state_handle || Pointer(Void).null)
          end
        end
      end
    end
  end
end

{% if flag?(:macos) %}
  class UI::AppKit::Renderer
    include UI::Effect::NativeRendererHook
  end
{% end %}

{% if flag?(:ios) %}
  class UI::UIKit::Renderer
    include UI::Effect::NativeRendererHook
  end
{% end %}
