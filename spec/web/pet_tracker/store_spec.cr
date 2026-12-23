require "spec"
require "../../../samples/pet_tracker/store"

# Numeric equality alone accepts signed positions.
private class IndexedPetStore < PetTracker::Store
  def position_of(id : String) : UInt32?
    pet_position(id)
  end
end

describe PetTracker::Store do
  it "locates the first and last records and leaves a missing ID alone" do
    store = IndexedPetStore.new("03")
    store.position_of("1").should eq(0_u32)
    store.position_of("3").should eq(2_u32)
    store.position_of("4").should be_nil
    store.dispatch("toggle", "1")
    store.pets.first.adopted?.should be_true
    store.pets.last.adopted?.should be_false
    store.dispatch("toggle", "3")
    store.pets.last.adopted?.should be_true
    store.dispatch("toggle", "4")
    store.revision.should eq(2_u64)
  end

  it "persists 400 graphemes and refuses the next one in drafts and archives" do
    store = PetTracker::Store.new("06")
    notes = "é" * 198 + "e\u0301" * 201 + "👩🏽‍⚕️"
    store.dispatch("notes", notes)
    store.draft.notes.should eq(notes)
    store.dispatch("notes", notes + "🐈")
    store.draft.notes.should eq(notes)
    store.dispatch("save")
    store.page.should eq("list")
    restored = PetTracker::Store.new("07b", store.archive)
    restored.pets.last.notes.should eq(notes)
    restored.pets.last.notes += "🐈"
    expect_raises(ArgumentError, "Invalid archive") { PetTracker::Store.new("07b", restored.archive) }
  end

  it "round-trips a pre-rename file with the original name key" do
    original = File.read(File.join(__DIR__, "../../fixtures/pet_tracker_legacy.json"))
    store = PetTracker::Store.new("07a", original)
    store.pets.first.pet_name.should eq("Mochi")
    store.archive.should eq(original)
    store.pets.first.pet_name = "Scout"
    store.archive.should eq(original.sub("Mochi", "Scout"))
    PetTracker::Store.new("07a", store.archive).pets.first.pet_name.should eq("Scout")
    store.pets.first.pet_name = " "
    expect_raises(ArgumentError, "Invalid archive") { PetTracker::Store.new("07a", store.archive) }
  end

  describe "#initialize" do
    it "loads a saved pet even when its ID matches a removal fixture" do
      saved = [PetTracker::Pet.new(2_u32, "Scout", "Dog")].to_json
      store = PetTracker::Store.new("05b", saved)
      store.archive.should eq(saved)
      store.revision.should eq(0)
      store.notice.should be_empty
    end

    context "at the boundary" do
      it "uses saved records without opening or deleting a fixture ID" do
        saved = [PetTracker::Pet.new(9_u32, "Scout", "Rabbit", age: 12_u8, group: 99_u8, notes: "é" * 400, coordinator: "Eli")].to_json
        %w[01 02 03 04 05a 05b 06].each do |chapter|
          store = PetTracker::Store.new(chapter, saved)
          store.page.should eq("list")
          store.revision.should eq(0)
          store.draft.id.should eq(0)
          store.notice.should be_empty
          store.archive.should eq(saved)
          store.dispatch("open", "9")
          store.draft.pet_name.should eq("Scout")
        end
        PetTracker::Store.new("07a", saved).page.should eq("signin")
        PetTracker::Store.new("07b", saved).page.should eq("loading")
      end
    end

    context "just past the boundary" do
      {
        "blank name"          => PetTracker::Pet.new(1_u32, " ", "Cat"),
        "unknown species"     => PetTracker::Pet.new(1_u32, "Max", "Other"),
        "unknown coordinator" => PetTracker::Pet.new(1_u32, "Max", "Cat", coordinator: "Other"),
        "age below one"       => PetTracker::Pet.new(1_u32, "Max", "Cat", age: 0_u8),
        "age above twelve"    => PetTracker::Pet.new(1_u32, "Max", "Cat", age: 13_u8),
        "group below one"     => PetTracker::Pet.new(1_u32, "Max", "Cat", group: 0_u8),
        "group above 99"      => PetTracker::Pet.new(1_u32, "Max", "Cat", group: 100_u8),
        "401 characters"      => PetTracker::Pet.new(1_u32, "Max", "Cat", notes: "é" * 401),
      }.each do |reason, pet|
        it "refuses an archive with #{reason}" do
          expect_raises(ArgumentError, "Invalid archive") do
            PetTracker::Store.new("03", [pet].to_json)
          end
        end
      end

      it "refuses duplicate record IDs even when both records are valid" do
        pets = [PetTracker::Pet.new(1_u32, "Max", "Cat"), PetTracker::Pet.new(1_u32, "Pip", "Rabbit")]
        expect_raises(ArgumentError, "Invalid archive") { PetTracker::Store.new("03", pets.to_json) }
      end
    end
  end

  describe "#valid_submission?" do
    it "allows a valid edit without replacing the record" do
      store = PetTracker::Store.new("04")
      store.dispatch("name", "Scout")
      store.valid_submission?("save").should be_true
      store.pets.first.pet_name.should eq("Mochi")
    end

    context "at the boundary" do
      it "accepts a one-character draft and leaves the archive untouched" do
        store = PetTracker::Store.new("01")
        store.dispatch("add")
        store.dispatch("name", "X")
        store.valid_submission?("save").should be_true
        store.pets.should be_empty
        store.revision.should eq(0)
      end
    end

    context "just past the boundary" do
      it "checks credentials and the active draft without committing" do
        store = PetTracker::Store.new
        store.valid_submission?("").should be_false
        store.valid_submission?("save").should be_false
        store.valid_submission?("signin").should be_true
        store.dispatch("email", "")
        store.valid_submission?("signin").should be_false
        store.dispatch("email", "nora@fosternetwork.org")
        store.dispatch("password", "")
        store.valid_submission?("signin").should be_false
        store.dispatch("password", "goodhomes123")
        store.dispatch("signin")
        store.valid_submission?("signin").should be_false
        store.dispatch("loaded")
        before = store.archive
        store.dispatch("add")
        store.valid_submission?("save").should be_false
        store.dispatch("cancel")
        store.valid_submission?("save").should be_false
        store.dispatch("open", "1")
        store.valid_submission?("save").should be_true
        store.dispatch("name", " ")
        store.valid_submission?("save").should be_false
        store.archive.should eq(before)
        store.revision.should eq(0)
      end
    end
  end

  describe "#dispatch" do
    it "takes the demo passkey from failed sign-in through loading only once" do
      store = PetTracker::Store.new
      store.dispatch("password", "")
      store.dispatch("signin")
      store.error.should eq("Check your email and password.")
      store.dispatch("passkey")
      store.page.should eq("loading")
      store.error.should be_empty
      store.dispatch("loaded")
      store.dispatch("passkey")
      store.page.should eq("list")
    end

    it "keeps a removal notice until a recognized list action" do
      store = PetTracker::Store.new("05a")
      store.notice.should be_empty
      store.dispatch("confirm")
      store.notice.should eq("Rocky was removed.")
      store.dispatch("unknown")
      store.dispatch("")
      store.notice.should eq("Rocky was removed.")
      store.dispatch("search", "Pip")
      store.notice.should be_empty
    end

    it "requires the local account before loading the foster list" do
      store = PetTracker::Store.new
      store.dispatch("password", "")
      store.dispatch("signin")
      store.page.should eq("signin")
      store.error.should eq("Check your email and password.")
      store.dispatch("password", "goodhomes123")
      store.dispatch("signin")
      store.page.should eq("loading")
      store.dispatch("loaded")
      store.visible.map(&.pet_name).should eq(%w[Mochi Rocky])
    end

    it "validates, saves, edits and adopts a record, including after restart" do
      store = PetTracker::Store.new("01")
      store.dispatch("add")
      store.dispatch("save")
      store.error.should eq("Name is required.")
      store.pets.should be_empty
      store.dispatch("name", " Pip ")
      store.dispatch("species", "Rabbit")
      store.dispatch("save")
      store.pets.first.pet_name.should eq("Pip")
      store.dispatch("open", "1")
      store.dispatch("adopt")
      store.pets.first.adopted?.should be_false
      store.dispatch("save")
      PetTracker::Store.new("03", store.archive).pets.first.adopted?.should be_true
    end

    it "filters by status and case-insensitive text and ignores missing records" do
      store = PetTracker::Store.new("03")
      store.dispatch("filter", "1")
      store.visible.map(&.pet_name).should eq(%w[Mochi Pip])
      store.dispatch("search", "PI")
      store.visible.map(&.pet_name).should eq(["Pip"])
      store.dispatch("filter", "2")
      store.visible.should be_empty
      store.dispatch("open", "4")
      store.page.should eq("list")
    end

    it "removes only on confirmation and keeps IDs stable" do
      store = PetTracker::Store.new("03")
      store.dispatch("open", "2")
      store.dispatch("remove")
      store.page.should eq("confirm")
      store.pets.size.should eq(3)
      store.dispatch("cancel")
      store.dispatch("confirm")
      store.pets.size.should eq(3)
      store.dispatch("remove")
      store.dispatch("confirm")
      store.pets.map(&.id).should eq([1, 3])
      store.dispatch("add")
      store.dispatch("name", "Scout")
      store.dispatch("save")
      store.pets.last.id.should eq(4)
    end

    context "at the boundary" do
      it "accepts age and group one and clears the last note" do
        store = PetTracker::Store.new("06")
        store.dispatch("age", "2")
        store.draft.age.should eq(2)
        store.draft.group.should eq(2)
        store.draft.notes.should_not be_empty
        store.dispatch("age", "1")
        store.dispatch("group", "1")
        store.dispatch("notes", "")
        store.draft.age.should eq(1)
        store.draft.group.should eq(1)
        store.draft.notes.should eq("")
      end

      it "allows the last note, group, age and ID" do
        store = PetTracker::Store.new("06")
        store.dispatch("notes", "é" * 400)
        store.dispatch("age", "12")
        store.dispatch("group", "99")
        store.draft.notes.size.should eq(400)
        store.draft.age.should eq(12)
        store.draft.group.should eq(99)
        PetTracker::Pet.new(UInt32::MAX, "Max", "Cat").tag.should eq("#PT-4294967295")
      end
    end

    context "just past the boundary" do
      {"age" => ["", "-1", "0", "13"], "group" => ["", "-1", "0", "100"], "notes" => ["x" * 401], "species" => ["", "Other"]}.each do |field, values|
        it "ignores invalid #{field} without changing the draft" do
          store = PetTracker::Store.new("06")
          before = store.draft.to_json
          values.each do |value|
            store.dispatch(field, value)
            store.draft.to_json.should eq(before)
          end
        end
      end

      it "rejects an ID one above UInt32::MAX" do
        before = PetTracker::Store.new("06").draft.to_json
        expect_raises(JSON::ParseException, "Can't read UInt32 at line 1, column 7\n  parsing PetTracker::Pet#id at line 1, column 2") do
          PetTracker::Pet.from_json(before.sub("\"id\":3", "\"id\":4294967296"))
        end
      end

      it "refuses a zero ID in storage" do
        expect_raises(ArgumentError, "Invalid archive") do
          PetTracker::Store.new("03", [PetTracker::Pet.new(0_u32, "Max", "Cat")].to_json)
        end
      end

      it "cannot allocate another ID after the last legal ID" do
        store = PetTracker::Store.new("03", [PetTracker::Pet.new(UInt32::MAX, "Max", "Cat")].to_json)
        store.dispatch("add")
        store.page.should eq("list")
        store.pets.map(&.id).should eq([UInt32::MAX])
      end
    end

    it "preserves the adopted JSON key while account and adoption predicates change" do
      store = PetTracker::Store.new
      store.full?.should be_true
      store.revealed?.should be_false
      store.remember?.should be_true
      store.dispatch("eye")
      store.revealed?.should be_true
      store.dispatch("remember")
      store.remember?.should be_false
      store.dispatch("signin")
      store.dispatch("loaded")
      store.pets.first.adopted?.should be_false
      store.dispatch("toggle", "1")
      store.archive.should contain(%("adopted":true))
      restored = PetTracker::Store.new("03", store.archive)
      restored.full?.should be_false
      restored.pets.first.adopted?.should be_true
    end

    it "allocates the last UInt32 ID once and preserves the archive on exhaustion" do
      pets = [PetTracker::Pet.new(1_u32, "Cat", "Cat"), PetTracker::Pet.new(UInt32::MAX - 1, "Max", "Dog")]
      store = PetTracker::Store.new("03", pets.to_json)
      store.pets.first.id.should eq(1)
      store.dispatch("add")
      store.page.should eq("add")
      store.draft.id.should eq(UInt32::MAX)
      store.dispatch("name", "Last")
      store.dispatch("save")
      store.revision.should eq(1)
      saved = store.archive
      restored = PetTracker::Store.new("03", saved)
      restored.pets.last.id.should eq(UInt32::MAX)
      restored.dispatch("add")
      restored.page.should eq("list")
      restored.archive.should eq(saved)
      restored.revision.should eq(0)
    end

    {"filter" => ["-1", "3", ""], "open" => ["0", "999", ""], "toggle" => ["0", "999", ""]}.each do |action, values|
      it "preserves the removal notice on refused #{action} until the next accepted action" do
        store = PetTracker::Store.new("05b")
        archive = store.archive
        store.notice.should eq("Rocky was removed.")
        values.each do |value|
          store.dispatch(action, value)
          store.notice.should eq("Rocky was removed.")
          store.page.should eq("list")
          store.filter.should eq(0)
          store.archive.should eq(archive)
          store.revision.should eq(1)
        end
        store.dispatch(action, "1")
        store.notice.should be_empty
      end
    end

    it "cycles the coordinator on the draft and wraps after the last choice" do
      store = PetTracker::Store.new("01")
      store.dispatch("person")
      store.dispatch("add")
      store.draft.coordinator.should eq("Nora")
      %w[Rosa Eli Nora].each do |name|
        store.dispatch("person")
        store.draft.coordinator.should eq(name)
      end
      store.pets.should be_empty
    end

    it "changes the draft status only and discards edits on a valid tab change" do
      store = PetTracker::Store.new("07b")
      store.dispatch("loaded")
      store.dispatch("open", "1")
      store.draft.adopted?.should be_false
      store.dispatch("toggle", "2")
      store.draft.adopted?.should be_false
      store.dispatch("toggle", "1")
      store.draft.adopted?.should be_true
      store.pets.first.adopted?.should be_false
      store.dispatch("filter", "-1")
      store.page.should eq("edit")
      store.dispatch("filter", "3")
      store.page.should eq("edit")
      store.dispatch("filter")
      store.page.should eq("edit")
      store.dispatch("filter", "2")
      store.page.should eq("list")
      store.visible.map(&.pet_name).should eq(["Rocky"])
      store.revision.should eq(0)
    end
  end
