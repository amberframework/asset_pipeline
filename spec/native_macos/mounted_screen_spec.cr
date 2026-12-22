require "spec"
require "../../src/ui"

# `UI::MountedScreen` (phase 2 of the view-layer plan): a state change
# patches the mounted native views instead of rebuilding them. These specs
# render through the real AppKit renderer and SwiftKit facades, in-process,
# and check which native views a patch kept, changed, mounted or removed.
{% if flag?(:macos) %}
  require "./fixtures/fails_to_render"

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

    def self.layer_has_transition?(native : UI::NativeView) : Bool
      layer = Bridge.objc_send(native.handle.ptr!, sel("layer"))
      return false if layer.null?
      key = Bridge.nsstring_from_cstr("transition")
      !Bridge.objc_send_id(layer, sel("animationForKey:"), key).null?
    end

    def self.probe_screen(row_count : UInt32, tap_count : UInt32, changed_rows : UInt32, *, scrollable : Bool) : UI::View
      root = UI::VStack.new(spacing: 6.0)
      root << UI::Button.new("Tap me (rerender)") { }
      root << UI::Label.new("Taps: #{tap_count}")
      list = UI::VStack.new(spacing: 6.0)
      row_count.times do |index|
        row = UI::HStack.new(spacing: 8.0)
        changes = index < changed_rows ? tap_count : 0_u32
        row << UI::Label.new("Row #{index} · item #{index * 7_u32 + changes}")
        row << UI::Button.new("Edit #{index}") { }
        row << UI::Toggle.new("On", index.even?)
        list << row
      end
      if scrollable
        scroller = UI::ScrollView.new(list)
        scroller.frame_height = 760.0
        root << scroller
      else
        root << list
      end
      root
    end

    class CountingLabel < UI::Label
      class_property native_inputs_match_calls : UInt32 = 0_u32
      class_property patch_changes_calls : UInt32 = 0_u32

      def self.reset_counts : Nil
        @@native_inputs_match_calls = 0_u32
        @@patch_changes_calls = 0_u32
      end

      def native_inputs_match?(other : UI::View, except list_of_skipped_inputs : Tuple = UI::View::NO_SKIPPED_INPUTS) : Bool
        @@native_inputs_match_calls += 1_u32
        super
      end

      def patch_changes(previous : UI::View) : Array(UI::PatchEvent::Change)?
        @@patch_changes_calls += 1_u32
        super
      end
    end

    # The callback token a native control fires.
    def self.token_of(native : UI::NativeView) : UInt64
      binding = native.control_binding
      raise "no control binding" unless binding
      binding.token
    end

    # Holds its action open until the spec sends on the gate.
    class WaitForGate < UI::Action
      def initialize(@gate : Channel(Nil))
      end

      def perform : UI::ActionOutcome
        @gate.receive
        UI::ActionOutcome::Success.new("done")
      end
    end

    # Drains `UI::MainQueue` until the block is true or the deadline passes.
    def self.drain_until(deadline : Time::Span = 3.seconds, &) : Bool
      give_up_at = Time.instant + deadline
      while Time.instant < give_up_at
        UI::MainQueue.drain
        return true if yield
        sleep 2.milliseconds
      end
      false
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
      two.torn_down?.should be_false # released by the next main-queue drain
      UI::MainQueue.drain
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
      UI::MainQueue.drain
      replaced.torn_down?.should be_true
      MountedScreenSpec.arranged_subviews(mounted.native_view).should eq(MountedScreenSpec.child_pointers(mounted.native_view))
    end

    it "loads a new image URL into the mounted image view instead of mounting it again" do
      image_view = ->(url : String, priority : UI::LoadPriority) {
        image = UI::AsyncImage.new(url)
        image.load_priority = priority
        root = UI::VStack.new
        root << image
        root
      }
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, image_view.call("file:///tmp/first.png", UI::LoadPriority::High))
      image_before = mounted.native_view.children[0]

      summary = mounted.update(image_view.call("file:///tmp/second.png", UI::LoadPriority::High))
      summary.mounted_view_count.should eq(0)
      summary.patched_view_count.should eq(1)
      mounted.native_view.children[0].should be(image_before)

      mounted.update(image_view.call("file:///tmp/second.png", UI::LoadPriority::High)).patched_view_count.should eq(0)
      mounted.update(image_view.call("file:///tmp/second.png", UI::LoadPriority::Low)).mounted_view_count.should eq(1)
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
      root_before.torn_down?.should be_false
      UI::MainQueue.drain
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

    it "keeps a toggle the person flipped when the screen keeps the flip" do
      wifi_is_on = false
      list_of_flips = [] of Bool
      build = ->(label : String) {
        root = UI::VStack.new
        root << UI::Label.new(label)
        root << UI::Toggle.new("Wi-Fi", wifi_is_on) { |is_on|
          wifi_is_on = is_on
          list_of_flips << is_on
        }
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

    it "sets a flipped toggle back when the screen does not keep the flip" do
      build = -> {
        root = UI::VStack.new
        root << UI::Toggle.new("Wi-Fi", false) { |_is_on| }
        root.as(UI::View)
      }
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build.call)
      toggle = mounted.native_view.children[0]

      UI::CallbackRegistry.invoke_swiftkit(MountedScreenSpec.token_of(toggle), 1.0)
      summary = mounted.update(build.call)

      summary.patched_view_count.should eq(1)
      mounted.native_view.children[0].should be(toggle)
      mounted.update(build.call).patched_view_count.should eq(0)
    end

    it "mounts a text field again when the screen's text differs from the text it shows" do
      draft = ""
      build = -> {
        root = UI::VStack.new
        root << UI::TextField.new("Message", text: draft) { |_text| }
        root.as(UI::View)
      }
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build.call)
      field = mounted.native_view.children[0]

      # The field reports the typing, but this screen keeps no draft: the
      # send reads it elsewhere and leaves the screen's text empty.
      UI::CallbackRegistry.invoke_swiftkit_string(MountedScreenSpec.token_of(field), "hello")
      summary = mounted.update(build.call)

      summary.mounted_view_count.should eq(1)
      mounted.native_view.children[0].should_not be(field)
    end

    it "mounts a button again when it gains a tap handler" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, UI::VStack.new.tap { |root| root << UI::Button.new("Go") })
      before = mounted.native_view.children[0]
      summary = mounted.update(UI::VStack.new.tap { |root| root << UI::Button.new("Go") { } })
      summary.mounted_view_count.should eq(1)
      mounted.native_view.children[0].should_not be(before)
    end

    it "keeps a control its own tap removed alive until the next main-queue drain" do
      list_of_rows = ["keep", "delete me"]
      holder = [] of UI::MountedScreen
      build = uninitialized Proc(UI::View)
      build = -> {
        root = UI::VStack.new
        list_of_rows.each do |row|
          root << UI::Button.new(row) {
            list_of_rows.delete(row)
            holder.first.update(build.call)
          }
        end
        root.as(UI::View)
      }
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build.call)
      holder << mounted
      tapped = mounted.native_view.children[1]

      UI::CallbackRegistry.invoke_swiftkit(MountedScreenSpec.token_of(tapped), 0.0)

      mounted.native_view.children.size.should eq(1)
      tapped.torn_down?.should be_false
      UI::MainQueue.drain
      tapped.torn_down?.should be_true
    end

    it "patches the children of a ZStack in place" do
      build = ->(text : String) {
        overlay = UI::ZStack.new
        overlay << UI::Label.new(text)
        root = UI::VStack.new
        root << overlay
        root.as(UI::View)
      }
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build.call("a"))
      overlay_before = mounted.native_view.children[0]
      label_before = overlay_before.children[0]

      summary = mounted.update(build.call("b"))

      summary.patched_view_count.should eq(1)
      summary.mounted_view_count.should eq(0)
      mounted.native_view.children[0].should be(overlay_before)
      overlay_before.children[0].should be(label_before)
    end

    it "patches the content of a ScrollView in place" do
      build = ->(text : String) {
        content = UI::VStack.new
        content << UI::Label.new(text)
        root = UI::VStack.new
        root << UI::ScrollView.new(content)
        root.as(UI::View)
      }
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build.call("a"))
      scroll_before = mounted.native_view.children[0]

      summary = mounted.update(build.call("b"))

      summary.patched_view_count.should eq(1)
      summary.mounted_view_count.should eq(0)
      mounted.native_view.children[0].should be(scroll_before)
    end

    it "points an icon button's tap at the newest block" do
      list_of_taps = [] of String
      build = ->(title : String) {
        root = UI::VStack.new
        root << UI::Label.new(title)
        root << UI::IconButton.new("trash") { list_of_taps << title }
        root.as(UI::View)
      }
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build.call("first"))
      icon_button = mounted.native_view.children[1]
      token = MountedScreenSpec.token_of(icon_button)

      mounted.update(build.call("second")).mounted_view_count.should eq(0)
      UI::CallbackRegistry.invoke_swiftkit(token, 0.0)

      mounted.native_view.children[1].should be(icon_button)
      list_of_taps.should eq(["second"])
    end

    it "matches children by position when two of them share an id" do
      build = ->(list_of_texts : Array(String)) {
        root = UI::VStack.new
        list_of_texts.each do |text|
          label = UI::Label.new(text)
          label.id = "same"
          root << label
        end
        root.as(UI::View)
      }
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build.call(["a", "b", "c"]))
      first, second = mounted.native_view.children[0], mounted.native_view.children[1]

      summary = mounted.update(build.call(["b", "a"]))

      summary.patched_view_count.should eq(2)
      summary.mounted_view_count.should eq(0)
      summary.removed_view_count.should eq(1)
      mounted.native_view.children[0].should be(first)
      mounted.native_view.children[1].should be(second)
    end

    it "points a named text field at the current form state" do
      form_state = UI::FormState.new
      UI::FormState.current = form_state
      begin
        build = ->(status : String) {
          root = UI::VStack.new
          root << UI::Label.new(status)
          root << UI::TextField.new("Title", name: "title")
          root.as(UI::View)
        }
        mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build.call("Draft"))
        field = mounted.native_view.children[1]
        token = MountedScreenSpec.token_of(field)

        mounted.update(build.call("Saved")).mounted_view_count.should eq(0)
        UI::CallbackRegistry.invoke_swiftkit_string(token, "Quarterly plan")

        mounted.native_view.children[1].should be(field)
        form_state["title"].should eq("Quarterly plan")
      ensure
        UI::FormState.current = nil
      end
    end

    it "leaves a toggle alone while its action runs" do
      gate = Channel(Nil).new
      build = ->(is_on : Bool) {
        root = UI::VStack.new
        root << UI::Toggle.new("Sync", is_on, action_builder: ->(_is_on : Bool) { MountedScreenSpec::WaitForGate.new(gate).as(UI::Action) })
        root.as(UI::View)
      }
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build.call(false))
      toggle = mounted.native_view.children[0]
      toggle_view = mounted.view.as(UI::VStack).children[0].as(UI::Toggle)

      UI::CallbackRegistry.invoke_swiftkit(MountedScreenSpec.token_of(toggle), 1.0)
      toggle_view.running_an_action?.should be_true
      summary = mounted.update(build.call(true))

      summary.patched_view_count.should eq(0)
      summary.mounted_view_count.should eq(0)
      mounted.native_view.children[0].should be(toggle)
      gate.send(nil)
      MountedScreenSpec.drain_until { !toggle_view.running_an_action? }.should be_true
    end

    it "keeps what the person typed in a named field while a patch changes other views" do
      form_state = UI::FormState.new
      UI::FormState.current = form_state
      begin
        build = ->(status : String) {
          root = UI::VStack.new
          root << UI::Label.new(status)
          root << UI::TextField.new("Title", name: "title")
          root.as(UI::View)
        }
        mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build.call("Draft"))
        field = mounted.native_view.children[1]

        UI::CallbackRegistry.invoke_swiftkit_string(MountedScreenSpec.token_of(field), "Quarterly plan")
        mounted.update(build.call("Saved")).mounted_view_count.should eq(0)
        mounted.native_view.children[1].should be(field)

        # Clearing the form's value clears the field.
        form_state.update("title", "")
        mounted.update(build.call("Sent")).mounted_view_count.should eq(1)
        mounted.native_view.children[1].should_not be(field)
      ensure
        UI::FormState.current = nil
      end
    end

    it "mounts the whole screen again after a patch that raised partway" do
      build = ->(list_of_children : Array(UI::View)) {
        root = UI::VStack.new
        list_of_children.each { |child| root << child }
        root.as(UI::View)
      }
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build.call([UI::Label.new("a")] of UI::View))
      root_before = mounted.native_view

      expect_raises(UI::RenderError, "FailsToRender cannot render") do
        mounted.update(build.call([UI::Label.new("a"), MountedScreenSpec::FailsToRender.new] of UI::View))
      end
      mounted.needs_a_full_mount?.should be_true

      summary = mounted.update(build.call([UI::Label.new("b")] of UI::View))

      summary.root_replaced?.should be_true
      mounted.needs_a_full_mount?.should be_false
      mounted.native_view.should_not be(root_before)
      UI::MainQueue.drain
      root_before.torn_down?.should be_true
    end

    it "mounts the screen again after a failure nested inside a new container" do
      build = ->(child : UI::View) {
        row = UI::HStack.new
        row << UI::Label.new("row")
        row << child
        root = UI::VStack.new
        root << UI::Label.new("title")
        root << row
        root.as(UI::View)
      }
      renderer = UI::AppKit::Renderer.new
      mounted = UI::MountedScreen.new(renderer, UI::VStack.new.tap { |root| root << UI::Label.new("title") })

      expect_raises(UI::RenderError) do
        mounted.update(build.call(MountedScreenSpec::FailsToRender.new))
      end
      summary = mounted.update(build.call(UI::Label.new("fine")))

      summary.root_replaced?.should be_true
      mounted.native_view.children.size.should eq(2)
      mounted.native_view.children[1].children.size.should eq(2)
      # The renderer renders on as usual afterwards.
      mounted.update(build.call(UI::Label.new("still fine"))).mounted_view_count.should eq(0)
    end

    it "mounts a named field with its FormState value and keeps it on later patches" do
      form_state = UI::FormState.new
      UI::FormState.current = form_state
      begin
        build = ->(status : String) {
          root = UI::VStack.new
          root << UI::Label.new(status)
          root << UI::TextField.new("Title", name: "title")
          root.as(UI::View)
        }
        mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build.call("a"))

        form_state.update("title", "Preset")
        mounted.update(build.call("b")).mounted_view_count.should eq(1)
        field = mounted.native_view.children[1]
        mounted.view.as(UI::VStack).children[1].as(UI::TextField).text.should eq("Preset")

        mounted.update(build.call("c")).mounted_view_count.should eq(0)
        mounted.native_view.children[1].should be(field)
      ensure
        UI::FormState.current = nil
      end
    end
  end
{% end %}

