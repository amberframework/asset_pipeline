require "spec"
require "../../samples/pet_tracker/screens"

describe PetTracker::Screens do
  describe "#pet_list" do
    context "at the boundary" do
      it "accepts only one match" do
        store = PetTracker::Store.new("03")
        store.dispatch("search", "Mochi")
        screen = PetTracker::Screens.new(store, false)
        UI::Web::Renderer.new.render(screen.pet_list).should contain("Edit record")
      end
    end

    context "just past the boundary" do
      it "does not present a record for no match" do
        store = PetTracker::Store.new("03")
        store.dispatch("search", "Mochix")
        screen = PetTracker::Screens.new(store, false)
        UI::Web::Renderer.new.render(screen.pet_list).should_not contain("Edit record")
      end
    end

    it "uses a scroll view with a public grid and content-sized folded cards" do
      [true, false].each do |compact|
        screen = PetTracker::Screens.new(PetTracker::Store.new("03"), compact)
        stack = screen.pet_list.as(UI::ScrollView).content.as(UI::VStack)
        grid = stack.children.find(&.is_a?(UI::Grid)).as(UI::Grid)
        grid.column_count.should eq(compact ? 1 : 3)
        grid.children.flatten.size.should eq(3)
        card = grid.children.first.first.as(UI::Card)
        card.folded?.should be_true
        card.accessibility_label.should eq("Mochi")
        card.minimum_height.should be_nil
      end
    end
  end

  describe "#full_form" do
    context "at the boundary" do
      it "accepts the last valid group size" do
        store = PetTracker::Store.new("06")
        store.dispatch("group", "99")
        screen = PetTracker::Screens.new(store, false)
        UI::Web::Renderer.new.render(screen.full_form).should contain("99")
      end
    end

    context "just past the boundary" do
      it "does not present a record for an invalid size" do
        store = PetTracker::Store.new("06")
        store.dispatch("group", "100")
        screen = PetTracker::Screens.new(store, true)
        screen.full_form.should be_a(UI::VStack)
        store.draft.group.should_not eq(100)
      end
    end

    it "shares the real controls with the web renderer" do
      renderer = UI::Web::Renderer.new
      renderer.design_tokens = UI::DesignTokens::Tokens.default.with_brand(UI::DesignTokens::Amber.new)
      [true, false].each do |compact|
        html = renderer.render(PetTracker::Screens.new(PetTracker::Store.new("06"), compact).full_form)
        ["Pip", "Name", "Dog", "Rabbit", "Age", "Group size", "Notes", "Add a pet"].each do |word|
          html.should contain(word)
        end
      end
    end
  end
end

describe UI::Button do
  describe "#badge" do
    it "escapes the badge without changing the button label" do
      button = UI::Button.new("Pets")
      button.badge = "<3"
      button.label.should eq("Pets")
      UI::Web::Renderer.new.render(button).should contain("Pets<span>&lt;3</span>")
    end

    context "at the boundary" do
      it "renders a span for empty and populated badges" do
        renderer = UI::Web::Renderer.new
        button = UI::Button.new("Pets")
        button.badge = ""
        button.badge.should eq("")
        renderer.render(button).should contain("Pets<span></span>")
        button.badge = "3"
        button.badge.should eq("3")
        renderer.render(button).should contain("Pets<span>3</span>")
      end
    end

    context "just past the boundary" do
      it "omits the badge span when absent or cleared" do
        button = UI::Button.new("Pets")
        button.badge.should be_nil
        button.badge = "3"
        button.badge = nil
        UI::Web::Renderer.new.render(button).should contain("Pets</button>")
      end
    end
  end
end

