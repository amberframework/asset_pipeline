# `UI::CollectionAfterRelease`: starts the garbage collection an app is about
# to need right after a click or key is released, on a background thread,
# so the collector's stop of every thread lands while the main thread sleeps
# between inputs instead of inside the next press.
#
# Boehm stops the whole process for a collection's mark (20 to 30 ms for a
# 230 MB heap of 4 million objects on an M4 mini). A collection starts when
# some thread's allocation crosses the collector's trigger, which may be the
# instant a press arrives. After a release, the next input is rarely sooner
# than 150 ms, so a collection begun then finishes first: in the tap-latency
# gc row, 0 of 102 collections overlapped an input this way, against 9 of 57
# when the trigger chose the moment (lane-blockers evidence, 2026-12-01).
#
# `UI::MainQueue.install_run_loop_turns` calls `consider_collecting` each
# time the main run loop is about to wait. It reads the collector's counters
# without its lock (the main thread never waits on the collector here) and
# asks the collector thread to collect when the bytes allocated since the
# last collection reach `TRIGGER_FRACTION` of what the last
# allocation-triggered collection began at, a click or key was released in
# the last `RELEASE_WINDOW`, and no mouse button is held.
#
# An app turns it off with `UI::CollectionAfterRelease.enabled = false`
# before `UI::App.run`.
module UI
  module CollectionAfterRelease
    # Share of the last observed trigger at which a collection is started early.
    TRIGGER_FRACTION = 0.6
    # How recent a release must be for this turn to count as just after one.
    RELEASE_WINDOW = 100.milliseconds
    # Wait before collecting, so the release's own pass commits first.
    COMMIT_GRACE = 4.milliseconds

    class_property? enabled : Bool = true

    # Whether a collection should start now. *trigger_bytes* is 0 until an
    # allocation-triggered collection has been seen.
    def self.collection_due?(bytes_since_collection : UInt64, trigger_bytes : UInt64,
                             time_since_release : Time::Span, button_held : Bool) : Bool
      return false if trigger_bytes == 0 || button_held
      return false if time_since_release > RELEASE_WINDOW
      bytes_since_collection >= trigger_bytes * TRIGGER_FRACTION
    end

    # Follows the collector's counters across main-run-loop turns and learns
    # its trigger: when a collection happened that this module did not start,
    # the bytes allocated just before it are the trigger it crossed.
    class TriggerTracker
      getter trigger_bytes : UInt64 = 0_u64
      @last_collection_number : UInt64? = nil
      @last_bytes_since_collection : UInt64 = 0_u64

      # Records one observation; *started_by_us* is true when the collection
      # that advanced the count was one this module requested.
      def observe(collection_number : UInt64, bytes_since_collection : UInt64, started_by_us : Bool) : Nil
        if last_number = @last_collection_number
          if collection_number != last_number && !started_by_us && @last_bytes_since_collection > 0
            @trigger_bytes = @last_bytes_since_collection
          end
        end
        @last_collection_number = collection_number
        @last_bytes_since_collection = bytes_since_collection
      end
    end

    {% if flag?(:macos) %}
      lib LibCollectorCounters
        fun GC_get_prof_stats_unsafe(stats : LibGC::ProfStats*, size : LibC::SizeT) : LibC::SizeT
      end

      @[Link(framework: "CoreGraphics")]
      lib LibInputEventAge
        COMBINED_SESSION_STATE =      0
        LEFT_MOUSE_UP          =  2_u32
        RIGHT_MOUSE_UP         =  4_u32
        KEY_UP                 = 11_u32
        LEFT_MOUSE_BUTTON      =  0_u32
        fun CGEventSourceSecondsSinceLastEventType(state : Int32, event_type : UInt32) : Float64
        fun CGEventSourceButtonState(state : Int32, button : UInt32) : UInt8
      end

      @@tracker = TriggerTracker.new
      @@requests = Channel(Nil).new(1)
      @@collecting = Atomic(Int32).new(0)
      @@collections_started = Atomic(UInt64).new(0_u64)
      @@has_collector = false

      # Collections this module has started (for tests and the lane).
      def self.collections_started : UInt64
        @@collections_started.get
      end

      # Main thread, once per run-loop turn: never takes the collector's lock.
      def self.consider_collecting : Nil
        return unless enabled?
        stats = uninitialized LibGC::ProfStats
        LibCollectorCounters.GC_get_prof_stats_unsafe(pointerof(stats), sizeof(LibGC::ProfStats))
        collection_number = stats.gc_no.to_u64
        bytes_since_collection = stats.bytes_since_gc.to_u64
        @@tracker.observe(collection_number, bytes_since_collection, @@collecting.get == 1)
        trigger = @@tracker.trigger_bytes
        # The input-age reads cost a call into the window server: skip them while no collection is near.
        return if trigger == 0 || bytes_since_collection < trigger * TRIGGER_FRACTION
        return unless collection_due?(bytes_since_collection, trigger, time_since_release, button_held?)
        start_collector
        select
        when @@requests.send(nil)
        else
          # A collection is already requested.
        end
      end

      private def self.time_since_release : Time::Span
        state = LibInputEventAge::COMBINED_SESSION_STATE
        seconds = {LibInputEventAge::LEFT_MOUSE_UP, LibInputEventAge::RIGHT_MOUSE_UP, LibInputEventAge::KEY_UP}.min_of do |event_type|
          LibInputEventAge.CGEventSourceSecondsSinceLastEventType(state, event_type)
        end
        seconds.seconds
      end

      private def self.button_held? : Bool
        LibInputEventAge.CGEventSourceButtonState(LibInputEventAge::COMBINED_SESSION_STATE, LibInputEventAge::LEFT_MOUSE_BUTTON) != 0
      end

      private def self.start_collector : Nil
        return if @@has_collector
        @@has_collector = true
        Fiber::ExecutionContext::Isolated.new("ui-collection-after-release") do
          loop do
            @@requests.receive
            sleep COMMIT_GRACE
            @@collecting.set(1)
            GC.collect
            @@collections_started.add(1_u64)
            @@collecting.set(0)
          end
        end
      end
    {% end %}
  end
end
