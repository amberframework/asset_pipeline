require "spec"
require "../../samples/pet_tracker/screens"

describe PetTracker::Screens do
  describe "#pet_list" do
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

describe UI::View do
  it "leaves ordinary cards undecorated and accepts a folded actionable card" do
    plain = UI::Card.new
    plain.folded?.should be_false
    plain.on_tap.should be_nil
    state = false
    card = UI::Card.new(UI::Label.new("Open"), folded: true).identified("tap", "Open") { state = true }
    state.should be_false
    card.on_tap.not_nil!.call
    state.should be_true
    card.folded?.should be_true
  end

  it "keeps limits unsigned, allows the last character and rejects an oversized count" do
    area = UI::TextArea.new
    area.character_limit.should be_nil
    area.character_limit = UInt16::MAX
    area.character_limit.should eq(65_535)
    expect_raises(OverflowError) { area.character_limit = 65_536.to_u16 }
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
      grid.children[1].first.as(UI::Card).on_tap.not_nil!.call
      store.draft.name.should eq("Rocky")
      screen.build.should be_a(UI::NavigationStack)
      store.dispatch("back")
      store.page.should eq("list")
      store.visible.map(&.name).should eq(%w[Mochi Rocky Pip])
    end
  end
end