describe UI::View do
  it "leaves ordinary cards undecorated and accepts a folded actionable card" do
    plain = UI::Card.new
    plain.folded?.should be_false
    plain.on_tap.should be_nil
    state = false
    card = UI::Card.new(UI::Label.new("Open"), folded: true).identified("tap", "Open") { state = true }
    state.should be_false
    if tap = card.on_tap
      tap.call
    else
      fail("Expected a tappable card")
    end
    state.should be_true
    card.folded?.should be_true
  end

  it "renders a zero or maximum character limit only beside helper text" do
    area = UI::TextArea.new
    renderer = UI::Web::Renderer.new
    renderer.design_tokens = UI::DesignTokens::Tokens.default.with_brand(UI::DesignTokens::Amber.new)
    area.character_limit = 0_u16
    area.character_limit.should eq(0_u16)
    renderer.render(area).should_not contain("0 / 0")
    area.helper_text = "Optional"
    renderer.render(area).should contain("Optional<span>0 / 0</span>")
    area.character_limit = UInt16::MAX
    area.text = "é"
    renderer.render(area).should contain("Optional<span>1 / 65535</span>")
    area.character_limit = nil
    renderer.render(area).should_not contain("1 /")
    expect_raises(OverflowError, "Arithmetic overflow") { area.character_limit = -1.to_u16 }
  end

  it "keeps limits unsigned, allows the last character and rejects an oversized count" do
    area = UI::TextArea.new
    area.character_limit.should be_nil
    area.character_limit = UInt16::MAX
    area.character_limit.should eq(65_535)
    expect_raises(OverflowError, "Arithmetic overflow") { area.character_limit = 65_536.to_u16 }
    area.helper_text = "Optional"
    area.helper_text.should eq("Optional")
  end

  it "accepts optional slider legends without changing its range" do
    range = UI::Slider.new(1, 12, 1)
    range.tick_labels.should be_empty
    range.tick_labels = ["1 yr", "12+ yrs"]
    range.tick_labels.last.should eq("12+ yrs")
    range.minimum.should eq(1)
    range.maximum.should eq(12)
  end

  it "renders one shared branded document for every chapter, including emphasized text and folds" do
    renderer = UI::Web::Renderer.new
    renderer.design_tokens = UI::DesignTokens::Tokens.default.with_brand(UI::DesignTokens::Amber.new)
    %w[01 02 03 04 05a 05b 06 07a 07b].each do |chapter|
      root = PetTracker::Screens.new(PetTracker::Store.new(chapter), false).build
      document = renderer.render_document(root, "Pet Tracker")
      document.should contain("data-ap-folded")
      document.should contain("Good homes.") if chapter == "03"
      document.should contain("Remove Rocky?") if chapter == "05a"
      document.should contain("aria-busy") if chapter == "07b"
    end
  end
end

describe PetTracker::Screens do
  describe "#build" do
    context "at the boundary" do
      it "accepts an empty account" do
        screen = PetTracker::Screens.new(PetTracker::Store.new("01"), true)
        UI::Web::Renderer.new.render(screen.build).should contain("Add your first pet")
      end
    end

    context "just past the boundary" do
      it "does not present a record for a missing record" do
        store = PetTracker::Store.new("01")
        store.dispatch("open", "1")
        screen = PetTracker::Screens.new(store, false)
        UI::Web::Renderer.new.render(screen.build).should_not contain("Save changes")
      end
    end

    it "reflows fields and cards without losing the Mac sidebar at a narrow measure" do
      screen = PetTracker::Screens.new(PetTracker::Store.new("03"), false, narrow: true)
      screen.build.should be_a(UI::NavigationSplitView)
      list = screen.pet_list.as(UI::ScrollView).content.as(UI::VStack)
      grid = list.children.find(&.is_a?(UI::Grid)).as(UI::Grid)
      grid.column_count.should eq(1)
      grid.row_count.should eq(3)
      form = PetTracker::Screens.new(PetTracker::Store.new("06"), false, narrow: true)
      stack = form.full_form.as(UI::VStack)
      fields = stack.children.first.as(UI::ScrollView).content.as(UI::VStack)
      fields.children.count(&.is_a?(UI::Card)).should eq(7)
    end

    it "connects the public card callback to the chosen record, then returns to the same list" do
      store = PetTracker::Store.new("03")
      screen = PetTracker::Screens.new(store, true)
      list = screen.pet_list.as(UI::ScrollView).content.as(UI::VStack)
      grid = list.children.find(&.is_a?(UI::Grid)).as(UI::Grid)
      store.page.should eq("list")
      card = grid.children[1].first.as?(UI::Card) || fail("Missing second card")
      if tap = card.on_tap
        tap.call
      else
        fail("Expected a tappable card")
      end
      store.draft.name.should eq("Rocky")
      screen.build.should be_a(UI::NavigationStack)
      store.dispatch("back")
      store.page.should eq("list")
      store.visible.map(&.name).should eq(%w[Mochi Rocky Pip])
    end

    it "preserves equal columns, selected segments, vector buttons and custom knobs in HTML" do
      renderer = UI::Web::Renderer.new
      renderer.design_tokens = UI::DesignTokens::Tokens.default.with_brand(UI::DesignTokens::Amber.new)
      screen = PetTracker::Screens.new(PetTracker::Store.new("03"), false)
      html = renderer.render(screen.build)
      html.should contain("data-ap-equal")
      html.should contain(%(aria-pressed="true"))
      html.should contain("ap-icon-chevron-down")
      html.should_not contain(">chevron-down<")
      form = PetTracker::Screens.new(PetTracker::Store.new("06"), false)
      renderer.render(form.build).should contain(%(data-ap-knob="crystal"))
    end

    it "preserves the navigation role, destructive actions and dark portraits on the web" do
      renderer = UI::Web::Renderer.new
      renderer.design_tokens = UI::DesignTokens::Tokens.default.with_brand(UI::DesignTokens::Amber.new)
      screen = PetTracker::Screens.new(PetTracker::Store.new("04"), false)
      html = renderer.render(screen.build)
      html.should contain(%(data-ap-role="Navigation"))
      html.should contain(%(data-ap-destructive=""))
      html.should contain("cat-dark.svg")
      html.should_not contain("dog-dark.svg")
    end

    it "keeps field errors, legends and note limits with the right field on the web" do
      renderer = UI::Web::Renderer.new
      renderer.design_tokens = UI::DesignTokens::Tokens.default.with_brand(UI::DesignTokens::Amber.new)
      error = renderer.render(PetTracker::Screens.new(PetTracker::Store.new("02"), false).build)
      error.should contain(%(aria-invalid="true"))
      error.should_not contain("12+ yrs")
      full = renderer.render(PetTracker::Screens.new(PetTracker::Store.new("06"), false).build)
      full.should_not contain(%(aria-invalid="true"))
      full.should contain("12+ yrs")
      full.should contain("Bonded pair")
      full.should contain("#{PetTracker::NOTES.size} / 400")
    end

    it "identifies the destructive dialog on the web without decorating a plain confirmation" do
      renderer = UI::Web::Renderer.new
      renderer.design_tokens = UI::DesignTokens::Tokens.default.with_brand(UI::DesignTokens::Amber.new)
      screen = PetTracker::Screens.new(PetTracker::Store.new("05a"), false)
      dialog = renderer.render(screen.build).partition(%(role="alertdialog")).last
      dialog.should contain("ap-icon-warning")
      dialog.should contain(">#PT-02<")
      dialog.should contain(%(aria-label="Remove Rocky?"))
      plain = renderer.render(UI::ConfirmationDialog.new("Continue?"))
      plain.should_not contain("ap-icon-warning")
      plain.should_not contain("#PT-02")
    end

    it "reserves a separate badge, name, identifier and action on every loading card" do
      renderer = UI::Web::Renderer.new
      renderer.design_tokens = UI::DesignTokens::Tokens.default.with_brand(UI::DesignTokens::Amber.new)
      [false, true].each do |compact|
        screen = PetTracker::Screens.new(PetTracker::Store.new("07b"), compact)
        html = renderer.render(screen.pet_list)
        html.scan(/data-ap-view="Skeleton"/).size.should eq(compact ? 21 : 27)
      end
    end
  end
