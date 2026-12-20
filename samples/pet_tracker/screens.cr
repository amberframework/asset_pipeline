require "../../src/ui"
require "./store"
require "./list"
require "./form"
require "./chapters"

module PetTracker
  class Screens
    FILTERS = ["All pets", "Looking for a home", "Adopted"]
    SHORT   = %w[All Looking Adopted]
    SYMBOLS = [UI::Icon::Glyph::Paw, UI::Icon::Glyph::Home, UI::Icon::Glyph::Heart]
    ANIMALS = [UI::Icon::Glyph::Dog, UI::Icon::Glyph::Cat, UI::Icon::Glyph::Rabbit]

    def initialize(@store : Store, @compact : Bool, @notify : Proc(String, String, Nil)? = nil, *, @narrow = false)
    end

    private def send(action : String, value = "") : Nil
      if notify = @notify
        notify.call(action, value.to_s)
      else
        @store.dispatch(action, value.to_s)
      end
    end

    def build : UI::View
      return sign_in if @store.page == "signin"
      screen = case @store.page
               when "add"  then @store.full ? full_form : basic_form
               when "edit" then edit_form
               else             pet_list
               end
      if @compact
        root = compact_navigation(screen)
      else
        sheet = UI::Card.new(screen, folded: true).styled(:sheet)
        root = UI::NavigationSplitView.new(sidebar, sheet)
      end
      return confirmation(root) if @store.page == "confirm"
      root
    end

    private def compact_navigation(screen)
      if @store.page == "add"
        return UI::Sheet.new(screen).tap { |s| s.is_presented = true }
      elsif @store.page == "edit"
        return UI::NavigationStack.new(screen, @store.draft.name).tap { |n| n.shows_navigation_bar = false }
      end
      tabs = ["All pets", "Looking", "Adopted"].map_with_index do |label, i|
        UI::TabView::Tab.new(label, UI::Icon.new(SYMBOLS[i]).sprite_name, screen)
      end
      content = UI::TabView.new(tabs, @store.filter.to_i) { |index| send("filter", index) }
      bar = UI::HStack.new.styled(:navigation)
      bar << UI::Label.new("Pet ", emphasis: "Tracker").styled(:brand)
      bar << UI::Spacer.new << UI::IconButton.new("add") { send("add") }.identified("add", "Add a pet")
      navigation = UI::NavigationStack.new(UI::VStack.new(alignment: :fill).gap(:none) << bar << content)
      navigation.shows_navigation_bar = false
      navigation
    end

    private def counts
      pets = @store.pets
      adopted = pets.count(&.adopted)
      [pets.size, pets.size - adopted, adopted]
    end

    private def sidebar
      side = UI::VStack.new(alignment: :fill).styled(:sidebar).gap(:tight)
      brand = UI::VStack.new.gap(:tight)
      brand << UI::Image.new("mark.svg").styled(:emblem)
      brand << UI::Label.new("Pet Tracker").styled(:brand).tap { |label| label.text_alignment = :center }
      brand << UI::Label.new("Small records. Good homes.").styled(:accent).tap { |label| label.text_alignment = :center }
      side << brand << UI::Divider.new
      FILTERS.each_with_index do |text, i|
        item = UI::Button.new(text, style: :borderless, symbol: UI::Icon.new(SYMBOLS[i]).sprite_name) { send("filter", i) }
        item.badge = @store.page == "loading" ? "…" : counts[i].to_s
        item.styled(:selected) if @store.filter == i
        side << item.identified("filter:#{i}", text)
      end
      side << UI::Spacer.new << profile
    end

    private def profile
      name = UI::VStack.new(alignment: :leading).gap(:none)
      name << UI::Label.new("Nora") << UI::Label.new("Foster lead").styled(:subtitle)
      row = UI::HStack.new << UI::Avatar.new(initials: "N") << name << UI::Spacer.new
      row << UI::IconButton.new("chevron-down") { send("signout") }.identified("signout", "Sign out") unless @store.page == "signin"
      UI::Card.new(row).styled(:profile)
    end

    private def title(kicker, first, accent, summary)
      block = UI::VStack.new(alignment: :leading).gap(:tight)
      block << UI::Label.new(kicker).styled(:eyebrow)
      block << UI::Label.new(first, emphasis: accent).styled(:display)
      block << UI::Label.new(summary).styled(:subtitle)
    end

    private def heading
      copy = title("FOSTER NETWORK", "Small records. ", "Good homes.", "Track the animals moving through the foster network.")
      UI::HStack.new(alignment: :bottom) << copy << UI::Spacer.new << add_button
    end

    private def add_button
      UI::Button.new("Add a pet", style: :prominent, symbol: "add") { send("add") }.identified("add", "Add a pet")
    end

    private def list_tools
      (@compact || @narrow) ? fill_tools(UI::VStack.new(alignment: :fill)) : fill_tools(UI::HStack.new)
    end

    private def fill_tools(tools)
      if @compact && @store.pets.empty?
        tools << UI::Label.new("Small records. ", emphasis: "Good homes.").styled(:brand)
        tools << UI::Label.new("Track the animals moving through the foster network.").styled(:subtitle)
      end
      search = UI::SearchField.new("Search pets…") { |text| send("search", text) }.identified("search", "Search pets")
      search.text = @store.search
      tools << search if @compact && !@store.pets.empty?
      if @store.page == "loading"
        tools << (UI::HStack.new << UI::Skeleton.new(:block) << UI::Skeleton.new(:block) << UI::Skeleton.new(:block))
      else
        labels = (@compact ? SHORT : FILTERS).map_with_index { |t, i| @compact && @store.pets.empty? && i > 0 ? t : "#{t} (#{counts[i]})" }
        picker = UI::SegmentedControl.new(labels, @store.filter.to_i) { |index| send("filter", index) }
        picker.segment_icons = SYMBOLS unless @compact
        tools << picker.identified("filter", "Filter pets")
      end
      unless @compact || @store.pets.empty?
        tools << UI::Spacer.new unless @narrow
        tools << search
      end
      tools
    end

    private def totals
      return summaries(UI::VStack.new(alignment: :fill)) if @narrow
      row = UI::HStack.new
      row.fill_equally = true
      summaries(row)
    end

    private def summaries(row)
      FILTERS.each_with_index do |label, i|
        stat = UI::HStack.new << UI::Label.new(label, glyph: SYMBOLS[i]) << UI::Spacer.new
        stat << UI::Label.new(counts[i].to_s).styled(:title)
        row << UI::Card.new(stat).styled(:summary)
      end
      row
    end

    private def portrait(pet)
      UI::Image.new("#{pet.species.downcase}.svg").styled(:portrait).identified("portrait:#{pet.id}", pet.name)
    end

    private def avatar(pet)
      UI::Avatar.new("#{pet.species.downcase}.svg").styled(:thumbnail).identified("avatar:#{pet.id}", pet.name)
    end

    private def species_label(pet)
      UI::Label.new(pet.species, glyph: ANIMALS[SPECIES.index(pet.species) || 0]).styled(:accent)
    end

    private def identifier(pet)
      UI::Label.new(pet.tag).styled(:identifier)
    end

    private def status(pet)
      badge = UI::Button.new(pet.status) { send("toggle", pet.id) }.identified("toggle:#{pet.id}", pet.status)
      pet.adopted ? badge.styled(:positive_status) : badge.styled(:status)
    end

    private def form_heading
      title("NEW PET", "Add a ", "pet", "Record name, species, age, group size, and care notes.")
    end

    private def field(label : String, icon : UI::Icon::Glyph, control : UI::View, value : String? = nil) : UI::View
      caption = UI::HStack.new << UI::Label.new(label, glyph: icon).styled(:caption)
      caption << UI::Spacer.new << UI::Label.new(value) if value
      UI::VStack.new(alignment: :fill).gap(:tight) << caption << control
    end

    private def name_field(pet)
      placeholder = @compact ? "Enter pet name" : "Enter pet name (for example, Mochi)"
      input = UI::TextField.new(placeholder, text: pet.name) { |name| send("name", name) }
      input.styled(:selected) if @store.page == "add"
      input.error_message = @store.error unless @store.error.empty?
      field("Name", :paw, input.identified("name", "Name"))
    end

    private def species_picker(pet)
      index = SPECIES.index(pet.species) || 0
      picker = UI::SegmentedControl.new(SPECIES, index) { |n| send("species", SPECIES[n]) }
      picker.segment_icons = ANIMALS
      field("Species", ANIMALS[index], picker.identified("species", "Species"))
    end

    private def panel(content : UI::View) : UI::View
      UI::Card.new(content).styled(:panel).tap { |card| card.expand_vertical = content.expand_vertical }
    end

    private def adoption(pet) : UI::View
      toggle = UI::Toggle.new("", pet.adopted) { send("adopt") }.identified("adopt", "Adopted")
      if @compact && @store.full
        row = UI::HStack.new.styled(:field) << UI::Label.new(pet.adopted ? "Yes" : "No") << UI::Spacer.new << toggle
        return field("Adopted", :heart, row)
      end
      copy = UI::VStack.new(alignment: :leading).gap(:tight)
      copy << UI::Label.new("Adopted", glyph: :heart).styled(:caption)
      copy << UI::Label.new("Looking for a home while off").styled(:subtitle) unless @compact
      UI::HStack.new << copy << UI::Spacer.new << toggle
    end

    private def coordinator(pet) : UI::View
      copy = UI::VStack.new(alignment: :leading).gap(:tight)
      copy << UI::Label.new("Coordinator", glyph: :people).styled(:caption)
      copy << UI::Label.new("Assigned to #{pet.coordinator}").styled(:subtitle)
      change = UI::Button.new(pet.coordinator, symbol: "chevron-down") { send("person") }
      UI::HStack.new << copy << UI::Spacer.new << change.styled(:compact)
    end

    private def with_actions(content)
      editing = @store.page == "edit"
      title = editing ? "Save changes" : "Add a pet"
      body = UI::VStack.new(alignment: :fill).gap(:none)
      if @compact
        bar = UI::HStack.new.styled(:navigation)
        bar << UI::Button.new(editing ? "All pets" : "Cancel", style: :borderless) { send("cancel") }
        bar << UI::Spacer.new << UI::Label.new(editing ? @store.draft.name : title).styled(:title) << UI::Spacer.new
        bar << UI::Button.new(editing ? "Remove" : "Save", style: :borderless) { send(editing ? "remove" : "save") }
        body << bar
      end
      footer = UI::HStack.new.styled(:toolbar)
      unless @compact
        footer << UI::Spacer.new << UI::Button.new("Cancel") { send("cancel") }
      end
      save = UI::Button.new(title, style: :prominent, symbol: editing ? "check" : "add") { send("save") }
      save.fill_horizontal = @compact
      footer << save.identified("save", title)
      content.expand_vertical = true if @store.full
      if !@compact && @narrow && editing
        content << footer
      else
        body << UI::ScrollView.new(content).styled(:content) << footer
      end
    end
  end
end
