# Visible-row mounting for the AppKit renderer (phase 3 of the view-layer
# plan): a `UI::ScrollView` whose content is a `UI::VStack` mounts the rows
# on screen and puts a placeholder of the row's height in place of each of
# the others. Rows near the visible rect are mounted ahead of the scroll in
# idle time, so a scrolled frame finds its rows already mounted, and rows
# far out of view are taken out, also in idle time.

{% if flag?(:macos) %}
  require "weak_ref"

  module UI::AppKit
    # :nodoc:
    # objc_bridge_visible_rows.m (in libasset_pipeline_bridge.a).
    @[Link(framework: "AppKit")]
    lib LibVisibleRows
      fun ap_row_slot_new(height : Float64) : Void*
      fun ap_row_slot_put_row(slot : Void*, row : Void*) : Void
      fun ap_row_slot_take_row(slot : Void*) : Void
      fun ap_view_frame_height(view : Void*) : Float64
      fun ap_view_fitting_height(view : Void*) : Float64
      fun ap_scroll_view_visible_height(scroll_view : Void*) : Float64
      fun ap_stack_rows_in_view(stack_view : Void*, scroll_view : Void*, margin : Float64, ahead : Float64,
                                first : Int32*, last : Int32*, ahead_first : Int32*, ahead_last : Int32*) : Void
      fun ap_scroll_view_observe_visible_rect(scroll_view : Void*, tag : UInt64) : Void*
      fun ap_scroll_view_stop_observing(observers : Void*) : Void
      fun ap_view_holds_first_responder(view : Void*) : Int32
      fun ap_idle_work_new(tag : UInt64) : Void*
      fun ap_idle_work_request(token : Void*) : Void
      fun ap_idle_work_stop(token : Void*) : Void
    end

    # :nodoc:
    # The rows of one scrolling `UI::VStack`, mounted while they are near
    # the screen.
    #
    # Every row has a slot, a plain view that is the stack's arranged view
    # for as long as the row is in the list. A mounted row's view sits in its
    # slot, pinned to its four edges, so the row's own height decides the
    # slot's; an empty slot (a row not mounted) keeps the height its row last
    # had, or the first row's. Mounting a row or taking it out changes only
    # what its slot holds, so the stack's arranged views never change on a
    # scroll and the layout pass that follows lays out that slot alone: the
    # other rows keep their frames, and their controls (whose macOS 26 glass
    # rendering recomputes on any geometry change) do no work.
    #
    # The first mount measures the first row and mounts as many rows as fit
    # the scroll view's height plus `MARGIN`. Each time the visible rect
    # moves, any row that meets it (plus `MARGIN`) and is not mounted yet is
    # mounted at once. The rows within `AHEAD_SCREENS` of a screen beyond
    # that, on the side the list last scrolled toward, are mounted ahead of
    # the scroll when the main run loop next goes idle, a few rows per idle
    # turn (`IDLE_BUDGET_MS`), nearest first, so a scroll reaches rows that
    # are already mounted. Rows more than `KEPT_SCREENS` of a screen of rows
    # beyond those are taken out, also in idle time (a row holding the
    # keyboard focus stays), so a tap patches few more rows than the screen
    # shows.
    #
    # The stack's `NativeView` children stay one per row, in order (the
    # mounted row's view, or the empty slot), so `UI::MountedScreen`
    # patches the mounted rows in place and hands this mounter the newest
    # views of the others; it asks the mounter to put a row mounted again
    # (`put_mounted_row`) and to arrange the slots after a keyed patch
    # (`arrange_rows`). Row identity and the accessibility order follow the
    # slots' order, which is the rows' order.
    #
    # Main thread only.
    class VisibleRows < UI::RowMounter
      # Points above and below the visible rect whose rows are mounted at
      # once, so a small scroll shows mounted rows.
      MARGIN = 24.0

      # How far beyond the visible rect, in screens (the scroll view's
      # visible height), rows are mounted ahead of the scroll in idle time.
      AHEAD_SCREENS = 0.5

      # How many screens of rows beyond the rows wanted mounted stay mounted
      # before the idle work takes them out, so a small scroll back and forth
      # does not mount and take out the same rows.
      KEPT_SCREENS = 0.25

      # Main-thread time one idle turn may spend mounting and taking out
      # rows before it leaves the rest for the next idle turn (it always
      # does one row).
      IDLE_BUDGET_MS = 4.0

      # The most rows taken out whose views are kept to show rows mounted
      # later (a mounted row reuses one, patched, instead of new native
      # views, whose first drawing waits on the window server).
      SPARE_ROW_LIMIT = 16

      # How long a row's view rests after it was taken out before a row
      # mounted later reuses it: drawn again sooner, its layers' backing
      # stores may still be on screen in the window server, and drawing waits
      # for the next frame.
      SPARE_REST_MS = 100.0

      # The views of the rows, newest first mounted from.
      getter list_of_views : Array(View)

      @list_of_mounted : Array(Bool)
      # The stack's arranged view for each row: it holds the row's view
      # while the row is mounted, and is the stack's child itself while not.
      @list_of_slots = [] of NativeView
      # Views of rows taken out, with the row view each last showed, for
      # rows mounted later to reuse.
      @list_of_spare_rows = [] of {View, NativeView, Float64}
      @observers : Void* = Pointer(Void).null
      @idle_work : Void* = Pointer(Void).null
      # The measured height of the first row, the estimate for rows not yet
      # mounted.
      @row_height : Float64 = 1.0
      # Whether `@row_height` was measured (a list mounted empty measures its
      # first row when it mounts one).
      @row_height_measured = false
      # Set by `stop!`: the mounter no longer mounts rows.
      getter? stopped = false
      # Set while the visible rect is being filled: mounting rows lays the
      # stack out again, which moves the visible rect.
      @showing_rows = false
      # The rows to have mounted (the visible rows and the rows ahead of
      # them) and, around them, the rows to keep, from the last look at the
      # visible rect. The idle work mounts and takes out rows to match.
      @wanted_rows : Range(Int32, Int32) = 0..-1
      @kept_rows : Range(Int32, Int32) = 0..-1
      # The first and last row that met the visible rect at that look, which
      # the idle work mounts outward from.
      @first_in_view = 0
      @last_in_view = -1
      # Whether the list last scrolled toward its end (down): the rows ahead
      # are mounted on that side.
      @scrolls_toward_end = true

      # Mounts *list_of_views* into *stack* (an empty vertical
      # `NSStackView`), the rows that fit the scroll view's height first.
      def initialize(@renderer : Renderer, @stack : NativeView, @scroll_ptr : Void*, list_of_views : Array(View), spacing : Float64)
        @list_of_views = list_of_views
        @list_of_mounted = Array(Bool).new(list_of_views.size, false)
        viewport_height = LibVisibleRows.ap_scroll_view_visible_height(@scroll_ptr)
        filled_height = 0.0
        list_of_views.each_with_index do |row_view, index|
          slot = new_slot(@row_height)
          if filled_height <= viewport_height + MARGIN
            native = @renderer.render_subtree(row_view)
            # One measured row stands for the height of every row not yet
            # mounted (an empty slot's height).
            note_row_height(LibVisibleRows.ap_view_fitting_height(native.handle.ptr!)) if index == 0
            LibVisibleRows.ap_row_slot_put_row(slot.handle.ptr!, native.handle.ptr!)
            append(slot, native)
            @list_of_mounted[index] = true
            filled_height += @row_height + spacing
          else
            append(slot, slot)
          end
        end
        # The registry holds the mounter weakly, so a screen dropped
        # without `teardown!` can still be collected (its finalizer stops
        # the observation).
        weak_self = WeakRef.new(self)
        token = CallbackRegistry.register do
          if mounter = weak_self.value
            mounter.show_rows_in_view
          end
        end
        @stack.track_callback_id(token)
        @observers = LibVisibleRows.ap_scroll_view_observe_visible_rect(@scroll_ptr, token)
        idle_token = CallbackRegistry.register do
          if mounter = weak_self.value
            mounter.do_idle_work
          end
        end
        @stack.track_callback_id(idle_token)
        @idle_work = LibVisibleRows.ap_idle_work_new(idle_token)
      end

      def mounted?(index : Int32) : Bool
        @list_of_mounted[index]? || false
      end

      def update_rows(list_of_views : Array(View), list_of_mounted : Array(Bool)) : Nil
        rows_changed = list_of_mounted.size != @list_of_mounted.size || list_of_mounted != @list_of_mounted
        @list_of_views = list_of_views
        @list_of_mounted = list_of_mounted
        return unless rows_changed
        # Rows came or went: fill the visible rect once the stack has them.
        UI::MainQueue.post { show_rows_in_view }
      end

      def placeholder_for_new_row : NativeView
        new_slot(@row_height)
      end

      # Puts *native*, the newly mounted view of the mounted row at *index*,
      # in that row's slot (`UI::MountedScreen` replaces the stack's child
      # and retires the old view).
      def put_mounted_row(index : Int32, native : NativeView) : Nil
        slot = @list_of_slots[index]
        LibVisibleRows.ap_row_slot_put_row(slot.handle.ptr!, native.handle.ptr!)
      end

      # Puts the slots in the order of *list_of_natives* (the stack's new
      # children after a keyed patch: a mounted row where *list_of_mounted*
      # says so, else a slot) and takes out the slots of *list_of_removed*.
      # A kept row keeps its slot; a row mounted by the patch gets a new one.
      def arrange_rows(list_of_natives : Array(NativeView), list_of_mounted : Array(Bool), list_of_removed : Array(NativeView)) : Nil
        slot_by_child = {} of NativeView => NativeView
        @stack.children.each_with_index { |child, index| slot_by_child[child] = @list_of_slots[index] }
        list_of_new_slots = list_of_natives.map_with_index do |native, index|
          if slot = slot_by_child[native]?
            slot
          elsif list_of_mounted[index]
            slot = new_slot(@row_height)
            LibVisibleRows.ap_row_slot_put_row(slot.handle.ptr!, native.handle.ptr!)
            slot
          else
            native
          end
        end
        list_of_arranged = @list_of_slots.select { |slot| list_of_new_slots.any?(&.same?(slot)) }
        @list_of_slots.each do |slot|
          next if list_of_arranged.any?(&.same?(slot))
          @renderer.remove_arranged_child(@stack, slot)
          # A slot that held a removed row is the mounter's own to release;
          # a removed placeholder is a stack child the patch retires.
          UI::MainQueue.post { slot.teardown! } unless list_of_removed.any?(&.same?(slot))
        end
        list_of_new_slots.each_with_index do |slot, index|
          current = list_of_arranged[index]?
          next if current && current.same?(slot)
          if moved_from = list_of_arranged.index(&.same?(slot))
            list_of_arranged.delete_at(moved_from)
            @renderer.remove_arranged_child(@stack, slot)
          end
          @renderer.insert_arranged_child(@stack, slot, index)
          list_of_arranged.insert(index, slot)
        end
        @list_of_slots = list_of_new_slots
      end

      # The number of rows mounted now.
      def mounted_row_count : Int32
        @list_of_mounted.count(&.itself)
      end

      def stop! : Nil
        @stopped = true
        observers = @observers
        unless observers.null?
          @observers = Pointer(Void).null
          LibVisibleRows.ap_scroll_view_stop_observing(observers)
        end
        idle_work = @idle_work
        unless idle_work.null?
          @idle_work = Pointer(Void).null
          LibVisibleRows.ap_idle_work_stop(idle_work)
        end
        # The slots holding a mounted row are not the stack's children, so
        # the stack's teardown does not release them.
        list_of_held_slots = [] of NativeView
        @list_of_slots.each_with_index do |slot, index|
          child = @stack.children[index]?
          list_of_held_slots << slot unless child && child.same?(slot)
        end
        UI::MainQueue.post { list_of_held_slots.each(&.teardown!) } unless list_of_held_slots.empty?
        list_of_spares = @list_of_spare_rows
        @list_of_spare_rows = [] of {View, NativeView, Float64}
        UI::MainQueue.post { list_of_spares.each { |(_, spare, _)| spare.teardown! } } unless list_of_spares.empty?
      end

      # Mounts at once the rows that meet the visible rect (plus `MARGIN`)
      # and are not mounted yet, then leaves mounting the rows ahead of them
      # and taking out the rows far from them to the idle work.
      def show_rows_in_view : Nil
        return if @showing_rows || @stopped
        @showing_rows = true
        begin
          ahead = LibVisibleRows.ap_scroll_view_visible_height(@scroll_ptr) * AHEAD_SCREENS
          first = -1
          last = -1
          ahead_first = -1
          ahead_last = -1
          LibVisibleRows.ap_stack_rows_in_view(@stack.handle.ptr!, @scroll_ptr, MARGIN, ahead,
            pointerof(first), pointerof(last), pointerof(ahead_first), pointerof(ahead_last))
          return if first < 0
          (first..last).each { |index| mount_row(index) unless mounted?(index) }
          note_rows_wanted(first, last, ahead_first, ahead_last)
          request_idle_work if idle_work_left?
        ensure
          @showing_rows = false
        end
      end

      # One idle turn: mounts the wanted rows nearest the visible rect first
      # and takes out the rows outside the kept range, until
      # `IDLE_BUDGET_MS` is spent; asks for another idle turn when work is
      # left.
      def do_idle_work : Nil
        return if @stopped || @showing_rows
        started = monotonic_ms
        loop do
          break unless do_one_idle_step
          break if monotonic_ms - started >= IDLE_BUDGET_MS
        end
        request_idle_work if idle_work_left?
      end

      # Notes the rows to mount ahead of the visible rows *first* to *last*
      # (on the side the list scrolls toward, up to *ahead_first* or
      # *ahead_last*) and the rows to keep around them.
      private def note_rows_wanted(first : Int32, last : Int32, ahead_first : Int32, ahead_last : Int32) : Nil
        if first > @first_in_view
          @scrolls_toward_end = true
        elsif first < @first_in_view
          @scrolls_toward_end = false
        end
        @first_in_view = first
        @last_in_view = last
        @wanted_rows = if @scrolls_toward_end
                         first..Math.max(ahead_last, last)
                       else
                         Math.min(ahead_first < 0 ? first : ahead_first, first)..last
                       end
        kept_row_count = Math.max(((last - first + 1) * KEPT_SCREENS).ceil.to_i, 2)
        @kept_rows = Math.max(@wanted_rows.begin - kept_row_count, 0)..(@wanted_rows.end + kept_row_count)
      end

      # Takes out one row outside the kept range when a wanted row waits and
      # no rested spare row view is left (the view rests `SPARE_REST_MS`,
      # then a later mount reuses it),
      # else mounts the nearest wanted row not yet mounted, else takes out
      # one row outside the kept range. False when there was nothing to do.
      private def do_one_idle_step : Bool
        if !has_a_rested_spare_row? && nearest_wanted_unmounted_row
          if index = first_row_to_take_out
            unmount_row(index)
            return true
          end
        end
        if index = nearest_wanted_unmounted_row
          mount_row(index)
          return true
        end
        if index = first_row_to_take_out
          unmount_row(index)
          return true
        end
        false
      end

      # Whether rows are left to mount ahead of the scroll or to take out.
      def idle_work_left? : Bool
        !nearest_wanted_unmounted_row.nil? || !first_row_to_take_out.nil?
      end

      private def request_idle_work : Nil
        idle_work = @idle_work
        LibVisibleRows.ap_idle_work_request(idle_work) unless idle_work.null?
      end

      # The wanted row nearest the visible rows that is not mounted, looking
      # out from them one row each way at a time.
      private def nearest_wanted_unmounted_row : Int32?
        row_count = @list_of_mounted.size
        wanted_first = Math.max(@wanted_rows.begin, 0)
        wanted_last = Math.min(@wanted_rows.end, row_count - 1)
        return nil if wanted_last < wanted_first
        (0..(wanted_last - wanted_first)).each do |distance|
          below = @last_in_view + distance
          return below if below <= wanted_last && below >= wanted_first && !mounted?(below)
          above = @first_in_view - distance
          return above if above >= wanted_first && above <= wanted_last && !mounted?(above)
        end
        nil
      end

      # A mounted row outside the kept range that does not hold the keyboard
      # focus.
      private def first_row_to_take_out : Int32?
        @list_of_mounted.each_with_index do |is_mounted, index|
          next unless is_mounted
          next if @kept_rows.includes?(index)
          return index unless holds_focus?(index)
        end
        nil
      end

      private def holds_focus?(index : Int32) : Bool
        LibVisibleRows.ap_view_holds_first_responder(@list_of_slots[index].handle.ptr!) == 1
      end

      # Adds *slot* as the stack's last arranged view and *child* (the
      # mounted row in it, or the slot itself) as its last child.
      private def append(slot : NativeView, child : NativeView) : Nil
        @renderer.insert_arranged_child(@stack, slot, @list_of_slots.size)
        @list_of_slots << slot
        @stack.add_child(child)
      end

      private def new_slot(height : Float64) : NativeView
        NativeView.new(ObjC.owned(LibVisibleRows.ap_row_slot_new(height), label: "NSView[row-slot]"))
      end

      private def note_row_height(height : Float64) : Nil
        @row_height = Math.max(height, 1.0)
        @row_height_measured = true
      end

      # Renders row *index* into its slot: the slot takes the row's height,
      # and since the stack's arranged views do not change, only that slot
      # is laid out again.
      private def mount_row(index : Int32) : Nil
        row_view = @list_of_views[index]? || return
        slot = @list_of_slots[index]
        native = reuse_spare_row(row_view) || @renderer.render_subtree(row_view)
        note_row_height(LibVisibleRows.ap_view_fitting_height(native.handle.ptr!)) unless @row_height_measured
        LibVisibleRows.ap_row_slot_put_row(slot.handle.ptr!, native.handle.ptr!)
        replace_child(index, native)
        @list_of_mounted[index] = true
      end

      # Takes row *index* out of its slot, which keeps the row's height; the
      # row's view is kept to show a row mounted later, or released by a
      # later `UI::MainQueue` drain (a row's own control may still be on the
      # stack).
      private def unmount_row(index : Int32) : Nil
        slot = @list_of_slots[index]
        previous = @stack.children[index]
        LibVisibleRows.ap_row_slot_take_row(slot.handle.ptr!)
        replace_child(index, slot)
        @list_of_mounted[index] = false
        shown_view = @list_of_views[index]?
        if shown_view && @row_patcher && @list_of_spare_rows.size < SPARE_ROW_LIMIT
          @list_of_spare_rows << {shown_view, previous, monotonic_ms}
        else
          UI::MainQueue.post { previous.teardown! }
        end
      end

      # Milliseconds on the monotonic clock: `Time.instant` where the
      # compiler has it (crystal-alpha), else `Time.monotonic` (older
      # compilers the web CI builds the macOS gate specs with).
      {% if Time.has_constant?(:Instant) %}
        @clock_origin : Time::Instant = Time.instant

        private def monotonic_ms : Float64
          (Time.instant - @clock_origin).total_milliseconds
        end
      {% else %}
        private def monotonic_ms : Float64
          Time.monotonic.total_milliseconds
        end
      {% end %}

      private def has_a_rested_spare_row? : Bool
        spare = @list_of_spare_rows.first?
        return false unless spare
        monotonic_ms - spare[2] >= SPARE_REST_MS
      end

      # A spare row's view patched to show *row_view*, or nil when there is
      # none (or no patcher yet).
      private def reuse_spare_row(row_view : View) : NativeView?
        patcher = @row_patcher
        return nil unless patcher
        spare = @list_of_spare_rows.first?
        return nil unless spare
        shown_view, native, taken_out_at = spare
        # The oldest spare first, and only once it has rested.
        return nil if monotonic_ms - taken_out_at < SPARE_REST_MS
        @list_of_spare_rows.shift
        patcher.call(shown_view, native, row_view)
      end

      private def replace_child(index : Int32, child : NativeView) : Nil
        list_of_children = @stack.children.dup
        list_of_children[index] = child
        @stack.replace_children(list_of_children)
      end
    end
  end
{% end %}
