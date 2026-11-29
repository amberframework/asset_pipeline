# An NSRect from a no-argument Objective-C message (`frame`, `bounds`): an
# HFA, returned in registers on arm64. Shared by the native specs that
# measure laid-out views.
{% if flag?(:macos) %}
  lib LibObjCRectMessage
    struct Rect
      x : Float64
      y : Float64
      width : Float64
      height : Float64
    end

    fun send_rect = objc_msgSend(receiver : Void*, selector : Void*) : Rect
  end
{% end %}
