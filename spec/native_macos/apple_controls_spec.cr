require "spec"
require "../../src/ui"

{% if flag?(:macos) %}
  require "./apple_controls_cases_spec"

  describe UI::MountedScreen do
    describe "#update" do
      it "moves keyed cards, rebinds the surviving tap and retires only the removed token" do
        with_amber_renderer do |renderer|
          before = UI::CallbackRegistry.size
          action = ""
          first = UI::Card.new(UI::Label.new("A")).identified("a", "A") { action = "first" }
          last = UI::Card.new(UI::Label.new("B")).identified("b", "B") { action = "old" }
          initial = UI::Grid.new([UI::Grid::Column.new, UI::Grid::Column.new])
          initial.add_row([first, last] of UI::View)
          screen = UI::MountedScreen.new(renderer, initial)
          root = screen.native_view
          removed = root.children.first
          survivor = root.children.last
          token = survivor.control_binding.try(&.token) || fail("missing card binding")
          UI::CallbackRegistry.call(token)
          action.should eq("old")
          UI::CallbackRegistry.size.should eq(before + 2)
          filtered = UI::Grid.new(initial.columns)
          filtered.add_row([UI::Card.new(UI::Label.new("Updated")).identified("b", "B") { action = "new" }] of UI::View)
          patch = screen.update(filtered)
          patch.root_replaced?.should be_false
          patch.removed_view_count.should eq(1)
          root.children.first.same?(survivor).should be_true
          removed.torn_down?.should be_false
          UI::CallbackRegistry.call(token)
          action.should eq("new")
          screen.release_retired_views
          removed.torn_down?.should be_true
          UI::CallbackRegistry.size.should eq(before + 1)
          screen.update(UI::Grid.new(initial.columns))
          root.children.should be_empty
          screen.release_retired_views
          survivor.torn_down?.should be_true
          action = "released"
          UI::CallbackRegistry.call(token)
          action.should eq("released")
          UI::CallbackRegistry.size.should eq(before)
          screen.teardown!
        end
      end

      it "consumes one prepared card at the matching insertion and releases stale or unused bindings" do
        with_amber_renderer do |renderer|
          before = UI::CallbackRegistry.size
          screen = UI::MountedScreen.new(renderer, UI::VStack.new)
          root = screen.native_view
          action = ""
          expect_raises(ArgumentError, "A prepared child needs an id") { screen.prepare_child(UI::Button.new("Missing")) }
          expect_raises(ArgumentError, "A prepared child needs an id") { screen.prepare_child(UI::Button.new("Empty").identified("")) }
          screen.prepare_child(UI::Button.new("Old") { }.identified("old"))
          UI::CallbackRegistry.size.should eq(before + 1)
          screen.prepare_child(UI::Button.new("New") { action = "draft" }.identified("a"))
          root.children.should be_empty
          UI::CallbackRegistry.size.should eq(before + 1)
          patch = screen.update(UI::VStack.new << UI::Button.new("New") { action = "saved" }.identified("a"))
          patch.mounted_view_count.should eq(0)
          root.children.size.should eq(1)
          saved = root.children.first
          token = saved.control_binding.try(&.token) || fail("missing saved binding")
          UI::CallbackRegistry.call(token)
          action.should eq("saved")
          screen.prepare_child(UI::Button.new("Unused") { }.identified("other"))
          UI::CallbackRegistry.size.should eq(before + 2)
          screen.update(UI::VStack.new << UI::Button.new("New") { }.identified("a"))
          UI::CallbackRegistry.size.should eq(before + 1)
          root.children.first.same?(saved).should be_true
          screen.prepare_child(UI::Button.new("Last") { }.identified("last"))
          screen.teardown!
          UI::CallbackRegistry.size.should eq(before)
        end
      end

      it "replaces a button when the callback disappears and skips a hidden replacement" do
        with_amber_renderer do |renderer|
          original = UI::Button.new("Continue") { }
          screen = UI::MountedScreen.new(renderer, UI::VStack.new << original)
          first = screen.native_view.children.first
          disabled = UI::Button.new("Continue")
          screen.update(UI::VStack.new << disabled)
          screen.native_view.children.first.same?(first).should be_false
          hidden = UI::Button.new("Continue")
          hidden.hidden = true
          screen.update(UI::VStack.new << hidden)
          screen.native_view.children.should be_empty
          screen.teardown!
          first.torn_down?.should be_true
        end
      end
    end
  end
{% end %}
