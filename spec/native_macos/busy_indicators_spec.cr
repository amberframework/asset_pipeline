require "spec"
require "../../src/ui"
require "./support/objc_rect_message"

# The busy indicators on AppKit (BUILD_PLAN C4): each view renders through
# the real renderer, its effect reaches the native view the motion belongs
# to, and the loop is running once attached. The loops' layers, timing,
# Reduce Motion forms and busy hold are covered by the Swift package's
# BusyIndicatorTests.
{% if flag?(:macos) %}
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
  end

  describe "busy indicators on AppKit" do
    it "draws a skeleton as one shimmering placeholder" do
      native = UI::AppKit::Renderer.new.render(UI::Skeleton.new(shape: :block, width: 120.0, height: 80.0))
      BusyIndicatorsSpec.loop_state(native, "sweeping-shimmer").should eq(1)
    end

    it "puts a status dot's ring on the dot, not on the row or the label" do
      native = UI::AppKit::Renderer.new.render(UI::StatusDot.new("Online now"))
      carriers = BusyIndicatorsSpec.carriers(native, "pulse-ring")
      carriers.size.should eq(1)
      carriers.first.should be(native.children.first)
      BusyIndicatorsSpec.loop_state(carriers.first, "pulse-ring").should eq(1)
    end

    it "gives an offline dot no ring" do
      native = UI::AppKit::Renderer.new.render(UI::StatusDot.new("Offline", tone: :offline))
      BusyIndicatorsSpec.carriers(native, "pulse-ring").should be_empty
    end

    it "flows the thinking bar's gradient" do
      native = UI::AppKit::Renderer.new.render(UI::ThinkingBar.new(width: 320.0))
      BusyIndicatorsSpec.loop_state(native, "flowing-gradient").should eq(1)
    end

    it "turns the dot ring loader" do
      native = UI::AppKit::Renderer.new.render(UI::DotRingLoader.new)
      BusyIndicatorsSpec.loop_state(native, "dot-ring").should eq(1)
    end

    it "scrolls the marquee's strip of two copies inside its window" do
      native = UI::AppKit::Renderer.new.render(UI::Marquee.new(["Nimbus", "Hexlab", "Quartz"], width: 240.0))
      carriers = BusyIndicatorsSpec.carriers(native, "marquee-scroll")
      carriers.size.should eq(1)
      carriers.first.should_not be(native)
      carriers.first.children.size.should eq(2)
    end

    it "lets the marquee's strip keep its own width, wider than its window" do
      native = UI::AppKit::Renderer.new.render(UI::Marquee.new(["Nimbus", "Hexlab", "Quartz", "Lumen", "Arcadia"], width: 240.0))
      sel = ->(name : String) { UI::AppKit::LibObjCBridge.sel_registerName(name) }
      scroll_view = native.handle.ptr!
      UI::AppKit::LibObjCBridge.objc_send(scroll_view, sel.call("layoutSubtreeIfNeeded"))
      document = UI::AppKit::LibObjCBridge.objc_send(scroll_view, sel.call("documentView"))
      fail "the marquee has no document view" if document.null?
      strip_width = LibObjCRectMessage.send_rect(document, sel.call("frame")).width
      window_width = LibObjCRectMessage.send_rect(scroll_view, sel.call("bounds")).width
      window_width.should eq(240.0)
      fail "the strip is #{strip_width} pt in a #{window_width} pt window" unless strip_width > window_width * 1.5
    end

    it "staggers the children of a stack it is put on" do
      stack = UI::Skeleton.text_block(line_count: 3).with_effect(UI::Effects::StaggeredEntrance.new)
      native = UI::AppKit::Renderer.new.render(stack)
      BusyIndicatorsSpec.attached?(native, "staggered-entrance").should be_true
      native.children.count { |child| BusyIndicatorsSpec.loop_state(child, "sweeping-shimmer") == 1 }.should eq(3)
    end

    it "keeps a busy-trigger loop still until its control reports busy" do
      native = UI::AppKit::Renderer.new.render(UI::Button.new("Sync").with_effect(UI::Effects::SweepingShimmer.new(trigger: :while_busy)))
      BusyIndicatorsSpec.loop_state(native, "sweeping-shimmer").should eq(0)
      layer = BusyIndicatorsSpec.layer_of(native)
      UI::Effect::LibSwiftKitEffects.apsk_effect_apply_state(layer, 6) # busy
      BusyIndicatorsSpec.loop_state(native, "sweeping-shimmer").should eq(1)
    end

    it "draws the dot ring loader round, so a pulse ring added to it is round too" do
      native = UI::AppKit::Renderer.new.render(UI::DotRingLoader.new(diameter: 28.0))
      layer = BusyIndicatorsSpec.layer_of(native)
      ObjCDoubleMessage.send(layer, UI::AppKit::LibObjCBridge.sel_registerName("cornerRadius")).should eq(14.0)
    end

    it "keeps an effect added to an indicator view on its native view" do
      native = UI::AppKit::Renderer.new.render(UI::DotRingLoader.new.with_effect(UI::Effects::PulseRing.new(color: UI::Color.new(r: 0.2, g: 0.5, b: 1.0))))
      BusyIndicatorsSpec.attached?(native, "dot-ring").should be_true
      BusyIndicatorsSpec.loop_state(native, "pulse-ring").should eq(1)
    end
  end
{% end %}
