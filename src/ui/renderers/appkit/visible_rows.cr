# Visible-row mounting for the AppKit renderer (phase 3 of the view-layer
# plan): a `UI::ScrollView` whose content is a `UI::VStack` mounts the rows
# on screen and puts a placeholder of the row's height in place of each of
# the others; scrolling mounts the rows that come into view and takes out
# the ones that went far out of it.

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
      fun ap_stack_rows_in_view(stack_view : Void*, scroll_view : Void*, margin : Float64, first : Int32*, last : Int32*) : Void
      fun ap_scroll_view_observe_visible_rect(scroll_view : Void*, tag : UInt64) : Void*
      fun ap_scroll_view_stop_observing(observers : Void*) : Void
      fun ap_view_holds_first_responder(view : Void*) : Int32
    end

    # :nodoc:
    # The rows of one scrolling `UI::VStack`, mounted while they are on
    # screen.
    #
    # The first mount measures the first row and mounts as many rows as fit
    # the scroll view's height plus `MARGIN`; the rest start as placeholders
    # of the first row's height. Each time the visible rect moves, the rows
    # that meet it (plus `MARGIN`) are mounted, and rows more than one
    # screen of rows away are replaced by a placeholder of their last
    # height (a row holding the keyboard focus stays). The stack's
    # `NativeView` children stay one per row, so `UI::MountedScreen`
    # patches the mounted rows in place (inserting, removing and moving
    # rows by key) and hands this mounter the newest views of the others.
    #
    # Main thread only.
    class VisibleRows < UI::RowMounter
      # Points above and below the visible rect whose rows are mounted too,
      # so a small scroll shows mounted rows.
      MARGIN = 24.0

      # The views of the rows, newest first mounted from.
      getter list_of_views : Array(View)

      @list_of_mounted : Array(Bool)
      @observers : Void* = Pointer(Void).null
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
        return if observers.null?
        @observers = Pointer(Void).null
        LibVisibleRows.ap_scroll_view_stop_observing(observers)
      end

      # Mounts the rows that meet the visible rect (plus `MARGIN`) and takes
      # out the rows more than one screen of rows away from it.
      def show_rows_in_view : Nil
        return if @showing_rows || @stopped
        @showing_rows = true
        begin
          first = -1
          last = -1
          LibVisibleRows.ap_stack_rows_in_view(@stack.handle.ptr!, @scroll_ptr, MARGIN, pointerof(first), pointerof(last))
          return if first < 0
          (first..last).each { |index| mount_row(index) unless mounted?(index) }
          kept_row_count = last - first + 1
          @list_of_mounted.each_with_index do |is_mounted, index|
            next unless is_mounted
            next unless index < first - kept_row_count || index > last + kept_row_count
            unmount_row(index) unless holds_focus?(index)
          end
        ensure
          @showing_rows = false
        end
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
