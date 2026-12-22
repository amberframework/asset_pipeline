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
      fun ap_row_list_new(spacing : Float64, top : Float64, leading : Float64, bottom : Float64, trailing : Float64, alignment : LibC::Long) : Void*
      fun ap_row_list_become_document_view(scroll_view : Void*, list : Void*) : Void
      fun ap_row_slot_new(height : Float64) : Void*
      fun ap_row_list_insert_slot(list : Void*, slot : Void*, index : LibC::Long) : Void
      fun ap_row_list_remove_slot(list : Void*, slot : Void*) : Void
      fun ap_row_list_put_row(list : Void*, slot : Void*, row : Void*) : Void
      fun ap_row_list_hide_row(list : Void*, slot : Void*) : Void
      fun ap_row_list_take_row(list : Void*, slot : Void*) : Void
      fun ap_row_list_drop_row(list : Void*, slot : Void*, row : Void*) : Void
      fun ap_row_list_order_rows(list : Void*) : Void
      fun ap_row_list_note_patched_rows(list : Void*) : Void
      fun ap_row_list_measure_waiting_rows(list : Void*, budget_ms : Float64) : LibC::Long
      fun ap_row_list_rows_waiting_to_be_measured(list : Void*) : LibC::Long
      fun ap_row_list_place_rows(list : Void*) : Void
      fun ap_row_list_rows_in_view(list : Void*, scroll_view : Void*, margin : Float64, ahead : Float64,
                                   first : Int32*, last : Int32*, ahead_first : Int32*, ahead_last : Int32*) : Void
      fun ap_row_list_slot_count(list : Void*) : LibC::Long
      fun ap_row_list_slot_at(list : Void*, index : LibC::Long) : Void*
      fun ap_view_lay_out_and_draw(view : Void*) : Void
      fun ap_view_frame_height(view : Void*) : Float64
      fun ap_scroll_view_visible_height(scroll_view : Void*) : Float64
      fun ap_scroll_view_observe_visible_rect(scroll_view : Void*, tag : UInt64) : Void*
      fun ap_scroll_view_stop_observing(observers : Void*) : Void
      fun ap_view_holds_first_responder(view : Void*) : Int32
      fun ap_idle_work_new(tag : UInt64) : Void*
      fun ap_idle_work_request(token : Void*) : Void
      fun ap_idle_work_request_after(token : Void*, delay_ms : Float64) : Int32
      fun ap_idle_work_ms_into_pass : Float64
      fun ap_idle_work_stop(token : Void*) : Void
    end

    # :nodoc:
    # The rows of one scrolling `UI::VStack`, mounted while they are near
    # the screen.
    #
    # The list is a frame-laid document view (`APRowListView` in
    # objc_bridge_visible_rows.m), not an `NSStackView`: it is flipped, its
    # height is the sum of its rows, and each row has a slot, a plain view the
    # list keeps (not in the view tree) that holds the row's place and height.
    # A mounted row's view is the list's subview at its slot's frame; an empty
    # slot (a row not mounted) keeps the height its row last had, or the first
    # row's. Nothing in the list uses Auto Layout, so a scroll (the clip view's
    # bounds moving) changes no frame and lays nothing out: the render server
    # moves the rows on the GPU. A row is measured when it is put in a slot,
    # and again after a patch only when something in it asks for layout; a
    # height change moves the rows below it and changes nothing else.
    #
    # A row taken out is hidden and stays at its slot (a spare row
    # view, up to `SPARE_ROW_LIMIT`), the way a table view keeps the row
    # views it reuses: it stays in the window with its size, layers and
    # tracking areas, and a row mounted later is shown in it, patched and
    # moved to that row's slot, instead of in new native views (whose
    # first layout and drawing wait on the window server). A row mounted
    # again uses the spare left in its own slot first. The idle work fills
    # the spare pool after the first mount (`SPARE_POOL_SIZE` rows past the
    # kept ones, each laid out and drawn once), and lays out and draws each
    # row it mounts within its own idle budget.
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
    # The list's `NativeView` children stay one per row, in order (the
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
      # rows before it leaves the rest for the next idle turn (a turn
      # the run loop asks for in a busy pass does none, see `BUSY_PASS_MS`).
      IDLE_BUDGET_MS = 4.0

      # Main-thread time the run-loop pass of an idle turn may have used
      # for the turn to still mount or take out a row. A pass that has run
      # longer (a scrolled frame that drew much) keeps what is left of its
      # frame: the work waits for a pass with room.
      BUSY_PASS_MS = 8.0

      # How long after an idle turn left its work for a later pass the
      # work is asked for again (the list may not scroll again to ask). A
      # scrolling list asks on each frame; this is longer than a short
      # animated scroll, so the retry falls after it, not between two of
      # its frames.
      RETRY_AFTER_MS = 150.0

      # The most rows taken out whose views are kept to show rows mounted
      # later (a mounted row reuses one, patched, instead of new native
      # views, whose first drawing waits on the window server).
      SPARE_ROW_LIMIT = 16

      # How many spare row views the idle work makes after the first mount,
      # so the first scrolled rows are shown in reused views too.
      SPARE_POOL_SIZE = 8

      # The views of the rows, newest first mounted from.
      getter list_of_views : Array(View)

      @list_of_mounted : Array(Bool)
      # The list's slot for each row: the row's view is placed at it while
      # the row is mounted, and it is the list's child itself while not.
      @list_of_slots = [] of NativeView
      # A spare row view: a row taken out, hidden and still pinned to *slot*;
      # *shown_view* is the row view it last showed.
      record SpareRow, shown_view : View, native : NativeView, slot : NativeView

      # Spare row views, oldest first.
      @list_of_spare_rows = [] of SpareRow
      # Whether the idle work has filled the spare pool after the first
      # mount.
      @spare_pool_filled = false
      # Set when a reused row view moved to another slot: the list's
      # subviews are put in the rows' order (the accessibility order) at the
      # end of the pass.
      @rows_need_ordering = false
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
      # list out again, which moves the visible rect.
      @showing_rows = false
      # The rows to have mounted (the visible rows and the rows ahead of
      # them) and, around them, the rows to keep, from the last look at the
      # visible rect. The idle work mounts and takes out rows to match.
      @wanted_rows : Range(Int32, Int32) = 0..-1
      @kept_rows : Range(Int32, Int32) = 0..-1
      # Milliseconds of main-thread time the run-loop pass has used so far
      # (specs put their own clock here).
      property ms_into_pass : Proc(Float64) = ->{ LibVisibleRows.ap_idle_work_ms_into_pass }
      # :nodoc:
      # How many delayed requests this list scheduled; a request made while
      # one waits is not counted (specs read it).
      getter delayed_request_count = 0
      # The first and last row that met the visible rect at that look, which
      # the idle work mounts outward from.
      @first_in_view = 0
      @last_in_view = -1
      # Whether the list last scrolled toward its end (down): the rows ahead
      # are mounted on that side.
      @scrolls_toward_end = true

      # Mounts *list_of_views* into *list* (an empty row list, the scroll
      # view's document view), the rows that fit the scroll view's height
      # first.
      def initialize(@renderer : Renderer, @list : NativeView, @scroll_ptr : Void*, list_of_views : Array(View), spacing : Float64)
        @list_of_views = list_of_views
        @list_of_mounted = Array(Bool).new(list_of_views.size, false)
        viewport_height = LibVisibleRows.ap_scroll_view_visible_height(@scroll_ptr)
        filled_height = 0.0
        list_of_views.each_with_index do |row_view, index|
          slot = new_slot(@row_height)
          if filled_height <= viewport_height + MARGIN
            native = @renderer.render_list_row(row_view)
            append(slot, native)
            pin_row(slot, native)
            # One measured row stands for the height of every row not yet
            # mounted (an empty slot's height).
            note_row_height(LibVisibleRows.ap_view_frame_height(slot.handle.ptr!)) if index == 0
            @list_of_mounted[index] = true
            filled_height += @row_height + spacing
          else
            append(slot, slot)
          end
        end
        LibVisibleRows.ap_row_list_place_rows(@list.handle.ptr!)
        # The registry holds the mounter weakly, so a screen dropped
        # without `teardown!` can still be collected (its finalizer stops
        # the observation).
        weak_self = WeakRef.new(self)
        token = CallbackRegistry.register do
          if mounter = weak_self.value
            mounter.show_rows_in_view
          end
        end
        @list.track_callback_id(token)
        @observers = LibVisibleRows.ap_scroll_view_observe_visible_rect(@scroll_ptr, token)
        idle_token = CallbackRegistry.register do
          if mounter = weak_self.value
            mounter.do_idle_work_in_a_pass_with_room
          end
        end
        @list.track_callback_id(idle_token)
        @idle_work = LibVisibleRows.ap_idle_work_new(idle_token)
      end

      def mounted?(index : Int32) : Bool
        @list_of_mounted[index]? || false
      end

      def update_views_in_place(list_of_views : Array(View)) : Nil
        @list_of_views = list_of_views
        LibVisibleRows.ap_row_list_note_patched_rows(@list.handle.ptr!)
        request_idle_work if rows_wait_to_be_measured?
      end

      def update_rows(list_of_views : Array(View), list_of_mounted : Array(Bool)) : Nil
        rows_changed = list_of_mounted.size != @list_of_mounted.size || list_of_mounted != @list_of_mounted
        @list_of_views = list_of_views
        @list_of_mounted = list_of_mounted
        # A patch that changed what a mounted row holds may change its
        # height: a row line is measured again in the list's next layout
        # pass, any other row in idle time, so the tap does not wait for it.
        LibVisibleRows.ap_row_list_note_patched_rows(@list.handle.ptr!)
        request_idle_work if rows_wait_to_be_measured?
        return unless rows_changed
        # Rows came or went: fill the visible rect once the list has them.
        UI::MainQueue.post { show_rows_in_view }
      end

      def placeholder_for_new_row : NativeView
        new_slot(@row_height)
      end

      # Puts *native*, the newly mounted view of the mounted row at *index*,
      # in that row's slot (`UI::MountedScreen` replaces the list's child
      # and retires the old view).
      def put_mounted_row(index : Int32, native : NativeView) : Nil
        pin_row(@list_of_slots[index], native)
      end

      # Puts the slots in the order of *list_of_natives* (the list's new
      # children after a keyed patch: a mounted row where *list_of_mounted*
      # says so, else a slot) and takes out the slots of *list_of_removed*.
      # A kept row keeps its slot; a row mounted by the patch gets a new one.
      def arrange_rows(list_of_natives : Array(NativeView), list_of_mounted : Array(Bool), list_of_removed : Array(NativeView)) : Nil
        slot_by_child = {} of NativeView => NativeView
        @list.children.each_with_index { |child, index| slot_by_child[child] = @list_of_slots[index] }
        list_of_new_slots = list_of_natives.map_with_index do |native, index|
          if slot = slot_by_child[native]?
            slot
          elsif list_of_mounted[index]
            new_slot(@row_height)
          else
            native
          end
        end
        list_of_arranged = @list_of_slots.select { |slot| list_of_new_slots.any?(&.same?(slot)) }
        @list_of_slots.each do |slot|
          next if list_of_arranged.any?(&.same?(slot))
          # The removed row pinned to the slot leaves the window with it.
          drop_spare_in(slot)
          LibVisibleRows.ap_row_list_remove_slot(@list.handle.ptr!, slot.handle.ptr!)
          # A slot that held a removed row is the mounter's own to release;
          # a removed placeholder is a list child the patch retires.
          UI::MainQueue.post { slot.teardown! } unless list_of_removed.any?(&.same?(slot))
        end
        list_of_new_slots.each_with_index do |slot, index|
          current = list_of_arranged[index]?
          next if current && current.same?(slot)
          if moved_from = list_of_arranged.index(&.same?(slot))
            list_of_arranged.delete_at(moved_from)
          end
          # Moves the slot when the list has it already.
          LibVisibleRows.ap_row_list_insert_slot(@list.handle.ptr!, slot.handle.ptr!, index)
          list_of_arranged.insert(index, slot)
        end
        @list_of_slots = list_of_new_slots
        list_of_new_slots.each_with_index do |slot, index|
          native = list_of_natives[index]
          pin_row(slot, native) if list_of_mounted[index] && !native.same?(slot)
        end
        LibVisibleRows.ap_row_list_place_rows(@list.handle.ptr!)
        order_rows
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
        # The slots holding a mounted row are not the list's children, so
        # the list's teardown does not release them.
        list_of_held_slots = [] of NativeView
        @list_of_slots.each_with_index do |slot, index|
          child = @list.children[index]?
          list_of_held_slots << slot unless child && child.same?(slot)
        end
        UI::MainQueue.post { list_of_held_slots.each(&.teardown!) } unless list_of_held_slots.empty?
        list_of_spares = @list_of_spare_rows
        @list_of_spare_rows = [] of SpareRow
        UI::MainQueue.post { list_of_spares.each(&.native.teardown!) } unless list_of_spares.empty?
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
          LibVisibleRows.ap_row_list_rows_in_view(@list.handle.ptr!, @scroll_ptr, MARGIN, ahead,
            pointerof(first), pointerof(last), pointerof(ahead_first), pointerof(ahead_last))
          return if first < 0
          (first..last).each { |index| mount_row(index) unless mounted?(index) }
          note_rows_wanted(first, last, ahead_first, ahead_last)
          order_rows
          request_idle_work if idle_work_left?
        ensure
          @showing_rows = false
        end
      end

      # The idle turn the run loop asks for: does the idle work when the
      # pass has used less than `BUSY_PASS_MS`, else leaves it for a later
      # pass and asks again after `RETRY_AFTER_MS`, so a frame that took
      # most of its interval is not made longer by a row mounted behind it.
      def do_idle_work_in_a_pass_with_room : Nil
        return if @stopped || @showing_rows
        if pass_is_busy?
          ask_for_idle_work_after_a_rest
          return
        end
        do_idle_work(stops_when_the_pass_is_busy: true)
      end

      # One idle turn: mounts the wanted rows nearest the visible rect first
      # and takes out the rows outside the kept range, until
      # `IDLE_BUDGET_MS` is spent (or, with *stops_when_the_pass_is_busy*,
      # the pass has used `BUSY_PASS_MS`); asks for another idle turn when
      # work is left.
      def do_idle_work(stops_when_the_pass_is_busy : Bool = false) : Nil
        return if @stopped || @showing_rows
        started = monotonic_ms
        # Rows a patch changed are measured first (their height may have
        # changed), within the same budget.
        LibVisibleRows.ap_row_list_measure_waiting_rows(@list.handle.ptr!, IDLE_BUDGET_MS)
        left_for_a_later_pass = false
        loop do
          # Asked before each row, the first one too: the measuring above
          # may have used what room the pass had.
          if stops_when_the_pass_is_busy && pass_is_busy?
            left_for_a_later_pass = true
            break
          end
          break unless do_one_idle_step
          break if monotonic_ms - started >= IDLE_BUDGET_MS
        end
        order_rows
        return unless idle_work_left?
        if left_for_a_later_pass
          ask_for_idle_work_after_a_rest
        else
          request_idle_work
        end
      end

      # Asks for the idle work again `RETRY_AFTER_MS` from now (requests
      # made while one waits are one request).
      private def ask_for_idle_work_after_a_rest : Nil
        idle_work = @idle_work
        return if idle_work.null?
        @delayed_request_count += 1 if LibVisibleRows.ap_idle_work_request_after(idle_work, RETRY_AFTER_MS) == 1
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
      # no spare row view is left (a later mount reuses it), else mounts the
      # nearest wanted row not yet mounted, laid out and drawn now, else
      # takes out one row outside the kept range, else adds a spare row view
      # to the pool. False when there was nothing to do.
      private def do_one_idle_step : Bool
        if @list_of_spare_rows.empty? && nearest_wanted_unmounted_row
          if index = first_row_to_take_out
            unmount_row(index)
            return true
          end
        end
        if index = nearest_wanted_unmounted_row
          native = mount_row(index)
          LibVisibleRows.ap_view_lay_out_and_draw(native.handle.ptr!) if native
          return true
        end
        if index = first_row_to_take_out
          unmount_row(index)
          return true
        end
        if index = next_row_for_the_spare_pool
          add_spare_row(index)
          return true
        end
        # Nothing left to do: the spare pool is as full as it gets.
        @spare_pool_filled = true
        false
      end

      # Whether rows are left to mount ahead of the scroll or to take out,
      # or spare row views to make, or rows to measure again.
      def idle_work_left? : Bool
        rows_wait_to_be_measured? || !nearest_wanted_unmounted_row.nil? || !first_row_to_take_out.nil? || !next_row_for_the_spare_pool.nil?
      end

      # Whether the run-loop pass has used `BUSY_PASS_MS` of main-thread time.
      private def pass_is_busy? : Bool
        @ms_into_pass.call >= BUSY_PASS_MS
      end

      # Whether rows a patch changed wait to be measured again.
      private def rows_wait_to_be_measured? : Bool
        LibVisibleRows.ap_row_list_rows_waiting_to_be_measured(@list.handle.ptr!) > 0
      end

      # A row past the kept ones, on the side the list scrolls toward (else
      # the other), to make a spare row view of while the pool is filled
      # after the first mount; nil once it is full (or there is no such
      # row, or no patcher to reuse the spares with).
      private def next_row_for_the_spare_pool : Int32?
        return nil if @spare_pool_filled || @row_patcher.nil?
        return nil if @list_of_spare_rows.size >= SPARE_POOL_SIZE
        # Not before the first look at the visible rect.
        return nil if @kept_rows.end < @kept_rows.begin
        row_count = Math.min(@list_of_mounted.size, @list_of_slots.size)
        list_of_sides = [Math.max(@kept_rows.end + 1, 0)...row_count, (0...Math.min(@kept_rows.begin, row_count)).reverse_each]
        list_of_sides.reverse! unless @scrolls_toward_end
        list_of_sides.each do |side|
          side.each do |index|
            slot = @list_of_slots[index]? || next
            next if mounted?(index) || spare_in?(slot)
            return index
          end
        end
        nil
      end

      # Renders row *index* (off screen, past the kept rows) in new native
      # views, lays it out and draws it in its slot, and keeps it there
      # hidden as a spare.
      private def add_spare_row(index : Int32) : Nil
        row_view = @list_of_views[index]? || return
        slot = @list_of_slots[index]
        native = @renderer.render_list_row(row_view)
        pin_row(slot, native)
        LibVisibleRows.ap_view_lay_out_and_draw(native.handle.ptr!)
        LibVisibleRows.ap_row_list_hide_row(@list.handle.ptr!, slot.handle.ptr!)
        @list_of_spare_rows << SpareRow.new(row_view, native, slot)
        @spare_pool_filled = true if @list_of_spare_rows.size >= SPARE_POOL_SIZE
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
        LibVisibleRows.ap_view_holds_first_responder(@list.children[index].handle.ptr!) == 1
      end

      # Adds *slot* as the list's last slot and *child* (the mounted row in
      # it, or the slot itself) as its last child.
      private def append(slot : NativeView, child : NativeView) : Nil
        LibVisibleRows.ap_row_list_insert_slot(@list.handle.ptr!, slot.handle.ptr!, @list_of_slots.size)
        @list_of_slots << slot
        @list.add_child(child)
      end

      private def new_slot(height : Float64) : NativeView
        NativeView.new(ObjC.owned(LibVisibleRows.ap_row_slot_new(height), label: "NSView[row-slot]"))
      end

      private def note_row_height(height : Float64) : Nil
        @row_height = Math.max(height, 1.0)
        @row_height_measured = true
      end

      # Shows row *index* in its slot (a spare row view, patched, or new
      # native views) and returns the row's view: the slot takes the row's
      # height, and only the rows below it move when that height changed.
      private def mount_row(index : Int32) : NativeView?
        row_view = @list_of_views[index]? || return
        slot = @list_of_slots[index]
        native = reuse_spare_row(slot, row_view) || @renderer.render_list_row(row_view)
        pin_row(slot, native)
        note_row_height(LibVisibleRows.ap_view_frame_height(slot.handle.ptr!)) unless @row_height_measured
        replace_child(index, native)
        @list_of_mounted[index] = true
        native
      end

      # Takes row *index* out of its slot, which keeps the row's height; the
      # row's view stays there hidden, a spare for a row mounted later, or
      # leaves the window and is released by a later `UI::MainQueue` drain
      # (a row's own control may still be on the call stack).
      private def unmount_row(index : Int32) : Nil
        slot = @list_of_slots[index]
        previous = @list.children[index]
        replace_child(index, slot)
        @list_of_mounted[index] = false
        shown_view = @list_of_views[index]?
        if shown_view && @row_patcher && @list_of_spare_rows.size < SPARE_ROW_LIMIT
          LibVisibleRows.ap_row_list_hide_row(@list.handle.ptr!, slot.handle.ptr!)
          @list_of_spare_rows << SpareRow.new(shown_view, previous, slot)
        else
          LibVisibleRows.ap_row_list_take_row(@list.handle.ptr!, slot.handle.ptr!)
          UI::MainQueue.post { previous.teardown! }
        end
      end

      # Pins *native*, a mounted row's view, to *slot* and shows it.
      private def pin_row(slot : NativeView, native : NativeView) : Nil
        drop_spare_in(slot) unless spare_in?(slot, native)
        LibVisibleRows.ap_row_list_put_row(@list.handle.ptr!, slot.handle.ptr!, native.handle.ptr!)
        @rows_need_ordering = true
      end

      # Whether a spare row view (*native*, when given) is pinned to *slot*.
      private def spare_in?(slot : NativeView, native : NativeView? = nil) : Bool
        @list_of_spare_rows.any? do |spare|
          spare.slot.same?(slot) && (native.nil? || spare.native.same?(native))
        end
      end

      # Takes the spare row view pinned to *slot*, if any, out of the pool
      # and out of the window (another row is put in that slot).
      private def drop_spare_in(slot : NativeView) : Nil
        index = @list_of_spare_rows.index(&.slot.same?(slot))
        return unless index
        spare = @list_of_spare_rows.delete_at(index).native
        LibVisibleRows.ap_row_list_drop_row(@list.handle.ptr!, slot.handle.ptr!, spare.handle.ptr!)
        UI::MainQueue.post { spare.teardown! }
      end

      # A spare row view patched to show *row_view* and pinned to *slot*:
      # the one hidden in *slot* itself when there is one, else the oldest.
      # Nil when there is none (or no patcher yet).
      private def reuse_spare_row(slot : NativeView, row_view : View) : NativeView?
        patcher = @row_patcher
        return nil unless patcher
        index = @list_of_spare_rows.index(&.slot.same?(slot)) || 0
        spare = @list_of_spare_rows[index]?
        return nil unless spare
        @list_of_spare_rows.delete_at(index)
        native = spare.native
        patched = patcher.call(spare.shown_view, native, row_view)
        # A spare the patch could not reuse (it mounted new views) leaves the
        # window; the patcher retired it.
        LibVisibleRows.ap_row_list_drop_row(@list.handle.ptr!, spare.slot.handle.ptr!, native.handle.ptr!) unless patched.same?(native)
        patched
      end

      # Puts the list's subviews in the rows' order after reused row views
      # moved to other slots.
      private def order_rows : Nil
        return unless @rows_need_ordering
        @rows_need_ordering = false
        LibVisibleRows.ap_row_list_order_rows(@list.handle.ptr!)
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

      private def replace_child(index : Int32, child : NativeView) : Nil
        list_of_children = @list.children.dup
        list_of_children[index] = child
        @list.replace_children(list_of_children)
      end
    end
  end
{% end %}
