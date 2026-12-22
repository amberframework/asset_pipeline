require "spec"
require "../../src/ui"

private def with_amber_renderer(&) : Nil
  renderer = UI::AppKit::Renderer.new
  renderer.design_tokens = UI::DesignTokens::Tokens.default.with_brand(UI::DesignTokens::Amber.new)
  yield renderer
end

describe "UI::Native::AppleControlInputs" do
  describe ".new" do
    it "keeps the projected children in display order" do
      children = [UI::Label.new("A"), UI::Label.new("B"), UI::Label.new("C")] of UI::View
      children[1].hidden = true
      inputs = UI::Native::AppleControlInputs.new("{}", children)
      inputs.list_of_children.should eq([children.first, children.last])
      inputs.native_index(2_u32).should eq(1_u32)
      children.size.should eq(3)
    end

    context "at the boundary" do
      it "keeps the only child" do
        child = UI::Label.new("First")
        inputs = UI::Native::AppleControlInputs.new("{}", [child] of UI::View)
        inputs.list_of_children.should eq([child])
        inputs.native_index(0_u32).should eq(0_u32)
      end
    end

    context "just past the boundary" do
      it "drops the last child when hidden" do
        hidden = UI::Label.new("Hidden").tap(&.hidden=(true))
        inputs = UI::Native::AppleControlInputs.new("{}", [hidden] of UI::View)
        inputs.list_of_children.should be_empty
        inputs.native_index(0_u32).should be_nil
      end
    end
  end

  describe "#native_index" do
    it "translates logical positions past a hidden sibling" do
      hidden = UI::Label.new("Hidden").tap(&.hidden=(true))
      visible = UI::Label.new("Visible")
      inputs = UI::Native::AppleControlInputs.describe(UI::VStack.new << hidden << visible)
      inputs.native_index(0_u32).should be_nil
      inputs.native_index(1_u32).should eq(0_u32)
      inputs.list_of_children.should eq([visible])
    end

    context "at the boundary" do
      it "maps the last visible slot directly" do
        inputs = UI::Native::AppleControlInputs.describe(UI::VStack.new << UI::Label.new("A"))
        inputs.native_index(0_u32).should eq(0_u32)
      end
    end

    context "just past the boundary" do
      it "skips missing slots and out-of-range paths" do
        inputs = UI::Native::AppleControlInputs.describe(UI::VStack.new)
        inputs.native_index(0_u32).should be_nil
        inputs.native_index(UInt32::MAX).should be_nil
      end
    end
  end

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

    it "uses the displayed label text after applying whitespace rules" do
      label = UI::Label.new("One   two")
      label.whitespace = UI::Whitespace::Collapse
      UI::Native::AppleControlInputs.describe(label).properties.should contain(%("text":"One two"))
    end

    it "omits missing icons, requires one per segment and refuses short and long lists" do
      picker = UI::SegmentedControl.new(["A", "B"])
      UI::Native::AppleControlInputs.describe(picker).properties.should_not contain(%("icons":))
      picker.segment_icons = [UI::Icon::Glyph::Paw, UI::Icon::Glyph::Cat]
      UI::Native::AppleControlInputs.describe(picker).properties.should contain(%("icons":["paw","cat"]))
      [1, 3].each do |size|
        picker.segment_icons = Array.new(size, UI::Icon::Glyph::Cat)
        expect_raises(ArgumentError, "Expected one icon per segment") { UI::Native::AppleControlInputs.describe(picker) }
      end
    end

    it "projects the first and last UInt16 tab indexes and rejects either overflow" do
      tabs = UI::TabView.new
      [0, 65_535].each do |index|
        tabs.selected_index = index
        inputs = UI::Native::AppleControlInputs.describe(tabs)
        inputs.properties.should contain(%("index":#{index}))
        inputs.list_of_children.should be_empty
      end
      [-1, 65_536].each do |index|
        tabs.selected_index = index
        expect_raises(OverflowError, "Arithmetic overflow") { UI::Native::AppleControlInputs.describe(tabs) }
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

  describe "#can_rebind?" do
    it "allows two empty action slots without registering a callback" do
      with_binding(UI::Card.new) do |binding|
        binding.can_rebind?(UI::Card.new).should be_true
        binding.token.should eq(0)
      end
    end

    context "at the boundary" do
      it "checks compatible slots without redirecting the callback" do
        label = ""
        with_binding(UI::Button.new("A") { label = "A" }) do |binding|
          binding.can_rebind?(UI::Button.new("B") { label = "B" }).should be_true
          UI::CallbackRegistry.call(binding.token)
          label.should eq("A")
        end
      end
    end

    context "just past the boundary" do
      it "rejects a missing action or a different class" do
        with_binding(UI::Button.new("A") { }) do |binding|
          binding.can_rebind?(UI::Button.new("A")).should be_false
          binding.can_rebind?(UI::Card.new).should be_false
        end
      end
    end
  end

  it "ignores nonfinite and overflowing segment callbacks before integer conversion" do
    index = -1
    with_binding(UI::SegmentedControl.new(["A"]) { |value| index = value }) do |binding|
      UI::CallbackRegistry.call_float(binding.token, 0.0)
      index.should eq(0)
      [Float64::NAN, Float64::INFINITY, -1.0, Int32::MAX.to_f + 1].each do |invalid|
        UI::CallbackRegistry.call_float(binding.token, invalid)
        index.should eq(0)
      end
      UI::CallbackRegistry.call_float(binding.token, Int32::MAX.to_f)
      index.should eq(Int32::MAX)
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
        native = renderer.full_remount(sheet)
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
          native = renderer.full_remount(UI::VStack.new << UI::Label.new("Only child"))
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
          native = renderer.full_remount(UI::HStack.new << button)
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

private def fixed_wrappers(child : UI::View) : Array(UI::View)
  [
    UI::Card.new(child),
    UI::ScrollView.new(child),
    UI::Sheet.new(child).tap(&.is_presented=(true)),
    UI::TabView.new([UI::TabView::Tab.new("A", content: child)]),
    UI::NavigationStack.new(child, "Title"),
    UI::NavigationSplitView.new(content: child),
    UI::ZStack.new << child,
  ] of UI::View
end

# Hold references across a failed patch to verify ownership independently of GC.
class UI::AppKit::TrackingAppleRenderer < UI::AppKit::Renderer
  getter mounts = [] of UI::NativeView

  def render_subtree(view : UI::View) : UI::NativeView
    super.tap { |native| mounts << native }
  end
end

describe UI::MountedScreen do
  describe "#update" do
    it "keeps the retired button's original callback when SwiftKit refuses the style change" do
      with_amber_renderer do |renderer|
        tapped = ""
        screen = UI::MountedScreen.new(renderer, UI::Button.new("A") { tapped = "old" })
        old = screen.native_view
        token = old.control_binding.try(&.token) || fail("Missing button token")
        UI::CallbackRegistry.call(token)
        tapped.should eq("old")
        patch = screen.update(UI::Button.new("B", style: :prominent) { tapped = "new" })
        patch.root_replaced?.should be_true
        old.torn_down?.should be_false
        tapped = ""
        UI::CallbackRegistry.call(token)
        tapped.should eq("old")
        UI::CallbackRegistry.call(screen.native_view.control_binding.try(&.token) || fail("Missing replacement"))
        tapped.should eq("new")
        screen.release_retired_views
        old.torn_down?.should be_true
        screen.teardown!
      end
    end

    context "just past the boundary" do
      it "disposes adopted and newly mounted siblings when a later keyed insertion raises" do
        renderer = UI::AppKit::TrackingAppleRenderer.new
        renderer.design_tokens = UI::DesignTokens::Tokens.default.with_brand(UI::DesignTokens::Amber.new)
        before = UI::CallbackRegistry.size
        screen = UI::MountedScreen.new(renderer, UI::VStack.new)
        root = screen.native_view
        screen.prepare_child(UI::Button.new("A") { }.identified("a"))
        renderer.mounts.first.torn_down?.should be_false
        UI::CallbackRegistry.size.should eq(before + 1)
        row = UI::VStack.new << UI::Button.new("A") { }.identified("a") << UI::Button.new("B") { }.identified("b")
        row << UI::SegmentedControl.new(["X"], -1).identified("bad")
        expect_raises(OverflowError, "Arithmetic overflow") { screen.update(row) }
        screen.needs_a_full_mount?.should be_true
        root.children.should be_empty
        renderer.mounts.size.should eq(2)
        renderer.mounts.all?(&.torn_down?).should be_true
        UI::CallbackRegistry.size.should eq(before)
        screen.update(UI::VStack.new).root_replaced?.should be_true
        screen.needs_a_full_mount?.should be_false
        screen.teardown!
        root.torn_down?.should be_true
      end

      it "releases an in-order replacement on failure without releasing the original child" do
        renderer = UI::AppKit::TrackingAppleRenderer.new
        renderer.design_tokens = UI::DesignTokens::Tokens.default.with_brand(UI::DesignTokens::Amber.new)
        before = UI::CallbackRegistry.size
        screen = UI::MountedScreen.new(renderer, UI::HStack.new << UI::Label.new("A") << UI::Label.new("B"))
        old = screen.native_view.children.first
        row = UI::HStack.new << UI::Button.new("A") { } << UI::SegmentedControl.new(["X"], -1)
        expect_raises(OverflowError, "Arithmetic overflow") { screen.update(row) }
        renderer.mounts.last.torn_down?.should be_true
        old.torn_down?.should be_false
        UI::CallbackRegistry.size.should eq(before)
        screen.teardown!
        old.torn_down?.should be_true
      end

      it "mounts each fixed wrapper once without replacing its retired child" do
        with_amber_renderer do |renderer|
          before = UI::CallbackRegistry.size
          original = fixed_wrappers(UI::Label.new("A"))
          changed = fixed_wrappers(UI::Button.new("B") { }.identified("b"))
          original.zip(changed) do |wrapper, replacement|
            screen = UI::MountedScreen.new(renderer, wrapper)
            root = screen.native_view
            old = root.children.first
            screen.prepare_child(UI::Button.new("B") { }.identified("b"))
            UI::CallbackRegistry.size.should eq(before + 1)
            patch = screen.update(replacement)
            patch.root_replaced?.should be_true
            patch.mounted_view_count.should eq(1)
            patch.removed_view_count.should eq(0)
            patch.patched_view_count.should eq(0)
            root.children.first.should be(old)
            old.torn_down?.should be_false
            UI::CallbackRegistry.size.should eq(before + 1)
            screen.release_retired_views
            old.torn_down?.should be_true
            screen.teardown!
            UI::CallbackRegistry.size.should eq(before)
          end
        end
      end

      it "discards a prepared button when the final callback slot is absent" do
        renderer = UI::AppKit::TrackingAppleRenderer.new
        renderer.design_tokens = UI::DesignTokens::Tokens.default.with_brand(UI::DesignTokens::Amber.new)
        before = UI::CallbackRegistry.size
        screen = UI::MountedScreen.new(renderer, UI::VStack.new)
        screen.prepare_child(UI::Button.new("A") { }.identified("a"))
        prepared = renderer.mounts.first
        prepared.torn_down?.should be_false
        UI::CallbackRegistry.size.should eq(before + 1)
        patch = screen.update(UI::VStack.new << UI::Button.new("A").identified("a"))
        patch.mounted_view_count.should eq(1)
        prepared.torn_down?.should be_true
        screen.native_view.children.first.should_not be(prepared)
        UI::CallbackRegistry.size.should eq(before)
        screen.teardown!
      end
    end

    context "at the boundary" do
      it "matches duplicate IDs by position when a sibling is appended" do
        with_amber_renderer do |renderer|
          row = UI::VStack.new << UI::Label.new("A").identified("x") << UI::Label.new("B").identified("x")
          screen = UI::MountedScreen.new(renderer, row)
          original = screen.native_view.children.dup
          next_row = UI::VStack.new << UI::Label.new("B").identified("x") << UI::Label.new("A").identified("x")
          patch = screen.update(next_row << UI::Label.new("C").identified("c"))
          patch.mounted_view_count.should eq(1)
          patch.patched_view_count.should eq(2)
          patch.removed_view_count.should eq(0)
          screen.native_view.children.first(2).should eq(original)
          screen.teardown!
          original.all?(&.torn_down?).should be_true
        end
      end
    end
  end
end

describe UI::MountedScreen do
  describe "#update" do
    it "dispatches branded grid changes using flat cell paths before deferred retirement" do
      with_amber_renderer do |renderer|
        grid = UI::Grid.new.identified("cards")
        grid.add_row([UI::Label.new("A").identified("a"), UI::Label.new("B").identified("b")] of UI::View)
        screen = renderer.mount(grid)
        removed, kept = screen.native_view.children
        calls = [] of String
        screen.on_patch("a") do |event|
          removed.torn_down?.should be_false
          event.stop_propagation
        end
        screen.on_patch("cards") { |event| calls << event.view_id }
        next_grid = UI::Grid.new.identified("cards")
        next_grid.add_row([UI::Label.new("New").identified("b"), UI::Label.new("C").identified("c")] of UI::View)
        summary = screen.update(next_grid)
        summary.events.map(&.kind).should eq([UI::PatchEvent::Kind::Removed, UI::PatchEvent::Kind::Moved, UI::PatchEvent::Kind::PropertyChanged, UI::PatchEvent::Kind::Inserted])
        calls.should eq(%w(b b c))
        screen.native_view.children.first.should be(kept)
        removed.torn_down?.should be_false
        UI::MainQueue.drain
        removed.torn_down?.should be_true
        screen.teardown!
      end
    end

    context "at the boundary" do
      it "emits one insertion when a prepared slot is adopted" do
        with_amber_renderer do |renderer|
          screen = renderer.mount(UI::VStack.new)
          screen.prepare_child(UI::Label.new("New").identified("card"))
          patch = screen.update(UI::VStack.new << UI::Label.new("New").identified("card"))
          patch.events.map(&.view_id).should eq(["card"])
          patch.mounted_view_count.should eq(0)
          screen.teardown!
        end
      end
    end

    context "just past the boundary" do
      it "keeps the old tree and emits nothing on invalid selection" do
        with_amber_renderer do |renderer|
          screen = renderer.mount(UI::SegmentedControl.new)
          calls = [] of String
          screen.on_patch { |event| calls << event.view_id }
          expect_raises(OverflowError, "Arithmetic overflow") { screen.update(UI::SegmentedControl.new(["a"], -1)) }
          calls.should be_empty
          screen.teardown!
        end
      end
    end
  end
end
