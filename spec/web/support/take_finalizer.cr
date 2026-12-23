# Whether the garbage collector would still call `finalize` on *object*. Asking
# takes the finalizer away.
def take_finalizer?(object : Reference) : Bool
  none = LibGC::Finalizer.new(Pointer(Void).null, Pointer(Void).null)
  taken = none
  LibGC.register_finalizer_ignore_self(object.as(Void*), none, nil, pointerof(taken), nil)
  !taken.pointer.null?
end
