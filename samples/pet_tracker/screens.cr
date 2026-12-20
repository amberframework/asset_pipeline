require "./store"
require "../../src/ui/native/paper/control"

module PetTracker
  alias View = UI::Native::Paper

  # Shared form, record and navigation composition. Breakpoints use the
  # actual content width, including split views and resized Mac windows.
  class Screens
    FILTERS = ["All pets", "Looking for a home", "Adopted"]
    SYMBOLS = %w[paw home heart]
    SHORT   = %w[All Looking Adopted]

    def initialize(@s : Store, @phone : Bool, @large : Bool, @top : Float64, @bottom : Float64)
    end

    def build(w : Float64, h : Float64) : View
      root = View.new("window", 0, 0, w, h)
      root.fill = "canvas"
      if @phone
        phone(root)
      else
        mac(root)
      end
      confirm(root) if @s.page == "confirm"
      root
    end

    private def counts
      records = @s.page == "add" && @s.draft.valid? ? @s.pets + [@s.draft] : @s.pets
      adopted = records.count(&.adopted)
      [records.size, records.size - adopted, adopted]
    end

    private def phone(root)
      w, h = root.w, root.h
      nav = @top + 53
      bottom = @bottom + 58
      page = @s.page
      if page == "signin"
        signin(root)
        return
      end
      bar = root.box("navigation", 0, 0, w, nav, "bar")
      bar.line(nav - 1)
      if page == "add" || page == "edit"
        edit = page == "edit"
        bar.label(edit ? "All pets" : "Cancel", 17, @top + 4, 88, 44, 14, "link", "bold", "left", edit ? "back" : "", "cancel")
        bar.label(edit ? @s.draft.name : "Add a pet", 104, @top + 4, w - 208, 44, 17, "ink", "display", "center")
        bar.label(edit ? "Remove" : "Save", w - 98, @top + 4, 80, 44, 14, edit ? "error" : "link", "bold", "right", "", edit ? "remove" : "save")
        footer = root.box("toolbar", 0, h - @bottom - 69, w, @bottom + 69, "bar")
        footer.line(0)
        footer.button(edit ? "Save changes" : "Add a pet", "save", 17, 13, w - 34, 48, edit ? "check" : (@s.full ? "plus" : ""))
        body = root.box("scroll", 0, nav, w, footer.y - nav, "canvas")
        phone_form(body, edit)
      else
        bar.label("Pet |Tracker", 17, @top + 4, w - 90, 44, 24, "ink", "display")
        bar.button("", "add", w - 61, @top + 4, 44, 44, "plus").size = 18
        body = root.box("scroll", 0, nav, w, h - nav - bottom, "canvas")
        content = body.box("list", 17, 16, w - 34, Math.max(body.h - 32, phone_list_height))
        list(content)
        tabs = root.box("tabs", 0, h - bottom, w, bottom, "bar")
        tabs.line(0)
        SHORT.each_with_index do |title, i|
          tab = tabs.box("tab", 8 + i*(w - 16)/3, 4, (w - 16)/3, 49, action: "filter:#{i}")
          tone = i == @s.filter ? "link" : "muted"
          tab.label("", 0, 4, tab.w, 22, 18, tone, "bold", "center", SYMBOLS[i])
          tab.label(i == 0 ? "All pets" : title, 0, 26, tab.w, 17, 11, tone, "bold", "center")
        end
      end
    end

    private def phone_list_height
      @s.pets.empty? ? 430 : 120 + (@s.page == "loading" ? 3 : @s.visible.size) * (@large ? 156 : 132) + (@s.notice.empty? ? 0 : 54)
    end

    private def mac(root)
      w, h = root.w, root.h
      title = root.box("navigation", 0, 0, w, 45, "bar")
      title.label("Pet Tracker", 0, 0, w, 44, 12, "muted", "bold", "center")
      title.line(44)
      if @s.page == "signin"
        signin(root)
        return
      end
      side = w < 1100 ? 212 : 249
      root.box("separator", side - 1, 45, 1, h - 45, "line")
      sidebar(root.box("sidebar", 0, 45, side - 1, h - 45, "sidebar"))
      inset = w < 1100 ? 16 : 32
      inner = w < 1100 ? 20 : 33
      panel = root.box("sheet", side + inset, 69, w - side - inset*2 - 1, h - 94, "sheet", 16, "border")
      edit = @s.page == "edit"
      form = edit || @s.page == "add"
      content = panel.box("scroll", inner - 9, 25, panel.w - inner*2 + 18, panel.h - 50)
      width = content.w - 18
      if form
        height = edit ? (@s.full ? 840 : 510) : (@s.full ? 650 : 610)
        mac_form(content.box("form", 9, 0, width, Math.max(content.h, height)), edit)
      else
        row_count = (@s.visible.size + 2) // 3
        height = 169 + Math.max(row_count, 1)*(@large ? 343 : 317) + (@s.notice.empty? ? 0 : 56) + 72
        list(content.box("list", 9, 0, width, Math.max(content.h, height)))
      end
    end

    private def sidebar(side)
      w = side.w
      side.box("art", (w - 28)/2, 24, 28, 37).icon = "mark"
      side.label("Pet Tracker", 8, 63, w - 16, 31, 23, "ink", "display", "center")
      side.label("Small records. Good homes.", 8, 96, w - 16, 18, 12, "link", "bold", "center")
      side.line(131, 17)
      FILTERS.each_with_index do |title, i|
        active = i == @s.filter
        row = side.box("option", 17, 148 + i*42, w - 34, 38, active ? "active" : "", 10, active ? "amberLine" : "", "filter:#{i}")
        row.box("marker", 0, 8, 3, 22, "primaryEnd", 2) if active
        row.label(title, 13, 0, row.w - 50, 38, 14, active ? "link" : "soft", "bold", "left", SYMBOLS[i])
        pill = row.box("count", row.w - 35, 9, 22, 20, active ? "accent" : "subtle", 10)
        pill.label(@s.page == "loading" ? "…" : counts[i].to_s, 0, 0, 22, 20, 11, active ? "terminal" : "ink", "bold", "center")
      end
      profile(side, 17, side.h - 68, w - 34)
    end

    private def profile(side, x, y, width)
      p = side.box("profile", x, y, width, 52, "sheet", 12, "line", "signout")
      p.box("badge", 13, 9, 34, 34, "amber", 17, "strong").label("N", 0, 0, 34, 34, 13, "link", "display", "center")
      p.label("Nora", 59, 9, width - 90, 18, 13)
      p.label("Foster lead", 59, 28, width - 90, 14, 11, "muted", "regular")
      p.label("", width - 32, 0, 22, 52, 14, "ink", "bold", "center", "down")
    end

    private def heading(v, eyebrow, title, subtitle, y, action = false)
      v.box("rule", 0, y + 14, 20, 1, "link")
      v.label(eyebrow, 28, y + 4, v.w - 48, 20, 11, "link", "caps")
      width = action ? v.w - 174 : v.w - 24
      v.label(title, 0, y + 21, width, 48, 36, "ink", "display")
      v.label(subtitle, 0, y + 66, width, 22, 14, "muted", "regular")
      v.button("Add a pet", "add", v.w - 161, y + 44, 137, 44, "plus") if action
    end

    private def list(v)
      empty = @s.pets.empty?
      loading = @s.page == "loading"
      w = v.w
      if @phone
        if empty
          v.label("Small records. |Good homes.", 0, 0, w, 32, 24, "ink", "display")
          v.label("Track the animals moving through the foster network.", 0, 32, w, 21, 13, "muted", "regular")
        else
          v.field("search", @s.search, 0, 44, false, "search", "Search pets…")
        end
      else
        heading(v, "FOSTER NETWORK", "Small records. |Good homes.", "Track the animals moving through the foster network.", 0, true)
        unless empty
          search = v.box("group", w - Math.min(w*0.31, 260), 108, Math.min(w*0.31, 260), 40)
          search.field("search", @s.search, 0, 40, false, "search", "Search pets…")
        end
      end
      pos = @phone ? (empty ? 64 : 56) : 108
      width = @phone ? w : Math.min(w * 0.66, 480)
      height = @phone ? 52 : 40
      if loading
        3.times { |i| v.box("skeleton", i*(width + 8)/3, pos, (width - 16)/3, height - 4, "skeleton", 10) }
      else
        titles = (@phone ? SHORT : FILTERS).map_with_index { |t, i| empty && @phone && i > 0 ? t : "#{t} (#{counts[i]})" }
        v.segments(titles, @phone ? ["", "", ""] : SYMBOLS, ["filter:0", "filter:1", "filter:2"], @s.filter, pos, width, height, !@phone)
      end
      y = pos + height + (@phone ? (empty ? 16 : 12) : 20)
      if empty
        empty_state(v, y)
        return
      end
      unless @s.notice.empty?
        notice = v.box("notice", 0, y - 6, w, 40, "green", 10, "greenLine")
        notice.label(@s.notice, 14, 0, w - 28, 40, 13, "adopted", "bold", "left", "check")
        notice.label("#{@s.pets.size} pets in list", w - 132, 0, 116, 40, 13, "adopted", "bold", "right")
        y += @phone ? 54 : 42
      end
      width = @phone ? w : (w - 32)/3
      height = (@phone ? (loading ? 111 : 120) : (loading ? 283 : 301)) + (@large ? 24 : 0)
      if loading
        3.times { |i| skeleton(v, i, width, y, height) }
      else
        @s.visible.each_with_index do |pet, i|
          x = @phone ? 0 : (width + 16)*(i % 3)
          top = y + (@phone ? i*(height + 12) : (i//3)*(height + 16))
          card = v.box("card", x, top, width, height, "card", 14, "border", "open:#{pet.id}")
          card.focused = i == 0 && @s.notice.empty?
          record(card, pet)
        end
        if @s.visible.empty?
          v.label("No matching pets", 0, y + 32, w, 48, 22, "muted", "display", "center")
        end
      end
      return if @phone
      FILTERS.each_with_index do |title, i|
        stat = v.box("stat", i*(w + 12)/3, v.h - 58, (w - 24)/3, 58, "panel", 12, "line", "filter:#{i}")
        if loading
          stat.box("skeleton", 16, 17, stat.w/2, 14, "skeleton", 6)
          stat.box("skeleton", stat.w - 42, 13, 24, 22, "skeleton", 6)
        else
          stat.label(title, 16, 0, stat.w - 61, 58, 13, "soft", "bold", "left", SYMBOLS[i])
          stat.label(counts[i].to_s, stat.w - 47, 0, 31, 58, 22, ["ink", "link", "adopted"][i], "display", "right")
        end
      end
    end

    private def record(c, pet)
      w, h = c.w, c.h
      image = c.box("portrait", 17, @phone ? 15 : 17, @phone ? 52 : w - 34, @phone ? 52 : 143, "", @phone ? 26 : 10, @phone ? "strong" : "line")
      image.icon = pet.species.downcase
      x = @phone ? 81 : 17
      y = @phone ? 15 : 172
      tag = status(c, pet, y, @phone ? 33 : (w < 250 ? 17 : 41))
      c.label(pet.species, x, y, Math.max(44, tag.x - x - 3), 24, 12, "link", "bold", "left", pet.species.downcase)
      c.label(pet.name, x, y + 25, w - x - 17, h - y - 74, @phone ? 21 : 26, "ink", "display")
      c.line(h - 43 - (@phone ? 0 : 6), 17)
      c.label(pet.tag, 17, h - 41, w*0.35, 32, 11, "muted", "mono")
      c.label("Edit record →", w - 127, h - 41, 110, 32, 13, "link", "bold", "right")
    end

    private def status(c, pet, y, inset)
      width = Math.min(pet.adopted ? 81 : 139, c.w*0.52)
      tag = c.box("status", c.w - inset - width, y, width, 24, pet.adopted ? "green" : "amber", 12, pet.adopted ? "greenLine" : "amberLine", "toggle:#{pet.id}")
      tag.label("●  #{pet.status}", 4, 0, width - 8, 24, 11, pet.adopted ? "adopted" : "waiting", "bold", "center")
      tag
    end

    private def skeleton(v, i, w, y, h)
      c = v.box("placeholder", @phone ? 0 : i*(w + 16), @phone ? y + i*(h + 12) : y, w, h, "card", 14, "border")
      c.box("skeleton", 17, 15, @phone ? 52 : w - 34, @phone ? 52 : 143, "skeleton", @phone ? 26 : 10)
      left = @phone ? 81 : 17
      c.box("skeleton", left, @phone ? 18 : 177, w*0.22, 13, "skeleton", 6)
      c.box("skeleton", w*0.65, @phone ? 18 : 174, w*0.30, 20, "skeleton", 9)
      c.box("skeleton", left, @phone ? 43 : 207, w*0.37, 23, "skeleton", 6)
      c.line(h - 40, 17)
      c.box("skeleton", 17, h - 30, w*0.20, 12, "skeleton", 6)
      c.box("skeleton", w - 94, h - 30, 77, 12, "skeleton", 6)
    end

    private def empty_state(v, y)
      c = v.box(@phone ? "card" : "empty", 0, y, v.w, v.h - y, "panel", 14, "border")
      m = c.h/2
      c.box("symbol", c.w/2 - 27, m - 115, 54, 54, "amber", 14, "strong").label("", 0, 0, 54, 54, 21, "link", "bold", "center", "paw")
      c.label("Add your first pet", 12, m - 46, c.w - 24, 38, @phone ? 24 : 28, "ink", "display", "center")
      c.label(@phone ? "Start your foster list with a pet’s name, species,\nand adoption status." : "Start your foster list with a pet’s name, species, and whether\nthey have found a home yet.", 12, m + 3, c.w - 24, 47, 14, "muted", "regular", "center")
      width = @phone ? c.w - 50 : 137
      c.button("Add a pet", "add", (c.w - width)/2, m + 70, width, @phone ? 48 : 44, "plus")
    end

    private def caption(v, title, icon, y = 0)
      v.label(title, 0, y, v.w, 18, 13, "soft", "bold", "left", icon)
    end

    private def name(v)
      caption(v, "Name", "paw")
      field = v.field("name", @s.draft.name, 23, 44, true, "field", @phone ? "Enter pet name" : "Enter pet name (for example, Mochi)")
      unless @s.error.empty?
        field.border = "error"
        field.label("", v.w - 32, 0, 22, 44, 14, "error", "bold", "center", "warn")
        v.label(@s.error, 0, 72, v.w, 17, 12, "error")
        v.label("Required", v.w - 96, 0, 96, 18, 11, "error", "bold", "right") unless @phone
      end
    end

    private def species(v)
      caption(v, "Species", @s.draft.species.downcase)
      v.segments(SPECIES, SPECIES.map(&.downcase), SPECIES.map { |t| "species:#{t}" }, SPECIES.index(@s.draft.species) || 0, 23, v.w, @phone ? 52 : 40)
    end

    private def adopted(v, hint)
      row = v.box("row", 0, 0, v.w, v.h, action: "adopt")
      row.label("Adopted", 0, hint.empty? ? 0 : 1, v.w - 62, hint.empty? ? v.h : 18, 13, "ink", "bold", "left", "heart")
      row.label(hint, 0, 22, v.w - 52, 20, 12, "muted", "regular") unless hint.empty?
      row.toggle("adopt", @s.draft.adopted, v.w - 46, (v.h - 44)/2)
    end

    private def age(v)
      caption(v, "Age", "calendar")
      years = @s.draft.age
      v.label(years == 1 ? "1 yr" : "#{years} yrs", v.w - 75, 0, 75, 18, 15, "ink", "bold", "right")
      v.slider(years, 19, "knob")
      unless @phone
        ["<1 yr", "2 yrs", "5 yrs", "8 yrs", "12+ yrs"].each_with_index do |t, i|
          v.label(t, (v.w - 50)*i/4, 62, 50, 16, 11, "muted", "regular", i == 0 ? "left" : (i == 4 ? "right" : "center"))
        end
      end
    end

    private def group_size(v)
      caption(v, "Group size", "paw")
      v.stepper(@s.draft.group, 23, @phone ? 46 : 38)
    end

    private def warning(v, y)
      v.box("notice", 0, y, v.w, 44, "warning", 10, "danger").label(@s.error, 14, 0, v.w - 28, 44, 13, "error", "bold", "left", "warn")
    end

    private def phone_form(body, edit)
      v = body.box("form", 17, 16, body.w - 34, Math.max(body.h - 32, edit ? (@s.full ? 814 : 493) : (@s.full ? 544 : 325)))
      w = v.w
      y = 0
      if edit
        c = v.box("card", 0, 0, w, 230, "card", 14, "border")
        c.box("portrait", 15, 15, w - 30, 156, "", 10, "line").icon = @s.draft.species.downcase
        c.label(@s.draft.name, 15, 181, w - 220, 32, 22, "ink", "display")
        c.label(@s.draft.tag, w - 210, 181, 50, 32, 10, "muted", "mono")
        status(c, @s.draft, 186, 15)
        y = 246
      elsif !@s.error.empty?
        warning(v, 0)
        y = 60
      end
      name(v.box("group", 0, y, w, 90))
      y += @s.error.empty? ? 80 : 103
      species(v.box("group", 0, y, w, 75))
      y += 89
      if @s.full
        panel = v.box("panel", 0, y, w, 82, "panel", 12, "line")
        age(panel.box("group", 15, 14, w - 30, 64))
        y += 95
        half = (w - 12)/2
        group_size(v.box("group", 0, y, half, 69))
        toggle = v.box("group", half + 12, y, half, 69)
        caption(toggle, "Adopted", "heart")
        row = toggle.box("row", 0, 23, half, 46, "field", 10, "fieldLine", "adopt")
        row.label(@s.draft.adopted ? "Yes" : "No", 12, 0, half - 76, 46, 13)
        row.toggle("adopt", @s.draft.adopted, half - 59, 1)
        y += 82
        caption(v, "Notes", "notes", y)
        v.field("notes", @s.draft.notes, y + 23, v.h - y - 23, false, "notes", "Add care notes")
      else
        row = v.box("panel", 0, y, w, 56, "card", 12, "fieldLine")
        adopted(row.box("row", 14, 6, w - 28, 44), edit ? "" : "Off while looking for a home")
      end
    end

    private def panel(v, x, y, w, h)
      v.box("panel", x, y, w, h, "panel", 12, "line").box("group", 17, 12, w - 34, h - 24)
    end

    private def mac_form(v, edit)
      w = v.w
      if edit
        v.label("All pets", 0, 0, 106, 32, 13, "link", "bold", "left", "back", "cancel")
        status(v, @s.draft, 4, 24)
        v.label(@s.draft.tag, w - 241, 0, 70, 32, 11, "muted", "mono", "right")
        left = (w - 24)*0.475
        card = v.box("panel", 0, 50, left, 445, "panel", 12, "line")
        card.box("portrait", 21, 21, left - 42, 228, "", 10, "line").icon = @s.draft.species.downcase
        card.label(@s.draft.species, 21, 265, left - 42, 24, 12, "link", "bold", "left", @s.draft.species.downcase)
        status(card, @s.draft, 265, 21)
        card.label(@s.draft.name, 21, 298, left - 42, 46, 34, "ink", "display")
        card.label(@s.draft.tag, 21, 345, left - 42, 20, 11, "muted", "mono")
        card.line(379, 21)
        card.button("Remove pet", "remove", 21, 392, 116, 32, "trash", "danger").size = 12
        form = panel(v, left + 24, 50, w - left - 24, @s.full ? 785 : 420)
        form.label("—  EDIT RECORD", 6, 12, form.w - 12, 20, 11, "link", "caps")
        form.label("Edit #{@s.draft.name}", 6, 36, form.w - 12, 40, 26, "ink", "display")
        name(form.box("group", 6, 90, form.w - 12, 90))
        species(form.box("group", 6, 168, form.w - 12, 65))
        adopted(panel(form, 6, 248, form.w - 12, 70), "Turn on when #{@s.draft.name} goes home")
        if @s.full
          age(form.box("group", 6, 329, form.w - 12, 80))
          group_size(form.box("group", 6, 414, form.w - 12, 68))
          notes(panel(form, 6, 490, form.w - 12, 187))
        end
        actions(form, true)
      elsif @s.full
        heading(v, "NEW PET", "Add a |pet", "Record name, species, age, group size, and care notes.", 0)
        half = (w - 16)/2
        name(panel(v, 0, 99, half, 92))
        species(panel(v, half + 16, 99, half, 92))
        age(panel(v, 0, 205, half, 104))
        group_size(panel(v, half + 16, 205, half, 104))
        adopted(panel(v, 0, 322, half, 68), "Looking for a home while off")
        who = panel(v, half + 16, 322, half, 68)
        caption(who, "Coordinator", "people")
        who.label("Assigned to #{@s.draft.coordinator}", 0, 22, who.w - 67, 18, 12, "muted", "regular")
        who.button(@s.draft.coordinator + " ﹀", "person", who.w - 65, 4, 65, 32, "", "second").size = 12
        notes(panel(v, 0, 404, w, v.h - 477))
        actions(v, false)
      else
        v.label("All pets", 0, 0, 110, 32, 13, "link", "bold", "left", "back", "cancel")
        heading(v, "NEW PET", "Add a |pet", "Enter a name, choose a species, and set whether this pet has been adopted.", 49)
        warning(v, 152) unless @s.error.empty?
        name(panel(v, 0, 212, w, 119))
        species(panel(v, 0, 347, w, 92))
        adopted(panel(v, 0, 455, w, 76), "Leave off while this pet is still looking for a home.")
        actions(v, false)
      end
    end

    private def notes(v)
      caption(v, "Notes", "notes")
      area = v.field("notes", @s.draft.notes, 26, v.h - 26, false, "notes", "Add care notes")
      area.label("Bonded pair · Indoor pen", 13, area.h - 28, area.w - 106, 20, 11, "muted", "mono") if @s.draft.species == "Rabbit"
      area.label("#{@s.draft.notes.size} / 400", area.w - 90, area.h - 28, 76, 20, 11, "muted", "mono", "right")
    end

    private def actions(v, edit)
      h = edit ? 36 : 44
      w = edit ? 144 : 190
      v.line(v.h - h - 16)
      v.button("Cancel", "cancel", v.w - w - 110, v.h - h, 98, h, "", "second")
      v.button(edit ? "Save changes" : "Add a pet", "save", v.w - w, v.h - h, w, h, edit ? "check" : (@s.full ? "plus" : ""))
    end

    private def confirm(root)
      w = @phone ? root.w - 44 : 420
      h = @phone ? 202 : 228
      shade = root.box("scrim", 0, @phone ? @top : 45, root.w, root.h - (@phone ? @top + @bottom : 45), "terminal", action: "cancel")
      v = shade.box("alert", (root.w - w)/2, (shade.h - h)/2, w, h, "sheet", 14, "border")
      x = @phone ? 21 : 25
      v.box("symbol", x, x, 38, 38, "warning", 10, "amberLine").label("", 0, 0, 38, 38, 18, "error", "bold", "center", "warn")
      v.label("Remove #{@s.draft.name}?", x + 50, x - 6, w - x*2 - 50, 32, @phone ? 20 : 23, "ink", "display")
      v.label(@s.draft.tag, x + 50, x + 22, w - x*2 - 50, 17, 11, "muted", "mono")
      v.label("This removes #{@s.draft.name} from your foster list. You cannot undo\nthis action.", x, x + 58, w - 2*x, 46, 14, "soft", "regular")
      v.line(h - 82, x) unless @phone
      width = @phone ? (w - x*2 - 10)/2 : 171
      v.button("Cancel", "cancel", @phone ? x : 118, h - x - 44, @phone ? width : 97, 44, "", "second")
      v.button(@phone ? "Remove" : "Remove #{@s.draft.name}", "confirm", w - x - width, h - x - 44, width, 44, @phone ? "" : "trash", "danger")
    end

    private def signin(root)
      w, h = root.w, root.h
      if @phone
        scroll = root.box("scroll", 0, @top, w, h - @top - @bottom)
        y = Math.max((scroll.h - 454)/2, 12)
        scroll.box("art", w/2 - 19, y, 38, 50).icon = "mark"
        scroll.label("Pet Tracker", 17, y + 55, w - 34, 42, 30, "ink", "display", "center")
        scroll.label("Small records. Good homes.", 17, y + 98, w - 34, 22, 14, "link", "bold", "center")
        card = scroll.box("sheet", 25, y + 138, w - 50, 316, "sheet", 16, "border")
        f = card.box("group", 20, 20, card.w - 40, 276)
        offset = 0
      else
        card = root.box("sheet", (w - 760)/2, (h - 460)/2 + 22, 760, 460, "sheet", 16, "border")
        brand = card.box("side", 1, 1, 348, 458, "sidebar", 16)
        brand.box("art", 28, 36, 36, 48).icon = "mark"
        brand.label("—  FOSTER NETWORK", 28, 96, 292, 22, 11, "link", "caps")
        brand.label("Small records.", 28, 122, 292, 44, 34, "ink", "display")
        brand.label("Good homes.", 28, 158, 292, 44, 34, "link", "italic")
        brand.label("Track the animals moving through the foster\nnetwork.", 28, 209, 292, 44, 14, "muted", "regular")
        profile(brand, 28, 370, 292)
        f = card.box("group", 382, 34, 345, 392)
        f.label("Sign in", 0, 0, f.w, 44, 28, "ink", "display")
        f.label("Sign in with your coordinator account.", 0, 44, f.w, 24, 14, "muted", "regular")
        offset = 82
      end
      caption(f, "Email", "email", offset)
      f.field("email", @s.email, 22 + offset, 44, true)
      caption(f, "Password", "lock", 82 + offset)
      password = f.field("password", @s.password, 102 + offset, 44, false, @s.revealed ? "field" : "secure")
      password.label("", f.w - 44, 0, 44, 44, 15, "muted", "bold", "center", "eye", "eye")
      unless @phone
        f.label("Keep signed in", 0, 153 + offset, f.w - 58, 44, 13)
        f.toggle("remember", @s.remember, f.w - 46, 153 + offset)
      end
      pos = @phone ? 167 : 285
      f.label(@s.error, 0, pos - 21, f.w - 60, 19, 12, "error") unless @s.error.empty?
      f.button("Sign in", "signin", 0, pos, f.w, @phone ? 48 : 44)
      f.button("Continue with Passkey", "passkey", 0, pos + 60, f.w, 44, "lock", "second")
    end
  end
end
