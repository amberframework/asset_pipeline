module UI
  module Native
    # :nodoc:
    module Finalizer
      # Takes back the finalizer of *object*, whose cleanup is done: its
      # `finalize` would do nothing. With the finalizer left in place the
      # collector keeps the object for one more collection. It also collects
      # far more often, because once finalizers have run it counts each new
      # object that has one as 10,000 allocated bytes.
      def self.cancel(object : Reference) : Nil
        # `-Dgc_none` builds have no collector and no finalizers.
        {% if @top_level.has_constant?(:LibGC) %}
          none = LibGC::Finalizer.new(Pointer(Void).null, Pointer(Void).null)
          LibGC.register_finalizer_ignore_self(object.as(Void*), none, nil, nil, nil)
        {% end %}
      end
    end
  end
end
