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

    def initialize(@store : Store, @compact : Bool, @notify : Proc(String, String, Nil)? = nil, *, @narrow : Bool = false, @separate_chrome : Bool = false)
    end

    private def send(action : String, value : String = "") : Nil
      if notify = @notify
        notify.call(action, value)
      else
        @store.dispatch(action, value)
      end
    end

    # Builds only the route body when the native host owns the surrounding chrome.
    def route : UI::View
      case @store.page
      when "signin" then sign_in
      when "add"    then @store.full? ? full_form : basic_form
      when "edit"   then edit_form
      else               pet_list
      end
    end

    # Keeps one navigation shell around the active route. The host pins
    # the mounted page into the empty overlay between the bars.
    def chrome : UI::View
      outlet = UI::ZStack.new.identified("route")
      if @compact
        navigation_bar = @store.page == "edit" || @store.page == "add" ? form_bar : list_bar
        UI::VStack.new(alignment: :fill).gap(:none).identified("navigation") << navigation_bar << filters(outlet)
      else
        sheet = UI::Card.new(outlet, folded: true).styled(:sheet).identified("sheet")
        UI::NavigationSplitView.new(sidebar, sheet).styled(:navigation).identified("navigation")
      end
    end

    # Builds the standalone tree for the web and the body for a native mount.
    def build : UI::View
      screen = route
      return screen if @store.page == "signin"
      if @separate_chrome
        return @store.page == "confirm" ? confirmation(screen) : screen
      end
      if @compact
        root = compact_navigation(screen)
      else
        sheet = UI::Card.new(screen, folded: true).styled(:sheet)
        root = UI::NavigationSplitView.new(sidebar, sheet).styled(:navigation)
      end
      return confirmation(root) if @store.page == "confirm"
      root
    end

    private def compact_navigation(screen : UI::View) : UI::View
      if @store.page == "add"
        return UI::Sheet.new(screen).tap(&.is_presented=(true))
      elsif @store.page == "edit"
        detail = @store.full? ? filters(screen) : screen
        return UI::NavigationStack.new(detail, @store.draft.pet_name).tap(&.shows_navigation_bar=(false))
      end
      content = filters(screen)
      navigation = UI::NavigationStack.new(UI::VStack.new(alignment: :fill).gap(:none) << list_bar << content)
      navigation.shows_navigation_bar = false
      navigation
    end

    private def theme_button : UI::IconButton
      UI::IconButton.new("palette") { send("theme") }.styled(:compact).identified("theme", "Switch appearance")
    end

    private def list_bar : UI::HStack
      navigation_bar = UI::HStack.new.styled(:navigation).identified("NavigationBar")
      navigation_bar << UI::Label.new("Pet ", emphasis: "Tracker").styled(:brand).identified("brand")
      navigation_bar << UI::Spacer.new << theme_button << UI::IconButton.new("add") { send("add") }.identified("add", "Add a pet")
    end

    private def form_bar : UI::HStack
      editing = @store.page == "edit"
      back_title = editing ? "←  All pets" : "Cancel"
      action = editing ? "remove" : "save"
      label = editing ? "Remove" : "Save"
      navigation_bar = UI::HStack.new.styled(:navigation).identified("NavigationBar")
      navigation_bar << UI::Button.new(back_title, style: :borderless) { send("cancel") }.identified("back", back_title)
      navigation_bar << UI::Spacer.new << UI::Label.new(editing ? @store.draft.pet_name : "Add a pet").styled(:title).identified("routeTitle") << UI::Spacer.new
      navigation_bar << UI::Button.new(label, style: :borderless) { send(action) }.identified("bar:#{action}", label)
    end

    private def filters(screen : UI::View) : UI::TabView
      tabs = ["All pets", "Looking", "Adopted"].map_with_index do |label, i|
        UI::TabView::Tab.new(label, UI::Icon.new(SYMBOLS[i]).sprite_name, screen)
      end
      UI::TabView.new(tabs, @store.filter.to_i) { |index| send("filter", index.to_s) }.identified("tabs")
    end

    private def counts : {UInt32, UInt32, UInt32}
      total = @store.pets.size.to_u32
      adopted = @store.pets.count(&.adopted?).to_u32
      if @store.page == "add" && @store.draft.valid?
        total += 1_u32
        adopted += 1_u32 if @store.draft.adopted?
      end
      {total, total - adopted, adopted}
    end

    private def sidebar
      side = UI::VStack.new(alignment: :fill).styled(:sidebar).gap(:tight).identified("sidebar")
      brand = UI::VStack.new.gap(:tight)
      brand << UI::Image.new("mark.svg").styled(:emblem)
      brand << UI::Label.new("Pet Tracker").styled(:brand).tap(&.text_alignment=(:center))
      brand << UI::Label.new("Small records. Good homes.").styled(:accent).tap(&.text_alignment=(:center))
      side << brand << UI::Divider.new
      list_of_counts = counts
      FILTERS.each_with_index do |text, index|
        filter_button = UI::Button.new(text, style: :borderless, symbol: UI::Icon.new(SYMBOLS[index]).sprite_name) { send("filter", index.to_s) }
        filter_button.badge = @store.page == "loading" ? "…" : list_of_counts[index].to_s
        filter_button.styled(:selected) if @store.filter == index
        side << filter_button.identified("filter:#{index}", text)
      end
      side << UI::Spacer.new << theme_button << profile
    end

    private def profile
      name = UI::VStack.new(alignment: :leading).gap(:none)
      name << UI::Label.new("Nora") << UI::Label.new("Foster lead").styled(:subtitle)
      row = UI::HStack.new << UI::Avatar.new(initials: "N") << name << UI::Spacer.new
      row << UI::IconButton.new("chevron-down") { send("signout") }.identified("signout", "Sign out") unless @store.page == "signin"
      UI::Card.new(row).styled(:profile).identified("profile")
    end

    private def title(kicker : String, first : String, accent : String, summary : String) : UI::VStack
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

    private def responsive_stack(vertical : Bool, *, equal : Bool = false, & : Array(UI::View) -> Nil) : UI::View
      if vertical
        UI::VStack.new(alignment: :fill).tap { |column| yield column.children }
      else
        row = UI::HStack.new
        row.fill_equally = equal
        yield row.children
        row
      end
    end

    private def list_tools : UI::View
      responsive_stack(@compact || @narrow) { |tools| fill_tools(tools) }.identified("tools")
    end

    private def filter_labels : Array(String)
      list_of_counts = counts
      (@compact ? SHORT : FILTERS).map_with_index do |title, index|
        @compact && @store.pets.empty? && index > 0 ? title : "#{title} (#{list_of_counts[index]})"
      end
    end

    private def fill_tools(tools : Array(UI::View)) : Nil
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
        labels = filter_labels
        picker = UI::SegmentedControl.new(labels, @store.filter.to_i) { |index| send("filter", index.to_s) }
        picker.segment_icons = SYMBOLS unless @compact
        tools << picker.identified("filter", "Filter pets")
      end
      unless @compact
        tools << UI::Spacer.new unless @narrow
        tools << search unless @store.pets.empty?
      end
    end

    private def totals : UI::View
      responsive_stack(@narrow, equal: true) { |cards| summaries(cards) }
    end

    private def summaries(cards : Array(UI::View)) : Nil
      list_of_counts = counts
      roles = {UI::View::Presentation::Title, UI::View::Presentation::Status, UI::View::Presentation::PositiveStatus}
      FILTERS.each_with_index do |label, i|
        stat = UI::HStack.new
        if @store.page == "loading"
          stat << UI::Skeleton.new << UI::Spacer.new << UI::Skeleton.new.styled(:compact)
        else
          stat << UI::Label.new(label, glyph: SYMBOLS[i]) << UI::Spacer.new
          stat << UI::Label.new(list_of_counts[i].to_s).styled(roles[i])
        end
        cards << UI::Card.new(stat).styled(:summary).identified("total:#{i}")
      end
    end

    private def portrait(pet : Pet)
      UI::Image.new("#{pet.species.downcase}.svg").styled(:portrait).identified("portrait:#{pet.id}", pet.pet_name)
    end

    private def avatar(pet : Pet)
      UI::Avatar.new("#{pet.species.downcase}.svg").styled(:thumbnail).identified("avatar:#{pet.id}", pet.pet_name)
    end

    private def species_label(pet : Pet)
      UI::Label.new(pet.species, glyph: ANIMALS[SPECIES.index(pet.species) || 0]).styled(:accent)
    end

    private def identifier(pet : Pet)
      UI::Label.new(pet.tag).styled(:identifier)
    end

    private def status(pet : Pet)
      badge = UI::Button.new(pet.status) { send("toggle", pet.id.to_s) }.identified("toggle:#{pet.id}", pet.status)
      pet.adopted? ? badge.styled(:positive_status) : badge.styled(:status)
    end

    private def form_heading
      title("NEW PET", "Add a ", "pet", "Record name, species, age, group size, and care notes.")
    end

    private def field(label : String, icon : UI::Icon::Glyph, control : UI::View, value : String? = nil) : UI::View
      caption = UI::HStack.new << UI::Label.new(label, glyph: icon).styled(:caption)
      caption << UI::Spacer.new << UI::Label.new(value) if value
      UI::VStack.new(alignment: :fill).gap(:tight) << caption << control
    end

    private def removed_notice : UI::View
      row = UI::HStack.new.styled(:success)
      row << UI::Label.new(@store.notice, glyph: :check) << UI::Spacer.new
      row << UI::Label.new("#{@store.pets.size} pets in list") unless @compact
      row
    end

    private def name_field(pet : Pet)
      placeholder = @compact ? "Enter pet name" : "Enter pet name (for example, Mochi)"
      input = UI::TextField.new(placeholder, text: pet.pet_name) { |name| send("name", name) }
      input.styled(:selected)
      input.error_message = @store.error unless @store.error.empty?
      hint = "Required" if !@compact && !@store.error.empty?
      field("Name", :paw, input.identified("name", "Name"), hint)
    end

    private def rounded_count(value : Float64) : String
      return "" unless value.finite? && value >= 0 && value <= UInt8::MAX
      value.round.to_u8.to_s
    end

    private def species_picker(pet : Pet)
      index = SPECIES.index(pet.species) || 0
      picker = UI::SegmentedControl.new(SPECIES, index) do |choice|
        if choice >= 0 && (species = SPECIES[choice]?)
          send("species", species)
        end
      end
      picker.segment_icons = ANIMALS
      field("Species", ANIMALS[index], picker.identified("species", "Species"))
    end

    private def panel(content : UI::View) : UI::View
      UI::Card.new(content).styled(:panel).tap(&.expand_vertical=(content.expand_vertical?))
    end

    private def adoption(pet : Pet) : UI::View
      toggle = UI::Toggle.new("", pet.adopted?) { send("adopt") }.identified("adopt", "Adopted")
      if @compact && @store.full?
        row = UI::HStack.new.styled(:field) << UI::Label.new(pet.adopted? ? "Yes" : "No") << UI::Spacer.new << toggle
        return field("Adopted", :heart, row)
      end
      copy = UI::VStack.new(alignment: :leading).gap(:tight)
      copy << UI::Label.new("Adopted", glyph: :heart).styled(:caption)
      if !@compact || @store.page == "add"
        copy << UI::Label.new(adoption_hint(pet)).styled(:subtitle)
      end
      UI::HStack.new << copy << UI::Spacer.new << toggle
    end

    private def adoption_hint(pet : Pet) : String
      return "Turn on when #{pet.pet_name} goes home" if @store.page == "edit"
      return "Off while looking for a home" if @compact
      @store.full? ? "Looking for a home while off" : "Leave off while this pet is still looking for a home."
    end

    private def coordinator(pet : Pet) : UI::View
      copy = UI::VStack.new(alignment: :leading).gap(:tight)
      copy << UI::Label.new("Coordinator", glyph: :people).styled(:caption)
      copy << UI::Label.new("Assigned to #{pet.coordinator}").styled(:subtitle)
      change = UI::Button.new(pet.coordinator, symbol: "chevron-down") { send("person") }.identified("person", pet.coordinator)
      UI::HStack.new << copy << UI::Spacer.new << change.styled(:compact)
    end

    private def with_actions(content : UI::VStack) : UI::View
      editing = @store.page == "edit"
      title = editing ? "Save changes" : "Add a pet"
      body = UI::VStack.new(alignment: :fill).gap(:none)
      body << form_bar if @compact && !@separate_chrome
      footer = UI::HStack.new.styled(:toolbar).identified("toolbar")
      unless @compact
        footer << UI::Spacer.new << UI::Button.new("Cancel") { send("cancel") }.identified("cancel", "Cancel")
      end
      icon = editing ? "check" : @store.full? ? "add" : nil
      save = UI::Button.new(title, style: :prominent, symbol: icon) { send("save") }
      save.fill_horizontal = @compact
      footer << save.identified("save", title)
      content.expand_vertical = true if @store.full?
      if !@compact && @narrow && editing
        content << footer
      else
        body << UI::ScrollView.new(content).styled(:content) << footer
      end
    end
  end
end