end

{% if flag?(:macos) %}
  require "../../../samples/pet_tracker/bridge"

  describe PetTracker::Bridge do
    it "prepares the first card through the mounted C bridge and releases it on reset" do
      PetTracker::Bridge.connect(->(_action : UInt8*, _value : UInt8*) { nil })
      before = UI::CallbackRegistry.size
      empty = "".to_unsafe
      String.new(pet_event("start01".to_unsafe, empty)).should contain(%("archive":"[]"))
      pet_mount(false, 1280.0, false).null?.should be_false
      String.new(pet_event("add".to_unsafe, empty)).should contain(%("page":"add"))
      pet_event("name".to_unsafe, "Scout".to_unsafe)
      String.new(pet_event("validate".to_unsafe, "save".to_unsafe)).should eq("valid")
      String.new(pet_event("prepare_counts".to_unsafe, empty)).should be_empty
      callbacks = UI::CallbackRegistry.size
      String.new(pet_event("prepare_child".to_unsafe, empty)).should be_empty
      UI::CallbackRegistry.size.should be > callbacks
      saved = String.new(pet_event("save".to_unsafe, empty))
      saved.should contain(%("revision":1))
      saved.should contain("Scout")
      String.new(pet_event("insert_card".to_unsafe, empty)).should be_empty
      pet_reset
      UI::CallbackRegistry.size.should eq(before)
    end

    it "returns an error snapshot for either null C string and accepts the next event" do
      null = Pointer(UInt8).null
      empty = "".to_unsafe
      String.new(pet_event("start01".to_unsafe, empty)).should contain(%("archive":"[]"))
      [{null, empty}, {empty, null}, {null, null}].each do |action, value|
        snapshot = String.new(pet_event(action, value))
        snapshot.should contain(%("error":"Invalid event"))
        snapshot.should contain(%("page":"list"))
        snapshot.should contain(%("archive":"[]"))
      end
      pet_reset
      String.new(pet_event("add".to_unsafe, empty)).should contain(%("page":"add"))
    end

    describe ".update" do
      it "restores the prior records and page immediately after a refused disk change" do
        original = String.new(PetTracker::Bridge.update("start03", ""))
        changed = String.new(PetTracker::Bridge.update("toggle", "1"))
        changed.should contain(%("revision":1))
        String.new(PetTracker::Bridge.update("rollback", "")).should eq(original)
        PetTracker::Bridge.update("open", "1")
        confirmation = String.new(PetTracker::Bridge.update("remove", ""))
        String.new(PetTracker::Bridge.update("confirm", "")).should contain(%("revision":1))
        String.new(PetTracker::Bridge.update("rollback", "")).should eq(confirmation)
        String.new(PetTracker::Bridge.update("confirm", "")).should contain(%("revision":1))
        committed = String.new(PetTracker::Bridge.update("", ""))
        String.new(PetTracker::Bridge.update("rollback", "")).should eq(committed)
      end

      it "recovers from malformed JSON and invalid records without leaking the previous store" do
        saved = [PetTracker::Pet.new(9_u32, "Scout", "Cat")].to_json
        {"[", [PetTracker::Pet.new(0_u32, "Max", "Cat")].to_json}.each do |broken|
          String.new(PetTracker::Bridge.update("start03", saved)).should contain("Scout")
          snapshot = String.new(PetTracker::Bridge.update("start07a", broken))
          snapshot.should contain(%("page":"signin"))
          snapshot.should contain(%("archive":"[]"))
          snapshot.should contain(%("error":"Invalid archive"))
          String.new(PetTracker::Bridge.update("validate", "signin")).should eq("valid")
          String.new(PetTracker::Bridge.update("start03", saved)).should contain("Scout")
        end
      end
    end
  end
{% end %}
