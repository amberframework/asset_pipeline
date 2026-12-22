require "spec"
require "../../../src/ui"

private def patch_list(*keys : String) : UI::View
  list = UI::VStack.new.identified("list")
  keys.each { |key| list << UI::Label.new(key).identified(key) }
  UI::ScrollView.new(list).identified("shell")
end

describe UI::PatchEvent do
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
