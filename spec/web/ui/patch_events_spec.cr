require "spec"
require "../../../src/ui"

private def patch_list(*keys : String) : UI::View
  list = UI::VStack.new.identified("list")
  keys.each { |key| list << UI::Label.new(key).identified(key) }
  UI::ScrollView.new(list).identified("shell")
end

describe UI::PatchSource do
  describe "#on_patch" do
    it "delivers old and new locations to the target, parent, root and screen" do
      screen = UI::Web::Renderer.new.mount(patch_list("a", "b"))
      calls = [] of String
      screen.on_patch { |event| calls << "screen:#{event.view_id}" }
      %w(shell list a b c).each do |key|
        screen.on_patch(key) { |event| calls << "#{key}:#{event.view_id}" }
      end
      screen.update(patch_list("a", "b")).events.should be_empty
      events = screen.update(patch_list("b", "c")).events
      events.map(&.kind).should eq([UI::PatchEvent::Kind::Removed, UI::PatchEvent::Kind::Moved, UI::PatchEvent::Kind::Inserted])
      events.map(&.path).should eq([[0_u32, 0_u32], [0_u32, 0_u32], [0_u32, 1_u32]])
      events[1].previous_path.should eq([0_u32, 1_u32])
      calls.should eq(%w(a:a list:a shell:a screen:a b:b list:b shell:b screen:b c:c list:c shell:c screen:c))
      screen.update(UI::Label.new("next").identified("detail")).events.map(&.kind).should eq([UI::PatchEvent::Kind::RootReplaced])
    end

    it "stops after this target, preserves peers and independently cancels motion" do
      screen = UI::Web::Renderer.new.mount(UI::Label.new("Looking").identified("status"))
      calls = [] of String
      screen.on_patch { calls << "screen" }
      first = screen.on_patch("status") do |event|
        calls << "first"
        event.stop_propagation
      end
      second = screen.on_patch("status") do |event|
        calls << "second"
        event.prevent_default
      end
      event = screen.update(UI::Label.new("Adopted").identified("status")).events.first
      event.kind.property_changed?.should be_true
      {event.property_name, event.old_value, event.new_value}.should eq({"text", "Looking", "Adopted"})
      event.default_prevented?.should be_true
      calls.should eq(%w(first second))
      screen.remove_patch_listener(first).should be_true
      screen.remove_patch_listener(first).should be_false
      screen.update(UI::Label.new("New").identified("status")).events.first.default_prevented?.should be_true
      calls.should eq(%w(first second second screen))
      screen.remove_patch_listener(second).should be_true
      screen.update(UI::Label.new("Last").identified("status")).events.first.default_prevented?.should be_false
      calls.last.should eq("screen")
    end

    it "skips removals during dispatch and starts new listeners next event" do
      screen = UI::Web::Renderer.new.mount(patch_list("a"))
      calls = [] of String
      late = screen.on_patch { calls << "late" }
      screen.on_patch("a") do
        screen.remove_patch_listener(late)
        screen.on_patch { calls << "new" }
      end
      screen.update(patch_list("b"))
      calls.should eq(["new"])
    end

    context "at the boundary" do
      it "accepts screen listeners without an ID and recovers the last listener slot" do
        screen = UI::Web::Renderer.new.mount(UI::Label.new(""))
        screen.listener_count.should eq(0)
        first = screen.on_patch { }
        (UInt16::MAX - 1).times { screen.on_patch { } }
        screen.listener_count.should eq(UInt16::MAX)
        expect_raises(ArgumentError, "At most 65535 patch listeners") { screen.on_patch { } }
        screen.remove_patch_listener(first).should be_true
        screen.listener_count.should eq(65534)
        screen.on_patch { }
        screen.listener_count.should eq(UInt16::MAX)
      end

      it "keeps the largest path index and depth" do
        event = UI::PatchEvent.new(:inserted, "card", Array.new(255, UInt32::MAX))
        event.path.last.should eq(UInt32::MAX)
        event.depth.should eq(UInt8::MAX)
        expect_raises(OverflowError) { (UInt32::MAX.to_u64 + 1).to_u32 }
      end
    end

    context "just past the boundary" do
      it "refuses empty identities, a missing property and excess depth" do
        screen = UI::Web::Renderer.new.mount(UI::Label.new(""))
        expect_raises(ArgumentError, "A listener ID cannot be blank") { screen.on_patch(" ") { } }
        expect_raises(ArgumentError, "A patch needs a view ID") { UI::PatchEvent.new(:removed, "", [] of UInt32) }
        expect_raises(ArgumentError, "A property change needs a property") { UI::PatchEvent.new(:property_changed, "a", [] of UInt32) }
        expect_raises(ArgumentError, "Patch depth exceeds 255") { UI::PatchEvent.new(:inserted, "a", Array.new(256, 0_u32)) }
      end
    end
  end
