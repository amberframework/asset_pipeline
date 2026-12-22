module PetTracker
  class Screens
    private def empty_state
      empty = UI::VStack.new.gap(:roomy)
      empty << UI::Spacer.new
      empty << UI::Label.new("", glyph: :paw).styled(:emblem)
      empty << UI::Label.new("Add your first pet").styled(:heading)
      message = @compact ? "Start your foster list with a pet’s name, species, and adoption status." : "Start your foster list with a pet’s name, species, and whether they have found a home yet."
      empty << UI::Label.new(message).styled(:subtitle).tap(&.text_alignment=(:center))
      action = add_button
      action.fill_horizontal = @compact
      empty << action << UI::Spacer.new
      UI::Card.new(empty, folded: @compact).styled(:empty).tap(&.expand_vertical=(true))
    end

    private def placeholders
      cards = UI::Grid.new.gap(:roomy)
      rows = Array(UI::View).new(3) do
        shape = UI::VStack.new(alignment: :fill)
        labels = UI::HStack.new << UI::Skeleton.new.styled(:caption) << UI::Spacer.new << UI::Skeleton.new.styled(:status)
        name = UI::HStack.new << UI::Skeleton.new.styled(:heading) << UI::Spacer.new
        if @compact
          lines = UI::VStack.new(alignment: :fill) << labels << name
          shape << (UI::HStack.new << UI::Skeleton.new(:circle) << lines)
        else
          shape << UI::Skeleton.new(:block).styled(:portrait) << labels << name
        end
        footer = UI::HStack.new << UI::Skeleton.new.styled(:caption) << UI::Spacer.new << UI::Skeleton.new
        shape << UI::Divider.new << footer
        UI::Card.new(shape)
      end
      rows.each_slice(@compact || @narrow ? 1 : 3) { |row| cards.add_row(row) }
      cards
    end

    private def basic_form
      form = UI::VStack.new(alignment: :fill).gap(:roomy)
      unless @compact
        form << (UI::HStack.new << back << UI::Spacer.new)
        form << title("NEW PET", "Add a ", "pet", "Enter a name, choose a species, and set whether this pet has been adopted.")
      end
      form << UI::Label.new(@store.error, glyph: :warning).styled(:warning) unless @store.error.empty?
      name = name_field(@store.draft)
      species = species_picker(@store.draft)
      form << (@compact ? name : panel(name))
      form << (@compact ? species : panel(species))
      form << panel(adoption(@store.draft))
      with_actions(form)
    end

    private def back
      UI::Button.new("←  All pets", style: :borderless) { send("back") }.identified("back", "All pets")
    end

    private def edit_form
      pet = @store.draft
      info = UI::VStack.new(alignment: :fill).gap(:roomy)
      info << portrait(pet).styled(:detail)
      if @compact
        info << (UI::HStack.new << UI::Label.new(pet.name).styled(:heading) << identifier(pet) << UI::Spacer.new << status(pet))
      else
        info << (UI::HStack.new << species_label(pet) << UI::Spacer.new << status(pet))
        info << UI::Label.new(pet.name).styled(:display) << identifier(pet) << UI::Divider.new
        remove = UI::Button.new("Remove pet", style: :prominent, role: :destructive, symbol: "trash") { send("remove") }.identified("remove", "Remove pet")
        info << (UI::HStack.new << remove << UI::Spacer.new)
      end
      fields = UI::VStack.new(alignment: :fill).gap(:roomy)
      if @compact
        fields << UI::Card.new(info, folded: true)
      else
        fields << UI::Label.new("EDIT RECORD").styled(:eyebrow)
        fields << UI::Label.new("Edit #{pet.name}").styled(:heading)
      end
      fields << name_field(pet) << species_picker(pet) << panel(adoption(pet))
      if @store.full?
        slider = UI::Slider.new(1, 12, pet.age.to_f) { |v| send("age", rounded_count(v)) }
        slider.identified("age", "Age")
        slider.knob_icon = :crystal
        slider.step = 1
        fields << field("Age", :calendar, slider, "#{pet.age} yr")
        fields << field("Group size", :paw, UI::Stepper.new(1, 99, pet.group.to_f) { |v| send("group", rounded_count(v)) }.identified("group", "Group size"))
        notes = UI::TextArea.new("Add care notes") { |v| send("notes", v) }
        notes.identified("notes", "Notes")
        notes.text = pet.notes
        notes.character_limit = 400
        fields << field("Notes", :note, notes)
      end
      return with_actions(fields) if @compact
      left = panel(info)
      right = panel(with_actions(fields))
      if @narrow
        pair = UI::VStack.new(alignment: :fill) << left << right
      else
        row = UI::HStack.new(alignment: :top).gap(:wide)
        row.fill_equally = true
        pair = row << left << right
      end
      top = UI::HStack.new << back << UI::Spacer.new << identifier(pet) << status(pet)
      UI::ScrollView.new(UI::VStack.new(alignment: :fill).gap(:roomy) << top << pair).styled(:content)
    end

    private def confirmation(root : UI::View) : UI::ZStack
      pet = @store.draft
      dialog = UI::ConfirmationDialog.new("Remove #{pet.name}?", "This removes #{pet.name} from your foster list. You cannot undo this action.")
      dialog.accessibility_hint = pet.tag
      dialog.is_presented = true
      dialog.confirm_label = @compact ? "Remove" : "Remove #{pet.name}"
      dialog.confirm_style = :destructive
      dialog.on_confirm = -> { send("confirm") }
      dialog.on_cancel = -> { send("cancel") }
      UI::ZStack.new << root << dialog
    end

    private def sign_in
      brand = UI::VStack.new(alignment: @compact ? UI::Alignment::Center : UI::Alignment::Leading).gap(:small)
      brand << UI::Image.new("mark.svg").styled(:large_emblem)
      if @compact
        brand << UI::Label.new("Pet Tracker").styled(:display)
        brand << UI::Label.new("Small records. Good homes.").styled(:accent)
      else
        brand << title("FOSTER NETWORK", "Small records. ", "Good homes.", "Track the animals moving through the foster network.")
        brand << UI::Spacer.new << profile
      end
      email = UI::TextField.new("Email", name: "email", text: @store.email) { |value| send("email", value) }
      email.styled(:selected)
      password = if @store.revealed?
                   UI::TextField.new("Password", name: "password", text: @store.password) { |value| send("password", value) }
                 else
                   UI::SecureField.new("Password", name: "password", text: @store.password) { |value| send("password", value) }
                 end
      reveal = UI::IconButton.new("eye") { send("eye") }.identified("reveal", @store.revealed? ? "Hide password" : "Show password")
      reveal.styled(:compact)
      password_row = UI::HStack.new.gap(:tight) << password.tap(&.accessibility_label=("Password")) << reveal
      form = UI::VStack.new(alignment: :fill).gap(:roomy)
      unless @compact
        form << UI::Label.new("Sign in").styled(:heading)
        form << UI::Label.new("Sign in with your coordinator account.").styled(:subtitle)
      end
      form << field("Email", :mail, email.tap(&.accessibility_label=("Email")))
      form << field("Password", :lock, password_row)
      form << UI::Toggle.new("Keep signed in", @store.remember?) { send("remember") }.identified("remember", "Keep signed in") unless @compact
      form << UI::Label.new(@store.error).styled(:warning) unless @store.error.empty?
      form << UI::Button.new("Sign in", style: :prominent) { send("signin") }.identified("signin", "Sign in")
      form << UI::Button.new("Continue with Passkey", symbol: "lock") { send("passkey") }.identified("passkey", "Continue with Passkey")
      if @compact
        stack = UI::VStack.new(alignment: :fill).gap(:wide) << brand << UI::Card.new(form, folded: true)
        UI::ScrollView.new(stack).styled(:sign_in)
      else
        row = UI::HStack.new.gap(:none) << brand.styled(:hero) << form.styled(:content)
        row.fill_equally = true
        UI::Card.new(row, folded: true).styled(:sign_in)
      end
    end
  end
end
