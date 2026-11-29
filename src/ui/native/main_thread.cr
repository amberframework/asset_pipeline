# Keeps the main fiber on the main thread for AppKit and UIKit apps, and
# fails with a named error when a native entry point runs anywhere else.
#
# AppKit and UIKit must only be used from the process's main thread. Since
# Crystal 1.21 the runtime runs execution contexts by default: the main fiber
# lives in the default `Fiber::ExecutionContext::Parallel` context, whose
# first scheduler is bound to the main thread. Every 10 ms the runtime's
# monitor thread looks for a scheduler whose thread is inside `Fiber.syscall`
# (`File.open`, `getaddrinfo`) and hands that scheduler to a pool thread. When
# it is the main thread's scheduler, the main fiber resumes on the pool thread
# and the next AppKit call traps, or AppKit runs off the main thread and
# corrupts its state (crimson-knight/crystal#118).
#
# The reopening of `Fiber.syscall` below skips the handoff bookkeeping while
# it runs on the main thread, so the monitor never sees the main thread's
# scheduler as detachable. Every other thread keeps the stock behavior, and
# the default multithreaded runtime stays on. It is the one stdlib reopening
# in this shard; it goes away when the runtime pins the main fiber itself.
#
# First written as commit 75ff6f0e (branch opus/main-fiber-affinity); merged
# in phase 1 of the view-layer plan, which moves action work to the `ui-work`
# context (`UI::ActionWorkers`) and keeps the main thread for the run loop.

{% if flag?(:macos) || flag?(:ios) %}
  module UI::MainThread
    lib LibPthreadMainThread
      # Returns 1 on the process's main thread, 0 elsewhere (libSystem).
      fun pthread_main_np : LibC::Int
    end

    # Raised when an AppKit or UIKit entry point runs off the main thread.
    # Raising here, before any native call, replaces the trap AppKit would
    # otherwise cause.
    class OffMainThreadError < Exception
      def initialize(entry_point : String)
        super(
          "#{entry_point} called off the main thread (thread #{Thread.current.name.inspect}). " \
          "AppKit and UIKit must run on the main thread: hand results back with UI::MainQueue.post. " \
          "See src/ui/native/main_thread.cr."
        )
      end
    end

    # Whether the current thread is the process's main thread.
    def self.on_main_thread? : Bool
      LibPthreadMainThread.pthread_main_np == 1
    end

    # Raises `OffMainThreadError` naming *entry_point* unless the current
    # thread is the main thread.
    def self.assert!(entry_point : String) : Nil
      raise OffMainThreadError.new(entry_point) unless on_main_thread?
    end

    # Whether the main fiber stays on the main thread: this build keeps the
    # main thread's scheduler out of the monitor's syscall handoff, and the
    # default context still has its one scheduler (an app that resizes it
    # lets another scheduler pick the main fiber up whenever it waits).
    # False when execution contexts are off (`-Dwithout_mt`), where the main
    # fiber cannot leave the main thread anyway, and when the stdlib no
    # longer has the `Fiber.syscall` seam the pin reopens. Verified against
    # agent-crystal 1.22.3; it can go once the runtime pins the main fiber
    # itself (crimson-knight/crystal#118).
    def self.pins_main_fiber? : Bool
      {% if (!flag?(:without_mt) && !flag?(:preview_mt) || flag?(:execution_context)) &&
              Fiber.class.has_method?(:syscall) %}
        Fiber::ExecutionContext.default.capacity == 1
      {% else %}
        false
      {% end %}
    end
  end

  {% if (!flag?(:without_mt) && !flag?(:preview_mt) || flag?(:execution_context)) &&
          Fiber.class.has_method?(:syscall) %}
    class Fiber
      # Runs a syscall on the main thread without marking its scheduler as
      # detachable, so the monitor never moves the main fiber off the main
      # thread. Off the main thread this is the stock `Fiber.syscall`.
      #
      # Cost: while the main thread blocks in the syscall, the other fibers
      # of the default context wait for it instead of moving to a pool
      # thread. A blocking syscall on the main thread stalls the run loop
      # regardless; slow work belongs in an action (`UI::ActionWorkers`).
      def self.syscall(&)
        if UI::MainThread.on_main_thread?
          yield
        else
          previous_def { yield }
        end
      end
    end
  {% end %}
{% end %}
