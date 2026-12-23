require "json"

module PetTracker
  SPECIES = %w[Dog Cat Rabbit]
  PEOPLE  = %w[Nora Rosa Eli]
  NOTES   = "Curious Dutch rabbit arriving with a bonded littermate. Loves timothy hay and calm pens."

  class Pet
    include JSON::Serializable
    getter id : UInt32
    # Preserves archives written by earlier tutorial chapters.
    @[JSON::Field(key: "name")]
    property pet_name : String
    property species : String, notes : String, coordinator : String
    property? adopted : Bool
    property age : UInt8, group : UInt8

    def initialize(@id : UInt32, @pet_name : String, @species : String, @adopted : Bool = false, @age : UInt8 = 1_u8, @group : UInt8 = 1_u8, @notes : String = "", @coordinator : String = "Nora")
    end

    def tag : String
      "#PT-#{id.to_s.rjust(2, '0')}"
    end

    def status : String
      adopted? ? "Adopted" : "Looking for a home"
    end

    # Counts the same extended grapheme clusters as the native editor.
    def self.valid_notes?(text : String) : Bool
      text.each_grapheme.size <= 400
    end

    def valid? : Bool
      id > 0 && !pet_name.blank? && SPECIES.includes?(species) && PEOPLE.includes?(coordinator) &&
        (1..12).includes?(age) && (1..99).includes?(group) && Pet.valid_notes?(notes)
    end
  end

  # The chapter is only a starting point. All checkpoints and live input
  # follow the same actions and never mutate a saved pet until Save.
  class Store
    getter pets : Array(Pet)
    getter page = "list", error = "", notice = "", draft = Pet.new(0_u32, "", "Cat")
    getter search = "", filter = 0_u8
    getter? full : Bool = true
    getter email = "nora@fosternetwork.org", password = "goodhomes123"
    getter? revealed : Bool = false
    getter? remember : Bool = true
    getter revision = 0_u64

    def initialize(chapter : String = "07a", saved : String = "")
      @full = {"06", "07a", "07b"}.includes?(chapter)
      @page = "signin" if chapter == "07a"
      @page = "loading" if chapter == "07b"
      # Chapter actions refer to fixture IDs and must never edit a saved archive.
      unless saved.empty?
        @pets = Array(Pet).from_json(saved)
        raise ArgumentError.new("Invalid archive") unless @pets.all?(&.valid?) && @pets.uniq(&.id).size == @pets.size
        return
      end
      @pets = [Pet.new(1_u32, "Mochi", "Cat"), Pet.new(2_u32, "Rocky", "Dog", true)]
      load_fixture(chapter) unless chapter == "07a" || chapter == "07b"
    end

    private def load_fixture(chapter : String) : Nil
      case chapter
      when "01", "02"
        @pets.clear
        if chapter == "02"
          dispatch("add")
          dispatch("save")
        end
      when "06"
        dispatch("add")
        @draft = pip
      else
        @pets << pip
        case chapter
        when "04" then dispatch("open", "1")
        when "05a", "05b"
          dispatch("open", "2")
          dispatch("remove")
          dispatch("confirm") if chapter == "05b"
        end
      end
    end

    private def pip : Pet
      Pet.new(3_u32, "Pip", "Rabbit", false, 1_u8, 2_u8, NOTES, "Eli")
    end

    def visible : Array(Pet)
      query = search.strip.downcase
      pets.select do |pet|
        (filter == 0 || pet.adopted? == (filter == 2)) &&
          (pet.pet_name + " " + pet.species + " " + pet.tag).downcase.includes?(query)
      end
    end

    # Keeps the untrimmed draft and original records until the host has
    # replaced the file. Only record-changing actions need a checkpoint.
    def checkpoint : self
      previous = dup
      @pets = pets.dup
      @draft = draft.dup
      previous
    end

    def archive : String
      pets.to_json
    end

    def valid_submission?(key : String) : Bool
      case key
      when "signin" then page == "signin" && email == "nora@fosternetwork.org" && password == "goodhomes123"
      when "save"   then {"add", "edit"}.includes?(page) && draft.valid?
      else               false
      end
    end

    private def save : Nil
      @draft.pet_name = draft.pet_name.strip
      unless draft.valid?
        @error = "Name is required."
        return
      end
      if page == "edit"
        index = pets.index { |record| record.id == draft.id }
        return unless index
        pets[index] = draft.dup
      else
        pets << draft.dup
      end
      @filter = 0_u8
      @search = ""
      @revision += 1
      @page = "list"
      @error = ""
    end

    # Unknown events and actions for a different page are ignored.
    def dispatch(action : String, value : String = "") : Nil
      case page
      when "signin"
        signin_action(action, value)
      when "loading"
        @page = "list" if action == "loaded"
      when "list"
        list_action(action, value)
      when "confirm"
        if action == "cancel"
          @page = "edit"
        elsif action == "confirm"
          @pets.reject! { |record| record.id == draft.id }
          @notice = "#{draft.pet_name} was removed."
          @revision += 1
          @page = "list"
        end
      when "add", "edit"
        form_action(action, value)
      end
    end

    private def signin_action(action : String, value : String) : Nil
      case action
      when "email"    then @email = value
      when "password" then @password = value
      when "eye"      then @revealed = !revealed?
      when "remember" then @remember = !remember?
      when "signin", "passkey"
        if action == "passkey" || valid_submission?(action)
          @page = "loading"
          @error = ""
        else
          @error = "Check your email and password."
        end
      end
    end

    private def list_action(action : String, value : String) : Nil
      case action
      when "signout" then @page = "signin"
      when "search"  then @search = value
      when "filter"
        index = value.to_u8?
        return unless index && index <= 2
        @filter = index
      when "open", "toggle"
        position = pet_position(value)
        return unless position
        pet = @pets[position]
        if action == "toggle"
          updated = pet.dup
          updated.adopted = !pet.adopted?
          @pets[position] = updated
          @revision += 1
        else
          @draft = pet.dup
          @page = "edit"
        end
      when "add"
        highest = pets.max_of?(&.id) || 0_u32
        return if highest == UInt32::MAX
        @draft = Pet.new(highest + 1, "", "Cat")
        @page = "add"
      else
        return
      end
      @notice = ""
    end

    private def pet_position(value : String) : UInt32?
      return unless id = value.to_u32?
      position = @pets.index { |record| record.id == id }
      position.to_u32 if position
    end

    private def form_action(action : String, value : String) : Nil
      case action
      when "cancel", "back"
        @page = "list"
        @error = ""
      when "name"
        @draft.pet_name = value
        @error = "" unless value.blank?
      when "filter" then leave_with_filter(value)
      when "remove" then @page = "confirm" if page == "edit"
      when "save"   then save
      else
        edit_draft(action, value)
      end
    end

    private def leave_with_filter(value : String) : Nil
      return unless full? && page == "edit"
      index = value.to_u8?
      return unless index && index <= 2
      @page = "list"
      @error = ""
      list_action("filter", value)
    end

    private def edit_draft(action : String, value : String) : Nil
      case action
      when "species" then @draft.species = value if SPECIES.includes?(value)
      when "adopt"   then @draft.adopted = !draft.adopted?
      when "toggle"
        @draft.adopted = !draft.adopted? if page == "edit" && value.to_u32? == draft.id
      when "person" then @draft.coordinator = PEOPLE[((PEOPLE.index(draft.coordinator) || 0) + 1) % PEOPLE.size]
      else
        edit_details(action, value) if full?
      end
    end

    private def edit_details(action : String, value : String) : Nil
      if action == "notes"
        @draft.notes = value if Pet.valid_notes?(value)
      elsif number = value.to_u8?
        @draft.age = number if action == "age" && (1..12).includes?(number)
        @draft.group = number if action == "group" && (1..99).includes?(number)
      end
    end
  end
end
