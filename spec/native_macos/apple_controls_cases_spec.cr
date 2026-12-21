require "spec"
require "../../src/ui"

private def with_amber_renderer(&) : Nil
  renderer = UI::AppKit::Renderer.new
  renderer.design_tokens = UI::DesignTokens::Tokens.default.with_brand(UI::DesignTokens::Amber.new)
  yield renderer
end

describe "UI::Native::AppleControlInputs" do
  describe ".describe" do
    it "omits absent options and preserves empty and populated badges" do
      button = UI::Button.new("Pets")
      properties = UI::Native::AppleControlInputs.describe(button).properties
      properties.should_not contain(%("badge":))
      properties.should_not contain(":null")
      button.badge = ""
      UI::Native::AppleControlInputs.describe(button).properties.should contain(%("badge":""))
      button.badge = "3"
      UI::Native::AppleControlInputs.describe(button).properties.should contain(%("badge":"3"))
    end

    it "encodes unsigned grid and selection edges with the Swift wire keys" do
      grid = UI::Grid.new.gap(:section)
      grid.row_spacing = 9.0
      UI::Native::AppleControlInputs.describe(grid).properties.should contain(%("columns":0))
      grid.columns = Array.new(255) { UI::Grid::Column.new }
      json = UI::Native::AppleControlInputs.describe(grid).properties
      json.should contain(%("columns":255))
      json.should contain(%("rowSpacing":9))
      json.should contain(%("gap":6))
      grid.columns << UI::Grid::Column.new
      expect_raises(OverflowError, "Arithmetic overflow") { UI::Native::AppleControlInputs.describe(grid) }
      picker = UI::SegmentedControl.new
      UI::Native::AppleControlInputs.describe(picker).properties.should contain(%("index":0))
      picker.selected_index = 65_535
      UI::Native::AppleControlInputs.describe(picker).properties.should contain(%("index":65535))
      [-1, 65_536].each do |index|
        picker.selected_index = index
        expect_raises(OverflowError, "Arithmetic overflow") { UI::Native::AppleControlInputs.describe(picker) }
      end
    end

    it "projects each supported control and its native properties" do
      cases = {
        UI::Label.new("Hello")                              => %("text":"Hello"),
        UI::Image.new("cat.svg")                            => %("image":"cat.svg"),
        UI::Avatar.new(initials: "AB")                      => %("text":"AB"),
        UI::Skeleton.new                                    => %("style":),
        UI::Spacer.new(4.0)                                 => %("minimum":4),
        UI::Divider.new(:vertical)                          => %("vertical":true),
        UI::Button.new("Save")                              => %("text":"Save"),
        UI::IconButton.new("add")                           => %("icon":"add"),
        UI::TextField.new("Name")                           => %("placeholder":"Name"),
        UI::SecureField.new("Secret")                       => %("placeholder":"Secret"),
        UI::SearchField.new("Find")                         => %("placeholder":"Find"),
        UI::TextArea.new("Notes")                           => %("placeholder":"Notes"),
        UI::Slider.new(1, 12, 2)                            => %("maximum":12),
        UI::Stepper.new(1, 99, 3)                           => %("value":3),
        UI::Toggle.new("On", true)                          => %("checked":true),
        UI::SegmentedControl.new(["A", "B"], 1)             => %("index":1),
        UI::ConfirmationDialog.new("Remove")                => %("text":"Remove"),
        UI::VStack.new                                      => %("equal":false),
        UI::HStack.new                                      => %("equal":false),
        UI::ZStack.new                                      => %("spacing":0),
        UI::ScrollView.new                                  => %("vertical":true),
        UI::Sheet.new                                       => %("visible":false),
        UI::NavigationStack.new(UI::Label.new("A"), "Pets") => %("text":"Pets"),
        UI::NavigationSplitView.new                         => %("sidebar":),
        UI::Grid.new([UI::Grid::Column.new])                => %("columns":1),
        UI::Card.new(folded: true)                          => %("folded":true),
      } of UI::View => String
      cases.each do |view, property|
        properties = UI::Native::AppleControlInputs.describe(view).properties
        properties.should contain(%("kind":"#{view.class.name.split("::").last}"))
        properties.should contain(property)
      end
    end

    context "at the boundary" do
      it "keeps just the last selected tab and drops hidden or missing children" do
        last = UI::Label.new("Last")
        tabs = UI::TabView.new([UI::TabView::Tab.new("A"), UI::TabView::Tab.new("B", content: last)], 1)
        UI::Native::AppleControlInputs.describe(tabs).list_of_children.should eq([last])
        last.hidden = true
        UI::Native::AppleControlInputs.describe(tabs).list_of_children.should be_empty
        UI::Native::AppleControlInputs.describe(UI::Card.new).list_of_children.should be_empty
      end
    end

    context "just past the boundary" do
      it "rejects an unsupported view" do
        expect_raises(UI::RenderError, "Unsupported Apple control UI::ProgressView") do
          UI::Native::AppleControlInputs.describe(UI::ProgressView.new)
        end
      end
    end
  end
end

