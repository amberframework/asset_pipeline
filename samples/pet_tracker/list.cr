module PetTracker
  class Screens
    # An insertion beneath the form can fit before its action row mounts.
    def pet_list(*, defer_actions_for : UInt32? = nil) : UI::View
      list = UI::VStack.new(alignment: :fill).gap(@compact ? UI::Gap::Regular : UI::Gap::Roomy)
      list << heading unless @compact
      list << list_tools
      list << removed_notice unless @store.notice.empty?
      visible = @store.visible
      if @store.page == "loading"
        list << placeholders
      elsif @store.pets.empty?
        list << empty_state
      elsif visible.empty?
        list << UI::Label.new("No matching pets").styled(:heading)
      else
        cards = UI::Grid.new.identified("cards").gap(@compact ? UI::Gap::Regular : UI::Gap::Roomy)
        columns = @compact || @narrow ? 1 : 3
        cards.columns = Array.new(columns) { UI::Grid::Column.new }
        first = visible.first?
        visible.each_slice(columns) do |row|
          cards.add_row { |cells| row.each { |pet| cells << pet_card(pet, first, defer_actions: pet.id == defer_actions_for) } }
        end
        list << cards
      end
      unless @compact || @store.pets.empty?
        list << UI::Spacer.new << totals
      end
      UI::ScrollView.new(list).styled(:content)
    end

    # Builds the validated draft for a detached grid insertion.
    def draft_card : UI::View
      pet_card(@store.draft, @store.visible.first?, defer_actions: true)
    end

    private def pet_card(pet : Pet, first : Pet?, *, defer_actions : Bool) : UI::View
      body = UI::VStack.new(alignment: :fill).gap(@compact ? UI::Gap::Small : UI::Gap::Regular)
      info = UI::VStack.new(alignment: :fill).gap(:small)
      badges = UI::HStack.new.gap(:small)
      badges << species_label(pet) << UI::Spacer.new << status(pet)
      info << badges << UI::Label.new(pet.pet_name).styled(:heading)
      if @compact || @narrow
        body << (UI::HStack.new << avatar(pet) << info)
      else
        body << portrait(pet) << info
      end
      unless defer_actions
        body << UI::Divider.new
        edit = UI::Button.new("Edit record →", style: :borderless) { send("open", pet.id.to_s) }.identified("edit:#{pet.id}", "Edit #{pet.pet_name}")
        body << (UI::HStack.new << identifier(pet) << UI::Spacer.new << edit)
      end
      card = UI::Card.new(body, folded: true).identified("open:#{pet.id}", pet.pet_name) { send("open", pet.id.to_s) }
      selected = {"list", "add"}.includes?(@store.page) && @store.notice.empty? && pet == first
      selected ? card.styled(:selected) : card
    end
  end
end
