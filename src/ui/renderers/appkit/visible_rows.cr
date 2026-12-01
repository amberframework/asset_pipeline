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
      fun ap_row_placeholder_new(height : Float64) : Void*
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
    # The first mount measures the first row and mounts as many rows as fit
    # the scroll view's height plus `MARGIN`; the rest start as placeholders
    # of the first row's height. Each time the visible rect moves, any row
    # that meets it (plus `MARGIN`) and is not mounted yet is mounted at
    # once. The rows within `AHEAD_SCREENS` of a screen beyond that, on the
    # side the list last scrolled toward, are mounted ahead of the scroll
    # when the main run loop next goes idle, a few rows per idle turn
    # (`IDLE_BUDGET_MS`), nearest first, so a scroll reaches rows that are
    # already mounted. Rows more than `KEPT_SCREENS` of a screen of rows
    # beyond those are replaced, also in idle time, by a placeholder of their
    # last height (a row holding the keyboard focus stays), so a tap patches
    # few more rows than the screen shows. A placeholder keeps its row's
    # height, so a swap leaves the other rows where they were.
    # The stack's `NativeView` children stay one per row, so
    # `UI::MountedScreen` patches the mounted rows in place (inserting,
    # removing and moving rows by key) and hands this mounter the newest
    # views of the others.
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

      # The views of the rows, newest first mounted from.
      getter list_of_views : Array(View)

      @list_of_mounted : Array(Bool)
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
          if filled_height <= viewport_height + MARGIN
            native = @renderer.render_subtree(row_view)
            append(native)
            @list_of_mounted[index] = true
            # One measured row stands for the height of every row not yet
            # mounted.
            measure_row_height(native) if index == 0
            filled_height += @row_height + spacing
          else
            append(placeholder(@row_height))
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
        placeholder(@row_height)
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
        started = Time.instant
        loop do
          break unless do_one_idle_step
          break if (Time.instant - started).total_milliseconds >= IDLE_BUDGET_MS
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

      # Mounts the nearest wanted row not yet mounted, else takes out one row
      # outside the kept range. False when there was nothing to do.
      private def do_one_idle_step : Bool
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
        LibVisibleRows.ap_view_holds_first_responder(@stack.children[index].handle.ptr!) == 1
      end

      private def append(native : NativeView) : Nil
        @renderer.insert_arranged_child(@stack, native, @stack.children.size)
        @stack.add_child(native)
      end

      private def placeholder(height : Float64) : NativeView
        NativeView.new(ObjC.owned(LibVisibleRows.ap_row_placeholder_new(height), label: "NSView[row-placeholder]"))
      end

      private def measure_row_height(native : NativeView) : Nil
        @row_height = Math.max(LibVisibleRows.ap_view_fitting_height(native.handle.ptr!), 1.0)
        @row_height_measured = true
      end

      private def mount_row(index : Int32) : Nil
        row_view = @list_of_views[index]? || return
        native = @renderer.render_subtree(row_view)
        measure_row_height(native) unless @row_height_measured
        swap(index, native)
        @list_of_mounted[index] = true
      end

      private def unmount_row(index : Int32) : Nil
        mounted = @stack.children[index]
        swap(index, placeholder(LibVisibleRows.ap_view_frame_height(mounted.handle.ptr!)))
        @list_of_mounted[index] = false
      end

      # Puts *native* in place of the stack's child at *index*; the old one
      # is released by a later `UI::MainQueue` drain (a row's own control
      # may still be on the stack).
      private def swap(index : Int32, native : NativeView) : Nil
        list_of_children = @stack.children.dup
        previous = list_of_children[index]
        @renderer.remove_arranged_child(@stack, previous)
        @renderer.insert_arranged_child(@stack, native, index)
        list_of_children[index] = native
        @stack.replace_children(list_of_children)
        UI::MainQueue.post { previous.teardown! }
      end
    end
  end
{% end %}
