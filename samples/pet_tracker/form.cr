module PetTracker
  class Screens
    def full_form : UI::View
      pet = @store.draft
      form = UI::VStack.new(alignment: :fill).gap(:roomy)
      form << form_heading unless @compact
      name = name_field(pet)
      species = species_picker(pet)
      age = UI::Slider.new(1, 12, pet.age.to_f) { |v| send("age", rounded_count(v)) }
      age.knob_icon = :crystal
      age.step = 1
      age.label = "Age"
      age.identified("age", "Age")
      age.tick_labels = ["<1 yr", "2 yrs", "5 yrs", "8 yrs", "12+ yrs"] unless @compact
      years = pet.age == 1 ? "1 yr" : "#{pet.age} yrs"
      age_panel = field("Age", :calendar, age, years)
      group = UI::Stepper.new(1, 99, pet.group.to_f) { |v| send("group", rounded_count(v)) }
      group.label = "Group size"
      group.identified("group", "Group size")
      group_panel = field("Group size", :paw, group)
      adopted = adoption(pet)
      if @compact
        form << name << species << UI::Card.new(age_panel).styled(:panel)
        pair = UI::HStack.new(alignment: :top)
        pair.fill_equally = true
        form << (pair << group_panel << adopted)
        form << coordinator(pet)
      elsif @narrow
        [name, species, age_panel, group_panel, adopted, coordinator(pet)].each { |control| form << panel(control) }
      else
        fields = UI::Grid.new.gap(:roomy)
        fields.add_row([panel(name), panel(species)] of UI::View)
        fields.add_row([panel(age_panel), panel(group_panel)] of UI::View)
        fields.add_row([panel(adopted), panel(coordinator(pet))] of UI::View)
        form << fields
      end
      notes = UI::TextArea.new("Add care notes") { |value| send("notes", value) }
      notes.text = pet.notes
      notes.identified("notes", "Notes")
      notes.expand_vertical = true
      notes.character_limit = 400
      notes.helper_text = "Bonded pair  ·  Indoor pen" unless @compact
      note_field = field("Notes", :note, notes)
      note_field.expand_vertical = true
      form << (@compact ? note_field : panel(note_field))
      with_actions(form)
    end
  end
end