private def with_binding(view : UI::View, &) : Nil
  binding = UI::Native::AppleControlBinding.new(view, UI::Native::AppleControlInputs.describe(view))
  begin
    yield binding
  ensure
    UI::CallbackRegistry.unregister(binding.token) unless binding.token.zero?
    UI::CallbackRegistry.unregister(binding.secondary) unless binding.secondary.zero?
  end
end

describe "UI::Native::AppleControlBinding" do
  describe ".new" do
    it "registers string and numeric changes in their own slots" do
      text = ""
      with_binding(UI::TextField.new("Name") { |value| text = value }) do |binding|
        UI::CallbackRegistry.call_string(binding.token, "Pip")
        text.should eq("Pip")
      end
      age = 0.0
      with_binding(UI::Slider.new(1, 12, 1) { |value| age = value }) do |binding|
        UI::CallbackRegistry.call_float(binding.token, 12.0)
        age.should eq(12.0)
      end
    end

    context "at the boundary" do
      it "supports a cancel callback without a confirm callback" do
        dialog = UI::ConfirmationDialog.new("Delete")
        canceled = false
        dialog.on_cancel = -> { canceled = true; nil }
        with_binding(dialog) do |binding|
          binding.token.should eq(0_u64)
          UI::CallbackRegistry.call(binding.secondary)
          canceled.should be_true
        end
      end
    end

    context "just past the boundary" do
      it "does not allocate a token for a missing action" do
        before = UI::CallbackRegistry.size
        with_binding(UI::Card.new) do |binding|
          binding.token.should eq(0_u64)
          binding.secondary.should eq(0_u64)
          UI::CallbackRegistry.size.should_not be > before
        end
      end
    end
  end

  describe "#rebind" do
    it "redirects the live token and keeps its target after a refused replacement" do
      name = ""
      with_binding(UI::Button.new("A") { name = "A" }) do |binding|
        token = binding.token
        UI::CallbackRegistry.call(token)
        name.should eq("A")
        binding.rebind(UI::Button.new("B") { name = "B" }).should be_true
        binding.token.should eq(token)
        UI::CallbackRegistry.call(token)
        name.should eq("B")
        name = ""
        binding.rebind(UI::Button.new("C")).should be_false
        UI::CallbackRegistry.call(token)
        name.should eq("B")
      end
    end

    context "at the boundary" do
      it "accepts two absent slots" do
        with_binding(UI::Card.new) { |binding| binding.rebind(UI::Card.new).should be_true }
      end
    end

    context "just past the boundary" do
      it "rejects another kind or one extra callback slot" do
        with_binding(UI::ConfirmationDialog.new("A")) do |binding|
          binding.rebind(UI::Card.new).should be_false
          dialog = UI::ConfirmationDialog.new("B")
          dialog.on_cancel = -> { nil }
          binding.rebind(dialog).should be_false
          binding.secondary.should eq(0_u64)
        end
      end
    end
  end
end

describe "UI::Native::AppleControls" do
  describe "#visit" do
    it "mounts each public child once and releases each callback with the root" do
      with_amber_renderer do |renderer|
        before = UI::CallbackRegistry.size
        form = UI::VStack.new(alignment: :fill)
        form << UI::TextField.new("Name") { |_| }
        form << UI::SecureField.new("Password") { |_| }
        form << UI::SearchField.new("Find") { |_| }
        form << UI::TextArea.new("Notes") { |_| }
        form << UI::SegmentedControl.new(["One", "Two"], 1) { |_| }
        form << UI::Slider.new(1, 3, 2) { |_| }.tap(&.knob_icon=(:crystal))
        form << UI::Stepper.new(1, 2, 1) { |_| }
        form << UI::Toggle.new("Selected", true) { |_| }
        form << UI::Button.new("Save") { }
        form << UI::IconButton.new("add") { }
        form << UI::Skeleton.new
        sheet = UI::Card.new(form, folded: true).identified("form", "Test") { }
        native = renderer.render(sheet)
        native.handle.label.should eq("UI::Card")
        native.children.first.children.size.should eq(form.children.size)
        UI::CallbackRegistry.size.should eq(before + 11)
        native.teardown!
        native.torn_down?.should be_true
        UI::CallbackRegistry.size.should eq(before)
        native.teardown!
        UI::CallbackRegistry.size.should eq(before)
      end
    end

    context "at the boundary" do
      it "renders one visible child without requiring an action" do
        with_amber_renderer do |renderer|
          native = renderer.render(UI::VStack.new << UI::Label.new("Only child"))
          native.children.map(&.handle.label).should eq(["UI::Label"])
          native.teardown!
        end
      end
    end

    context "just past the boundary" do
      it "never registers callbacks for hidden children" do
        with_amber_renderer do |renderer|
          before = UI::CallbackRegistry.size
          button = UI::Button.new("Hidden") { }
          button.hidden = true
          native = renderer.render(UI::HStack.new << button)
          native.children.should be_empty
          UI::CallbackRegistry.size.should_not be > before
          native.teardown!
        end
      end
    end
  end
end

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

    context "at the boundary" do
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
    end

    context "just past the boundary" do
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
end
