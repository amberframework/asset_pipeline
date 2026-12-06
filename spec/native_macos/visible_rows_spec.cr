require "spec"
require "../../src/ui"

# Phase 3 of the view-layer plan: plain AppKit labels (`NSTextField`) and a
# scrolling `UI::VStack` that mounts only the rows on screen
# (`UI::AppKit::VisibleRows`). The specs render through the real AppKit
# renderer and SwiftKit, in-process, and lay the scroll view out detached
# from any window.
{% if flag?(:macos) %}
  # A view's frame (objc_msgSend returns a CGRect in registers on arm64).
  lib LibVisibleRowsSpecFrame
    fun objc_msgSend_frame = objc_msgSend(receiver : Void*, selector : Void*) : UI::AppKit::LibObjCBridge::CGRect
    fun object_getClassName(object : Void*) : UInt8*
  end

  # How many times a list asked its row lines to typeset new texts
  # (AppKitRowLine.swift).
  lib LibRowLineSpecCounts
    fun apsk_row_line_typeset_request_count : LibC::Long
  end

  # How many characters of a view's digit roll are moving
  # (AppKitDigitRollHost.swift); -1 when the view has no roll.
  lib LibDigitRollSpecProbe
    fun apsk_digit_roll_moving_character_count(view : Void*) : Int32
  end

  module VisibleRowsSpec
    alias Bridge = UI::AppKit::LibObjCBridge

    def self.sel(name : String) : Void*
      Bridge.sel_registerName(name)
    end

    # A screen of *row_count* rows of (label, button, toggle) in a scroll
    # view *height* points tall.
    # With *list_of_ids*, row n is keyed by its n-th id.
    def self.build(row_count : Int32, height : Float64, tap : Int32 = 0, list_of_ids : Array(String)? = nil) : UI::View
      list = UI::VStack.new(spacing: 6.0)
      row_count.times do |index|
        row = UI::HStack.new(spacing: 8.0)
        row.id = list_of_ids.try(&.[index])
        row << UI::Label.new("Row #{index} tap #{tap}")
        row << UI::Button.new("Edit #{index}") { }
        row << UI::Toggle.new("On", index.even?)
        list << row
      end
      scroller = UI::ScrollView.new(list)
      scroller.frame_height = height
      root = UI::VStack.new
      root << scroller
      root
    end

    # A screen of *row_count* rows in a scroll view 200 points tall: row n
    # holds a label and, after it, a label carrying a digit roll (with
    # *rolls*) or a stepper at n + *tap*.
    def self.build_value_rows(row_count : Int32, tap : Int32 = 0, rolls : Bool = true) : UI::View
      list = UI::VStack.new(spacing: 6.0)
      row_count.times do |index|
        row = UI::HStack.new(spacing: 8.0)
        row << UI::Label.new("Row #{index}")
        if rolls
          row << UI::Label.new("Count #{index + tap}").with_effect(UI::Effects::DigitRoll.new)
        else
          row << UI::Stepper.new(0.0, 999.0, (index + tap).to_f)
        end
        list << row
      end
      scroller = UI::ScrollView.new(list)
      scroller.frame_height = 200.0
      root = UI::VStack.new
      root << scroller
      root
    end

    # How many characters of the digit roll on *native* are moving.
    def self.moving_characters(native : UI::NativeView) : Int32
      LibDigitRollSpecProbe.apsk_digit_roll_moving_character_count(native.handle.ptr!)
    end

    # The text a rendered AppKit stepper shows.
    def self.stepper_text(native : UI::NativeView) : String
      buffer = Bytes.new(64)
      length = LibSwiftKitAppKitLeaves.apsk_appkit_stepper_shown_text(native.handle.ptr!, buffer.to_unsafe, buffer.size)
      raise "not an AppKit stepper" if length < 0
      String.new(buffer[0, length])
    end

    # Mounts *screen*, scrolls to row 80 and back to row 40, and returns the
    # mounted screen with the indexes of rows now shown in row views that
    # first showed other rows (reused spares).
    def self.reuse_rows(screen : UI::View) : {UI::MountedScreen, Array(Int32)}
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, screen)
      lay_out(mounted, 400.0, 200.0)
      rows = visible_rows(mounted)
      list_of_first_rows = (0...120).select { |index| rows.mounted?(index) }.map { |index| row_stack(mounted).children[index] }
      scroll_to_row(mounted, 80)
      rows.show_rows_in_view
      finish_idle_work(rows)
      scroll_to_row(mounted, 40)
      rows.show_rows_in_view
      finish_idle_work(rows)
      list_of_reused = (0...120).select do |index|
        rows.mounted?(index) && list_of_first_rows.any?(&.same?(row_stack(mounted).children[index]))
      end
      {mounted, list_of_reused}
    end

    def self.scroll_view(mounted : UI::MountedScreen) : UI::NativeView
      mounted.native_view.children[0]
    end

    def self.row_stack(mounted : UI::MountedScreen) : UI::NativeView
      scroll_view(mounted).children[0]
    end

    def self.visible_rows(mounted : UI::MountedScreen) : UI::AppKit::VisibleRows
      row_mounter = row_stack(mounted).row_mounter
      raise "the row stack has no row mounter" unless row_mounter.is_a?(UI::AppKit::VisibleRows)
      row_mounter
    end

    # Sizes the scroll view and lays it out, as a window would.
    def self.lay_out(mounted : UI::MountedScreen, width : Float64, height : Float64) : Nil
      scroll_pointer = scroll_view(mounted).handle.ptr!
      VisibleRowsSpec::Bridge.objc_send_bool(scroll_pointer, sel("setTranslatesAutoresizingMaskIntoConstraints:"), 1)
      Bridge.objc_set_frame(scroll_pointer, Bridge::CGRect.new(x: 0.0, y: 0.0, width: width, height: height))
      VisibleRowsSpec::Bridge.objc_send(scroll_pointer, sel("layoutSubtreeIfNeeded"))
    end

    # Scrolls row *index* (mounted or a placeholder) into view, and lays out
    # again. A placeholder is a slot outside the view tree: the list scrolls
    # to the slot's frame.
    def self.scroll_to_row(mounted : UI::MountedScreen, index : Int32) : Nil
      list_pointer = row_stack(mounted).handle.ptr!
      slot_frame = LibVisibleRowsSpecFrame.objc_msgSend_frame(arranged_views(mounted)[index], sel("frame"))
      target = Bridge::CGRect.new(x: slot_frame.x, y: slot_frame.y, width: 1.0, height: 1.0)
      VisibleRowsSpec::Bridge.objc_send_rect_void(list_pointer, sel("scrollRectToVisible:"), target)
      VisibleRowsSpec::Bridge.objc_send(scroll_view(mounted).handle.ptr!, sel("layoutSubtreeIfNeeded"))
    end

    # Runs the mounter's idle work until none is left, as the run loop's idle
    # turns would.
    def self.finish_idle_work(rows : UI::AppKit::VisibleRows) : Nil
      100.times do
        break unless rows.idle_work_left?
        rows.do_idle_work
      end
      raise "idle work never finished" if rows.idle_work_left?
    end

    # The height of each arranged row of the stack, from its last layout:
    # equal heights put every row at the same place.
    def self.row_heights(mounted : UI::MountedScreen) : Array(Float64)
      row_stack(mounted).children.map { |row| UI::AppKit::LibVisibleRows.ap_view_frame_height(row.handle.ptr!) }
    end

    # The row list's slots, in order.
    def self.arranged_views(mounted : UI::MountedScreen) : Array(Void*)
      list_pointer = row_stack(mounted).handle.ptr!
      count = UI::AppKit::LibVisibleRows.ap_row_list_slot_count(list_pointer)
      Array(Void*).new(count) { |index| UI::AppKit::LibVisibleRows.ap_row_list_slot_at(list_pointer, index) }
    end

    # The scroll view's clip view.
    def self.clip_view(mounted : UI::MountedScreen) : Void*
      VisibleRowsSpec::Bridge.objc_send(scroll_view(mounted).handle.ptr!, sel("contentView"))
    end

    # The class name of the Objective-C object *object*.
    def self.class_name(object : Void*) : String
      String.new(LibVisibleRowsSpecFrame.object_getClassName(object))
    end

    # The UTF-8 text of an NSString (empty for nil).
    def self.ns_string(string : Void*) : String
      return "" if string.null?
      String.new(Bridge.objc_send(string, sel("UTF8String")).as(UInt8*))
    end

    # Runs the blocks posted to the main queue (a label state sets its text
    # there).
    def self.drain_main_queue : Nil
      run_loop = Bridge.objc_send(Bridge.objc_getClass("NSRunLoop".to_unsafe), sel("currentRunLoop"))
      until_date = Bridge.objc_send_1d_ret_id(Bridge.objc_getClass("NSDate".to_unsafe), sel("dateWithTimeIntervalSinceNow:"), 0.05)
      Bridge.objc_send_void_id(run_loop, sel("runUntilDate:"), until_date)
    end

    # The frame of *view* (x, y, width, height).
    def self.frame(view : Void*) : {Float64, Float64, Float64, Float64}
      rect = LibVisibleRowsSpecFrame.objc_msgSend_frame(view, sel("frame"))
      {rect.x, rect.y, rect.width, rect.height}
    end

    # The superview of *native* (null when it is out of the view tree).
    def self.superview(native : UI::NativeView) : Void*
      VisibleRowsSpec::Bridge.objc_send(native.handle.ptr!, sel("superview"))
    end

    def self.hidden?(view : Void*) : Bool
      VisibleRowsSpec::Bridge.objc_send(view, sel("isHidden")).address != 0
    end

    # The stack's subviews, in order.
    def self.subviews(mounted : UI::MountedScreen) : Array(Void*)
      list = Bridge.objc_send(row_stack(mounted).handle.ptr!, sel("subviews"))
      count = Bridge.objc_send(list, sel("count")).address.to_i
      Array(Void*).new(count) { |index| Bridge.objc_send_long(list, sel("objectAtIndex:"), index.to_i64) }
    end

    # The text an AppKit label shows.
    def self.label_text(native : UI::NativeView) : String
      string = Bridge.objc_send(native.handle.ptr!, sel("stringValue"))
      String.new(Bridge.objc_send(string, sel("UTF8String")).as(UInt8*))
    end

    # Whether *view* is an NSTextField.
    def self.text_field?(view : Void*) : Bool
      field_class = Bridge.objc_getClass("NSTextField".to_unsafe)
      Bridge.objc_send_id(view, sel("isKindOfClass:"), field_class).address & 0xff != 0
    end

    # The size an Objective-C method returning an NSSize gives. An NSSize
    # comes back in the first two of the four registers a CGRect does on
    # arm64, so the rect call reads it as its origin.
    def self.size_from(object : Void*, selector : String) : {Float64, Float64}
      rect = LibVisibleRowsSpecFrame.objc_msgSend_frame(object, sel(selector))
      {rect.x, rect.y}
    end

    # The width of the text field *view*'s cell holding its text on one line.
    def self.cell_width(view : Void*) : Float64
      size_from(Bridge.objc_send(view, sel("cell")), "cellSize")[0]
    end

    def self.appkit_leaf?(native : UI::NativeView) : Bool
      LibSwiftKitAppKitLeaves.apsk_view_is_appkit_leaf(native.handle.ptr!) == 1
    end
  end

  describe UI::AppKit::VisibleRows do
    it "mounts only the rows that fit the scroll view's height" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, VisibleRowsSpec.build(120, 200.0))
      rows = VisibleRowsSpec.visible_rows(mounted)

      rows.mounted_row_count.should be > 0
      rows.mounted_row_count.should be < 20
      VisibleRowsSpec.row_stack(mounted).children.size.should eq(120)
      rows.mounted?(0).should be_true
      rows.mounted?(119).should be_false
    end

    it "places the rows by frame in a list as wide as the clip view and as tall as its rows, centered as the stack aligns them" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, VisibleRowsSpec.build(120, 200.0))
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      list_pointer = VisibleRowsSpec.row_stack(mounted).handle.ptr!
      clip_width = VisibleRowsSpec.frame(VisibleRowsSpec.clip_view(mounted))[2]
      list_frame = VisibleRowsSpec.frame(list_pointer)
      first_row = VisibleRowsSpec.frame(VisibleRowsSpec.row_stack(mounted).children[0].handle.ptr!)
      second_row = VisibleRowsSpec.frame(VisibleRowsSpec.row_stack(mounted).children[1].handle.ptr!)

      clip_width.should be > 0.0
      list_frame[2].should eq(clip_width)
      # A row keeps its own width, centered (a VStack's default alignment).
      first_row[2].should be > 0.0
      first_row[2].should be <= clip_width
      first_row[0].should eq(((clip_width - first_row[2]) / 2).floor)
      first_row[1].should eq(0.0)
      # The next row starts one spacing (6 pt) below the first.
      second_row[1].should eq(first_row[3] + 6.0)
      list_frame[3].should eq(VisibleRowsSpec.row_heights(mounted).sum + 6.0 * 119)
    end

    it "measures a row wider than the list at the list's width, so its label wraps" do
      screen = VisibleRowsSpec.build(40, 200.0)
      list = screen.as(UI::VStack).children[0].as(UI::ScrollView).content.as(UI::VStack)
      long_row = UI::HStack.new(spacing: 8.0)
      long_row << UI::Label.new("A long label with many words that cannot fit on one line of a narrow list " * 3)
      list.children[0] = long_row
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, screen)
      VisibleRowsSpec.lay_out(mounted, 240.0, 200.0)

      clip_width = VisibleRowsSpec.frame(VisibleRowsSpec.clip_view(mounted))[2]
      long_frame = VisibleRowsSpec.frame(VisibleRowsSpec.row_stack(mounted).children[0].handle.ptr!)
      one_line_height = VisibleRowsSpec.row_heights(mounted)[1]
      long_frame[2].should eq(clip_width)
      long_frame[3].should be > one_line_height * 2
    end

    it "changes no frame when the list scrolls" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, VisibleRowsSpec.build(120, 200.0))
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      rows = VisibleRowsSpec.visible_rows(mounted)
      rows.show_rows_in_view
      VisibleRowsSpec.finish_idle_work(rows)
      list_pointer = VisibleRowsSpec.row_stack(mounted).handle.ptr!
      list_of_row_pointers = VisibleRowsSpec.subviews(mounted)
      frames_before = list_of_row_pointers.map { |row| VisibleRowsSpec.frame(row) }
      list_frame_before = VisibleRowsSpec.frame(list_pointer)

      clip = VisibleRowsSpec.clip_view(mounted)
      VisibleRowsSpec::Bridge.objc_send_rect_void(clip, VisibleRowsSpec.sel("scrollToPoint:"), VisibleRowsSpec::Bridge::CGRect.new(x: 0.0, y: 30.0, width: 0.0, height: 0.0))

      list_of_row_pointers.map { |row| VisibleRowsSpec.frame(row) }.should eq(frames_before)
      VisibleRowsSpec.frame(list_pointer).should eq(list_frame_before)
      VisibleRowsSpec::Bridge.objc_send(list_pointer, VisibleRowsSpec.sel("needsLayout")).address.should eq(0)
    end

    it "places the rows again when the list gets narrower" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, VisibleRowsSpec.build(120, 200.0))
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      VisibleRowsSpec.lay_out(mounted, 120.0, 200.0)

      clip_width = VisibleRowsSpec.frame(VisibleRowsSpec.clip_view(mounted))[2]
      VisibleRowsSpec.frame(VisibleRowsSpec.row_stack(mounted).handle.ptr!)[2].should eq(clip_width)
      row = VisibleRowsSpec.frame(VisibleRowsSpec.row_stack(mounted).children[0].handle.ptr!)
      (row[0] + row[2]).should be <= clip_width
    end

    it "mounts every row when the renderer is told to" do
      renderer = UI::AppKit::Renderer.new
      renderer.mounts_only_visible_rows = false
      mounted = UI::MountedScreen.new(renderer, VisibleRowsSpec.build(30, 200.0))

      VisibleRowsSpec.row_stack(mounted).row_mounter.should be_nil
      VisibleRowsSpec.row_stack(mounted).children.size.should eq(30)
    end

    it "patches the mounted rows in place and mounts no row that is off screen" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, VisibleRowsSpec.build(120, 200.0))
      rows = VisibleRowsSpec.visible_rows(mounted)
      mounted_before = rows.mounted_row_count
      first_row = VisibleRowsSpec.row_stack(mounted).children[0]

      summary = mounted.update(VisibleRowsSpec.build(120, 200.0, tap: 1))

      summary.mounted_view_count.should eq(0)
      summary.patched_view_count.should eq(mounted_before)
      rows.mounted_row_count.should eq(mounted_before)
      VisibleRowsSpec.row_stack(mounted).children[0].should be(first_row)
      VisibleRowsSpec.label_text(first_row.children[0]).should eq("Row 0 tap 1")
    end

    it "mounts a row scrolled into view from the newest screen" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, VisibleRowsSpec.build(120, 200.0))
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      rows = VisibleRowsSpec.visible_rows(mounted)
      mounted.update(VisibleRowsSpec.build(120, 200.0, tap: 7))
      rows.mounted?(60).should be_false

      VisibleRowsSpec.scroll_to_row(mounted, 60)
      rows.show_rows_in_view

      rows.mounted?(60).should be_true
      row = VisibleRowsSpec.row_stack(mounted).children[60]
      VisibleRowsSpec.label_text(row.children[0]).should eq("Row 60 tap 7")
    end

    it "takes rows far out of view out again" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, VisibleRowsSpec.build(120, 200.0))
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      rows = VisibleRowsSpec.visible_rows(mounted)
      rows.mounted?(0).should be_true

      VisibleRowsSpec.scroll_to_row(mounted, 80)
      rows.show_rows_in_view
      VisibleRowsSpec.finish_idle_work(rows)

      rows.mounted?(0).should be_false
      rows.mounted_row_count.should be < 30
      VisibleRowsSpec.row_stack(mounted).children.size.should eq(120)
    end

    it "mounts the rows ahead of the visible rect in idle time, not on the scrolled frame" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, VisibleRowsSpec.build(120, 200.0))
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      rows = VisibleRowsSpec.visible_rows(mounted)
      rows.show_rows_in_view
      mounted_on_screen = rows.mounted_row_count
      rows.idle_work_left?.should be_true

      VisibleRowsSpec.finish_idle_work(rows)

      # Half a screen (100 pt) of rows below the visible ones is mounted ahead.
      rows.mounted_row_count.should be > mounted_on_screen
      rows.mounted?(mounted_on_screen).should be_true
      rows.mounted?(119).should be_false
    end

    it "leaves the other rows where they were when it mounts or takes out a row" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, VisibleRowsSpec.build(120, 200.0))
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      rows = VisibleRowsSpec.visible_rows(mounted)
      rows.show_rows_in_view
      VisibleRowsSpec.finish_idle_work(rows)
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      heights_before = VisibleRowsSpec.row_heights(mounted)

      VisibleRowsSpec.scroll_to_row(mounted, 80)
      rows.show_rows_in_view
      VisibleRowsSpec.finish_idle_work(rows)
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)

      VisibleRowsSpec.row_heights(mounted).should eq(heights_before)
    end

    it "mounts and takes out rows in their slots, so the list keeps its slots" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, VisibleRowsSpec.build(120, 200.0))
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      rows = VisibleRowsSpec.visible_rows(mounted)
      slots_before = VisibleRowsSpec.arranged_views(mounted)

      VisibleRowsSpec.scroll_to_row(mounted, 80)
      rows.show_rows_in_view
      VisibleRowsSpec.finish_idle_work(rows)

      rows.mounted?(80).should be_true
      rows.mounted?(0).should be_false
      VisibleRowsSpec.arranged_views(mounted).should eq(slots_before)
      row = VisibleRowsSpec.row_stack(mounted).children[80]
      VisibleRowsSpec.label_text(row.children[0]).should eq("Row 80 tap 0")
    end

    it "shows a row it mounts in the patched view of a row it took out" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, VisibleRowsSpec.build(120, 200.0))
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      rows = VisibleRowsSpec.visible_rows(mounted)
      list_of_first_rows = (0...120).select { |index| rows.mounted?(index) }.map { |index| VisibleRowsSpec.row_stack(mounted).children[index] }

      VisibleRowsSpec.scroll_to_row(mounted, 80)
      rows.show_rows_in_view
      VisibleRowsSpec.finish_idle_work(rows)
      VisibleRowsSpec.scroll_to_row(mounted, 40)
      rows.show_rows_in_view
      VisibleRowsSpec.finish_idle_work(rows)

      list_of_reused = (0...120).select do |index|
        rows.mounted?(index) && list_of_first_rows.any?(&.same?(VisibleRowsSpec.row_stack(mounted).children[index]))
      end
      list_of_reused.should_not be_empty
      list_of_reused.each do |index|
        row = VisibleRowsSpec.row_stack(mounted).children[index]
        VisibleRowsSpec.label_text(row.children[0]).should eq("Row #{index} tap 0")
      end
    end

    it "keeps the rows it takes out in the window, shown again or hidden as spares" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, VisibleRowsSpec.build(120, 200.0))
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      rows = VisibleRowsSpec.visible_rows(mounted)
      first_row = VisibleRowsSpec.row_stack(mounted).children[0]

      VisibleRowsSpec.scroll_to_row(mounted, 80)
      rows.show_rows_in_view
      VisibleRowsSpec.finish_idle_work(rows)

      rows.mounted?(0).should be_false
      # Row 0's view shows a row mounted later, or waits hidden for one.
      VisibleRowsSpec.superview(first_row).should eq(VisibleRowsSpec.row_stack(mounted).handle.ptr!)
      list_of_hidden = VisibleRowsSpec.subviews(mounted).select { |view| VisibleRowsSpec.hidden?(view) }
      list_of_hidden.should_not be_empty
    end

    it "keeps the list's subviews in the rows' order, each row at its slot, after reused row views move" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, VisibleRowsSpec.build(120, 200.0))
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      rows = VisibleRowsSpec.visible_rows(mounted)
      VisibleRowsSpec.scroll_to_row(mounted, 80)
      rows.show_rows_in_view
      VisibleRowsSpec.finish_idle_work(rows)
      VisibleRowsSpec.scroll_to_row(mounted, 40)
      rows.show_rows_in_view
      VisibleRowsSpec.finish_idle_work(rows)

      list_of_subviews = VisibleRowsSpec.subviews(mounted)
      list_of_slots = VisibleRowsSpec.arranged_views(mounted)
      list_of_mounted_indexes = (0...120).select { |index| rows.mounted?(index) }
      list_of_mounted_indexes.should_not be_empty
      # The mounted rows are subviews in the rows' order, each at its own
      # slot's frame.
      list_of_positions = list_of_mounted_indexes.map do |index|
        row = VisibleRowsSpec.row_stack(mounted).children[index].handle.ptr!
        VisibleRowsSpec.frame(row).should eq(VisibleRowsSpec.frame(list_of_slots[index]))
        list_of_subviews.index(row) || raise "row #{index} is not a subview"
      end
      list_of_positions.should eq(list_of_positions.sort)
    end

    it "runs its idle work safely after a patch shortens a scrolled list" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, VisibleRowsSpec.build(120, 200.0))
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      rows = VisibleRowsSpec.visible_rows(mounted)
      VisibleRowsSpec.scroll_to_row(mounted, 110)
      rows.show_rows_in_view

      mounted.update(VisibleRowsSpec.build(10, 200.0, tap: 1))
      rows.show_rows_in_view
      VisibleRowsSpec.finish_idle_work(rows)

      VisibleRowsSpec.row_stack(mounted).children.size.should eq(10)
      rows.mounted?(0).should be_true
    end

    it "scrolls a patched list to its end and back, a row at a time, reusing row views" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, VisibleRowsSpec.build(120, 200.0))
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      rows = VisibleRowsSpec.visible_rows(mounted)
      list_of_targets = (0...120).step(3).to_a
      list_of_targets += list_of_targets.reverse
      list_of_targets.each_with_index do |target, tap|
        mounted.update(VisibleRowsSpec.build(120, 200.0, tap: tap))
        VisibleRowsSpec.scroll_to_row(mounted, target)
        rows.show_rows_in_view
        VisibleRowsSpec.finish_idle_work(rows)
      end

      rows.mounted?(0).should be_true
      row = VisibleRowsSpec.row_stack(mounted).children[0]
      VisibleRowsSpec.label_text(row.children[0]).should eq("Row 0 tap #{list_of_targets.size - 1}")
    end

    it "lets a mounted row that grows make its slot taller" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, VisibleRowsSpec.build(120, 200.0))
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      height_before = VisibleRowsSpec.row_heights(mounted)[0]
      taller = VisibleRowsSpec.build(120, 200.0)
      list = taller.as(UI::VStack).children[0].as(UI::ScrollView).content.as(UI::VStack)
      tall_row = UI::VStack.new(spacing: 4.0)
      3.times { |line| tall_row << UI::Label.new("Line #{line}") }
      list.children[0] = tall_row

      mounted.update(taller)
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)

      VisibleRowsSpec.row_heights(mounted)[0].should be > height_before
    end

    it "removes a row in place and keeps the scroll view and its mounted rows" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, VisibleRowsSpec.build(120, 200.0))
      scroll_before = VisibleRowsSpec.scroll_view(mounted)
      first_row = VisibleRowsSpec.row_stack(mounted).children[0]

      summary = mounted.update(VisibleRowsSpec.build(119, 200.0, tap: 1))

      summary.root_replaced?.should be_false
      summary.mounted_view_count.should eq(0)
      VisibleRowsSpec.scroll_view(mounted).should be(scroll_before)
      VisibleRowsSpec.row_stack(mounted).children.size.should eq(119)
      VisibleRowsSpec.row_stack(mounted).children[0].should be(first_row)
      VisibleRowsSpec.label_text(first_row.children[0]).should eq("Row 0 tap 1")
    end

    it "mounts a keyed row inserted among the mounted rows at once" do
      list_of_ids = (0...120).map { |index| "row-#{index}" }
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, VisibleRowsSpec.build(120, 200.0, list_of_ids: list_of_ids))
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      first_row = VisibleRowsSpec.row_stack(mounted).children[0]
      rows = VisibleRowsSpec.visible_rows(mounted)

      summary = mounted.update(VisibleRowsSpec.build(121, 200.0, list_of_ids: ["new"] + list_of_ids))

      summary.mounted_view_count.should eq(1)
      VisibleRowsSpec.row_stack(mounted).children.size.should eq(121)
      VisibleRowsSpec.row_stack(mounted).children[1].should be(first_row)
      rows.mounted?(0).should be_true
      rows.mounted?(1).should be_true
      VisibleRowsSpec.label_text(VisibleRowsSpec.row_stack(mounted).children[0].children[0]).should eq("Row 0 tap 0")
    end

    it "gives a keyed row inserted off screen a placeholder, mounted once it is in view" do
      list_of_ids = (0...120).map { |index| "row-#{index}" }
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, VisibleRowsSpec.build(120, 200.0, list_of_ids: list_of_ids))
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      rows = VisibleRowsSpec.visible_rows(mounted)
      list_of_new_ids = list_of_ids[0...100] + ["new"] + list_of_ids[100..]

      summary = mounted.update(VisibleRowsSpec.build(121, 200.0, list_of_ids: list_of_new_ids))

      summary.mounted_view_count.should eq(0)
      rows.mounted?(100).should be_false

      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      VisibleRowsSpec.scroll_to_row(mounted, 100)
      rows.show_rows_in_view

      rows.mounted?(100).should be_true
      VisibleRowsSpec.label_text(VisibleRowsSpec.row_stack(mounted).children[100].children[0]).should eq("Row 100 tap 0")
    end

    it "stops mounting rows once the screen is torn down" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, VisibleRowsSpec.build(120, 200.0))
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      rows = VisibleRowsSpec.visible_rows(mounted)
      mounted_before = rows.mounted_row_count

      mounted.teardown!
      rows.show_rows_in_view

      rows.mounted_row_count.should eq(mounted_before)
      rows.stopped?.should be_true
    end
  end

  describe "UI::Label on AppKit" do
    it "mounts a plain label as an AppKit text field and sets its text in place" do
      root = UI::VStack.new
      root << UI::Label.new("Hello")
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, root)
      label = mounted.native_view.children[0]

      VisibleRowsSpec.appkit_leaf?(label).should be_true
      VisibleRowsSpec.label_text(label).should eq("Hello")

      next_root = UI::VStack.new
      next_root << UI::Label.new("Goodbye")
      mounted.update(next_root)

      mounted.native_view.children[0].should be(label)
      VisibleRowsSpec.label_text(label).should eq("Goodbye")
    end

    it "keeps the SwiftUI facade for a label with padding" do
      padded = UI::Label.new("Padded")
      padded.padding = UI::EdgeInsets.new(top: 4.0, leading: 4.0, bottom: 4.0, trailing: 4.0)
      root = UI::VStack.new
      root << padded
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, root)

      VisibleRowsSpec.appkit_leaf?(mounted.native_view.children[0]).should be_false
    end

    it "lays out a list row of labels, buttons and toggles as a row line whose labels draw their own text" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, VisibleRowsSpec.build(40, 200.0))
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      row = VisibleRowsSpec.row_stack(mounted).children[0]
      label = row.children[0]

      row.handle.label.should eq(UI::AppKit::Renderer::ROW_LINE_LABEL)
      VisibleRowsSpec.class_name(label.handle.ptr!).should eq("APSKDrawnLabel")
      VisibleRowsSpec.label_text(label).should eq("Row 0 tap 0")
      # It reads as static text whose value is its text.
      VisibleRowsSpec.ns_string(VisibleRowsSpec::Bridge.objc_send(label.handle.ptr!, VisibleRowsSpec.sel("accessibilityRole"))).should eq("AXStaticText")
      VisibleRowsSpec.ns_string(VisibleRowsSpec::Bridge.objc_send(label.handle.ptr!, VisibleRowsSpec.sel("accessibilityValue"))).should eq("Row 0 tap 0")
    end

    it "keeps a list row with any other child as a stack" do
      screen = VisibleRowsSpec.build(40, 200.0)
      list = screen.as(UI::VStack).children[0].as(UI::ScrollView).content.as(UI::VStack)
      nested = UI::HStack.new(spacing: 8.0)
      titles = UI::VStack.new(spacing: 2.0)
      titles << UI::Label.new("Title")
      titles << UI::Label.new("Subtitle")
      nested << titles
      nested << UI::Toggle.new("On", true)
      list.children[0] = nested
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, screen)

      VisibleRowsSpec.row_stack(mounted).children[0].handle.label.should eq("NSStackView[h]")
      VisibleRowsSpec.row_stack(mounted).children[1].handle.label.should eq(UI::AppKit::Renderer::ROW_LINE_LABEL)
    end

    it "lays out a list row holding a view whose design fixes its size as a row line, at that size" do
      screen = VisibleRowsSpec.build(40, 200.0)
      list = screen.as(UI::VStack).children[0].as(UI::ScrollView).content.as(UI::VStack)
      tile = UI::ZStack.new
      tile.minimum_width = 32.0
      tile.maximum_width = 32.0
      tile.minimum_height = 18.0
      list.children[0].as(UI::HStack) << tile
      # Only a minimum width: the view may grow, so the row stays a stack.
      growing = UI::ZStack.new
      growing.minimum_width = 32.0
      growing.minimum_height = 18.0
      list.children[1].as(UI::HStack) << growing
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, screen)
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      row = VisibleRowsSpec.row_stack(mounted).children[0]
      VisibleRowsSpec::Bridge.objc_send(row.handle.ptr!, VisibleRowsSpec.sel("layoutSubtreeIfNeeded"))

      row.handle.label.should eq(UI::AppKit::Renderer::ROW_LINE_LABEL)
      tile_frame = VisibleRowsSpec.frame(row.children[3].handle.ptr!)
      tile_frame[2].should eq(32.0)
      tile_frame[3].should eq(18.0)
      toggle_frame = VisibleRowsSpec.frame(row.children[2].handle.ptr!)
      tile_frame[0].should be_close(toggle_frame[0] + toggle_frame[2] + 8.0, 0.5)
      VisibleRowsSpec.row_stack(mounted).children[1].handle.label.should eq("NSStackView[h]")
    end

    it "gives a spacer in a row line the width the row has left, so the row spans the list" do
      screen = VisibleRowsSpec.build(40, 200.0)
      list = screen.as(UI::VStack).children[0].as(UI::ScrollView).content.as(UI::VStack)
      spaced = UI::HStack.new(spacing: 8.0)
      spaced << UI::Label.new("Left")
      spaced << UI::Spacer.new
      spaced << UI::Toggle.new("On", true)
      list.children[0] = spaced
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, screen)
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      row = VisibleRowsSpec.row_stack(mounted).children[0]
      VisibleRowsSpec::Bridge.objc_send(row.handle.ptr!, VisibleRowsSpec.sel("layoutSubtreeIfNeeded"))

      clip_width = VisibleRowsSpec.frame(VisibleRowsSpec.clip_view(mounted))[2]
      row_frame = VisibleRowsSpec.frame(row.handle.ptr!)
      toggle_frame = VisibleRowsSpec.frame(row.children[2].handle.ptr!)
      row_frame[2].should eq(clip_width)
      (toggle_frame[0] + toggle_frame[2]).should be_close(row_frame[2], 0.5)
      VisibleRowsSpec.frame(row.children[1].handle.ptr!)[2].should be > 0.0
    end

    it "redraws a label whose new text keeps its slot, and moves nothing" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, VisibleRowsSpec.build(40, 200.0))
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      row = VisibleRowsSpec.row_stack(mounted).children[0]
      VisibleRowsSpec::Bridge.objc_send(row.handle.ptr!, VisibleRowsSpec.sel("layoutSubtreeIfNeeded"))
      label = row.children[0]
      row_before = VisibleRowsSpec.frame(row.handle.ptr!)
      label_before = VisibleRowsSpec.frame(label.handle.ptr!)

      # "tap 0" -> "tap 8": the same width in the system font's tabular digits.
      mounted.update(VisibleRowsSpec.build(40, 200.0, tap: 8))
      VisibleRowsSpec.drain_main_queue
      # Only the label changes: the row is not asked to lay out, and the
      # list's layout pass finds the same width and measures nothing.
      VisibleRowsSpec::Bridge.objc_send(row.handle.ptr!, VisibleRowsSpec.sel("needsLayout")).address.should eq(0)
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      VisibleRowsSpec::Bridge.objc_send(row.handle.ptr!, VisibleRowsSpec.sel("needsLayout")).address.should eq(0)

      VisibleRowsSpec.row_stack(mounted).children[0].should be(row)
      VisibleRowsSpec.label_text(label).should eq("Row 0 tap 8")
      VisibleRowsSpec.frame(row.handle.ptr!).should eq(row_before)
      VisibleRowsSpec.frame(label.handle.ptr!).should eq(label_before)
    end

    it "asks the row lines to typeset a patch's new texts once, in the list's layout pass" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, VisibleRowsSpec.build(40, 200.0))
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      VisibleRowsSpec.drain_main_queue
      before = LibRowLineSpecCounts.apsk_row_line_typeset_request_count

      mounted.update(VisibleRowsSpec.build(40, 200.0, tap: 8))
      VisibleRowsSpec.drain_main_queue
      # The patch only records the texts.
      LibRowLineSpecCounts.apsk_row_line_typeset_request_count.should eq(before)

      # One request covers every changed row, in the layout pass.
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      LibRowLineSpecCounts.apsk_row_line_typeset_request_count.should eq(before + 1)
      VisibleRowsSpec.label_text(VisibleRowsSpec.row_stack(mounted).children[0].children[0]).should eq("Row 0 tap 8")
    end

    it "measures rows whose labels a patch widened in the list's layout pass, not in the patch" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, VisibleRowsSpec.build(40, 200.0))
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      # The first layout's visible-rect check runs now, so nothing posted
      # before the patch measures the rows after it.
      VisibleRowsSpec.drain_main_queue
      list_pointer = VisibleRowsSpec.row_stack(mounted).handle.ptr!
      row = VisibleRowsSpec.row_stack(mounted).children[0]
      VisibleRowsSpec::Bridge.objc_send(row.handle.ptr!, VisibleRowsSpec.sel("layoutSubtreeIfNeeded"))
      row_before = VisibleRowsSpec.frame(row.handle.ptr!)

      # "tap 0" -> "tap 10": every changed label is a digit wider. The
      # patch only records the texts; the rows wait for the layout pass.
      mounted.update(VisibleRowsSpec.build(40, 200.0, tap: 10))
      VisibleRowsSpec.drain_main_queue

      VisibleRowsSpec.frame(row.handle.ptr!).should eq(row_before)
      VisibleRowsSpec::Bridge.objc_send(list_pointer, VisibleRowsSpec.sel("needsLayout")).address.should_not eq(0)

      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      VisibleRowsSpec.label_text(row.children[0]).should eq("Row 0 tap 10")
      row_after = VisibleRowsSpec.frame(row.handle.ptr!)
      row_after[2].should be > row_before[2]
      row_after[3].should eq(row_before[3])
      toggle_frame = VisibleRowsSpec.frame(row.children[2].handle.ptr!)
      (toggle_frame[0] + toggle_frame[2]).should be_close(row_after[2], 0.5)
      VisibleRowsSpec::Bridge.objc_send(list_pointer, VisibleRowsSpec.sel("needsLayout")).address.should eq(0)
    end

    it "mounts a label a keyed patch adds to a row line as a drawn label" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, VisibleRowsSpec.build(40, 200.0))
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      next_screen = VisibleRowsSpec.build(40, 200.0)
      list = next_screen.as(UI::VStack).children[0].as(UI::ScrollView).content.as(UI::VStack)
      first_row = list.children[0].as(UI::HStack)
      extra = UI::Label.new("Extra")
      extra.id = "extra"
      first_row.children.insert(1, extra)
      first_row.children.each_with_index { |child, index| child.id ||= "child-#{index}" }
      mounted.update(next_screen)
      VisibleRowsSpec.drain_main_queue

      row = VisibleRowsSpec.row_stack(mounted).children[0]
      row.handle.label.should eq(UI::AppKit::Renderer::ROW_LINE_LABEL)
      VisibleRowsSpec.class_name(row.children[1].handle.ptr!).should eq("APSKDrawnLabel")
      VisibleRowsSpec.label_text(row.children[1]).should eq("Extra")
    end

    it "places a trailing label in a spacer row again when its text changes width" do
      build = ->(count : String) do
        screen = VisibleRowsSpec.build(40, 200.0)
        list = screen.as(UI::VStack).children[0].as(UI::ScrollView).content.as(UI::VStack)
        spaced = UI::HStack.new(spacing: 8.0)
        spaced << UI::Spacer.new
        spaced << UI::Label.new(count)
        list.children[0] = spaced
        screen
      end
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build.call("12 items"))
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      row = VisibleRowsSpec.row_stack(mounted).children[0]
      VisibleRowsSpec::Bridge.objc_send(row.handle.ptr!, VisibleRowsSpec.sel("layoutSubtreeIfNeeded"))
      label = row.children[1]
      width_before = VisibleRowsSpec.frame(label.handle.ptr!)[2]

      mounted.update(build.call("3 items"))
      VisibleRowsSpec.drain_main_queue
      VisibleRowsSpec::Bridge.objc_send(row.handle.ptr!, VisibleRowsSpec.sel("layoutSubtreeIfNeeded"))

      VisibleRowsSpec.row_stack(mounted).children[0].should be(row)
      label_frame = VisibleRowsSpec.frame(label.handle.ptr!)
      label_frame[2].should be < width_before
      (label_frame[0] + label_frame[2]).should be_close(VisibleRowsSpec.frame(row.handle.ptr!)[2], 0.5)
    end

    it "places a button in a spacer row again when its patched title changes width" do
      build = ->(title : String) do
        screen = VisibleRowsSpec.build(40, 200.0)
        list = screen.as(UI::VStack).children[0].as(UI::ScrollView).content.as(UI::VStack)
        spaced = UI::HStack.new(spacing: 8.0)
        spaced << UI::Label.new("Name")
        spaced << UI::Spacer.new
        spaced << UI::Button.new(title)
        list.children[0] = spaced
        screen
      end
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build.call("Follow"))
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      row = VisibleRowsSpec.row_stack(mounted).children[0]
      VisibleRowsSpec::Bridge.objc_send(row.handle.ptr!, VisibleRowsSpec.sel("layoutSubtreeIfNeeded"))
      button = row.children[2]
      width_before = VisibleRowsSpec.frame(button.handle.ptr!)[2]

      mounted.update(build.call("Following everyone"))
      VisibleRowsSpec.drain_main_queue
      # The list measures a patched row line in its layout pass.
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)

      VisibleRowsSpec.row_stack(mounted).children[0].should be(row)
      row.children[2].should be(button)
      button_frame = VisibleRowsSpec.frame(button.handle.ptr!)
      button_frame[2].should be > width_before
      (button_frame[0] + button_frame[2]).should be_close(VisibleRowsSpec.frame(row.handle.ptr!)[2], 0.5)
    end

    it "measures a row at its children's own width again when a patched button title changes width" do
      build = ->(title : String) do
        screen = VisibleRowsSpec.build(40, 200.0)
        list = screen.as(UI::VStack).children[0].as(UI::ScrollView).content.as(UI::VStack)
        list.children[0].as(UI::HStack).children[1] = UI::Button.new(title)
        screen
      end
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build.call("Edit"))
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      row = VisibleRowsSpec.row_stack(mounted).children[0]
      VisibleRowsSpec::Bridge.objc_send(row.handle.ptr!, VisibleRowsSpec.sel("layoutSubtreeIfNeeded"))
      button = row.children[1]
      row_width_before = VisibleRowsSpec.frame(row.handle.ptr!)[2]
      button_width_before = VisibleRowsSpec.frame(button.handle.ptr!)[2]

      # No label changes: only the button's title, so the row must not be
      # taken for a row whose labels kept their widths.
      mounted.update(build.call("Edit every row"))
      VisibleRowsSpec.drain_main_queue
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)

      row.children[1].should be(button)
      VisibleRowsSpec.frame(button.handle.ptr!)[2].should be > button_width_before
      row_width_after = VisibleRowsSpec.frame(row.handle.ptr!)[2]
      row_width_after.should be > row_width_before
      toggle_frame = VisibleRowsSpec.frame(row.children[2].handle.ptr!)
      (toggle_frame[0] + toggle_frame[2]).should be_close(row_width_after, 0.5)
    end

    it "keeps a list row whose label has a box of its own as a stack" do
      screen = VisibleRowsSpec.build(40, 200.0)
      list = screen.as(UI::VStack).children[0].as(UI::ScrollView).content.as(UI::VStack)
      padded = UI::Label.new("Padded")
      padded.padding = UI::EdgeInsets.new(top: 4.0, leading: 4.0, bottom: 4.0, trailing: 4.0)
      boxed = UI::HStack.new(spacing: 8.0)
      boxed << padded
      boxed << UI::Toggle.new("On", true)
      list.children[0] = boxed
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, screen)

      VisibleRowsSpec.row_stack(mounted).children[0].handle.label.should eq("NSStackView[h]")
    end

    it "lays out a list row whose label carries a digit roll as a row line, the label an AppKit text field at its own size" do
      screen = VisibleRowsSpec.build(40, 200.0)
      list = screen.as(UI::VStack).children[0].as(UI::ScrollView).content.as(UI::VStack)
      rolling = UI::HStack.new(spacing: 8.0)
      rolling << UI::Label.new("Taps: 3").with_effect(UI::Effects::DigitRoll.new)
      rolling << UI::Toggle.new("On", true)
      list.children[0] = rolling
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, screen)
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)

      row = VisibleRowsSpec.row_stack(mounted).children[0]
      row.handle.label.should eq(UI::AppKit::Renderer::ROW_LINE_LABEL)
      VisibleRowsSpec::Bridge.objc_send(row.handle.ptr!, VisibleRowsSpec.sel("layoutSubtreeIfNeeded"))
      label = row.children[0]
      VisibleRowsSpec.text_field?(label.handle.ptr!).should be_true
      LibSwiftKitAppKitLeaves.apsk_view_is_appkit_leaf(label.handle.ptr!).should eq(1)
      VisibleRowsSpec.label_text(label).should eq("Taps: 3")
      VisibleRowsSpec.frame(label.handle.ptr!)[2].should be >= VisibleRowsSpec.cell_width(label.handle.ptr!) - 0.5
      # The toggle sits after the label, the row's spacing apart.
      label_frame = VisibleRowsSpec.frame(label.handle.ptr!)
      VisibleRowsSpec.frame(row.children[1].handle.ptr!)[0].should be_close(label_frame[0] + label_frame[2] + 8.0, 0.5)
    end

    it "places a rolled label in a row line again when a patch makes its text wider, so the text fits" do
      build = ->(text : String) do
        screen = VisibleRowsSpec.build(40, 200.0)
        list = screen.as(UI::VStack).children[0].as(UI::ScrollView).content.as(UI::VStack)
        rolling = UI::HStack.new(spacing: 8.0)
        rolling << UI::Label.new(text).with_effect(UI::Effects::DigitRoll.new)
        rolling << UI::Toggle.new("On", true)
        list.children[0] = rolling
        screen
      end
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build.call("Taps: 9"))
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      row = VisibleRowsSpec.row_stack(mounted).children[0]
      VisibleRowsSpec::Bridge.objc_send(row.handle.ptr!, VisibleRowsSpec.sel("layoutSubtreeIfNeeded"))
      label = row.children[0]
      width_before = VisibleRowsSpec.frame(label.handle.ptr!)[2]

      mounted.update(build.call("Taps: 12345"))
      VisibleRowsSpec.drain_main_queue
      # The list measures a patched row line in its layout pass.
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      VisibleRowsSpec::Bridge.objc_send(row.handle.ptr!, VisibleRowsSpec.sel("layoutSubtreeIfNeeded"))

      VisibleRowsSpec.row_stack(mounted).children[0].should be(row)
      row.children[0].should be(label)
      VisibleRowsSpec.label_text(label).should eq("Taps: 12345")
      label_frame = VisibleRowsSpec.frame(label.handle.ptr!)
      label_frame[2].should be > width_before
      label_frame[2].should be >= VisibleRowsSpec.cell_width(label.handle.ptr!) - 0.5
      VisibleRowsSpec.frame(row.children[1].handle.ptr!)[0].should be_close(label_frame[0] + label_frame[2] + 8.0, 0.5)
    end

    it "places a rolled label in a row line again when its text is set outside a patch and gets wider" do
      screen = VisibleRowsSpec.build(40, 200.0)
      list = screen.as(UI::VStack).children[0].as(UI::ScrollView).content.as(UI::VStack)
      rolled = UI::Label.new("Taps: 9").with_effect(UI::Effects::DigitRoll.new)
      rolling = UI::HStack.new(spacing: 8.0)
      rolling << rolled
      rolling << UI::Toggle.new("On", true)
      list.children[0] = rolling
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, screen)
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      row = VisibleRowsSpec.row_stack(mounted).children[0]
      VisibleRowsSpec::Bridge.objc_send(row.handle.ptr!, VisibleRowsSpec.sel("layoutSubtreeIfNeeded"))
      label = row.children[0]
      width_before = VisibleRowsSpec.frame(label.handle.ptr!)[2]

      # Only the label hears of it: the row line learns from the field.
      rolled.text = "Taps: 12345"
      VisibleRowsSpec.drain_main_queue
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      VisibleRowsSpec::Bridge.objc_send(row.handle.ptr!, VisibleRowsSpec.sel("layoutSubtreeIfNeeded"))

      VisibleRowsSpec.label_text(label).should eq("Taps: 12345")
      label_frame = VisibleRowsSpec.frame(label.handle.ptr!)
      label_frame[2].should be > width_before
      label_frame[2].should be >= VisibleRowsSpec.cell_width(label.handle.ptr!) - 0.5
      VisibleRowsSpec.frame(row.children[1].handle.ptr!)[0].should be_close(label_frame[0] + label_frame[2] + 8.0, 0.5)
    end

    it "gives a long rolled label in a narrow row line its share of the row, wrapped, so the toggle after it stays in the row" do
      screen = VisibleRowsSpec.build(40, 200.0)
      list = screen.as(UI::VStack).children[0].as(UI::ScrollView).content.as(UI::VStack)
      rolling = UI::HStack.new(spacing: 8.0)
      rolling << UI::Label.new("Messages waiting for your review: 12").with_effect(UI::Effects::DigitRoll.new)
      rolling << UI::Toggle.new("On", true)
      list.children[0] = rolling
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, screen)
      VisibleRowsSpec.lay_out(mounted, 220.0, 200.0)
      row = VisibleRowsSpec.row_stack(mounted).children[0]
      VisibleRowsSpec::Bridge.objc_send(row.handle.ptr!, VisibleRowsSpec.sel("layoutSubtreeIfNeeded"))

      row.handle.label.should eq(UI::AppKit::Renderer::ROW_LINE_LABEL)
      row_width = VisibleRowsSpec.frame(row.handle.ptr!)[2]
      label_frame = VisibleRowsSpec.frame(row.children[0].handle.ptr!)
      toggle_frame = VisibleRowsSpec.frame(row.children[1].handle.ptr!)
      (label_frame[0] + label_frame[2]).should be <= row_width
      label_frame[2].should be < VisibleRowsSpec.cell_width(row.children[0].handle.ptr!)
      label_frame[3].should be > 20.0
      (toggle_frame[0] + toggle_frame[2]).should be_close(row_width, 0.5)
      toggle_frame[0].should be_close(label_frame[0] + label_frame[2] + 8.0, 0.5)
    end

    it "keeps a plain label and a long rolled label both visible in a narrow row line" do
      screen = VisibleRowsSpec.build(40, 200.0)
      list = screen.as(UI::VStack).children[0].as(UI::ScrollView).content.as(UI::VStack)
      mixed = UI::HStack.new(spacing: 8.0)
      mixed << UI::Label.new("Steps walked today")
      mixed << UI::Label.new("Messages waiting for your review: 12").with_effect(UI::Effects::DigitRoll.new)
      mixed << UI::Toggle.new("On", true)
      list.children[0] = mixed
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, screen)
      VisibleRowsSpec.lay_out(mounted, 220.0, 200.0)
      row = VisibleRowsSpec.row_stack(mounted).children[0]
      VisibleRowsSpec::Bridge.objc_send(row.handle.ptr!, VisibleRowsSpec.sel("layoutSubtreeIfNeeded"))

      row.handle.label.should eq(UI::AppKit::Renderer::ROW_LINE_LABEL)
      row_frame = VisibleRowsSpec.frame(row.handle.ptr!)
      plain_frame = VisibleRowsSpec.frame(row.children[0].handle.ptr!)
      rolled_frame = VisibleRowsSpec.frame(row.children[1].handle.ptr!)
      toggle_frame = VisibleRowsSpec.frame(row.children[2].handle.ptr!)
      plain_frame[2].should be > 30.0
      rolled_frame[2].should be > 30.0
      # A few lines each, not a 1-point column of single letters.
      plain_frame[3].should be < 120.0
      rolled_frame[3].should be < 120.0
      row_frame[3].should be < 120.0
      (toggle_frame[0] + toggle_frame[2]).should be <= row_frame[2] + 0.5
    end

    it "keeps a rolled label's slot and every other frame when a patch makes its text narrower" do
      build = ->(text : String) do
        screen = VisibleRowsSpec.build(40, 200.0)
        list = screen.as(UI::VStack).children[0].as(UI::ScrollView).content.as(UI::VStack)
        rolling = UI::HStack.new(spacing: 8.0)
        rolling << UI::Label.new(text).with_effect(UI::Effects::DigitRoll.new)
        rolling << UI::Toggle.new("On", true)
        list.children[0] = rolling
        screen
      end
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build.call("Taps: 12345"))
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      row = VisibleRowsSpec.row_stack(mounted).children[0]
      VisibleRowsSpec::Bridge.objc_send(row.handle.ptr!, VisibleRowsSpec.sel("layoutSubtreeIfNeeded"))
      label = row.children[0]
      label_before = VisibleRowsSpec.frame(label.handle.ptr!)
      toggle_before = VisibleRowsSpec.frame(row.children[1].handle.ptr!)

      mounted.update(build.call("Taps: 7"))
      VisibleRowsSpec.drain_main_queue
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      VisibleRowsSpec::Bridge.objc_send(row.handle.ptr!, VisibleRowsSpec.sel("layoutSubtreeIfNeeded"))

      row.children[0].should be(label)
      VisibleRowsSpec.label_text(label).should eq("Taps: 7")
      VisibleRowsSpec.frame(label.handle.ptr!).should eq(label_before)
      VisibleRowsSpec.frame(row.children[1].handle.ptr!).should eq(toggle_before)
    end

    it "keeps a row line when a patch gives its label a digit roll, the label now an AppKit text field" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, VisibleRowsSpec.build(40, 200.0))
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      VisibleRowsSpec.row_stack(mounted).children[0].handle.label.should eq(UI::AppKit::Renderer::ROW_LINE_LABEL)

      next_screen = VisibleRowsSpec.build(40, 200.0)
      list = next_screen.as(UI::VStack).children[0].as(UI::ScrollView).content.as(UI::VStack)
      list.children[0].as(UI::HStack).children[0].with_effect(UI::Effects::DigitRoll.new)
      mounted.update(next_screen)
      VisibleRowsSpec.drain_main_queue

      row = VisibleRowsSpec.row_stack(mounted).children[0]
      row.handle.label.should eq(UI::AppKit::Renderer::ROW_LINE_LABEL)
      VisibleRowsSpec.text_field?(row.children[0].handle.ptr!).should be_true
      VisibleRowsSpec.label_text(row.children[0]).should eq("Row 0 tap 0")
      VisibleRowsSpec.class_name(VisibleRowsSpec.row_stack(mounted).children[1].children[0].handle.ptr!).should eq("APSKDrawnLabel")
    end

    it "lays out a list row holding a stepper as a row line, the stepper at its own size" do
      screen = VisibleRowsSpec.build(40, 200.0)
      list = screen.as(UI::VStack).children[0].as(UI::ScrollView).content.as(UI::VStack)
      list.children[0].as(UI::HStack) << UI::Stepper.new(0.0, 99.0, 3.0)
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, screen)
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)

      row = VisibleRowsSpec.row_stack(mounted).children[0]
      row.handle.label.should eq(UI::AppKit::Renderer::ROW_LINE_LABEL)
      VisibleRowsSpec::Bridge.objc_send(row.handle.ptr!, VisibleRowsSpec.sel("layoutSubtreeIfNeeded"))
      stepper = row.children[3]
      VisibleRowsSpec.stepper_text(stepper).should eq("3")
      stepper_frame = VisibleRowsSpec.frame(stepper.handle.ptr!)
      own_width, own_height = VisibleRowsSpec.size_from(stepper.handle.ptr!, "intrinsicContentSize")
      stepper_frame[2].should be_close(own_width, 0.5)
      stepper_frame[3].should be_close(own_height, 0.5)
    end

    it "keeps a list row holding a stepper with a box of its own as a stack" do
      screen = VisibleRowsSpec.build(40, 200.0)
      list = screen.as(UI::VStack).children[0].as(UI::ScrollView).content.as(UI::VStack)
      boxed = UI::Stepper.new(0.0, 99.0, 3.0)
      boxed.padding = UI::EdgeInsets.new(top: 4.0, leading: 4.0, bottom: 4.0, trailing: 4.0)
      list.children[0].as(UI::HStack) << boxed
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, screen)

      VisibleRowsSpec.row_stack(mounted).children[0].handle.label.should eq("NSStackView[h]")
      VisibleRowsSpec.row_stack(mounted).children[1].handle.label.should eq(UI::AppKit::Renderer::ROW_LINE_LABEL)
    end

    it "keeps a stepper row a row line across a patch that changes the value" do
      build = ->(value : Float64) do
        screen = VisibleRowsSpec.build(40, 200.0)
        list = screen.as(UI::VStack).children[0].as(UI::ScrollView).content.as(UI::VStack)
        list.children[0].as(UI::HStack) << UI::Stepper.new(0.0, 99.0, value)
        screen
      end
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build.call(3.0))
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      row = VisibleRowsSpec.row_stack(mounted).children[0]
      stepper = row.children[3]

      mounted.update(build.call(42.0))
      VisibleRowsSpec.drain_main_queue

      VisibleRowsSpec.row_stack(mounted).children[0].should be(row)
      row.handle.label.should eq(UI::AppKit::Renderer::ROW_LINE_LABEL)
      row.children[3].should be(stepper)
      VisibleRowsSpec.stepper_text(stepper).should eq("42")
    end

    it "shows a reused row's rolled label at its new text at once, and rolls it on a patch" do
      mounted, list_of_reused = VisibleRowsSpec.reuse_rows(VisibleRowsSpec.build_value_rows(120))
      list_of_reused.should_not be_empty
      list_of_reused.each do |index|
        row = VisibleRowsSpec.row_stack(mounted).children[index]
        row.handle.label.should eq(UI::AppKit::Renderer::ROW_LINE_LABEL)
        label = row.children[1]
        VisibleRowsSpec.text_field?(label.handle.ptr!).should be_true
        VisibleRowsSpec.label_text(label).should eq("Count #{index}")
        VisibleRowsSpec.moving_characters(label).should eq(0)
      end

      mounted.update(VisibleRowsSpec.build_value_rows(120, tap: 1))
      label = VisibleRowsSpec.row_stack(mounted).children[list_of_reused.first].children[1]
      VisibleRowsSpec.label_text(label).should eq("Count #{list_of_reused.first + 1}")
      VisibleRowsSpec.moving_characters(label).should be > 0
    end

    it "shows a reused stepper row's value at once, and rolls it on a patch" do
      mounted, list_of_reused = VisibleRowsSpec.reuse_rows(VisibleRowsSpec.build_value_rows(120, rolls: false))
      list_of_reused.should_not be_empty
      list_of_reused.each do |index|
        stepper = VisibleRowsSpec.row_stack(mounted).children[index].children[1]
        VisibleRowsSpec.stepper_text(stepper).should eq(index.to_s)
        VisibleRowsSpec.moving_characters(stepper).should eq(0)
      end

      mounted.update(VisibleRowsSpec.build_value_rows(120, tap: 1, rolls: false))
      stepper = VisibleRowsSpec.row_stack(mounted).children[list_of_reused.first].children[1]
      VisibleRowsSpec.stepper_text(stepper).should eq((list_of_reused.first + 1).to_s)
      VisibleRowsSpec.moving_characters(stepper).should be > 0
    end

    it "mounts a row line again as a stack when a patch brings in a child it cannot hold" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, VisibleRowsSpec.build(40, 200.0))
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      VisibleRowsSpec.row_stack(mounted).children[0].handle.label.should eq(UI::AppKit::Renderer::ROW_LINE_LABEL)

      next_screen = VisibleRowsSpec.build(40, 200.0)
      list = next_screen.as(UI::VStack).children[0].as(UI::ScrollView).content.as(UI::VStack)
      titles = UI::VStack.new(spacing: 2.0)
      titles << UI::Label.new("Title")
      titles << UI::Label.new("Subtitle")
      list.children[0].as(UI::HStack).children[0] = titles
      mounted.update(next_screen)
      VisibleRowsSpec.drain_main_queue

      VisibleRowsSpec.row_stack(mounted).children[0].handle.label.should eq("NSStackView[h]")
      VisibleRowsSpec.row_stack(mounted).children[1].handle.label.should eq(UI::AppKit::Renderer::ROW_LINE_LABEL)
    end

    it "measures a spacer row again when a label's new text makes the other label wrap or unwrap" do
      long_name = "A rather long name that takes a good share of the row"
      build = ->(name : String) do
        screen = VisibleRowsSpec.build(40, 200.0)
        list = screen.as(UI::VStack).children[0].as(UI::ScrollView).content.as(UI::VStack)
        spaced = UI::HStack.new(spacing: 8.0)
        name_label = UI::Label.new(name)
        name_label.number_of_lines = 1
        spaced << name_label
        spaced << UI::Spacer.new
        spaced << UI::Label.new("A detail that runs to about two hundred and fifty points")
        list.children[0] = spaced
        screen
      end
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build.call(long_name))
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      row = VisibleRowsSpec.row_stack(mounted).children[0]
      wrapped_height = VisibleRowsSpec.frame(row.handle.ptr!)[3]

      # A short name leaves the detail room for one line: the row gets shorter.
      mounted.update(build.call("Al"))
      VisibleRowsSpec.drain_main_queue
      # The list measures a patched row line in its layout pass.
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      VisibleRowsSpec.row_stack(mounted).children[0].should be(row)
      one_line_height = VisibleRowsSpec.frame(row.handle.ptr!)[3]
      one_line_height.should be < wrapped_height

      # A one-line name that grows makes the detail wrap: the row grows back.
      mounted.update(build.call(long_name))
      VisibleRowsSpec.drain_main_queue
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      VisibleRowsSpec.frame(row.handle.ptr!)[3].should eq(wrapped_height)
    end

    it "gives a long label before a spacer the width the short labels leave" do
      screen = VisibleRowsSpec.build(40, 200.0)
      list = screen.as(UI::VStack).children[0].as(UI::ScrollView).content.as(UI::VStack)
      spaced = UI::HStack.new(spacing: 8.0)
      spaced << UI::Label.new("A subject line that runs to about two hundred points")
      spaced << UI::Spacer.new
      spaced << UI::Label.new("3d")
      list.children[0] = spaced
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, screen)
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      row = VisibleRowsSpec.row_stack(mounted).children[0]
      VisibleRowsSpec::Bridge.objc_send(row.handle.ptr!, VisibleRowsSpec.sel("layoutSubtreeIfNeeded"))

      subject_width = VisibleRowsSpec.frame(row.children[0].handle.ptr!)[2]
      age_width = VisibleRowsSpec.frame(row.children[2].handle.ptr!)[2]
      subject_width.should be > VisibleRowsSpec.frame(row.handle.ptr!)[2] / 2.0
      (subject_width + age_width).should be > VisibleRowsSpec.frame(row.handle.ptr!)[2] * 0.6
    end

    it "keeps a list row with size limits of its own as a stack" do
      screen = VisibleRowsSpec.build(40, 200.0)
      list = screen.as(UI::VStack).children[0].as(UI::ScrollView).content.as(UI::VStack)
      list.children[0].minimum_height = 44.0
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, screen)

      VisibleRowsSpec.row_stack(mounted).children[0].handle.label.should eq("NSStackView[h]")
      VisibleRowsSpec.row_stack(mounted).children[1].handle.label.should eq(UI::AppKit::Renderer::ROW_LINE_LABEL)
    end

    it "measures a row a patch changed while it was scrolled away when it is shown again" do
      long_text = "Row 0 now has a long text that wraps onto a second line in a list four hundred points wide"
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, VisibleRowsSpec.build(120, 200.0))
      VisibleRowsSpec.lay_out(mounted, 400.0, 200.0)
      rows = VisibleRowsSpec.visible_rows(mounted)
      one_line_height = VisibleRowsSpec.frame(VisibleRowsSpec.row_stack(mounted).children[0].handle.ptr!)[3]

      VisibleRowsSpec.scroll_to_row(mounted, 30)
      rows.show_rows_in_view
      VisibleRowsSpec.finish_idle_work(rows)
      next_screen = VisibleRowsSpec.build(120, 200.0)
      list = next_screen.as(UI::VStack).children[0].as(UI::ScrollView).content.as(UI::VStack)
      list.children[0].as(UI::HStack).children[0] = UI::Label.new(long_text)
      mounted.update(next_screen)
      VisibleRowsSpec.drain_main_queue
      VisibleRowsSpec.scroll_to_row(mounted, 0)
      rows.show_rows_in_view
      VisibleRowsSpec.finish_idle_work(rows)

      row = VisibleRowsSpec.row_stack(mounted).children[0]
      VisibleRowsSpec.label_text(row.children[0]).should eq(long_text)
      VisibleRowsSpec.frame(row.handle.ptr!)[3].should be > one_line_height
      VisibleRowsSpec.frame(VisibleRowsSpec.arranged_views(mounted)[0])[3].should eq(VisibleRowsSpec.frame(row.handle.ptr!)[3])
    end
  end
{% end %}
