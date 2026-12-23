# `UI::CollectionAfterRelease`: starts the garbage collection an app is about
# to need right after a control is activated (a click or key released on
# it), on a background thread, so the collector's stop of every thread
# lands while the main thread sleeps between inputs instead of inside the
# next press.
#
# Boehm stops the whole process for a collection's mark (20 to 30 ms for a
# 230 MB heap of 4 million objects on an M4 mini). A collection starts when
# some thread's allocation crosses the collector's trigger, which may be the
# instant a press arrives. After an activation the next input is rarely
# sooner than 150 ms, so a collection begun then finishes first. It costs
# more collections in all: each one starts at 60 % of the trigger instead of
# 100 % (32 to 47 per run in the tap-latency gc row).
#
# The SwiftKit action trampoline for clicks, toggles and value changes
# calls `note_control_activated` (main thread). Text changes, which arrive
# on key-down, do not count; arrow-key changes to a slider or stepper do.
# `UI::MainQueue.install_run_loop_turns` calls
# `consider_collecting` each time the main run loop is about to wait. It
# reads the collector's counters without its lock, so the main thread never
# waits on the collector here, and asks the collector thread to collect when
# a control was activated in the last `ACTIVATION_WINDOW`, no mouse button
# is held (a slider drag keeps activating), and the bytes allocated since
# the last collection reach `TRIGGER_PERCENT` of what the last collection
# this module did not start began at.
#
# An app turns it off with `UI::CollectionAfterRelease.enabled = false`
# before `UI::App.run`.
module UI
  module CollectionAfterRelease
    Log = ::Log.for(self)

    # Share of the learned trigger, in percent, at which a collection starts early.
    TRIGGER_PERCENT = 60_u64
    # How recent an activation must be for this turn to count as just after one.
    ACTIVATION_WINDOW = 100.milliseconds
    # Wait before collecting, so the activation's own pass commits first.
    COMMIT_GRACE = 4.milliseconds

    class_property? enabled : Bool = true

    # Whether a collection should start now. *trigger_bytes* is 0 until a
    # collection this module did not start has been seen.
    def self.collection_due?(bytes_since_collection : UInt64, trigger_bytes : UInt64,
                             time_since_activation : Time::Span, button_held : Bool) : Bool
      return false if trigger_bytes == 0 || button_held
      return false if time_since_activation > ACTIVATION_WINDOW
      bytes_since_collection * 100 >= trigger_bytes * TRIGGER_PERCENT
    end

    # Follows the collector's counters across main-run-loop turns and learns
    # its trigger: when the collection count moved past every collection this
    # module started, the bytes allocated just before it are the trigger the
    # allocating thread crossed.
    class TriggerTracker
      getter trigger_bytes : UInt64 = 0_u64
      @last_collection_number : UInt64? = nil
      @last_bytes_since_collection : UInt64 = 0_u64

      # Records one observation. *last_collection_started_here* is the
      # collection number this module's last collection produced (0 if none).
      # While *is_collecting_here*, a new collection number may be this
      # module's own, not yet noted: the observation is left to the next turn.
      def observe(collection_number : UInt64, bytes_since_collection : UInt64,
                  last_collection_started_here : UInt64, is_collecting_here : Bool) : Nil
        return if is_collecting_here
        if last_number = @last_collection_number
          # The bytes last seen led to the allocating thread's collection only
          # if this module has not collected since then.
          own_collection_since = last_collection_started_here > last_number
          if collection_number > last_number && !own_collection_since && @last_bytes_since_collection > 0
            @trigger_bytes = @last_bytes_since_collection
          end
        end
        @last_collection_number = collection_number
        @last_bytes_since_collection = bytes_since_collection
      end
    end

    # The collector thread reads Boehm counters (`LibGC::ProfStats`), so a
    # build with `-Dgc_none` (no collector, no `LibGC`) takes the empty branch.
    {% if flag?(:macos) && !flag?(:gc_none) && ::Fiber.has_constant?("ExecutionContext") && ::Time.has_constant?("Instant") %}
      lib LibCollectorCounters
        fun GC_get_prof_stats_unsafe(stats : LibGC::ProfStats*, size : LibC::SizeT) : LibC::SizeT
      end

      @[Link(framework: "CoreGraphics")]
      lib LibMouseButtons
        HID_SYSTEM_STATE   =     1
        LEFT_MOUSE_BUTTON  = 0_u32
        RIGHT_MOUSE_BUTTON = 1_u32
        fun CGEventSourceButtonState(state : Int32, button : UInt32) : UInt8
      end

      @@last_activation : Time::Instant? = nil
      @@tracker = TriggerTracker.new
      @@requests = Channel(Nil).new(1)
      @@last_collection_started_here = Atomic(UInt64).new(0_u64)
      # True from before this module collects until it has noted the
      # collection's number.
      @@is_collecting_here = Atomic(Bool).new(false)
      @@has_collector = false

      # :nodoc:
      # The trigger learned so far; 0 before the first. Main thread.
      def self.learned_trigger_bytes : UInt64
        @@tracker.trigger_bytes
      end

      # Main thread: a control's action is about to run.
      def self.note_control_activated : Nil
        @@last_activation = Time.instant
      end

      # Starts the collector thread. `UI::MainQueue.install_run_loop_turns`
      # calls it once, at startup, on the main thread.
      def self.start : Nil
        return if @@has_collector || !enabled?
        @@has_collector = true
        Fiber::ExecutionContext::Isolated.new("ui-collection-after-release") do
          loop do
            @@requests.receive
            sleep COMMIT_GRACE
            # A press that began during the grace keeps its turn.
            next if button_held?
            @@is_collecting_here.set(true)
            GC.collect
            @@last_collection_started_here.set(GC.prof_stats.gc_no.to_u64)
            @@is_collecting_here.set(false)
          end
        end
      end

      # Main thread, once per run-loop turn. Never takes the collector's lock
      # and never blocks; an error is logged, not raised into CoreFoundation.
      def self.consider_collecting : Nil
        return unless @@has_collector
        stats = uninitialized LibGC::ProfStats
        LibCollectorCounters.GC_get_prof_stats_unsafe(pointerof(stats), sizeof(LibGC::ProfStats))
        bytes_since_collection = stats.bytes_since_gc.to_u64
        # Read after the counters: a collection of this module that they
        # include is then either still marked here or already noted.
        is_collecting_here = @@is_collecting_here.get
        @@tracker.observe(stats.gc_no.to_u64, bytes_since_collection, @@last_collection_started_here.get, is_collecting_here)
        last_activation = @@last_activation
        return unless last_activation
        return unless collection_due?(bytes_since_collection, @@tracker.trigger_bytes,
                        Time.instant - last_activation, button_held?)
        @@last_activation = nil
        select
        when @@requests.send(nil)
        else
          # A collection is already requested.
        end
      rescue error
        Log.error(exception: error) { "Could not start a collection after a release" }
      end

      private def self.button_held? : Bool
        state = LibMouseButtons::HID_SYSTEM_STATE
        LibMouseButtons.CGEventSourceButtonState(state, LibMouseButtons::LEFT_MOUSE_BUTTON) != 0 ||
          LibMouseButtons.CGEventSourceButtonState(state, LibMouseButtons::RIGHT_MOUSE_BUTTON) != 0
      end
    {% else %}
      # Without execution contexts, without the Boehm collector, or off macOS
      # there is no collector thread.
      def self.note_control_activated : Nil
      end

      def self.start : Nil
      end

      def self.consider_collecting : Nil
      end
    {% end %}
  end
end