end

describe PetTracker::Screens do
  describe "#draft_card" do
    it "prepares and saves the first card with no visible predecessor" do
      empty = PetTracker::Store.new("03", "[]")
      search = PetTracker::Store.new("03")
      search.dispatch("search", "Ziggy")
      filtered = PetTracker::Store.new("05b")
      filtered.dispatch("filter", "2")
      [PetTracker::Store.new("01"), empty, search, filtered].each do |store|
        store.visible.should be_empty
        count = store.pets.size
        store.dispatch("add")
        store.dispatch("name", "Ziggy")
        store.valid_submission?("save").should be_true
        card = PetTracker::Screens.new(store, false).draft_card
        card.id.should eq("open:#{store.draft.id}")
        store.pets.size.should eq(count)
        store.dispatch("save")
        store.visible.last.name.should eq("Ziggy")
        store.pets.size.should eq(count + 1)
      end
    end

    it "mounts a named draft without its edit row" do
      screen = PetTracker::Screens.new(PetTracker::Store.new("06"), false)
      html = UI::Web::Renderer.new.render(screen.draft_card)
      html.should contain("Pip")
      html.should_not contain("Edit record")
    end

    context "at the boundary" do
      it "adds the last record's edit row only after the card fits" do
        store = PetTracker::Store.new("06")
        store.dispatch("save")
        screen = PetTracker::Screens.new(store, false)
        renderer = UI::Web::Renderer.new
        pending = renderer.render(screen.pet_list(defer_actions_for: 3_u32))
        pending.should contain("edit:2")
        pending.should_not contain("edit:3")
        renderer.render(screen.pet_list).should contain("edit:3")
      end
    end

    context "just past the boundary" do
      it "keeps all edit rows for a missing record" do
        screen = PetTracker::Screens.new(PetTracker::Store.new("03"), false)
        renderer = UI::Web::Renderer.new
        past = renderer.render(screen.pet_list(defer_actions_for: 4_u32))
        past.should contain("edit:3")
        past.should_not contain("edit:4")
        before = renderer.render(screen.pet_list(defer_actions_for: 0_u32))
        before.should contain("edit:1")
        before.should_not contain("edit:0")
      end
    end
  end
