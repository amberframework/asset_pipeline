# The one home of the native specs' objc_msgSend binding. Crystal binds a C
# symbol once per program, and every native spec compiles into one program,
# so a second `fun ... = objc_msgSend(...)` with another return type fails
# with "fun redefinition with different signature". The rect send below is
# the binding; any other return type calls objc_msgSend through its address,
# as ObjCDoubleMessage does. scripts/check_objc_msgsend_bindings.cr fails
# `make lint` and `make test-macos` when a spec binds the symbol elsewhere.
#
# An NSRect or a CGFloat from a no-argument Objective-C message (`frame`,
# `bounds`, `cornerRadius`, `doubleValue`), returned in registers on arm64.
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

  # A CGFloat from a no-argument message (`cornerRadius`, `doubleValue`). Crystal binds a C
  # symbol once, so this calls objc_msgSend through its address.
  module ObjCDoubleMessage
    def self.send(receiver : Void*, selector : Void*) : Float64
      address = LibC.dlsym(LibC::RTLD_DEFAULT, "objc_msgSend")
      raise "objc_msgSend is not loaded" if address.null?
      Proc(Void*, Void*, Float64).new(address, Pointer(Void).null).call(receiver, selector)
    end
  end
{% end %}
