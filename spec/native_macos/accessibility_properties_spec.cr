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
      UI::AppKit::Renderer.new.full_remount(view)
    end

    # A string property of the native view, or nil.
    def self.text(native : UI::NativeView, getter_name : String) : String?
      value = Bridge.objc_send(native.handle.ptr!, sel(getter_name))
      return nil if value.null?
      String.new(Bridge.objc_send(value, sel("UTF8String")).as(UInt8*))
    end

    # The accessibility identifiers set on a native view and the views inside it.
    def self.list_of_identifiers(pointer : Void*) : Array(String)
      list_of_identifiers = [] of String
      identifier = Bridge.objc_send(pointer, sel("accessibilityIdentifier"))
      unless identifier.null?
        text = String.new(Bridge.objc_send(identifier, sel("UTF8String")).as(UInt8*))
        list_of_identifiers << text unless text.empty?
      end
      list_of_subviews = Bridge.objc_send(pointer, sel("subviews"))
      unless list_of_subviews.null?
        subview_count = Bridge.objc_send(list_of_subviews, sel("count")).address
        subview_count.times do |index|
          subview = Bridge.objc_send_long(list_of_subviews, sel("objectAtIndex:"), index.to_i64)
          list_of_identifiers.concat(list_of_identifiers(subview))
        end
      end
      list_of_identifiers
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
      named = UI::VStack.new
      named.test_id = "inbox_test"
      named.accessibility_identifier = "inbox_list"
      AccessibilityPropertiesSpec.text(AccessibilityPropertiesSpec.render(named), "accessibilityIdentifier").should eq("inbox_list")

      tested = UI::VStack.new
      tested.test_id = "inbox_test"
      AccessibilityPropertiesSpec.text(AccessibilityPropertiesSpec.render(tested), "accessibilityIdentifier").should eq("inbox_test")
    end

    it "gives a label and a button their accessibility identifier" do
      label = UI::Label.new("Inbox")
      label.accessibility_identifier = "inbox_title"
      AccessibilityPropertiesSpec.list_of_identifiers(AccessibilityPropertiesSpec.render(label).handle.ptr!).should contain("inbox_title")

      button = UI::Button.new("Refresh") { }
      button.test_id = "refresh_test"
      button.accessibility_identifier = "mission-control-refresh"
      list_of_identifiers = AccessibilityPropertiesSpec.list_of_identifiers(AccessibilityPropertiesSpec.render(button).handle.ptr!)
      list_of_identifiers.should contain("mission-control-refresh")
      list_of_identifiers.should_not contain("refresh_test")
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

    it "states the selected trait" do
      plain = UI::VStack.new
      AccessibilityPropertiesSpec.flag?(AccessibilityPropertiesSpec.render(plain), "isAccessibilitySelected").should be_false

      selected = UI::VStack.new
      selected.accessibility_traits = [:selected]
      AccessibilityPropertiesSpec.flag?(AccessibilityPropertiesSpec.render(selected), "isAccessibilitySelected").should be_true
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

    it "keeps every view when rows are rebuilt with fresh action blocks, and runs the newest block" do
      list_of_archived = [] of String
      build_screen = ->(generation : String) do
        screen = UI::VStack.new
        3.times do |index|
          row = UI::HStack.new
          row << UI::Label.new("Message #{index}")
          row.accessibility_actions = [UI::AccessibilityAction.new("Archive") { list_of_archived << "#{generation} #{index}" }]
          row.accessibility_traits = index == 0 ? [:selected] : [] of Symbol
          screen << row
        end
        screen.as(UI::View)
      end
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build_screen.call("first"))
      summary = mounted.update(build_screen.call("second"))
      summary.mounted_view_count.should eq(0)
      summary.root_replaced?.should be_false

      first_row = mounted.native_view.children[0]
      binding = first_row.accessibility_action_binding.should_not be_nil
      UI::CallbackRegistry.call(binding.list_of_tokens[0])
      list_of_archived.should eq(["second 0"])
      AccessibilityPropertiesSpec.count(first_row, "accessibilityCustomActions").should eq(1)
      mounted.teardown!
    end

    it "sets a changed selected trait in place" do
      build_screen = ->(selected_index : Int32) do
        screen = UI::VStack.new
        2.times do |index|
          row = UI::HStack.new
          row << UI::Label.new("Message #{index}")
          row.accessibility_traits = index == selected_index ? [:selected] : [] of Symbol
          screen << row
        end
        screen.as(UI::View)
      end
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build_screen.call(0))
      summary = mounted.update(build_screen.call(1))
      summary.mounted_view_count.should eq(0)
      summary.patched_view_count.should eq(2)
      AccessibilityPropertiesSpec.flag?(mounted.native_view.children[0], "isAccessibilitySelected").should be_false
      AccessibilityPropertiesSpec.flag?(mounted.native_view.children[1], "isAccessibilitySelected").should be_true
      mounted.teardown!
    end

    it "sets a changed selected trait in place on a label held by a surface backing view" do
      build_screen = ->(is_selected : Bool) do
        screen = UI::VStack.new
        label = UI::Label.new("Inbox")
        label.background_fill_color = UI::ColorRole::SurfacePanel
        label.accessibility_traits = is_selected ? [:selected] : [] of Symbol
        screen << label
        screen.as(UI::View)
      end
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build_screen.call(false))
      summary = mounted.update(build_screen.call(true))
      summary.mounted_view_count.should eq(0)
      backing_pointer = mounted.native_view.children[0].handle.ptr!
      label_pointer = UI::Effects::LibSwiftKitSurface.apsk_surface_content_view(backing_pointer)
      label_pointer.should_not eq(backing_pointer)
      AccessibilityPropertiesSpec::Bridge.objc_send_ret_bool(label_pointer, AccessibilityPropertiesSpec.sel("isAccessibilitySelected")).should_not eq(0)
      mounted.teardown!
    end

    it "puts the accessibility of a filling label on the label, and stretches the backing view that holds it" do
      column = UI::VStack.new
      label = UI::Label.new("Search").grow!
      label.background_fill_color = UI::ColorRole::SurfacePanel
      label.accessibility_hint = "Searches the inbox"
      label.accessibility_traits = [:selected]
      column << label
      column << UI::Label.new("Short")
      native = AccessibilityPropertiesSpec.render(column)
      column_pointer = native.handle.ptr!
      AccessibilityPropertiesSpec::Bridge.objc_constrain_width(column_pointer, 400.0)
      AccessibilityPropertiesSpec::Bridge.objc_send(column_pointer, AccessibilityPropertiesSpec.sel("layoutSubtreeIfNeeded"))

      backing_pointer = native.children[0].handle.ptr!
      label_pointer = UI::Effects::LibSwiftKitSurface.apsk_surface_content_view(backing_pointer)
      label_pointer.should_not eq(backing_pointer)
      AccessibilityPropertiesSpec::Bridge.ap_view_alignment_width(backing_pointer).should be_close(400.0, 0.5)
      AccessibilityPropertiesSpec::Bridge.ap_view_alignment_width(native.children[1].handle.ptr!).should be < 200.0

      help = AccessibilityPropertiesSpec::Bridge.objc_send(label_pointer, AccessibilityPropertiesSpec.sel("accessibilityHelp"))
      help.null?.should be_false
      String.new(AccessibilityPropertiesSpec::Bridge.objc_send(help, AccessibilityPropertiesSpec.sel("UTF8String")).as(UInt8*)).should eq("Searches the inbox")
      AccessibilityPropertiesSpec::Bridge.objc_send_ret_bool(label_pointer, AccessibilityPropertiesSpec.sel("isAccessibilitySelected")).should_not eq(0)
      AccessibilityPropertiesSpec.text(native.children[0], "accessibilityHelp").should be_nil
    end

    it "keeps a label held by a surface backing view when its action blocks are rebuilt, and runs the newest block" do
      list_of_archived = [] of String
      build_screen = ->(generation : String) do
        screen = UI::VStack.new
        label = UI::Label.new("Inbox")
        label.background_fill_color = UI::ColorRole::SurfacePanel
        label.accessibility_actions = [UI::AccessibilityAction.new("Archive") { list_of_archived << generation }]
        screen << label
        screen.as(UI::View)
      end
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build_screen.call("first"))
      summary = mounted.update(build_screen.call("second"))
      summary.mounted_view_count.should eq(0)
      binding = mounted.native_view.children[0].accessibility_action_binding.should_not be_nil
      UI::CallbackRegistry.call(binding.list_of_tokens[0])
      list_of_archived.should eq(["second"])
      mounted.teardown!
    end

    it "mounts a view again when its action names change" do
      build_screen = ->(action_name : String) do
        screen = UI::VStack.new
        row = UI::HStack.new
        row << UI::Label.new("Message")
        row.accessibility_actions = [UI::AccessibilityAction.new(action_name) { }]
        screen << row
        screen.as(UI::View)
      end
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build_screen.call("Archive"))
      summary = mounted.update(build_screen.call("Delete"))
      summary.mounted_view_count.should eq(1)
      mounted.teardown!
    end

    it "keeps an async image when its action blocks are rebuilt with a new URL, and runs the newest block" do
      list_of_saved = [] of String
      build_screen = ->(generation : String) do
        screen = UI::VStack.new
        image = UI::AsyncImage.new("file:///tmp/apsk-accessibility-#{generation}.png")
        image.accessibility_actions = [UI::AccessibilityAction.new("Save") { list_of_saved << generation }]
        screen << image
        screen.as(UI::View)
      end
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build_screen.call("first"))
      image_before = mounted.native_view.children[0]
      summary = mounted.update(build_screen.call("second"))
      summary.mounted_view_count.should eq(0)
      summary.patched_view_count.should eq(1)
      mounted.native_view.children[0].should be(image_before)
      binding = image_before.accessibility_action_binding.should_not be_nil
      UI::CallbackRegistry.call(binding.list_of_tokens[0])
      list_of_saved.should eq(["second"])
      AccessibilityPropertiesSpec.count(image_before, "accessibilityCustomActions").should eq(1)
      mounted.teardown!
    end

    it "sets a changed selected trait in place on an async image" do
      build_screen = ->(is_selected : Bool) do
        screen = UI::VStack.new
        image = UI::AsyncImage.new("file:///tmp/apsk-accessibility-selected.png")
        image.accessibility_traits = is_selected ? [:selected] : [] of Symbol
        screen << image
        screen.as(UI::View)
      end
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build_screen.call(false))
      image_before = mounted.native_view.children[0]
      summary = mounted.update(build_screen.call(true))
      summary.mounted_view_count.should eq(0)
      summary.patched_view_count.should eq(1)
      mounted.native_view.children[0].should be(image_before)
      AccessibilityPropertiesSpec.flag?(image_before, "isAccessibilitySelected").should be_true
      mounted.teardown!
    end

    it "mounts an async image again when its action names change" do
      build_screen = ->(action_name : String) do
        screen = UI::VStack.new
        image = UI::AsyncImage.new("file:///tmp/apsk-accessibility-names.png")
        image.accessibility_actions = [UI::AccessibilityAction.new(action_name) { }]
        screen << image
        screen.as(UI::View)
      end
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build_screen.call("Save"))
      summary = mounted.update(build_screen.call("Share"))
      summary.mounted_view_count.should eq(1)
      mounted.teardown!
    end

    it "keeps the actions of a scroll view and its list when the list mounts its first rows" do
      build_screen = ->(generation : String) do
        list = UI::VStack.new
        list.accessibility_actions = [UI::AccessibilityAction.new("Refresh") { }]
        3.times do |index|
          row = UI::HStack.new
          row << UI::Label.new("Message #{index}")
          row.accessibility_actions = [UI::AccessibilityAction.new("Archive") { }]
          list << row
        end
        scroll = UI::ScrollView.new(list)
        scroll.accessibility_actions = [UI::AccessibilityAction.new("Jump to top") { }]
        scroll.as(UI::View)
      end
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build_screen.call("first"))
      scroll_binding = mounted.native_view.accessibility_action_binding.should_not be_nil
      scroll_binding.list_of_tokens.size.should eq(1)
      summary = mounted.update(build_screen.call("second"))
      summary.mounted_view_count.should eq(0)
      summary.root_replaced?.should be_false
      mounted.teardown!
    end

    it "unregisters the action blocks when the view is torn down" do
      registered_before = UI::CallbackRegistry.size
      row = UI::HStack.new
      row << UI::Label.new("Message")
      row.accessibility_actions = [
        UI::AccessibilityAction.new("Archive") { },
        UI::AccessibilityAction.new("Delete") { },
      ]
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, row)
      UI::CallbackRegistry.size.should eq(registered_before + 2)
      mounted.teardown!
      UI::CallbackRegistry.size.should eq(registered_before)
    end
  end
{% end %}
