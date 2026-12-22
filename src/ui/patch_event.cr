require "json"
require "./motion"

module UI
  # A change to one logical view. Paths start at the root ([]) and use
  # zero-based child indices. Removed views keep their old path and parents.
  class PatchEvent
    include JSON::Serializable

    enum Kind : UInt8
      Inserted
      Removed
      Moved
      PropertyChanged
      RootReplaced
    end

    # DOM property values use their displayed string form. Nil means absent.
    record Change, property_name : String, old_value : String?, new_value : String? do
      include JSON::Serializable
    end

    getter kind : Kind
    getter view_id : String
    getter path : Array(UInt32)
    getter previous_path : Array(UInt32)?
    getter changes : Array(Change)
    getter? propagation_stopped = false
    getter? default_prevented = false

    # :nodoc:
    @[JSON::Field(ignore: true)]
    getter ancestors = [] of String

    # Creates one event with up to 255 levels and all changed properties.
    def initialize(@kind : Kind, @view_id : String, @path : Array(UInt32),
                   @changes = [] of Change, @previous_path : Array(UInt32)? = nil,
                   @ancestors = [] of String)
      after_initialize
    end

    protected def after_initialize : Nil
      raise ArgumentError.new("A patch needs a view ID") if view_id.blank?
      raise ArgumentError.new("Patch depth exceeds 255") if path.size > UInt8::MAX || (@previous_path.try(&.size) || 0) > UInt8::MAX
      if kind.property_changed? && (changes.empty? || changes.any?(&.property_name.blank?))
        raise ArgumentError.new("A property change needs a property")
      end
    end

    # Returns zero for a root event.
    def depth : UInt8
      path.size.to_u8
    end

    {% for field in %w(property_name old_value new_value) %}
      # Returns the first change's {{field.id}}, or nil for a structural event.
      def {{field.id}} : String?
        changes.first?.try(&.{{field.id}})
      end
    {% end %}

    # Finishes the current target's listeners and skips its ancestors.
    def stop_propagation : Nil
      @propagation_stopped = true
    end

    # Suppresses the built-in transition without canceling the patch.
    def prevent_default : Nil
      @default_prevented = true
    end

    # Resolves the brand duration for *kind*, including the minimal opacity-only form.
    def self.duration_for(kind : Kind, motion : Motion, *, reduced : Bool) : Time::Span
      return motion.duration_reduced_motion if reduced
      case kind
      when .property_changed?, .removed? then motion.duration_fast
      when .root_replaced?               then motion.duration_slow
      else                                    motion.duration_base
      end
    end

    # Resolves the brand duration, including the minimal opacity-only form.
    def duration(motion : Motion, *, reduced : Bool) : Time::Span
      return Time::Span.zero if default_prevented?
      PatchEvent.duration_for(kind, motion, reduced: reduced)
    end
  end

  # A registration belongs to exactly one screen, even for a repeated block.
  class PatchListener
    # :nodoc:
    getter view_id : String?
    # :nodoc:
    getter callback : Proc(PatchEvent, Nil)

    # :nodoc:
    def initialize(@view_id : String?, @callback : Proc(PatchEvent, Nil))
    end
  end

  # Shared by a mounted native screen, web screen and reactive component.
  module PatchSource
    @listeners = Set(PatchListener).new

    # Listens at *view_id*, or at the screen when omitted. A blank ID is invalid.
    def on_patch(view_id : String? = nil, &callback : PatchEvent -> Nil) : PatchListener
      raise ArgumentError.new("A listener ID cannot be blank") if view_id && view_id.blank?
      raise ArgumentError.new("At most 65535 patch listeners") if listener_count == UInt16::MAX
      listener = PatchListener.new(view_id, callback)
      @listeners << listener
      listener
    end

    # Removes *listener*. Returns false for a stale or foreign registration.
    def remove_patch_listener(listener : PatchListener) : Bool
      @listeners.delete(listener)
    end

    # Counts live registrations across all targets on this screen.
    def listener_count : UInt16
      @listeners.size.to_u16
    end

    # Delivers an event to the registered target, ancestors and screen.
    def dispatch_patch(event : PatchEvent) : Nil
      return if @listeners.empty?
      # Capture once. New registrations wait for the next event, while
      # removing a listener takes effect even during the current dispatch.
      snapshot = @listeners.to_a
      notify_target(snapshot, event.view_id, event)
      event.ancestors.reverse_each do |parent|
        return if event.propagation_stopped?
        notify_target(snapshot, parent, event)
      end
      notify_target(snapshot, nil, event) unless event.propagation_stopped?
    end

    private def notify_target(snapshot : Array(PatchListener), target : String?, event : PatchEvent) : Nil
      snapshot.each do |listener|
        listener.callback.call(event) if listener.view_id == target && @listeners.includes?(listener)
      end
    end
  end
end
