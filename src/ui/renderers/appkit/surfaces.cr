# The AppKit renderer's parts of the surfaces wave (BUILD_PLAN C5): the
# corner shape on every layer a view rounds, and the avatar visit.

{% if flag?(:macos) %}
  class UI::AppKit::Renderer
    def visit(view : UI::Avatar)
      return mount_control(view,{image: view.image_source,text: view.initials,minimum: view.diameter}) if @design_tokens.component_palette
      UI::MainThread.assert!("UI::AppKit::Renderer#visit(UI::Avatar)")
      fill = view.initials_fill
      ptr = UI::Native::LibSwiftKitSurfaces.apsk_avatar_make(view.diameter, view.initials, fill.r, fill.g, fill.b, fill.a)
      if a11y = view.accessibility_label || (view.initials.empty? ? nil : view.initials)
        LibObjCBridge.objc_send_id(ptr, sel("setAccessibilityLabel:"), LibObjCBridge.nsstring_from_cstr(a11y.to_unsafe))
      end
      if tid = view.test_id
        LibObjCBridge.objc_send_id(ptr, sel("setAccessibilityIdentifier:"), LibObjCBridge.nsstring_from_cstr(tid.to_unsafe))
      end
      emit(ptr, "NSView[Avatar]")
      if placed = placed_native_view
        UI::Native::AvatarPhoto.load(placed, view, UI::Motion.for(@design_tokens))
      end
    end

    # The native view the last visit placed: the parent's last child, or the
    # top-level result.
    private def placed_native_view : NativeView?
      if parent = @stack.last?
        parent.children.last?
      else
        @result
      end
    end

    # Rounds *ptr*'s layer to the view's `corner_radius` with the view's
    # corner shape (or the app-wide one). A view with no radius is left as
    # it is.
    private def apply_corner_shape(ptr : Void*, view : UI::View) : Nil
      return unless view.corner_radius > 0
      {% if flag?(:macos) %}
        LibObjCBridge.objc_send_bool(ptr, sel("setWantsLayer:"), 1)
      {% end %}
      layer = LibObjCBridge.objc_send(ptr, sel("layer"))
      return if layer.null?
      LibObjCBridge.objc_send_1d(layer, sel("setCornerRadius:"), view.corner_radius)
      set_corner_curve(layer, UI::CornerShape.for_view(view, @design_tokens.corner_shape))
    end

    # Sets a layer's corner radius for a rounded rectangle (a card, a sheet,
    # a tile), with the app-wide corner shape. A circle or capsule sets its
    # radius directly and keeps the circular curve, so it stays round.
    private def set_rounded_corner(layer : Void*, radius : Float64) : Nil
      LibObjCBridge.objc_send_1d(layer, sel("setCornerRadius:"), radius)
      set_corner_curve(layer, @design_tokens.corner_shape)
    end

    private def set_corner_curve(layer : Void*, shape : UI::CornerShape) : Nil
      curve = LibObjCBridge.nsstring_from_cstr(shape.core_animation_corner_curve.to_unsafe)
      LibObjCBridge.objc_send_id(layer, sel("setCornerCurve:"), curve)
    end
  end
{% end %}