end

describe UI::View do
  describe "#id" do
    it "keeps explicit IDs when assigning chrome roles" do
      sidebar = UI::VStack.new.styled(:sidebar)
      sidebar.id.should eq("sidebar")
      sidebar.identified("contacts").styled(:sidebar).id.should eq("contacts")
    end

    context "at the boundary" do
      it "keys cards by the whole record ID and honors explicit overrides" do
        UI::Card.new(record_id: 0_u32).id.should eq("card:0")
        UI::Card.new(record_id: UInt32::MAX).id.should eq("card:4294967295")
        UI::Card.new(record_id: 1_u32).identified("pet").id.should eq("pet")
      end

      it "keeps named fields, chrome, navigation, toolbar actions, tabs and segments stable" do
        UI::TextField.new("Title", name: "pet").id.should eq("pet")
        UI::SecureField.new(name: "pin") { }.id.should eq("pin")
        UI::NavigationStack.new(UI::Label.new("A")).id.should eq("navigation")
        UI::NavigationSplitView.new.id.should eq("navigation")
        UI::VStack.new.styled(:sidebar).id.should eq("sidebar")
        UI::TabView.new.id.should eq("tabs")
        UI::SegmentedControl.new(["A", "B"], 1) { }.id.should eq("segments")
        bar = UI::HStack.new.styled(:toolbar) << UI::IconButton.new("add") << UI::Button.new("Save")
        bar.children.map(&.id).should eq(["action:add", "action:Save"])
        toolbar = UI::Toolbar.new
        toolbar.add_item("Edit")
        toolbar.items.first.id.should eq("action:Edit")
      end
    end

    context "just past the boundary" do
      it "rejects overflowing record IDs and keeps unkeyed fields and cards positional" do
        expect_raises(OverflowError, "Arithmetic overflow") { UI::Card.new(record_id: (UInt32::MAX.to_u64 + 1).to_u32) }
        UI::Card.new.id.should be_nil
        UI::TextField.new.id.should be_nil
        UI::SecureField.new(name: "").id.should be_nil
        expect_raises(ArgumentError, "A toolbar action needs a label") { UI::Toolbar.new.add_item(" ") }
      end
    end
  end
end

private def patch_depth(levels : UInt16, title : String) : UI::View
  view = UI::Label.new(title)
  levels.times { view = UI::VStack.new << view }
  view
end

