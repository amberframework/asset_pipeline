require "spec"
require "../../src/ui"

# `UI::MountedScreen` (phase 2 of the view-layer plan): a state change
# patches the mounted native views instead of rebuilding them. These specs
# render through the real AppKit renderer and SwiftKit facades, in-process,
# and check which native views a patch kept, changed, mounted or removed.
{% if flag?(:macos) %}
  module MountedScreenSpec
    alias Bridge = UI::AppKit::LibObjCBridge

    def self.sel(name : String) : Void*
      Bridge.sel_registerName(name)
    end

    # The stack's arranged subviews, in order.
    def self.arranged_subviews(container : UI::NativeView) : Array(Void*)
      list = Bridge.objc_send(container.handle.ptr!, sel("arrangedSubviews"))
      count = Bridge.objc_send(list, sel("count")).address
      Array(Void*).new(count) { |index| Bridge.objc_send_long(list, sel("objectAtIndex:"), index.to_i64) }
    end

    def self.child_pointers(container : UI::NativeView) : Array(Void*)
      container.children.map(&.handle.ptr!)
    end

    # The callback token a native control fires.
    def self.token_of(native : UI::NativeView) : UInt64
      binding = native.control_binding
      raise "no control binding" unless binding
      binding.token
    end

    class Screen
      property title = "Inbox"
      property list_of_rows = ["one", "two", "three"]
      property list_of_taps = [] of String
      property? keyed = false
      property saved_title_is_disabled = false

      def build : UI::View
        root = UI::VStack.new(spacing: 6.0)
        root << UI::Label.new(@title)
        save = UI::Button.new("Save #{@title}") { @list_of_taps << "save #{@title}" }
        save.disabled = @saved_title_is_disabled
        root << save
        list = UI::VStack.new(spacing: 4.0)
        @list_of_rows.each do |row|
          label = UI::Label.new("Row #{row}")
          label.id = row if keyed?
          list << label
        end
        root << list
        root
      end
    end
  end

  describe UI::MountedScreen do
    it "patches a label's text and a button's title in place, keeping their hosting views" do
      screen = MountedScreenSpec::Screen.new
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, screen.build)
      label_before = mounted.native_view.children[0]
      button_before = mounted.native_view.children[1]
      label_pointer = label_before.handle.ptr!

      screen.title = "Archive"
      summary = mounted.update(screen.build)

      summary.root_replaced?.should be_false
      summary.mounted_view_count.should eq(0)
      summary.patched_view_count.should eq(2)
      mounted.native_view.children[0].should be(label_before)
      mounted.native_view.children[1].should be(button_before)
      mounted.native_view.children[0].handle.ptr!.should eq(label_pointer)
      root_view = mounted.view.as(UI::VStack)
      root_view.children[0].swiftkit_state_handle.should eq(label_before.handle.state_handle)
    end

    it "points the button's tap at the newest block" do
      screen = MountedScreenSpec::Screen.new
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, screen.build)
      button = mounted.native_view.children[1]
      token = MountedScreenSpec.token_of(button)

      screen.title = "Archive"
      mounted.update(screen.build)
      UI::CallbackRegistry.invoke_swiftkit(token, 0.0)

      MountedScreenSpec.token_of(mounted.native_view.children[1]).should eq(token)
      screen.list_of_taps.should eq(["save Archive"])
    end

    it "changes nothing native when the rebuilt tree is the same" do
      screen = MountedScreenSpec::Screen.new
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, screen.build)
      list_before = mounted.native_view.children[2]
      rows_before = MountedScreenSpec.child_pointers(list_before)

      summary = mounted.update(screen.build)

      summary.patched_view_count.should eq(0)
      summary.mounted_view_count.should eq(0)
      summary.removed_view_count.should eq(0)
      MountedScreenSpec.child_pointers(mounted.native_view.children[2]).should eq(rows_before)
    end

    it "patches the disabled state through the reactive setter" do
      screen = MountedScreenSpec::Screen.new
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, screen.build)
      button_before = mounted.native_view.children[1]

      screen.saved_title_is_disabled = true
      summary = mounted.update(screen.build)

      summary.patched_view_count.should eq(1)
      mounted.native_view.children[1].should be(button_before)
      mounted.view.as(UI::VStack).children[1].as(UI::Button).disabled.should be_true
    end

    it "inserts, removes and moves keyed rows, keeping the native view of each row that stays" do
      screen = MountedScreenSpec::Screen.new
      screen.keyed = true
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, screen.build)
      list = mounted.native_view.children[2]
      one, two, three = list.children[0], list.children[1], list.children[2]

      screen.list_of_rows = ["three", "one", "four"]
      summary = mounted.update(screen.build)

      list_after = mounted.native_view.children[2]
      list_after.should be(list)
      list_after.children.size.should eq(3)
      list_after.children[0].should be(three)
      list_after.children[1].should be(one)
      list_after.children[2].should_not be(two)
      two.torn_down?.should be_true
      summary.mounted_view_count.should eq(1)
      summary.removed_view_count.should eq(1)
      MountedScreenSpec.arranged_subviews(list_after).should eq(MountedScreenSpec.child_pointers(list_after))
    end

    it "matches unkeyed rows by position and patches their text" do
      screen = MountedScreenSpec::Screen.new
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, screen.build)
      list = mounted.native_view.children[2]
      first_row = list.children[0]

      screen.list_of_rows = ["zero", "one"]
      summary = mounted.update(screen.build)

      list.children.size.should eq(2)
      list.children[0].should be(first_row)
      summary.patched_view_count.should eq(2)
      summary.removed_view_count.should eq(1)
      MountedScreenSpec.arranged_subviews(list).should eq(MountedScreenSpec.child_pointers(list))
    end

    it "mounts a child again when its class changes, and only that child" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, UI::VStack.new.tap { |root|
        root << UI::Label.new("a")
        root << UI::Label.new("b")
      })
      kept = mounted.native_view.children[0]
      replaced = mounted.native_view.children[1]

      summary = mounted.update(UI::VStack.new.tap { |root|
        root << UI::Label.new("a")
        root << UI::Divider.new
      })

      summary.mounted_view_count.should eq(1)
      summary.removed_view_count.should eq(1)
      mounted.native_view.children[0].should be(kept)
      replaced.torn_down?.should be_true
      MountedScreenSpec.arranged_subviews(mounted.native_view).should eq(MountedScreenSpec.child_pointers(mounted.native_view))
    end

    it "keeps an unchanged opaque view and mounts it again when an input changes" do
      card_view = ->(title : String) {
        card = UI::Card.new
        card.title = title
        root = UI::VStack.new
        root << card
        root
      }
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, card_view.call("Plan"))
      card_before = mounted.native_view.children[0]

      mounted.update(card_view.call("Plan")).mounted_view_count.should eq(0)
      mounted.native_view.children[0].should be(card_before)

      mounted.update(card_view.call("Budget")).mounted_view_count.should eq(1)
      mounted.native_view.children[0].should_not be(card_before)
    end

    it "replaces the root when the root's own inputs change" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, UI::VStack.new(spacing: 4.0))
      root_before = mounted.native_view
      summary = mounted.update(UI::VStack.new(spacing: 12.0))
      summary.root_replaced?.should be_true
      mounted.native_view.should_not be(root_before)
      root_before.torn_down?.should be_true
    end

    it "keeps what the person typed when the screen echoes it back, and while a patch changes other views" do
      typed_text = ""
      status = "Draft"
      build = -> {
        root = UI::VStack.new
        root << UI::Label.new(status)
        root << UI::TextField.new("Title", text: typed_text) { |text| typed_text = text }
        root.as(UI::View)
      }
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build.call)
      field = mounted.native_view.children[1]
      token = MountedScreenSpec.token_of(field)

      # The person types; the field reports it, and a worker's outcome then
      # changes the status label on the same screen.
      UI::CallbackRegistry.invoke_swiftkit_string(token, "Quarterly plan")
      typed_text.should eq("Quarterly plan")
      status = "Saved"
      summary = mounted.update(build.call)

      summary.mounted_view_count.should eq(0)
      mounted.native_view.children[1].should be(field)

      # A screen that sets new text mounts the field again with it.
      typed_text = ""
      mounted.update(build.call).mounted_view_count.should eq(1)
      mounted.native_view.children[1].should_not be(field)
    end

    it "leaves a toggle the person flipped alone when the screen does not override it" do
      list_of_flips = [] of Bool
      build = ->(label : String) {
        root = UI::VStack.new
        root << UI::Label.new(label)
        root << UI::Toggle.new("Wi-Fi", false) { |is_on| list_of_flips << is_on }
        root.as(UI::View)
      }
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build.call("a"))
      toggle = mounted.native_view.children[1]
      token = MountedScreenSpec.token_of(toggle)

      UI::CallbackRegistry.invoke_swiftkit(token, 1.0)
      summary = mounted.update(build.call("b"))

      summary.patched_view_count.should eq(1) # the label only
      mounted.native_view.children[1].should be(toggle)
      UI::CallbackRegistry.invoke_swiftkit(token, 0.0)
      list_of_flips.should eq([true, false])
    end

    it "mounts a button again when it gains a tap handler" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, UI::VStack.new.tap { |root| root << UI::Button.new("Go") })
      before = mounted.native_view.children[0]
      summary = mounted.update(UI::VStack.new.tap { |root| root << UI::Button.new("Go") { } })
      summary.mounted_view_count.should eq(1)
      mounted.native_view.children[0].should_not be(before)
    end
  end
{% end %}
