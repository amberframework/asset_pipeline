require "spec"
require "../../src/ui"
require "./support/objc_rect_message"

# The busy indicators on AppKit (BUILD_PLAN C4): each view renders through
# the real renderer, its effect reaches the native view the motion belongs
# to, and the loop is running once attached. The loops' layers, timing,
# Reduce Motion forms and busy hold are covered by the Swift package's
# BusyIndicatorTests.
{% if flag?(:macos) %}
  # Reads a layer's drawn contents (a CGImage, 8-bit RGBA).
  @[Link(framework: "CoreGraphics")]
  lib LibBusyIndicatorsImage
    fun CGImageGetWidth(image : Void*) : LibC::SizeT
    fun CGImageGetHeight(image : Void*) : LibC::SizeT
    fun CGImageGetBytesPerRow(image : Void*) : LibC::SizeT
    fun CGImageGetDataProvider(image : Void*) : Void*
    fun CGDataProviderCopyData(provider : Void*) : Void*
    fun CFDataGetBytePtr(data : Void*) : UInt8*
    fun CFRelease(object : Void*) : Void
  end

  module BusyIndicatorsSpec
    alias Bridge = UI::AppKit::LibObjCBridge
    alias Indicators = UI::Effects::LibSwiftKitBusyIndicators

    def self.layer_of(native : UI::NativeView) : Void*
      Bridge.objc_send(native.handle.ptr!, Bridge.sel_registerName("layer"))
    end

    # The loop state of *effect_name* on *native*: 1 running, 0 still, -1 absent.
    def self.loop_state(native : UI::NativeView, effect_name : String) : Int32
      layer = layer_of(native)
      return -1 if layer.null?
      Indicators.apsk_effect_busy_loop_state(layer, effect_name)
    end

    # Every native view in the tree under *native* (itself first) that
    # carries *effect_name*.
    def self.carriers(native : UI::NativeView, effect_name : String) : Array(UI::NativeView)
      found = [] of UI::NativeView
      found << native if loop_state(native, effect_name) >= 0 || attached?(native, effect_name)
      native.children.each { |child| found.concat(carriers(child, effect_name)) }
      found
    end

    def self.attached?(native : UI::NativeView, effect_name : String) : Bool
      layer = layer_of(native)
      !layer.null? && UI::Effect::LibSwiftKitEffects.apsk_effect_is_attached(layer, effect_name) == 1
    end

    def self.send(receiver : Void*, selector_name : String) : Void*
      Bridge.objc_send(receiver, Bridge.sel_registerName(selector_name))
    end

    def self.rect(receiver : Void*, selector_name : String) : LibObjCRectMessage::Rect
      LibObjCRectMessage.send_rect(receiver, Bridge.sel_registerName(selector_name))
    end

    # The first and last pixel columns of *image* that hold any ink, and its
    # width in pixels.
    def self.ink_columns(image : Void*) : {Int32, Int32, Int32}
      width = LibBusyIndicatorsImage.CGImageGetWidth(image).to_i
      height = LibBusyIndicatorsImage.CGImageGetHeight(image).to_i
      bytes_per_row = LibBusyIndicatorsImage.CGImageGetBytesPerRow(image).to_i
      data = LibBusyIndicatorsImage.CGDataProviderCopyData(LibBusyIndicatorsImage.CGImageGetDataProvider(image))
      bytes = LibBusyIndicatorsImage.CFDataGetBytePtr(data)
      inked = (0...width).select { |column| (0...height).any? { |row| bytes[row * bytes_per_row + column * 4 + 3] > 0 } }
      LibBusyIndicatorsImage.CFRelease(data)
      {inked.first? || -1, inked.last? || -1, width}
    end

    # The Objective-C class name of *receiver*.
    def self.class_name(receiver : Void*) : String
      String.new(send(send(receiver, "className"), "UTF8String").as(UInt8*))
    end

    # A BOOL property of *receiver*: arm64 returns it in the low byte.
    def self.yes?(receiver : Void*, selector_name : String) : Bool
      send(receiver, selector_name).address & 0xff == 1
    end
  end

  describe "busy indicators on AppKit" do
    # The motion assertions need full motion even on a reduced-motion host.
    before_all { UI::Effects::LibSwiftKitBusyIndicators.apsk_effect_override_reduce_motion(0) }
    after_all { UI::Effects::LibSwiftKitBusyIndicators.apsk_effect_override_reduce_motion(-1) }

    it "draws a skeleton as one shimmering placeholder" do
      native = UI::AppKit::Renderer.new.full_remount(UI::Skeleton.new(shape: :block, width: 120.0, height: 80.0))
      BusyIndicatorsSpec.loop_state(native, "sweeping-shimmer").should eq(1)
    end

    it "puts a status dot's ring on the dot, not on the row or the label" do
      native = UI::AppKit::Renderer.new.full_remount(UI::StatusDot.new("Online now"))
      carriers = BusyIndicatorsSpec.carriers(native, "pulse-ring")
      carriers.size.should eq(1)
      carriers.first.should be(native.children.first)
      BusyIndicatorsSpec.loop_state(carriers.first, "pulse-ring").should eq(1)
    end

    it "gives an offline dot no ring" do
      native = UI::AppKit::Renderer.new.full_remount(UI::StatusDot.new("Offline", tone: :offline))
      BusyIndicatorsSpec.carriers(native, "pulse-ring").should be_empty
    end

    it "flows the thinking bar's gradient" do
      native = UI::AppKit::Renderer.new.full_remount(UI::ThinkingBar.new(width: 320.0))
      BusyIndicatorsSpec.loop_state(native, "flowing-gradient").should eq(1)
    end

    it "turns the dot ring loader" do
      native = UI::AppKit::Renderer.new.full_remount(UI::DotRingLoader.new)
      BusyIndicatorsSpec.loop_state(native, "dot-ring").should eq(1)
    end

    it "scrolls the marquee's strip of copies inside its window" do
      native = UI::AppKit::Renderer.new.full_remount(UI::Marquee.new(["Nimbus", "Hexlab", "Quartz"], width: 240.0))
      carriers = BusyIndicatorsSpec.carriers(native, "marquee-scroll")
      carriers.size.should eq(1)
      carriers.first.should_not be(native)
      carriers.first.children.size.should be >= 2
    end

    it "holds the marquee strip at its own width in a plain window that clips it" do
      native = UI::AppKit::Renderer.new.full_remount(UI::Marquee.new(["Nimbus", "Hexlab", "Quartz", "Lumen", "Arcadia"], width: 240.0))
      window = native.handle.ptr!
      BusyIndicatorsSpec.send(window, "layoutSubtreeIfNeeded")
      # A plain view takes no swipe; an NSScrollView would scroll the strip.
      BusyIndicatorsSpec.class_name(window).should eq("NSView")
      BusyIndicatorsSpec.yes?(window, "clipsToBounds").should be_true
      native.children.size.should eq(1)
      strip = native.children.first
      BusyIndicatorsSpec.attached?(strip, "marquee-scroll").should be_true

      window_bounds = BusyIndicatorsSpec.rect(window, "bounds")
      strip_frame = BusyIndicatorsSpec.rect(strip.handle.ptr!, "frame")
      window_bounds.width.should eq(240.0)
      window_bounds.height.should eq(28.0)
      strip_frame.x.should eq(0.0)
      (strip_frame.y + strip_frame.height / 2).should be_close(window_bounds.height / 2, 0.5)
      fail "the strip is #{strip_frame.width} pt in a 240 pt window" unless strip_frame.width > window_bounds.width * 1.5
    end

    it "draws each marquee copy as one line of text, end to end, so sliding by one period shows no seam" do
      native = UI::AppKit::Renderer.new.full_remount(UI::Marquee.new(["Nimbus", "Hexlab", "Quartz"], width: 240.0))
      BusyIndicatorsSpec.send(native.handle.ptr!, "layoutSubtreeIfNeeded")
      strip = native.children.first
      strip.children.size.should be >= 2
      strip.children.each { |copy| BusyIndicatorsSpec.class_name(copy.handle.ptr!).should end_with("APSKMarqueeCopyView") }
      first_frame = BusyIndicatorsSpec.rect(strip.children[0].handle.ptr!, "frame")
      second_frame = BusyIndicatorsSpec.rect(strip.children[1].handle.ptr!, "frame")
      strip_width = BusyIndicatorsSpec.rect(strip.handle.ptr!, "frame").width
      # Frames land on whole points here (no window, so 1x), which can
      # round two equal half-point widths apart by a point.
      second_frame.width.should be_close(first_frame.width, 1.0)
      # A stack spaces labels by their alignment rects, which sit inside
      # their frames; one period is the second copy's offset from the first.
      (second_frame.x - first_frame.x).should be_close(strip_width / strip.children.size, 1.0)
    end

    it "holds enough copies that a window wider than one period shows text across the whole loop" do
      # The effects scene's strip: six items, a period of about 470 pt, in a
      # 560 pt window. With two copies the window ran past the strip's end
      # late in each loop.
      items = ["Nimbus", "Hexlab", "Quartz", "Lumen", "Arcadia", "Northwind"]
      native = UI::AppKit::Renderer.new.full_remount(UI::Marquee.new(items, width: 560.0))
      BusyIndicatorsSpec.send(native.handle.ptr!, "layoutSubtreeIfNeeded")
      strip = native.children.first
      copies = strip.children
      strip_width = BusyIndicatorsSpec.rect(strip.handle.ptr!, "frame").width
      period = BusyIndicatorsSpec.rect(copies[1].handle.ptr!, "frame").x - BusyIndicatorsSpec.rect(copies[0].handle.ptr!, "frame").x
      fail "the period is #{period} pt; this spec needs one under the 560 pt window" unless period < 560.0
      copies.size.should eq((560.0 / period).ceil.to_i + 1)
      period.should be_close(strip_width / copies.size, 1.0)
      # Slid on by a whole period, the window still ends inside the strip.
      fail "a #{strip_width} pt strip slid by #{period} pt leaves the 560 pt window past its end" unless strip_width - period >= 560.0

      # The slide is one period, at 100 pt per marquee-pace.
      layer = BusyIndicatorsSpec.layer_of(strip)
      key = UI::AppKit::LibObjCBridge.nsstring_from_cstr("apsk.marquee-scroll".to_unsafe)
      slide = UI::AppKit::LibObjCBridge.objc_send_id(layer, UI::AppKit::LibObjCBridge.sel_registerName("animationForKey:"), key)
      fail "the strip has no marquee scroll" if slide.null?
      to_value = ObjCDoubleMessage.send(BusyIndicatorsSpec.send(slide, "toValue"), UI::AppKit::LibObjCBridge.sel_registerName("doubleValue"))
      to_value.should be_close(-period, 1.0)
      duration = ObjCDoubleMessage.send(slide, UI::AppKit::LibObjCBridge.sel_registerName("duration"))
      duration.should be_close(-to_value / 100.0 * 2.5, 1e-6)

      # Only the first copy reaches assistive technology.
      copies.map_with_index { |copy, index| BusyIndicatorsSpec.yes?(copy.handle.ptr!, "isAccessibilityElement") == (index == 0) }.all?.should be_true
    end

    it "spaces the items inside a copy label as far apart as separate labels 32 pt apart" do
      items = ["Nimbus", "Hexlab", "Quartz"]
      native = UI::AppKit::Renderer.new.full_remount(UI::Marquee.new(items, width: 240.0))
      BusyIndicatorsSpec.send(native.handle.ptr!, "layoutSubtreeIfNeeded")
      copies = native.children.first.children
      # The second copy starts one copy and one 32 pt gap after the first.
      copy_width = BusyIndicatorsSpec.rect(copies[1].handle.ptr!, "frame").x - BusyIndicatorsSpec.rect(copies[0].handle.ptr!, "frame").x - 32.0

      separate = UI::HStack.new(spacing: 32.0, alignment: UI::Alignment::Center)
      items.each { |item| separate << UI::Label.new(item).as(UI::View) }
      separate_native = UI::AppKit::Renderer.new.full_remount(separate)
      # Laid out at its own width, as the marquee window lays out its strip.
      holder = BusyIndicatorsSpec.send(BusyIndicatorsSpec.send(UI::AppKit::LibObjCBridge.objc_getClass("NSView".to_unsafe), "alloc"), "init")
      UI::AppKit::LibObjCBridge.objc_embed_marquee_strip(holder, separate_native.handle.ptr!)
      BusyIndicatorsSpec.send(holder, "layoutSubtreeIfNeeded")
      separate_width = BusyIndicatorsSpec.rect(separate_native.handle.ptr!, "frame").width

      # Each separate label rounds its width up to a whole point; the copy
      # label rounds once, so they agree within a point per item.
      copy_width.should be_close(separate_width, items.size.to_f)
    end

    it "draws every marquee copy over its whole bounds, also a copy wholly outside the window" do
      # The lane's strip: 120 pt, three items. The second copy starts past the
      # window's trailing edge, where only the slide brings it in.
      native = UI::AppKit::Renderer.new.full_remount(UI::Marquee.new(["Nimbus", "Hexlab", "Quartz"], width: 120.0))
      BusyIndicatorsSpec.send(native.handle.ptr!, "layoutSubtreeIfNeeded")
      copies = native.children.first.children
      BusyIndicatorsSpec.rect(copies[1].handle.ptr!, "frame").x.should be > 120.0
      copies.each do |copy|
        layer = BusyIndicatorsSpec.send(copy.handle.ptr!, "layer")
        image = BusyIndicatorsSpec.send(layer, "contents")
        fail "marquee copy #{copies.index(copy)} of #{copies.size} has no drawn contents" if image.null?
        scale = ObjCDoubleMessage.send(layer, UI::AppKit::LibObjCBridge.sel_registerName("contentsScale"))
        bounds_width = BusyIndicatorsSpec.rect(copy.handle.ptr!, "bounds").width
        first_ink, last_ink, width_px = BusyIndicatorsSpec.ink_columns(image)
        width_px.should eq((bounds_width * scale).ceil.to_i)
        # Text from the first item's start to the last item's end, within the
        # glyphs' side bearings and the rounding up to whole points.
        (first_ink / scale).should be < 3.0
        (last_ink / scale).should be > bounds_width - 4.0
      end
    end

    it "clips a view that asks for it, and only that view" do
      clipped = UI::ZStack.new
      clipped.clip_to_bounds = true
      BusyIndicatorsSpec.yes?(UI::AppKit::Renderer.new.full_remount(clipped).handle.ptr!, "clipsToBounds").should be_true
      BusyIndicatorsSpec.yes?(UI::AppKit::Renderer.new.full_remount(UI::ZStack.new).handle.ptr!, "clipsToBounds").should be_false
    end

    it "staggers the children of a stack it is put on" do
      stack = UI::Skeleton.text_block(line_count: 3).with_effect(UI::Effects::StaggeredEntrance.new)
      native = UI::AppKit::Renderer.new.full_remount(stack)
      BusyIndicatorsSpec.attached?(native, "staggered-entrance").should be_true
      native.children.count { |child| BusyIndicatorsSpec.loop_state(child, "sweeping-shimmer") == 1 }.should eq(3)
    end

    it "keeps a busy-trigger loop still until its control reports busy" do
      native = UI::AppKit::Renderer.new.full_remount(UI::Button.new("Sync").with_effect(UI::Effects::SweepingShimmer.new(trigger: :while_busy)))
      BusyIndicatorsSpec.loop_state(native, "sweeping-shimmer").should eq(0)
      layer = BusyIndicatorsSpec.layer_of(native)
      UI::Effect::LibSwiftKitEffects.apsk_effect_apply_state(layer, 6) # busy
      BusyIndicatorsSpec.loop_state(native, "sweeping-shimmer").should eq(1)
    end

    it "draws the dot ring loader round, so a pulse ring added to it is round too" do
      native = UI::AppKit::Renderer.new.full_remount(UI::DotRingLoader.new(diameter: 28.0))
      layer = BusyIndicatorsSpec.layer_of(native)
      ObjCDoubleMessage.send(layer, UI::AppKit::LibObjCBridge.sel_registerName("cornerRadius")).should eq(14.0)
    end

    it "keeps an effect added to an indicator view on its native view" do
      native = UI::AppKit::Renderer.new.full_remount(UI::DotRingLoader.new.with_effect(UI::Effects::PulseRing.new(color: UI::Color.new(r: 0.2, g: 0.5, b: 1.0))))
      BusyIndicatorsSpec.attached?(native, "dot-ring").should be_true
      BusyIndicatorsSpec.loop_state(native, "pulse-ring").should eq(1)
    end
  end
{% end %}