{% if flag?(:macos) %}
  describe UI::MountedScreen::Routes do
    describe "#show" do
      context "at the boundary" do
        it "keeps chrome and visited routes, dispatches once on return and resets explicitly" do
          routes = UI::MountedScreen::Routes.new(UI::AppKit::Renderer.new)
          routes["list"]?.should be_nil
          chrome = routes.chrome(UI::Label.new("Pets"))
          list = routes.show("list", UI::Label.new("One"))
          original = list.native_view
          events = [] of UI::PatchEvent::Kind
          list.on_patch { |event| events << event.kind }
          routes.show("list", UI::Label.new("Two")).should be(list)
          events.should eq([UI::PatchEvent::Kind::PropertyChanged])
          detail = routes.show("detail", UI::Label.new("Mochi"))
          routes.chrome(UI::Label.new("More")).should be(chrome)
          routes.show("list", UI::Label.new("Two")).should be(list)
          list.native_view.should be(original)
          events.last.root_replaced?.should be_true
          routes["detail"]?.should be(detail)
          routes.reset
          routes["list"]?.should be_nil
          original.torn_down?.should be_true
          detail.native_view.torn_down?.should be_true
          chrome.native_view.torn_down?.should be_true
        end
      end

      context "just past the boundary" do
        it "lets the host cancel a root replacement on return without a second route event" do
          routes = UI::MountedScreen::Routes.new(UI::AppKit::Renderer.new)
          page = routes.show("a", UI::Label.new("First"))
          routes.show("b", UI::Label.new("Second"))
          events = [] of UI::PatchEvent
          routes.on_patch do |event|
            event.prevent_default
            events << event
          end
          routes.show("a", UI::VStack.new).should be(page)
          events.map(&.kind).should eq([UI::PatchEvent::Kind::RootReplaced])
          events.first.default_prevented?.should be_true
          routes.reset
        end

        it "rejects an empty route before mounting" do
          routes = UI::MountedScreen::Routes.new(UI::AppKit::Renderer.new)
          expect_raises(ArgumentError, "A route cannot be blank") { routes.show("", UI::Label.new("")) }
          routes[""]?.should be_nil
        end
      end
    end
  end

  describe UI::MountedScreen do
    describe "#update" do
      it "bubbles a property before default motion and replaces a changed root ID" do
        renderer = UI::AppKit::Renderer.new
        screen = renderer.mount((UI::VStack.new << UI::Label.new("One").identified("title")).identified("page"))
        calls = [] of String
        screen.on_patch("title") { |event| calls << "title"; event.prevent_default }
        screen.on_patch("page") { calls << "page" }
        screen.on_patch { calls << "screen" }
        summary = screen.update((UI::VStack.new << UI::Label.new("Two").identified("title")).identified("page"))
        summary.events.size.should eq(1)
        summary.events.first.default_prevented?.should be_true
        calls.should eq(%w(title page screen))
        summary = screen.update(UI::VStack.new.identified("next"))
        summary.root_replaced?.should be_true
        summary.events.map(&.kind).should eq([UI::PatchEvent::Kind::RootReplaced])
        screen.teardown!
      end

      it "walks the tree once per update and skips event-string work when listener_count is zero" do
        build_counting = ->(row_count : UInt32, tap : UInt32, scrollable : Bool) : UI::View {
          root = UI::VStack.new(spacing: 6.0)
          root << UI::Button.new("Tap me") { }
          root << UI::Label.new("Taps: #{tap}")
          list = UI::VStack.new(spacing: 6.0)
          row_count.times do |index|
            row = UI::HStack.new(spacing: 8.0)
            row << MountedScreenSpec::CountingLabel.new("Row #{index} · #{tap}")
            row << UI::Button.new("Edit #{index}") { }
            row << UI::Toggle.new("On", index.even?)
            list << row
          end
          if scrollable
            scroller = UI::ScrollView.new(list)
            scroller.frame_height = 760.0
            root << scroller
          else
            root << list
          end
          root
        }

        [40_u32, 120_u32].each do |rows|
          expected_views = 4_u32 + rows * 4_u32
          screen = UI::AppKit::Renderer.new.mount(build_counting.call(rows, 0_u32, false))
          MountedScreenSpec::CountingLabel.reset_counts
          summary = screen.update(build_counting.call(rows, 1_u32, false))
          # Every node in the tree is visited strictly once (never 2x).
          summary.visited_view_count.should eq(expected_views)
          MountedScreenSpec::CountingLabel.native_inputs_match_calls.should eq(rows)
          # With listener_count == 0, patch_changes is never called during update.
          MountedScreenSpec::CountingLabel.patch_changes_calls.should eq(0_u32)

          # Calling summary.events lazily materializes events once and caches them.
          first_events = summary.events
          first_events.size.should eq(rows + 1_u32)
          after_lazy = MountedScreenSpec::CountingLabel.patch_changes_calls
          after_lazy.should eq(rows)
          summary.events.should be(first_events)
          MountedScreenSpec::CountingLabel.patch_changes_calls.should eq(after_lazy)

          # With a listener attached, the tree is still walked strictly once.
          received = 0_u32
          screen.on_patch { |_event| received += 1_u32 }
          MountedScreenSpec::CountingLabel.reset_counts
          with_listener_summary = screen.update(build_counting.call(rows, 2_u32, false))
          with_listener_summary.visited_view_count.should eq(expected_views)
          MountedScreenSpec::CountingLabel.native_inputs_match_calls.should eq(rows)
          MountedScreenSpec::CountingLabel.patch_changes_calls.should eq(rows)
          received.should eq(rows + 1_u32)
          screen.teardown!
        end

        # Scrolling 120-row list without a listener visits only mounted rows.
        scroll_screen = UI::AppKit::Renderer.new.mount(build_counting.call(120_u32, 0_u32, true))
        MountedScreenSpec::CountingLabel.reset_counts
        scroll_summary = scroll_screen.update(build_counting.call(120_u32, 1_u32, true))
        scroll_summary.visited_view_count.should be < 485_u32
        MountedScreenSpec::CountingLabel.patch_changes_calls.should eq(0_u32)
        scroll_screen.teardown!
        UI::MainQueue.drain
      end

      it "keeps per-update allocations within budget for 40 and 120 rows with and without a listener" do
        # Baselines recorded before this change:
        #   3a992f0c no_listener: 40r 5.7-8.9 KB, 120r 6.6-25.7 KB
        #   ec51af8b no_listener: 40r 21.0-48.8 KB, 120r 44.2-143.9 KB
        #   ec51af8b listener:    40r 21.3-51.7 KB, 120r 45.5-151.0 KB
        measure_bytes = ->(rows : UInt32, changed : UInt32, scrollable : Bool, with_listener : Bool) {
          renderer = UI::AppKit::Renderer.new
          screen = renderer.mount(MountedScreenSpec.probe_screen(rows, 0_u32, changed, scrollable: scrollable))
          received = 0_u64
          screen.on_patch { |_event| received &+= 1_u64 } if with_listener
          warmup = Array(UI::View).new(3) { |i| MountedScreenSpec.probe_screen(rows, (i + 1).to_u32, changed, scrollable: scrollable) }
          measured = Array(UI::View).new(40) { |i| MountedScreenSpec.probe_screen(rows, (i + 4).to_u32, changed, scrollable: scrollable) }
          warmup.each { |v| screen.update(v); UI::MainQueue.drain }
          GC.collect
          before = GC.stats.total_bytes
          measured.each { |v| screen.update(v) }
          after = GC.stats.total_bytes
          UI::MainQueue.drain
          screen.teardown!
          UI::MainQueue.drain
          (after >= before ? after - before : 0_u64) // measured.size.to_u64
        }

        [false, true].each do |scrollable|
          [40_u32, 120_u32].each do |rows|
            measure_bytes.call(rows, rows, scrollable, false).should be <= 4_096_u64
            measure_bytes.call(rows, 1_u32, scrollable, false).should be <= 4_096_u64
            measure_bytes.call(rows, 1_u32, scrollable, true).should be <= 8_192_u64
          end
          measure_bytes.call(40_u32, 40_u32, scrollable, true).should be <= 45_000_u64
          measure_bytes.call(120_u32, 120_u32, scrollable, true).should be <= 125_000_u64
        end
      end

      it "delivers the exact same event order and content as PatchDiff across mixed updates" do
        snapshot = ->(list : Array(UI::PatchEvent)) {
          list.map do |event|
            {
              event.kind,
              event.view_id,
              event.path,
              event.previous_path,
              event.ancestors,
              event.changes.map { |c| {c.property_name, c.old_value, c.new_value} },
            }
          end
        }

        build_initial = -> : UI::View {
          root = UI::VStack.new.identified("root")
          btn = UI::Button.new("Save").identified("save")
          root << btn
          list = UI::VStack.new.identified("list")
          list << UI::Label.new("A").identified("a")
          list << UI::Label.new("B").identified("b")
          list << UI::Label.new("Swap").identified("swap")
          root << UI::ScrollView.new(list).identified("scroll")
          root
        }

        build_next = -> : UI::View {
          root = UI::VStack.new.identified("root")
          btn = UI::Button.new("Saved").identified("save")
          btn.disabled = true
          root << btn
          list = UI::VStack.new.identified("list")
          list << UI::Label.new("B2").identified("b")
          list << UI::Button.new("Swapped").identified("swap")
          list << UI::Label.new("C").identified("c")
          root << UI::ScrollView.new(list).identified("scroll")
          root
        }

        first_tree = build_initial.call
        next_tree = build_next.call
        expected = snapshot.call(UI::PatchDiff.new(first_tree, next_tree).events)

        screen = UI::AppKit::Renderer.new.mount(first_tree)
        delivered = [] of UI::PatchEvent
        bubbled = [] of String
        screen.on_patch("b") { |e| bubbled << "b:#{e.kind}" }
        screen.on_patch("list") { |e| bubbled << "list:#{e.view_id}:#{e.kind}" }
        screen.on_patch { |e| delivered << e }

        summary = screen.update(next_tree)
        snapshot.call(delivered).should eq(expected)
        snapshot.call(summary.events).should eq(expected)
        bubbled.should eq([
          "list:a:Removed",
          "b:Moved",
          "list:b:Moved",
          "b:PropertyChanged",
          "list:b:PropertyChanged",
          "list:swap:Removed",
          "list:swap:Inserted",
          "list:c:Inserted",
        ])

        # Also verify offscreen unmounted rows in a 120-row ScrollView emit identical events.
        first_scroll = MountedScreenSpec.probe_screen(120_u32, 0_u32, 120_u32, scrollable: true)
        next_scroll = MountedScreenSpec.probe_screen(120_u32, 1_u32, 120_u32, scrollable: true)
        scroll_expected = snapshot.call(UI::PatchDiff.new(first_scroll, next_scroll).events)
        scroll_screen = UI::AppKit::Renderer.new.mount(first_scroll)
        scroll_delivered = [] of UI::PatchEvent
        scroll_screen.on_patch { |e| scroll_delivered << e }
        scroll_summary = scroll_screen.update(next_scroll)
        snapshot.call(scroll_delivered).should eq(scroll_expected)
        snapshot.call(scroll_summary.events).should eq(scroll_expected)

        screen.teardown!
        scroll_screen.teardown!
        UI::MainQueue.drain
      end

      context "bulk property-change transition coalescing" do
        it "animates individual controls up to the threshold and coalesces the nearest container past it" do
          build_labels = ->(count : UInt32, version : UInt32) : UI::View {
            stack = UI::VStack.new.identified("box")
            count.times { |i| stack << UI::Label.new("Item #{i} v#{version}").identified("item:#{i}") }
            stack
          }

          # At the boundary: BULK_PROPERTY_TRANSITION_LIMIT (4) individual transitions.
          at_limit = UI::AppKit::Renderer.new.mount(build_labels.call(UI::MountedScreen::BULK_PROPERTY_TRANSITION_LIMIT, 0_u32))
          at_summary = at_limit.update(build_labels.call(UI::MountedScreen::BULK_PROPERTY_TRANSITION_LIMIT, 1_u32))
          at_summary.transition_count.should eq(UI::MountedScreen::BULK_PROPERTY_TRANSITION_LIMIT)
          MountedScreenSpec.layer_has_transition?(at_limit.native_view).should be_false
          at_limit.native_view.children.all? { |child| MountedScreenSpec.layer_has_transition?(child) }.should be_true
          at_limit.teardown!

          # Just past the boundary (5): coalesces to 1 transition on the nearest changed container.
          past_limit = UI::AppKit::Renderer.new.mount(build_labels.call(UI::MountedScreen::BULK_PROPERTY_TRANSITION_LIMIT + 1_u32, 0_u32))
          past_summary = past_limit.update(build_labels.call(UI::MountedScreen::BULK_PROPERTY_TRANSITION_LIMIT + 1_u32, 1_u32))
          past_summary.transition_count.should eq(1_u32)
          MountedScreenSpec.layer_has_transition?(past_limit.native_view).should be_true
          past_limit.native_view.children.none? { |child| MountedScreenSpec.layer_has_transition?(child) }.should be_true
          past_limit.teardown!

          # Scrollable 40-row screen changing <= limit (1 row + 1 header): individual transitions,
          # without promoting to the ScrollView viewport.
          small_scroll = UI::AppKit::Renderer.new.mount(MountedScreenSpec.probe_screen(40_u32, 0_u32, 1_u32, scrollable: true))
          small_summary = small_scroll.update(MountedScreenSpec.probe_screen(40_u32, 1_u32, 1_u32, scrollable: true))
          small_summary.transition_count.should eq(2_u32)
          small_scroll_native = small_scroll.native_view.children[2]
          small_first_label = small_scroll_native.children[0].children[0].children[0]
          MountedScreenSpec.layer_has_transition?(small_scroll_native).should be_false
          MountedScreenSpec.layer_has_transition?(small_first_label).should be_true
          small_scroll.teardown!

          # Scrollable 40-row screen changing > limit (40 rows): 1 transition on header label +
          # 1 on ScrollView viewport; untouched button and individual row labels carry no transition.
          scroll_screen = UI::AppKit::Renderer.new.mount(MountedScreenSpec.probe_screen(40_u32, 0_u32, 40_u32, scrollable: true))
          scroll_summary = scroll_screen.update(MountedScreenSpec.probe_screen(40_u32, 1_u32, 40_u32, scrollable: true))
          scroll_summary.transition_count.should eq(2_u32)
          button_native = scroll_screen.native_view.children[0]
          header_label = scroll_screen.native_view.children[1]
          scroll_native = scroll_screen.native_view.children[2]
          first_row_label = scroll_native.children[0].children[0].children[0]
          MountedScreenSpec.layer_has_transition?(button_native).should be_false
          MountedScreenSpec.layer_has_transition?(header_label).should be_true
          MountedScreenSpec.layer_has_transition?(scroll_native).should be_true
          MountedScreenSpec.layer_has_transition?(first_row_label).should be_false
          scroll_screen.teardown!
          UI::MainQueue.drain
        end

        it "honors prevent_default on all or one item without coalescing over a canceled target" do
          build_labels = ->(count : UInt32, version : UInt32) : UI::View {
            stack = UI::VStack.new.identified("box")
            count.times { |i| stack << UI::Label.new("Item #{i} v#{version}").identified("item:#{i}") }
            stack
          }

          # Canceling every event runs zero transitions.
          all_canceled = UI::AppKit::Renderer.new.mount(build_labels.call(6_u32, 0_u32))
          all_canceled.on_patch { |event| event.prevent_default }
          canceled_summary = all_canceled.update(build_labels.call(6_u32, 1_u32))
          canceled_summary.transition_count.should eq(0_u32)
          MountedScreenSpec.layer_has_transition?(all_canceled.native_view).should be_false
          all_canceled.native_view.children.none? { |child| MountedScreenSpec.layer_has_transition?(child) }.should be_true
          all_canceled.teardown!

          # Canceling one child (item:0) suppresses its transition and avoids coalescing the container over it.
          one_canceled = UI::AppKit::Renderer.new.mount(build_labels.call(6_u32, 0_u32))
          one_canceled.on_patch("item:0") { |event| event.prevent_default }
          partial_summary = one_canceled.update(build_labels.call(6_u32, 1_u32))
          partial_summary.transition_count.should eq(5_u32)
          MountedScreenSpec.layer_has_transition?(one_canceled.native_view).should be_false
          MountedScreenSpec.layer_has_transition?(one_canceled.native_view.children[0]).should be_false
          one_canceled.native_view.children[1..].all? { |child| MountedScreenSpec.layer_has_transition?(child) }.should be_true
          one_canceled.teardown!
          UI::MainQueue.drain
        end
      end
    end
  end
{% end %}