describe UI::PatchEvent do
  describe ".new" do
    it "keeps the old path for moves" do
      UI::PatchEvent.new(:moved, "pet", [1_u32], previous_path: [0_u32]).previous_path.should eq([0_u32])
    end

    context "at the boundary" do
      it "accepts the root without a parent" do
        UI::PatchEvent.new(:root_replaced, "root", [] of UInt32).depth.should eq(0)
      end
    end

    context "just past the boundary" do
      it "applies the same ID and depth limits to a decoded event" do
        event = UI::PatchEvent.new(:inserted, "a", [0_u32])
        expect_raises(ArgumentError, "A patch needs a view ID") { UI::PatchEvent.from_json(event.to_json.sub(%("a"), %(""))) }
        event.path.concat(Array.new(255, 0_u32))
        expect_raises(ArgumentError, "Patch depth exceeds 255") { UI::PatchEvent.from_json(event.to_json) }
      end

      it "refuses a missing property name and an oversized old path" do
        change = UI::PatchEvent::Change.new("", nil, "New")
        expect_raises(ArgumentError, "A property change needs a property") { UI::PatchEvent.new(:property_changed, "a", [] of UInt32, [change]) }
        expect_raises(ArgumentError, "Patch depth exceeds 255") { UI::PatchEvent.new(:moved, "a", [1_u32], previous_path: Array.new(256, 0_u32)) }
      end
    end
  end

  describe "#duration" do
    it "uses the active brand's fast, base and slow tokens" do
      motion = UI::Motion.default
      events = UI::PatchDiff.new(patch_list("a", "b"), patch_list("b", "c")).events
      events.map(&.duration(motion, reduced: false)).should eq([motion.duration_fast, motion.duration_base, motion.duration_base])
      root = UI::PatchEvent.new(:root_replaced, "list", [] of UInt32)
      root.duration(motion, reduced: false).should eq(motion.duration_slow)
    end

    context "at the boundary" do
      it "uses the reduced token for all five kinds" do
        motion = UI::Motion.default
        UI::PatchEvent::Kind.each do |kind|
          change = UI::PatchEvent::Change.new("text", nil, "Mochi")
          event = UI::PatchEvent.new(kind, "a", [1_u32], [change])
          event.duration(motion, reduced: true).should eq(motion.duration_reduced_motion)
        end
      end
    end

    context "just past the boundary" do
      it "suppresses even reduced motion after cancellation" do
        event = UI::PatchEvent.new(:removed, "a", [0_u32])
        event.prevent_default
        event.duration(UI::Motion.default, reduced: true).should eq(Time::Span.zero)
        event.duration(UI::Motion.default, reduced: true).should_not eq(UI::Motion.duration_reduced_motion)
      end
    end
  end

  describe ".duration_for" do
    it "matches instance #duration across every kind for full and reduced motion" do
      motion = UI::Motion.default
      change = UI::PatchEvent::Change.new("text", "A", "B")
      UI::PatchEvent::Kind.each do |kind|
        event = UI::PatchEvent.new(kind, "a", [0_u32], [change])
        UI::PatchEvent.duration_for(kind, motion, reduced: false).should eq(event.duration(motion, reduced: false))
        UI::PatchEvent.duration_for(kind, motion, reduced: true).should eq(event.duration(motion, reduced: true))
      end
    end

    context "at the boundary" do
      it "returns zero spans when a brand scale configures 0 ms durations" do
        zero_scale = UI::DesignTokens::Defaults.motion_scale.copy_with(
          duration_instant_ms: 0,
          duration_fast_ms: 0,
          duration_base_ms: 0,
          duration_slow_ms: 0,
          duration_reduced_motion_ms: 0,
        )
        motion = UI::Motion.new(zero_scale)
        UI::PatchEvent::Kind.each do |kind|
          UI::PatchEvent.duration_for(kind, motion, reduced: false).should eq(Time::Span.zero)
          UI::PatchEvent.duration_for(kind, motion, reduced: true).should eq(Time::Span.zero)
        end
      end
    end

    context "just past the boundary" do
      it "ignores event cancellation while instance #duration drops to zero" do
        motion = UI::Motion.default
        event = UI::PatchEvent.new(:root_replaced, "page", [] of UInt32)
        event.prevent_default
        event.duration(motion, reduced: false).should eq(Time::Span.zero)
        UI::PatchEvent.duration_for(:root_replaced, motion, reduced: false).should eq(motion.duration_slow)
        UI::PatchEvent.duration_for(:root_replaced, motion, reduced: false).should_not eq(Time::Span.zero)
        UI::PatchEvent.duration_for(:root_replaced, motion, reduced: true).should eq(motion.duration_reduced_motion)
      end
    end
  end
end

describe UI::PatchSource do
  describe "#remove_patch_listener" do
    it "removes just one registration" do
      screen = UI::Web::Renderer.new.mount(patch_list("a"))
      listener = screen.on_patch { }
      screen.remove_patch_listener(listener).should be_true
      screen.listener_count.should eq(0)
    end

    context "at the boundary" do
      it "ignores a second removal" do
        screen = UI::Web::Renderer.new.mount(patch_list("a"))
        listener = screen.on_patch { }
        screen.remove_patch_listener(listener)
        screen.remove_patch_listener(listener).should be_false
      end
    end

    context "just past the boundary" do
      it "rejects a registration from another screen" do
        first = UI::Web::Renderer.new.mount(patch_list("a"))
        second = UI::Web::Renderer.new.mount(patch_list("b"))
        second.remove_patch_listener(first.on_patch { }).should be_false
        first.listener_count.should eq(1)
      end
    end
  end
end

