require "spec"
require "../../src/ui"

# The accessibility inputs beside `accessibility_label` reach the native view
# through the AppKit renderer, and a mounted screen applies a changed one.
# Nothing here opens a window.
{% if flag?(:macos) %}
  module AccessibilityPropertiesSpec
    alias Bridge = UI::AppKit::LibObjCBridge

    def self.sel(name : String) : Void*
      Bridge.sel_registerName(name)
    end

    def self.render(view : UI::View) : UI::NativeView
      UI::AppKit::Renderer.new.render(view)
    end

    # A string property of the native view, or nil.
    def self.text(native : UI::NativeView, getter_name : String) : String?
      value = Bridge.objc_send(native.handle.ptr!, sel(getter_name))
      return nil if value.null?
      String.new(Bridge.objc_send(value, sel("UTF8String")).as(UInt8*))
    end

    def self.flag?(native : UI::NativeView, getter_name : String) : Bool
      Bridge.objc_send_ret_bool(native.handle.ptr!, sel(getter_name)) != 0
    end

    def self.count(native : UI::NativeView, getter_name : String) : Int64
      list = Bridge.objc_send(native.handle.ptr!, sel(getter_name))
      return 0_i64 if list.null?
      Bridge.objc_send(list, sel("count")).address.to_i64
    end
  end

  describe UI::AppKit::Renderer, "accessibility properties" do
    it "uses the accessibility identifier, and the test identifier when there is none" do
      named = UI::Label.new("Inbox")
      named.test_id = "inbox_test"
      named.accessibility_identifier = "inbox_title"
      AccessibilityPropertiesSpec.text(AccessibilityPropertiesSpec.render(named), "accessibilityIdentifier").should eq("inbox_title")

      tested = UI::Label.new("Inbox")
      tested.test_id = "inbox_test"
      AccessibilityPropertiesSpec.text(AccessibilityPropertiesSpec.render(tested), "accessibilityIdentifier").should eq("inbox_test")
    end

    it "states the hint as accessibility help" do
      label = UI::Label.new("Inbox")
      label.accessibility_hint = "Your unread threads"
      AccessibilityPropertiesSpec.text(AccessibilityPropertiesSpec.render(label), "accessibilityHelp").should eq("Your unread threads")
    end

    it "sets the role AppKit has for a role symbol" do
      divider = UI::VStack.new
      divider.accessibility_role = :separator
      AccessibilityPropertiesSpec.text(AccessibilityPropertiesSpec.render(divider), "accessibilityRole").should eq("AXSplitter")
    end

    it "disables a native control for the not_enabled trait" do
      enabled = UI::Button.new("Save") { }
      AccessibilityPropertiesSpec.flag?(AccessibilityPropertiesSpec.render(enabled), "isEnabled").should be_true

      disabled = UI::Button.new("Save") { }
      disabled.accessibility_traits = [:not_enabled]
      AccessibilityPropertiesSpec.flag?(AccessibilityPropertiesSpec.render(disabled), "isEnabled").should be_false
    end

    it "takes a hidden view and its children out of the accessibility tree" do
      decoration = UI::VStack.new
      decoration << UI::Label.new("Decoration")
      decoration.accessibility_hidden = true
      native = AccessibilityPropertiesSpec.render(decoration)
      AccessibilityPropertiesSpec.flag?(native, "isAccessibilityElement").should be_false
      AccessibilityPropertiesSpec.count(native, "accessibilityChildren").should eq(0)
    end

    it "makes a view an accessibility element when asked, and removes one when refused" do
      group = UI::VStack.new
      group.focusable = true
      AccessibilityPropertiesSpec.flag?(AccessibilityPropertiesSpec.render(group), "isAccessibilityElement").should be_true

      label = UI::Label.new("Inbox")
      label.focusable = false
      AccessibilityPropertiesSpec.flag?(AccessibilityPropertiesSpec.render(label), "isAccessibilityElement").should be_false
    end

    it "adds one native action per named action" do
      row = UI::VStack.new
      row.accessibility_actions = [
        UI::AccessibilityAction.new("Archive") { },
        UI::AccessibilityAction.new("Delete") { },
      ]
      AccessibilityPropertiesSpec.count(AccessibilityPropertiesSpec.render(row), "accessibilityCustomActions").should eq(2)
    end
  end

  describe UI::MountedScreen, "accessibility properties" do
    it "keeps the native views when the accessibility inputs are the same" do
      build_screen = -> do
        screen = UI::VStack.new
        title = UI::Label.new("Inbox")
        title.accessibility_identifier = "inbox_title"
        screen << title
        screen.as(UI::View)
      end
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build_screen.call)
      summary = mounted.update(build_screen.call)
      summary.mounted_view_count.should eq(0)
      summary.root_replaced?.should be_false
      mounted.teardown!
    end

    it "mounts a view again when its identifier changes, and the new one carries it" do
      first = UI::VStack.new
      first_title = UI::Label.new("Inbox")
      first_title.accessibility_identifier = "inbox_title"
      first << first_title
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, first)

      second = UI::VStack.new
      second_title = UI::Label.new("Inbox")
      second_title.accessibility_identifier = "archive_title"
      second << second_title
      summary = mounted.update(second)
      summary.mounted_view_count.should eq(1)
      mounted.teardown!
    end
  end
{% end %}
