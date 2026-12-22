require "spec"
require "../../src/ui"
require "./support/objc_rect_message"

# `fill_horizontal`, `fill_equally` and `fill_vertical` on the AppKit
# renderer: a filling child of a column is as wide as the column inside its
# padding, a row with a filling child stretches that child, and a mounted
# screen gives a child it puts into a stack the same treatment. Nothing here
# opens a window.
{% if flag?(:macos) %}
  module LayoutFillSpec
    alias Bridge = UI::AppKit::LibObjCBridge

    FILL_DISTRIBUTION          =  0_i64
    FILL_EQUALLY_DISTRIBUTION  =  1_i64
    GRAVITY_AREAS_DISTRIBUTION = -1_i64

    def self.sel(name : String) : Void*
      Bridge.sel_registerName(name)
    end

    # Gives *native* a width and lays its subtree out.
    def self.lay_out(native : UI::NativeView, width : Float64) : Nil
      pointer = native.handle.ptr!
      Bridge.objc_constrain_width(pointer, width)
      Bridge.objc_send(pointer, sel("layoutSubtreeIfNeeded"))
    end

    # The width the stack gave *native*: its alignment rectangle. A label's
    # frame is wider than that by the text field's alignment insets.
    def self.width(native : UI::NativeView) : Float64
      Bridge.ap_view_alignment_width(native.handle.ptr!)
    end

    def self.frame(native : UI::NativeView) : LibObjCRectMessage::Rect
      LibObjCRectMessage.send_rect(native.handle.ptr!, sel("frame"))
    end

    # The left and right alignment insets of *native* (NSEdgeInsets is four
    # doubles, returned the way an NSRect is: top, left, bottom, right).
    def self.horizontal_insets(native : UI::NativeView) : {Float64, Float64}
      insets = LibObjCRectMessage.send_rect(native.handle.ptr!, sel("alignmentRectInsets"))
      {insets.y, insets.height}
    end

    # The left and right edges of *native*'s alignment rectangle.
    def self.alignment_edges(native : UI::NativeView) : {Float64, Float64}
      frame = frame(native)
      left, right = horizontal_insets(native)
      {frame.x + left, frame.x + frame.width - right}
    end

    def self.distribution(native : UI::NativeView) : Int64
      Bridge.objc_send(native.handle.ptr!, sel("distribution")).address.to_i64!
    end
  end

  describe UI::AppKit::Renderer, "layout fill" do
    it "makes a filling child of a column as wide as the column" do
      column = UI::VStack.new
      column << UI::Label.new("Footer").grow!
      column << UI::Label.new("Short")
      native = UI::AppKit::Renderer.new.full_remount(column)
      LayoutFillSpec.lay_out(native, 400.0)
      LayoutFillSpec.width(native.children[0]).should be_close(400.0, 0.5)
      LayoutFillSpec.width(native.children[1]).should be < 200.0
    end

    it "keeps a filling child inside the column's padding" do
      column = UI::VStack.new
      column.padding = UI::EdgeInsets.new(top: 0.0, trailing: 20.0, bottom: 0.0, leading: 20.0)
      column << UI::Label.new("Footer").grow!
      native = UI::AppKit::Renderer.new.full_remount(column)
      LayoutFillSpec.lay_out(native, 400.0)
      LayoutFillSpec.width(native.children[0]).should be_close(360.0, 0.5)
    end

    it "lets an exact width win over fill in a column" do
      column = UI::VStack.new
      badge = UI::Label.new("New").grow!
      badge.minimum_width = 80.0
      badge.maximum_width = 80.0
      column << badge
      native = UI::AppKit::Renderer.new.full_remount(column)
      LayoutFillSpec.lay_out(native, 400.0)
      LayoutFillSpec.width(native.children[0]).should be_close(80.0, 0.5)
    end

    it "stretches the filling child of a row and leaves its sibling at its own width" do
      row = UI::HStack.new(spacing: 0.0)
      row << UI::Label.new("Search").grow!
      row << UI::Label.new("Go")
      native = UI::AppKit::Renderer.new.full_remount(row)
      LayoutFillSpec.distribution(native).should eq(LayoutFillSpec::FILL_DISTRIBUTION)
      LayoutFillSpec.lay_out(native, 400.0)
      sibling_width = LayoutFillSpec.width(native.children[1])
      sibling_width.should be < 100.0
      LayoutFillSpec.width(native.children[0]).should be_close(400.0 - sibling_width, 0.5)

      # The frame reaches past the alignment rectangle only by the label's
      # own small insets, which its cell draws inside.
      left, right = LayoutFillSpec.horizontal_insets(native.children[0])
      (left + right).should be <= 6.0
      (LayoutFillSpec.frame(native.children[0]).width).should be <= 400.0 - sibling_width + left + right + 0.5
      # The sibling starts where the filling child ends.
      _, filling_right_edge = LayoutFillSpec.alignment_edges(native.children[0])
      sibling_left_edge, _ = LayoutFillSpec.alignment_edges(native.children[1])
      sibling_left_edge.should be >= filling_right_edge - 0.5
      # The row keeps the width it was given.
      LayoutFillSpec.frame(native).width.should be_close(400.0, 0.5)
    end

    it "stretches a filling label that a surface style puts in a backing view" do
      row = UI::HStack.new(spacing: 0.0)
      search = UI::Label.new("Search").grow!
      search.background_fill_color = UI::ColorRole::SurfacePanel
      row << search
      row << UI::Label.new("Go")
      native = UI::AppKit::Renderer.new.full_remount(row)
      LayoutFillSpec.distribution(native).should eq(LayoutFillSpec::FILL_DISTRIBUTION)
      LayoutFillSpec.lay_out(native, 400.0)
      sibling_width = LayoutFillSpec.width(native.children[1])
      sibling_width.should be < 100.0
      LayoutFillSpec.width(native.children[0]).should be_close(400.0 - sibling_width, 0.5)
    end

    it "stretches the filling child when it comes last, after a label" do
      row = UI::HStack.new(spacing: 0.0)
      row << UI::Label.new("Go")
      row << UI::Label.new("Search").grow!
      native = UI::AppKit::Renderer.new.full_remount(row)
      LayoutFillSpec.lay_out(native, 400.0)
      sibling_width = LayoutFillSpec.width(native.children[0])
      sibling_width.should be < 100.0
      LayoutFillSpec.width(native.children[1]).should be_close(400.0 - sibling_width, 0.5)
    end

    it "keeps a filling child whose text is wider than its row, and leaves the sibling and the row alone" do
      build_row = ->(text : String) do
        row = UI::HStack.new(spacing: 0.0)
        row << UI::Label.new(text).grow!
        row << UI::Label.new("Go")
        row
      end
      short_row = UI::AppKit::Renderer.new.full_remount(build_row.call("Search"))
      LayoutFillSpec.lay_out(short_row, 400.0)
      sibling_width = LayoutFillSpec.width(short_row.children[1])

      long_row = UI::AppKit::Renderer.new.full_remount(build_row.call("A subject line far wider than the row it sits in " * 6))
      LayoutFillSpec.lay_out(long_row, 400.0)
      LayoutFillSpec.width(long_row.children[1]).should be_close(sibling_width, 0.5)
      LayoutFillSpec.frame(long_row).width.should be_close(400.0, 0.5)
      LayoutFillSpec.width(long_row.children[0]).should be_close(400.0 - sibling_width, 0.5)
    end

    it "holds a column's width when a filling child's text is wider than the column" do
      column = UI::VStack.new
      column << UI::Label.new("A footer line far wider than the column it sits in " * 6).grow!
      native = UI::AppKit::Renderer.new.full_remount(column)
      LayoutFillSpec.lay_out(native, 400.0)
      LayoutFillSpec.frame(native).width.should be_close(400.0, 0.5)
      LayoutFillSpec.width(native.children[0]).should be_close(400.0, 0.5)
    end

    it "leaves a row with no filling child on its own distribution" do
      row = UI::HStack.new
      row << UI::Label.new("One")
      row << UI::Label.new("Two")
      LayoutFillSpec.distribution(UI::AppKit::Renderer.new.full_remount(row)).should eq(LayoutFillSpec::GRAVITY_AREAS_DISTRIBUTION)
    end

    it "gives the children of a fill_equally row the same width" do
      row = UI::HStack.new(spacing: 0.0)
      row.fill_equally = true
      row << UI::Label.new("One")
      row << UI::Label.new("A much longer title")
      native = UI::AppKit::Renderer.new.full_remount(row)
      LayoutFillSpec.distribution(native).should eq(LayoutFillSpec::FILL_EQUALLY_DISTRIBUTION)
      LayoutFillSpec.lay_out(native, 400.0)
      LayoutFillSpec.width(native.children[0]).should be_close(200.0, 0.5)
      LayoutFillSpec.width(native.children[1]).should be_close(200.0, 0.5)
    end
  end

  describe UI::MountedScreen, "layout fill" do
    it "gives a filling child it adds to a column the column's width" do
      first = UI::VStack.new
      first << UI::Label.new("Title")
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, first)

      second = UI::VStack.new
      second << UI::Label.new("Title")
      second << UI::Label.new("Footer").grow!
      mounted.update(second).root_replaced?.should be_false
      native = mounted.native_view
      LayoutFillSpec.lay_out(native, 400.0)
      LayoutFillSpec.width(native.children[1]).should be_close(400.0, 0.5)
      mounted.teardown!
    end

    it "moves a row to the Fill distribution when a filling child arrives, and back when it leaves" do
      plain = -> do
        row = UI::HStack.new
        row << UI::Label.new("One")
        row.as(UI::View)
      end
      with_filling_child = UI::HStack.new
      with_filling_child << UI::Label.new("One")
      with_filling_child << UI::Label.new("Search").grow!

      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, plain.call)
      LayoutFillSpec.distribution(mounted.native_view).should eq(LayoutFillSpec::GRAVITY_AREAS_DISTRIBUTION)
      mounted.update(with_filling_child).root_replaced?.should be_false
      LayoutFillSpec.distribution(mounted.native_view).should eq(LayoutFillSpec::FILL_DISTRIBUTION)
      mounted.update(plain.call).root_replaced?.should be_false
      LayoutFillSpec.distribution(mounted.native_view).should eq(LayoutFillSpec::GRAVITY_AREAS_DISTRIBUTION)
      mounted.teardown!
    end
  end
{% end %}
