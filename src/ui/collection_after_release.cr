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
# the last collection reach `TRIGGER_PERCENT` of the trigger: what the last
# collection this module did not start began at, or, until there was one, an
# estimate (`estimated_trigger`). The estimate protects an app's taps from its
# first collection on.
#
# Before each collection the collector thread reads the data pages of the
# program and its macOS libraries (`UI::Native::LoadedDataPages`), while the
# app runs. The collector scans them with every thread stopped. When they were
# not in memory, that stop took up to 48 ms on an M4 mini, for a heap that
# otherwise takes 3 to 13 ms (issue #268).
#
# An app turns it off with `UI::CollectionAfterRelease.enabled = false`
# before `UI::App.run`.
require "./native/loaded_data_pages"

module UI
  module CollectionAfterRelease
    Log = ::Log.for(self)

    # Share of the trigger, in percent, at which a collection starts early.
    TRIGGER_PERCENT = 60_u64
    # How recent an activation must be for this turn to count as just after one.
    ACTIVATION_WINDOW = 100.milliseconds
    # Wait before collecting, so the activation's own pass commits first.
    COMMIT_GRACE = 4.milliseconds
    # The collector starts a collection once the allocation reaches about one
    # part in this many of what it has to scan (`GC_free_space_divisor`).
    FREE_SPACE_DIVISOR = 3_u64

    class_property? enabled : Bool = true

    # The allocation at which the collector is expected to start a collection
    # by itself, before it has been seen to: *data_bytes* is the data of the
    # program and its libraries, *live_bytes* what the last collection kept. The
    # collector counts pointer-free objects for less and other objects for
    # more, so this is an estimate.
    def self.estimated_trigger(data_bytes : UInt64, live_bytes : UInt64) : UInt64
      (data_bytes + live_bytes) // FREE_SPACE_DIVISOR
    end

    # Whether a collection should start now. *trigger_bytes* is 0 until the
    # trigger has been estimated or seen.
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
      # The learned trigger; 0 until a collection this module did not start.
      getter trigger_bytes : UInt64 = 0_u64
      @last_collection_number : UInt64? = nil
      @last_bytes_since_collection : UInt64 = 0_u64

      # The learned trigger, or *estimate* until there is one.
      def trigger_bytes_or(estimate : UInt64) : UInt64
        trigger_bytes == 0 ? estimate : trigger_bytes
      end

      # Records one observation. *last_collection_started_here* is the
      # collection number this module's last collection produced (0 if none).
      def observe(collection_number : UInt64, bytes_since_collection : UInt64,
                  last_collection_started_here : UInt64) : Nil
        if last_number = @last_collection_number
          advanced = collection_number != last_number
          if advanced && collection_number > last_collection_started_here && @last_bytes_since_collection > 0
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

      # What the main thread asks of the collector thread.
      enum Request : UInt8
        # Read the program's and libraries' data and estimate the trigger.
        EstimateTrigger
        # Collect, then estimate the trigger again.
        Collect
      end

      @@last_activation : Time::Instant? = nil
      @@tracker = TriggerTracker.new
      @@requests = Channel(Request).new(1)
      @@last_collection_started_here = Atomic(UInt64).new(0_u64)
      @@estimated_trigger_bytes = Atomic(UInt64).new(0_u64)
      @@has_collector = false
      @@has_asked_for_an_estimate = false

      # :nodoc:
      # The current estimate; 0 until the collector thread has made one.
      def self.estimated_trigger_bytes : UInt64
        @@estimated_trigger_bytes.get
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
          loop { serve(@@requests.receive) }
        end
      end

      # Collector thread: carries out one request.
      private def self.serve(request : Request) : Nil
        if request.estimate_trigger?
          data_bytes = UI::Native::LoadedDataPages.read_all
          @@estimated_trigger_bytes.set(estimated_trigger(data_bytes, 0_u64))
          return
        end
        sleep COMMIT_GRACE
        data_bytes = UI::Native::LoadedDataPages.read_all
        # A press that began meanwhile keeps its turn.
        return if button_held?
        GC.collect
        stats = GC.prof_stats
        @@last_collection_started_here.set(stats.gc_no.to_u64)
        live_bytes = stats.heap_size.to_u64 - stats.free_bytes.to_u64
        @@estimated_trigger_bytes.set(estimated_trigger(data_bytes, live_bytes))
      rescue error
        Log.error(exception: error) { "Could not serve #{request} after a release" }
      end

      # Main thread, once per run-loop turn. Never takes the collector's lock
      # and never blocks; an error is logged, not raised into CoreFoundation.
      def self.consider_collecting : Nil
        return unless @@has_collector
        # The first turn's end: the app has mounted its screen and its
        # libraries are loaded.
        unless @@has_asked_for_an_estimate
          @@has_asked_for_an_estimate = true
          ask_collector_thread(Request::EstimateTrigger)
        end
        stats = uninitialized LibGC::ProfStats
        LibCollectorCounters.GC_get_prof_stats_unsafe(pointerof(stats), sizeof(LibGC::ProfStats))
        bytes_since_collection = stats.bytes_since_gc.to_u64
        @@tracker.observe(stats.gc_no.to_u64, bytes_since_collection, @@last_collection_started_here.get)
        last_activation = @@last_activation
        return unless last_activation
        return unless collection_due?(bytes_since_collection, @@tracker.trigger_bytes_or(estimated_trigger_bytes),
                        Time.instant - last_activation, button_held?)
        @@last_activation = nil
        ask_collector_thread(Request::Collect)
      rescue error
        Log.error(exception: error) { "Could not start a collection after a release" }
      end

      # Never waits: a request made while another is waiting is dropped.
      private def self.ask_collector_thread(request : Request) : Nil
        select
        when @@requests.send(request)
        else
        end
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