describe UI::PatchDiff do
  describe ".new" do
    it "groups simultaneous changes to a button" do
      button = UI::Button.new("Save")
      next_button = UI::Button.new("Saved")
      next_button.disabled = true
      events = UI::PatchDiff.new(button, next_button).events
      events.size.should eq(1)
      events.first.changes.map(&.property_name).should eq(%w(label disabled))
    end

    context "at the boundary" do
      it "reports the last valid depth" do
        diff = UI::PatchDiff.new(patch_depth(255, "A"), patch_depth(255, "B"))
        diff.events.first.depth.should eq(255)
      end
    end

    context "just past the boundary" do
      it "rejects one more ancestor" do
        expect_raises(ArgumentError, "Patch depth exceeds 255") { UI::PatchDiff.new(patch_depth(256, "A"), patch_depth(256, "B")) }
      end
    end
  end

  describe ".children" do
    it "flattens a grid in display order" do
      grid = UI::Grid.new
      grid.add_row([UI::Label.new("A")] of UI::View)
      grid.add_row([UI::Label.new("B")] of UI::View)
      UI::PatchDiff.children(grid).should eq(grid.children.flatten)
    end

    context "at the boundary" do
      it "accepts an empty wrapper" do
        UI::PatchDiff.children(UI::ScrollView.new).should be_empty
      end
    end

    context "just past the boundary" do
      it "omits hidden sidebar slots" do
        split = UI::NavigationSplitView.new(UI::Label.new("Side"))
        split.shows_sidebar = false
        UI::PatchDiff.children(split).should be_empty
      end
    end
  end

  describe ".keys" do
    it "separates positions from IDs" do
      UI::PatchDiff.keys([UI::Label.new("A"), UI::Label.new("B").identified("0")] of UI::View).should eq(%w(at:0 id:0))
    end

    context "at the boundary" do
      it "uses position zero without an ID" do
        UI::PatchDiff.keys([UI::Card.new] of UI::View).should eq(["at:0"])
      end
    end

    context "just past the boundary" do
      it "falls back to positions for duplicate keys" do
        UI::PatchDiff.new(patch_list("a", "a"), patch_list("a", "b")).events.any?(&.kind.moved?).should be_false
      end
    end
  end
end

describe UI::Web::Renderer do
  describe "#mount" do
    it "records logical paths for nested markup" do
      screen = UI::Web::Renderer.new.mount(patch_list("a"))
      screen.html.should contain(%(data-ap-patch-path="0/0"))
    end

    context "at the boundary" do
      it "includes the empty root path for a single label" do
        UI::Web::Renderer.new.mount(UI::Label.new("A")).html.should contain(%(data-ap-patch-path=""))
      end
    end

    context "just past the boundary" do
      it "rejects a tree beyond the depth limit before replacing the current markup" do
        screen = UI::Web::Renderer.new.mount(UI::Label.new("A"))
        initial = screen.html
        expect_raises(ArgumentError, "Patch depth exceeds 255") { screen.update(patch_depth(256, "B")) }
        screen.html.should eq(initial)
      end
    end
  end
end

describe UI::PatchSource do
  describe "#dispatch_patch" do
    it "routes a typed change at the target before the screen" do
      screen = UI::Web::Renderer.new.mount(patch_list("pet"))
      calls = [] of String
      screen.on_patch { calls << "screen" }
      screen.on_patch("pet") { calls << "pet" }
      screen.dispatch_patch(UI::PatchEvent.new(:inserted, "pet", [0_u32]))
      calls.should eq(%w(pet screen))
    end

    context "at the boundary" do
      it "can dispatch before the first subscription" do
        screen = UI::Web::Renderer.new.mount(patch_list("pet"))
        screen.dispatch_patch(UI::PatchEvent.new(:inserted, "pet", [0_u32]))
        screen.listener_count.should eq(0)
      end
    end

    context "just past the boundary" do
      it "does not call an unrelated target" do
        screen = UI::Web::Renderer.new.mount(patch_list("pet"))
        calls = [] of String
        screen.on_patch("other") { calls << "other" }
        screen.dispatch_patch(UI::PatchEvent.new(:removed, "pet", [0_u32]))
        calls.should be_empty
      end
    end
  end
end