end

private def form_control(view : UI::View, id : String) : UI::View?
  return view if view.id == id
  case view
  when UI::VStack, UI::HStack
    view.children.each do |child|
      if found = form_control(child, id)
        return found
      end
    end
  when UI::ScrollView, UI::Card
    if content = view.content
      return form_control(content, id)
    end
  end
  nil
end

describe PetTracker::Screens do
  describe "#route" do
    it "applies a rounded age from the visible form without saving the draft" do
      store = PetTracker::Store.new("06")
      form = PetTracker::Screens.new(store, true).route
      age = form_control(form, "age").as?(UI::Slider).try(&.on_change) || fail("Missing slider")
      age.call(2.75)
      store.draft.age.should eq(3)
      store.revision.should eq(0)
    end

    context "at the boundary" do
      {"add", "edit"}.each do |page|
        it "rounds finite inputs and ignores invalid ages and groups on #{page}" do
          store = PetTracker::Store.new("06")
          if page == "edit"
            store.dispatch("back")
            store.dispatch("open", "1")
          end
          form = PetTracker::Screens.new(store, true).route
          age = form_control(form, "age").as?(UI::Slider).try(&.on_change) || fail("Missing slider")
          group = form_control(form, "group").as?(UI::Stepper).try(&.on_change) || fail("Missing stepper")
          age.call(11.9)
          group.call(98.9)
          store.draft.age.should eq(12)
          store.draft.group.should eq(99)
          [Float64::NAN, Float64::INFINITY, -Float64::INFINITY, Float64::MAX, -1.0, 0.0, 256.0].each do |invalid|
            age.call(invalid)
            group.call(invalid)
            store.draft.age.should eq(12)
            store.draft.group.should eq(99)
          end
          age.call(1.0)
          group.call(1.0)
          age.call(13.0)
          group.call(100.0)
          store.draft.age.should eq(1)
          store.draft.group.should eq(1)
        end
      end
    end

    context "just past the boundary" do
      it "rejects negative and missing species without wrapping to the last choice" do
        store = PetTracker::Store.new("06")
        form = PetTracker::Screens.new(store, true).route
        change = form_control(form, "species").as?(UI::SegmentedControl).try(&.on_change) || fail("Missing picker")
        change.call(0)
        store.draft.species.should eq("Dog")
        [-1, 3, Int32::MAX].each do |index|
          change.call(index)
          store.draft.species.should_not eq("Rabbit")
          store.draft.species.should eq("Dog")
        end
        change.call(2)
        store.draft.species.should eq("Rabbit")
      end
    end
  end
end

describe "Pet Tracker patches" do
  describe "#update" do
    it "changes status, filters keyed cards and inserts the saved draft" do
      store = PetTracker::Store.new("03")
      screens = PetTracker::Screens.new(store, false)
      screen = UI::Web::Renderer.new.mount(screens.pet_list)
      seen = [] of String
      screen.on_patch("cards") { |event| seen << event.view_id }
      store.dispatch("toggle", "1")
      adopted = screen.update(screens.pet_list).events.select { |event| event.view_id == "toggle:1" }
      adopted.size.should eq(1)
      adopted.first.property_name.should eq("label")
      adopted.first.old_value.should eq("Looking for a home")
      adopted.first.new_value.should eq("Adopted")
      seen.should contain("toggle:1")
      store.dispatch("filter", "1")
      filtered = screen.update(screens.pet_list).events
      filtered.any? { |event| event.kind.removed? && event.view_id == "open:1" }.should be_true
      filtered.any?(&.kind.moved?).should be_true
      store.dispatch("add")
      store.dispatch("name", "Olive")
      store.dispatch("save")
      saved = screen.update(screens.pet_list).events
      saved.count { |event| event.kind.inserted? && event.view_id == "open:4" }.should eq(1)
      screen.update(screens.pet_list).events.should be_empty
    end

    context "at the boundary" do
      it "removes the last visible card group" do
        store = PetTracker::Store.new("03")
        screens = PetTracker::Screens.new(store, true)
        screen = UI::Web::Renderer.new.mount(screens.pet_list)
        store.dispatch("search", "No such pet")
        screen.update(screens.pet_list).events.any? { |e| e.kind.removed? && e.view_id == "cards" }.should be_true
      end
    end

    context "just past the boundary" do
      it "ignores a missing pet and the first invalid filter" do
        store = PetTracker::Store.new("03")
        screens = PetTracker::Screens.new(store, true)
        screen = UI::Web::Renderer.new.mount(screens.pet_list)
        store.dispatch("toggle", "4")
        store.dispatch("filter", "3")
        screen.update(screens.pet_list).events.should be_empty
      end
    end
  end
end
