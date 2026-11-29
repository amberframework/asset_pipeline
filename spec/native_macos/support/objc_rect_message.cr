# An NSRect or a CGFloat from a no-argument Objective-C message (`frame`,
# `bounds`, `cornerRadius`), returned in registers on arm64. Shared by the native specs that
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

  # A CGFloat from a no-argument message (`cornerRadius`). Crystal binds a C
  # symbol once, so this calls objc_msgSend through its address.
  module ObjCDoubleMessage
    def self.send(receiver : Void*, selector : Void*) : Float64
      address = LibC.dlsym(LibC::RTLD_DEFAULT, "objc_msgSend")
      raise "objc_msgSend is not loaded" if address.null?
      Proc(Void*, Void*, Float64).new(address, Pointer(Void).null).call(receiver, selector)
    end
  end
{% end %}