describe UI::View do
  describe "#patch_changes" do
    it "reports false as a value" do
      changes = UI::Toggle.new("", true).patch_changes(UI::Toggle.new) || fail("Missing change")
      changes.first.old_value.should eq("false")
    end

    context "at the boundary" do
      it "keeps an empty string distinct from a missing value" do
        changes = UI::Label.new("").patch_changes(UI::Label.new("A")) || fail("Missing change")
        changes.first.new_value.should eq("")
      end
    end

    context "just past the boundary" do
      it "omits both password values" do
        first = UI::SecureField.new(text: "a")
        changes = UI::SecureField.new(text: "b").patch_changes(first) || fail("Missing change")
        changes.first.new_value.should be_nil
        changes.first.old_value.should be_nil
      end
    end
  end

  describe "#has_patch_changes?" do
    it "matches patch_changes presence without ignoring display changes or counting callbacks" do
      UI::Label.new("A").has_patch_changes?(UI::Label.new("A")).should be_false
      UI::Label.new("B").has_patch_changes?(UI::Label.new("A")).should be_true
      first_button = UI::Button.new("Save") { }
      second_button = UI::Button.new("Save") { }
      second_button.has_patch_changes?(first_button).should be_false
      disabled_button = UI::Button.new("Save") { }
      disabled_button.disabled = true
      disabled_button.has_patch_changes?(first_button).should be_true
      UI::Toggle.new("On", true).has_patch_changes?(UI::Toggle.new("On", false)).should be_true
    end

    context "at the boundary" do
      it "detects empty-string and secure-field changes" do
        UI::Label.new("").has_patch_changes?(UI::Label.new("A")).should be_true
        UI::Label.new("").has_patch_changes?(UI::Label.new("")).should be_false
        UI::SecureField.new(text: "b").has_patch_changes?(UI::SecureField.new(text: "a")).should be_true
        UI::SecureField.new(text: "a").has_patch_changes?(UI::SecureField.new(text: "a")).should be_false
      end
    end

    context "just past the boundary" do
      it "returns false when compared with a different view subclass" do
        UI::Label.new("A").has_patch_changes?(UI::Button.new("A")).should be_false
      end
    end
  end
end

describe UI::Web::Renderer do
  describe "#render_mounted" do
    it "limits targeting attributes to the current render" do
      renderer = UI::Web::Renderer.new
      renderer.render_mounted(patch_list("a"), UI::RenderContext.empty).should contain("data-ap-patch-path")
      renderer.render(patch_list("a")).should_not contain("data-ap-patch-path")
    end

    context "at the boundary" do
      it "indexes empty containers" do
        UI::Web::Renderer.new.render_mounted(UI::VStack.new, UI::RenderContext.empty).should contain("data-ap-patch-path")
      end
    end

    context "just past the boundary" do
      it "rejects the first unrepresentable depth" do
        expect_raises(ArgumentError, "Patch depth exceeds 255") { UI::Web::Renderer.new.render_mounted(patch_depth(256, ""), UI::RenderContext.empty) }
      end
    end
  end
end

describe UI::Card do
  describe ".new" do
    it "derives a stable primary action from its record" do
      card = UI::Card.new(UI::Label.new("Pet"), record_id: 3_u32, label: "Open") { }
      card.id.should eq("open:3")
      card.accessibility_label.should eq("Open")
    end

    context "at the boundary" do
      it "keeps the largest record ID" do
        UI::Card.new(record_id: UInt32::MAX).id.should eq("card:4294967295")
      end
    end

    context "just past the boundary" do
      it "leaves a missing record key positional" do
        UI::Card.new(record_id: nil).id.should be_nil
      end
    end
  end
end

describe UI::HStack do
  describe "#<<" do
    it "keys navigation actions by symbol across title changes" do
      bar = UI::HStack.new.styled(:navigation) << UI::Button.new("More", symbol: "plus")
      bar.children.first.id.should eq("action:plus")
    end

    context "at the boundary" do
      it "honors explicit action IDs" do
        bar = UI::HStack.new.styled(:toolbar) << UI::IconButton.new("pen").identified("edit")
        bar << UI::IconButton.new("pen")
        bar.children.map(&.id).should eq(["edit", "action:pen"])
      end
    end

    context "just past the boundary" do
      it "leaves ordinary buttons positional" do
        row = UI::HStack.new << UI::Button.new("Add")
        row.styled(:toolbar) << UI::Button.new("Save")
        row.children.first.id.should be_nil
        row.children.last.id.should eq("action:Save")
      end
    end
  end
end

describe UI::Toolbar do
  describe "#add_item" do
    it "retains the action callback" do
      bar = UI::Toolbar.new
      calls = [] of String
      bar.add_item("Add") { calls << "Add" }
      bar.items.first.action.try(&.call)
      calls.should eq(["Add"])
    end

    context "at the boundary" do
      it "accepts a one-character label" do
        bar = UI::Toolbar.new
        bar.add_item("+")
        bar.items.first.id.should eq("action:+")
      end
    end

    context "just past the boundary" do
      it "keeps an empty toolbar after a blank action" do
        bar = UI::Toolbar.new
        expect_raises(ArgumentError, "A toolbar action needs a label") { bar.add_item("") { } }
        bar.items.should be_empty
      end
    end
  end
end
