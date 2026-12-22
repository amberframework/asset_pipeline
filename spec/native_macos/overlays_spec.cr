require "spec"
require "../../src/ui"

# Wave C6a: the accordion, disclosure group, toast, share button, popover
# trigger and state cursor render as their Swift views through the AppKit
# renderer, and a header click reaches the Crystal callbacks.
{% if flag?(:macos) %}
  lib LibOverlaysSpecRuntime
    fun object_getClassName(object : Void*) : UInt8*
  end

  module OverlaysSpec
    def self.accordion : UI::Accordion
      accordion = UI::Accordion.new(group_name: "faq", open_index: 0)
      accordion.add_section("Shipping") { |section| section.content << UI::Label.new("Ships in two days.") }
      accordion.add_section("Returns") { |section| section.content << UI::Label.new("Free returns for 30 days.") }
      accordion.add_section("Warranty") { |section| section.content << UI::Label.new("One year.") }
      accordion
    end

    def self.class_name(native : UI::NativeView) : String
      String.new(LibOverlaysSpecRuntime.object_getClassName(native.handle.ptr!))
    end

    def self.sel(name : String) : Void*
      UI::AppKit::LibObjCBridge.sel_registerName(name)
    end

    # The rendered view's `isHidden`.
    def self.hidden?(native : UI::NativeView) : Bool
      UI::AppKit::LibObjCBridge.objc_send_ret_bool(native.handle.ptr!, sel("isHidden")) != 0
    end

    # The rendered view's `accessibilityLabel`, or nil.
    def self.accessibility_label(native : UI::NativeView) : String?
      label = UI::AppKit::LibObjCBridge.objc_send(native.handle.ptr!, sel("accessibilityLabel"))
      return nil if label.null?
      String.new(UI::AppKit::LibObjCBridge.objc_send(label, sel("UTF8String")).as(UInt8*))
    end
  end

  describe "UI::Accordion on AppKit (C6a)" do
    it "renders one Swift view that owns the open section" do
      native = UI::AppKit::Renderer.new.full_remount(OverlaysSpec.accordion)
      OverlaysSpec.class_name(native).should contain("APSKAppKitAccordionView")
      LibSwiftKitOverlays.apsk_accordion_open_index(native.handle.ptr!).should eq(0)
    end

    it "opens the clicked section, closes the open one and reports each change" do
      accordion = OverlaysSpec.accordion
      reported = [] of Int32?
      accordion.on_open_change = ->(index : Int32?) { reported << index; nil }
      native = UI::AppKit::Renderer.new.full_remount(accordion)
      LibSwiftKitOverlays.apsk_accordion_click_header(native.handle.ptr!, 2)
      LibSwiftKitOverlays.apsk_accordion_open_index(native.handle.ptr!).should eq(2)
      LibSwiftKitOverlays.apsk_accordion_click_header(native.handle.ptr!, 2)
      LibSwiftKitOverlays.apsk_accordion_open_index(native.handle.ptr!).should eq(-1)
      reported.should eq([2, nil])
      accordion.open_index.should be_nil
      accordion.open_index_after_header_click(1).should eq(1)
    end

    it "renders a standalone disclosure group as a one-section accordion reporting on_toggle" do
      group = UI::DisclosureGroup.new("Details", content: [UI::Label.new("More text").as(UI::View)])
      toggles = [] of Bool
      group.on_toggle = ->(is_expanded : Bool) { toggles << is_expanded; nil }
      native = UI::AppKit::Renderer.new.full_remount(group)
      LibSwiftKitOverlays.apsk_accordion_click_header(native.handle.ptr!, 0)
      LibSwiftKitOverlays.apsk_accordion_click_header(native.handle.ptr!, 0)
      toggles.should eq([true, false])
      group.expanded.should be_false
    end
  end

  describe "UI::Snackbar, UI::ShareButton and UI::Popover on AppKit (C6a)" do
    it "renders the toast as the Swift toast view" do
      toast = UI::Snackbar.new("Draft saved", "Undo")
      toast.is_presented = true
      native = UI::AppKit::Renderer.new.full_remount(toast)
      OverlaysSpec.class_name(native).should contain("APSKAppKitToastView")
    end

    it "renders the share button as the Swift share button" do
      native = UI::AppKit::Renderer.new.full_remount(UI::ShareButton.new("https://example.com"))
      OverlaysSpec.class_name(native).should contain("APSKAppKitShareButton")
    end

    it "gives the share button and the toast the view's accessibility label and hidden" do
      share = UI::ShareButton.new("https://example.com/invoices/2041", title: "Invoice 2041")
      share.accessibility_label = "Share invoice 2041"
      share.hidden = true
      shown_share = UI::ShareButton.new("https://example.com")
      shown_share.accessibility_label = "Share the report"
      toast = UI::Snackbar.new("Draft saved", "Undo")
      toast.accessibility_label = "Draft saved, undo available"
      toast.hidden = true
      toast.is_presented = true

      renderer = UI::AppKit::Renderer.new
      rendered_share = renderer.full_remount(share)
      rendered_shown_share = renderer.full_remount(shown_share)
      rendered_toast = renderer.full_remount(toast)

      OverlaysSpec.accessibility_label(rendered_share).should eq("Share invoice 2041")
      OverlaysSpec.hidden?(rendered_share).should be_true
      OverlaysSpec.accessibility_label(rendered_shown_share).should eq("Share the report")
      OverlaysSpec.hidden?(rendered_shown_share).should be_false
      OverlaysSpec.accessibility_label(rendered_toast).should eq("Draft saved, undo available")
      OverlaysSpec.hidden?(rendered_toast).should be_true
    end

    it "renders a popover with a trigger label as the trigger button" do
      popover = UI::Popover.new(UI::Label.new("Filters"))
      popover.trigger_label = "Filters"
      native = UI::AppKit::Renderer.new.full_remount(popover)
      OverlaysSpec.class_name(native).should contain("APSKAppKitPopoverTrigger")
    end

    it "keeps the inline popover card without a trigger label" do
      native = UI::AppKit::Renderer.new.full_remount(UI::Popover.new(UI::Label.new("Card")))
      OverlaysSpec.class_name(native).should_not contain("PopoverTrigger")
    end
  end

  describe "UI::Effects::StateCursor on AppKit (C6a)" do
    it "attaches to a button and follows its disabled state" do
      button = UI::Button.new("Delete") { }
      button.with_effect(UI::Effects::StateCursor.new)
      native = UI::AppKit::Renderer.new.full_remount(button)
      button.disabled = true
      UI::Effect::NativeHost.delivered_state(native).should eq(UI::Effect::ControlState::Disabled)
    end
  end
{% end %}
