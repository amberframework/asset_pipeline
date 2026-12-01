# `UI::MainQueue`: hands work from any thread back to the main thread, where
# the native toolkit and the views live.
#
# On macOS and iOS, `post` adds the block to a Crystal-side queue and asks
# the main dispatch queue to drain it. The host's run loop
# (`UI::App.run`: `[NSApp run]`, `UIApplicationMain`) services the main
# dispatch queue in every run-loop mode, event tracking included, so a block
# posted while the person holds a button down still runs.
#
# Elsewhere (the web target, specs, and Android until its host posts through
# `Handler(Looper.getMainLooper())`), `post` only queues; the host, or a
# spec, calls `drain` on its main thread, and may install a `wake_hook` that
# asks its own loop to do so.
#
# The queue holds Crystal blocks, not C closures: the native side only ever
# receives a pointer to `drain`, which captures nothing (lesson
# 20260927003050: C callbacks cannot capture locals).

module UI
  module MainQueue
    Log = ::Log.for(self)

    {% if flag?(:macos) || flag?(:ios) %}
      # libdispatch, part of libSystem. `dispatch_get_main_queue()` is a C
      # macro for the address of `_dispatch_main_q`.
      lib LibMainDispatch
        struct DispatchQueueStorage
          opaque : UInt8
        end

        $_dispatch_main_q : DispatchQueueStorage
        fun dispatch_async_f(queue : Void*, context : Void*, work : Void* -> Void)
      end
    {% end %}

    # Guards `@@list_of_pending_blocks`, which worker threads append to and
    # the main thread drains. Nothing logs or calls out while holding it, so
    # the main thread never waits on a lock behind a log write (lessons
    # 20261013002809, 20261013012632).
    @@lock = Mutex.new
    @@list_of_pending_blocks = Deque(Proc(Nil)).new
    @@wake_hook : Proc(Nil)? = nil

    # Runs *block* on the main thread, after the blocks posted before it.
    # Safe to call from any thread or execution context. An exception raised
    # by the block is logged and does not stop the blocks after it.
    def self.post(&block : -> Nil) : Nil
      @@lock.synchronize { @@list_of_pending_blocks << block }
      wake_main_thread
    end

    # Runs every block posted so far, in order, on the calling thread. The
    # native hosts call it on the main thread; on targets without one, the
    # host or a spec calls it. Returns the number of blocks run.
    def self.drain : Int32
      count_of_blocks_run = 0
      while block = next_pending_block
        run_safely(block)
        count_of_blocks_run += 1
      end
      count_of_blocks_run
    end

    # Gives the fibers of the default context that are ready to run a turn
    # on the main thread: the `Log` writer (the default async dispatcher
    # writes from a fiber there) and plain `spawn`s. A native run loop holds
    # the main thread and never returns to Crystal's scheduler, so without
    # these turns a worker that logs fills the log channel (2048 entries) and
    # blocks for good. `install_run_loop_turns` calls it at the end of every
    # run-loop pass; a host without a run loop calls it from its own loop.
    # Main thread only.
    def self.give_ready_fibers_a_turn : Nil
      Fiber.yield
    end

    {% if flag?(:macos) || flag?(:ios) %}
      @[Link(framework: "CoreFoundation")]
      lib LibRunLoopTurns
        K_CF_RUN_LOOP_BEFORE_WAITING = 1_u64 << 5
        $kCFRunLoopCommonModes : Void*
        fun CFRunLoopGetMain : Void*
        fun CFRunLoopObserverCreate(allocator : Void*, activities : UInt64, repeats : UInt8, order : Int64,
                                    callout : (Void*, UInt64, Void*) -> Void, context : Void*) : Void*
        fun CFRunLoopAddObserver(run_loop : Void*, observer : Void*, mode : Void*)
      end

      @@has_run_loop_turns = false

      # Gives ready fibers their turn (`give_ready_fibers_a_turn`) each time
      # the main run loop is about to wait, in every mode, and on macOS lets
      # `UI::CollectionAfterRelease` start a due collection. `UI::App.run`
      # installs it; call it once, on the main thread, from a host that runs
      # the main run loop itself.
      def self.install_run_loop_turns : Nil
        return if @@has_run_loop_turns
        @@has_run_loop_turns = true
        observer = LibRunLoopTurns.CFRunLoopObserverCreate(Pointer(Void).null,
          LibRunLoopTurns::K_CF_RUN_LOOP_BEFORE_WAITING, 1_u8, Int64::MAX,
          ->(_observer : Void*, _activity : UInt64, _info : Void*) {
            UI::MainQueue.give_ready_fibers_a_turn
            {% if flag?(:macos) %}
              UI::CollectionAfterRelease.consider_collecting
            {% end %}
          }, Pointer(Void).null)
        LibRunLoopTurns.CFRunLoopAddObserver(LibRunLoopTurns.CFRunLoopGetMain, observer, LibRunLoopTurns.kCFRunLoopCommonModes)
      end
    {% end %}

    # Blocks posted and not yet run.
    def self.pending_count : Int32
      @@lock.synchronize { @@list_of_pending_blocks.size }
    end

    # Installs the proc `post` calls to ask a host's own main loop to call
    # `drain`, for targets where the main dispatch queue does not exist
    # (Android). Ignored on macOS and iOS, which drain through libdispatch.
    def self.wake_hook=(hook : Proc(Nil)?) : Proc(Nil)?
      @@lock.synchronize { @@wake_hook = hook }
    end

    private def self.next_pending_block : Proc(Nil)?
      @@lock.synchronize { @@list_of_pending_blocks.shift? }
    end

    private def self.run_safely(block : Proc(Nil)) : Nil
      block.call
    rescue error
      Log.error(exception: error) { "A block posted to UI::MainQueue raised" }
    end

    private def self.wake_main_thread : Nil
      {% if flag?(:macos) || flag?(:ios) %}
        main_queue = pointerof(LibMainDispatch._dispatch_main_q).as(Void*)
        LibMainDispatch.dispatch_async_f(main_queue, Pointer(Void).null, ->(_context : Void*) {
          UI::MainQueue.drain
          nil
        })
      {% else %}
        if hook = @@lock.synchronize { @@wake_hook }
          hook.call
        end
      {% end %}
    end
  end
end
