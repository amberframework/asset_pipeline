# Builds the catalog pages of wave C6a, disclosure, overlays and toasts
# (BUILD_PLAN 3, "every wave's done-test"): one page per item under
# docs/web-design-system/catalog/effects/, each with live demos rendered by
# `UI::Web::Renderer`, its timing tokens, its states, its Reduce Motion form,
# its native and Linux forms, and the gate numbers the lanes measured
# (overlays-measured.json beside the pages).
#
# Regenerate with `crystal-alpha run scripts/regenerate_overlays_catalog.cr`;
# spec/web/ui/overlays/catalog_spec.cr fails when a committed page drifts.

require "html"
require "json"
require "../src/ui"

module OverlaysCatalog
  OUTPUT_DIRECTORY = File.expand_path("../docs/web-design-system/catalog/effects", __DIR__)
  MEASURED_PATH    = File.join(OUTPUT_DIRECTORY, "overlays-measured.json")

  # One measured gate, as the lanes reported it.
  struct MeasuredGate
    include JSON::Serializable

    getter gate : String = ""
    getter limit : String = ""
    getter web : String = ""
    getter macos : String = ""
  end

  # The gate numbers of one page, keyed by page slug in overlays-measured.json.
  struct MeasuredPage
    include JSON::Serializable

    getter measured_on : String = ""
    getter list_of_gates : Array(MeasuredGate) = [] of MeasuredGate
  end

  # overlays-measured.json: where the numbers were taken, and each page's gates.
  struct MeasuredFile
    include JSON::Serializable

    getter source : String = ""
    getter pages : Hash(String, MeasuredPage) = {} of String => MeasuredPage

    def self.load : MeasuredFile
      return from_json(%({})) unless File.exists?(MEASURED_PATH)
      from_json(File.read(MEASURED_PATH))
    end
  end

  # One live demo on a page. *html* is trusted markup from the renderer or
  # this file; *note* is plain text.
  record Demo, title : String, note : String, html : String, wide : Bool = false

  # One row of a page's timing table.
  record TimingRow, what : String, token : String, value : String

  # Everything one page shows.
  record Entry,
    slug : String,
    survey_row : String,
    title : String,
    lede : String,
    list_of_demos : Array(Demo),
    list_of_timing_rows : Array(TimingRow),
    states : String,
    reduced_motion : String,
    native : String,
    linux : String,
    where_it_runs : String,
    web_only : String,
    modern_replacement : String?

  def self.render(view : UI::View) : String
    UI::Web::Renderer.new.render(view)
  end

  def self.motion : UI::Motion
    UI::Motion.default
  end

  def self.ms(span : Time::Span) : String
    "#{span.total_milliseconds.round.to_i} ms"
  end

  def self.spring(token_name : String) : String
    scale = motion.scale
    spring = case token_name
             when "spring-smooth" then scale.spring_smooth
             when "spring-snappy" then scale.spring_snappy
             else                      scale.spring_interactive
             end
    "response #{spring.response_seconds} s, damping fraction #{spring.damping_fraction}; settles in #{spring.settle_ms.round.to_i} ms"
  end

  RENDER_SERVER = "Off the main thread once started: the compositor on the web, Core Animation's render server on macOS and iOS. The main thread sets the end state once per change."

  def self.accordion_entry : Entry
    faq = UI::Accordion.new(group_name: "catalog-faq", open_index: 0)
    faq.id = "faq"
    faq.add_section("What does the plan cost?") { |section| section.content << UI::Label.new("Twelve dollars a month per seat, billed monthly. Annual billing takes two months off.").as(UI::View) }
    faq.add_section("Can I cancel at any time?") { |section| section.content << UI::Label.new("Yes. Your workspace stays readable for 30 days after you cancel.").as(UI::View) }
    faq.add_section("Do you offer a free trial?") { |section| section.content << UI::Label.new("Fourteen days, every feature, no card needed.").as(UI::View) }
    faq.add_section("Where is my data stored?") { |section| section.content << UI::Label.new("In the region you pick when you create the workspace: US, EU or Australia.").as(UI::View) }

    settings = UI::Accordion.new(group_name: "catalog-settings")
    settings.add_section("Notifications") { |section| section.content << UI::Toggle.new("Email me a weekly summary").as(UI::View) }
    settings.add_section("Privacy") { |section| section.content << UI::Toggle.new("Show my status to teammates").as(UI::View) }

    single = UI::DisclosureGroup.new("Advanced options")
    single.content << UI::Label.new("A section on its own opens and closes without closing others.").as(UI::View)

    Entry.new(
      slug: "48-exclusive-accordion", survey_row: "48", title: "Accordion, one open at a time",
      lede: "Sections that open and close under their headers, where opening one closes the one that was open. The height and the chevron glide on spring-smooth instead of snapping.",
      list_of_demos: [
        Demo.new("Questions", "Open another question: the open one closes as the new one opens.", render(faq), wide: true),
        Demo.new("Settings groups", "Starts with every section closed. Clicking the open header closes it.", render(settings)),
        Demo.new("A section on its own", "A disclosure group with no group name keeps its own state.", render(single)),
      ],
      list_of_timing_rows: [
        TimingRow.new("Height", "spring-smooth", spring("spring-smooth")),
        TimingRow.new("Chevron turn (90 degrees)", "spring-smooth", spring("spring-smooth")),
        TimingRow.new("Header hover in", "duration-fast, ease-out", ms(motion.duration_fast)),
        TimingRow.new("Header press", "instant", "the pressed color in the next frame"),
      ],
      states: "Rest, hover and pressed on each header (drawn by CSS and AppKit in the next frame), focus ring on the header, open and closed for each section. The open index is one value per accordion.",
      reduced_motion: "The height changes at once and the content cross-fades in 100 ms; the chevron turns at once.",
      native: "macOS and iOS: one native stack owns the open index. A click on a header is answered on the main thread at once; frames are set once, and the height and the chevron move as Core Animation layer animations on the spring-smooth spring (CASpringAnimation, mass 1, stiffness (2 pi / 0.5) squared, damping 4 pi / 0.5). Each header is a button that reports its expanded state to VoiceOver.",
      linux: "Static look: every section shows its header; the open one shows its content. Once a GTK renderer exists: GtkExpander rows whose handler collapses the siblings, with a GtkRevealer for the slide.",
      where_it_runs: RENDER_SERVER,
      web_only: "None. Browsers without ::details-content and interpolate-size open and close the sections without the height motion; the one-open rule (the name attribute) works everywhere it is supported.",
      modern_replacement: nil)
  end

  def self.toast_entry : Entry
    live = UI::Snackbar.new("Invoice 2041 sent to Maple & Co.", action_label: "Undo")
    live.id = "toast-live"
    sticky = UI::Snackbar.new("You are offline. Changes save when you reconnect.")
    sticky.id = "toast-sticky"
    sticky.dismiss_after = nil
    at_rest = UI::Snackbar.new("Invoice 2041 sent to Maple & Co.", action_label: "Undo")
    at_rest.is_presented = true
    at_rest.dismiss_after = nil
    show_buttons = %(<div class="row"><button type="button" class="catalog-button" data-show-toast="toast-live">Show the timed toast</button><button type="button" class="catalog-button" data-show-toast="toast-sticky">Show the toast that stays</button></div>)
    Entry.new(
      slug: "80-toast-close", survey_row: "catalog", title: "Toast with a close button",
      lede: "A short message at the bottom of the window with an X to close it. It rises in on spring-snappy and leaves on ease-in over duration-fast, whether the person closes it, takes its action or lets it time out.",
      list_of_demos: [
        Demo.new("At rest", "The toast as it sits on screen: the message, the action and the X close button with its 44-point hit area. This copy is drawn in place and stays.", %(<div class="toast-inline">#{render(at_rest)}</div>), wide: true),
        Demo.new("Timed toast", "Closes itself after 4 s. Rest the pointer on it, or tab into it, and the countdown pauses; leave and it resumes with the time that was left. Escape closes it.", show_buttons + render(live) + render(sticky), wide: true),
      ],
      list_of_timing_rows: [
        TimingRow.new("Enter (opacity and an 8-point rise)", "spring-snappy", spring("spring-snappy")),
        TimingRow.new("Exit (close, action or timeout)", "duration-fast, ease-in", ms(motion.duration_fast)),
        TimingRow.new("Countdown", "dismiss_after", "4 s by default; nil keeps the toast until closed; paused on hover and focus"),
        TimingRow.new("Close button hover in", "duration-fast, ease-out", ms(motion.duration_fast)),
      ],
      states: "Hidden, entering, shown (counting down), paused (pointer or focus inside), leaving. The close button and the action have rest, hover, pressed and focus looks. The close button's hit area is 44 by 44 points.",
      reduced_motion: "Enter and exit become a 100 ms cross-fade with no rise. The countdown is unchanged.",
      native: "macOS and iOS: a Swift toast view with the message, the action and an X drawn from the shipped close icon in a 44-point hit area. Enter and exit are layer animations (opacity and position) on the same tokens. The countdown is one scheduled work item, paused by a tracking area on macOS (made once at mount) and while focus is inside.",
      linux: "Static look: the message and its buttons on an inverse surface. Once a GTK renderer exists: AdwToast in an AdwToastOverlay, which has a close button and timeout of its own.",
      where_it_runs: RENDER_SERVER,
      web_only: "None.",
      modern_replacement: nil)
  end

  def self.tooltip_entry : Entry
    rating = UI::Tooltip.new("Rated 4.9 by 210 guests in the last year")
    rating.content = UI::Button.new("4.9 stars")
    below = UI::Tooltip.new("Opens below when there is no room above")
    below.position = :bottom
    below.content = UI::Button.new("Help")
    trailing = UI::Tooltip.new("Prefers the trailing side")
    trailing.position = :trailing
    trailing.content = UI::Button.new("Details")
    row = UI::HStack.new(spacing: 24.0)
    row << rating.as(UI::View)
    row << below.as(UI::View)
    row << trailing.as(UI::View)
    leading = UI::Tooltip.new("Prefers the leading side")
    leading.position = :leading
    leading.content = UI::Button.new("Notes")
    row << leading.as(UI::View)

    rtl_tip = UI::Tooltip.new("Trailing in a right-to-left page is the left side")
    rtl_tip.position = :trailing
    rtl_tip.content = UI::Button.new("Right to left")
    rtl_row = UI::HStack.new(spacing: 24.0)
    rtl_row << rtl_tip.as(UI::View)
    rtl = %(<div dir="rtl" data-demo="rtl">) + render(rtl_row) + "</div>"

    edges = String.build do |io|
      io << %(<div class="edge-stage" data-edge-stage="tooltip">)
      {"top-left", "top-right", "bottom-left", "bottom-right"}.each do |corner|
        tip = UI::Tooltip.new("This tooltip stays inside the window at the #{corner.sub('-', ' ')} corner")
        tip.content = UI::Button.new(corner.sub('-', ' ').capitalize)
        io << %(<div class="edge edge--#{corner}">) << render(tip) << "</div>"
      end
      io << "</div>"
    end

    Entry.new(
      slug: "04-anchored-tooltip", survey_row: "04", title: "Anchored tooltip",
      lede: "A tooltip tied to its control with CSS anchor positioning. It prefers one side, flips to the other when that side has no room, and never leaves the window.",
      list_of_demos: [
        Demo.new("Preferred sides", "Hover or tab to each button. The bubble waits its delay (500 ms), fades in on ease-out over duration-fast and fades out a little slower.", render(row), wide: true),
        Demo.new("Right to left", "In a right-to-left page the leading and trailing sides swap, as the text direction does.", rtl, wide: true),
        Demo.new("At the window's edges", "Each corner's tooltip flips or slides to stay fully on screen.", edges, wide: true),
      ],
      list_of_timing_rows: [
        TimingRow.new("Delay before it shows", "Tooltip#delay", "500 ms by default"),
        TimingRow.new("Fade in", "duration-fast, ease-out", ms(motion.duration_fast)),
        TimingRow.new("Fade out", "duration-fast, ease-standard", ms(motion.duration_fast)),
      ],
      states: "Hidden; shown on hover or keyboard focus inside the control, after the delay; hidden again when both leave. The bubble is a role=tooltip element named by the control's aria-describedby.",
      reduced_motion: "A fade is already a cross-fade; it keeps the same timing.",
      native: "macOS: the view's toolTip, which AppKit shows after its own delay and keeps on screen. iOS: UIToolTipInteraction on the content (iPad pointer and Mac Catalyst).",
      linux: "Static look: none shown. Once a GTK renderer exists: gtk_widget_set_tooltip_text, which GTK keeps on screen.",
      where_it_runs: RENDER_SERVER,
      web_only: "The flip is CSS (position-try-fallbacks). Browsers without anchor positioning get ap-overlays.js placement, which flips and clamps the same way.",
      modern_replacement: nil)
  end

  def self.cursor_entry : Entry
    link = UI::LinkButton.new("Pricing", "/pricing").with_effect(UI::Effects::StateCursor.new)
    drag = UI::Button.new("Drag to reorder").with_effect(UI::Effects::StateCursor.new(cursor: :grab))
    disabled = UI::Button.new("Archive (disabled)").with_effect(UI::Effects::StateCursor.new)
    disabled_html = render(disabled).sub("<button ", "<button disabled ")
    busy_html = render(UI::Button.new("Saving").with_effect(UI::Effects::StateCursor.new)).sub("<button ", %(<button data-ap-state="busy" aria-busy="true" ))
    row = %(<div class="row">#{render(link)}#{render(drag)}#{disabled_html}#{busy_html}</div>)
    Entry.new(
      slug: "15-state-cursor", survey_row: "15", title: "Pointer per state",
      lede: "The system pointer tells the person what a click will do: a pointing hand on a link, an open hand on a drag handle, \"not allowed\" on a disabled control and the busy pointer while an action runs.",
      list_of_demos: [Demo.new("Four controls", "Move the pointer over each: link, drag handle, disabled, busy.", row, wide: true)],
      list_of_timing_rows: [TimingRow.new("Pointer change", "instant", "the window server draws the new pointer on the next pointer move")],
      states: "Rest, hover, pressed and focus show the named cursor; disabled shows not-allowed; pending and busy show progress on the web.",
      reduced_motion: "No motion; unchanged.",
      native: "macOS: an NSCursor set from the host view's cursor rect (pointingHand, openHand, iBeam, crosshair or arrow), switched to operationNotAllowed by the disabled state hook. AppKit has no public busy arrow, so busy keeps the named cursor. iOS: the system pointer effect on iPad.",
      linux: "Static look: the default pointer. Once a GTK renderer exists: gtk_widget_set_cursor_from_name with the CSS cursor name, switched on the state flags.",
      where_it_runs: "The window server draws the pointer; the main thread changes it once per state change.",
      web_only: "The busy pointer (progress); macOS keeps the named cursor while busy.",
      modern_replacement: "Image cursors read as a 2000s novelty. The modern form, built here, uses system cursors per state only.")
  end

  def self.share_entry : Entry
    share = UI::ShareButton.new("https://example.com/invoices/2041", title: "Invoice 2041")
    share.id = "share-invoice"
    share.text = "Invoice 2041 from Maple & Co."
    fallback = UI::ShareButton.new("https://example.com/reports/q3", label: "Copy link", title: "Q3 report")
    fallback.id = "share-copy"
    row = UI::HStack.new(spacing: 24.0)
    row << share.as(UI::View)
    row << fallback.as(UI::View)
    Entry.new(
      slug: "19-share-button", survey_row: "19", title: "Share button",
      lede: "A button that hands a link to the device's own share sheet: AirDrop, Messages, Mail and the rest. Where the browser has no share sheet, it copies the link and says so.",
      list_of_demos: [Demo.new("Share a link", "Desktop browsers without a share sheet copy the link; the label turns to \"Link copied\" for hold-success.", render(row), wide: true)],
      list_of_timing_rows: [
        TimingRow.new("Success look", "hold-success", ms(motion.hold_success)),
        TimingRow.new("Success color", "duration-base, ease-standard", ms(motion.duration_base)),
        TimingRow.new("Back to rest", "duration-base, ease-standard", ms(motion.duration_base)),
      ],
      states: "Rest, hover, pressed, focus; busy while the share sheet is open; success (\"Shared\" or \"Link copied\") for hold-success; closing the sheet returns to rest with no error look; a refused copy shows the error look for hold-success.",
      reduced_motion: "Color changes only; unchanged.",
      native: "macOS: NSSharingServicePicker shown from the button; picking a service shows the success label. iOS: UIActivityViewController presented from the button.",
      linux: "Static look: a plain button. Once a GTK renderer exists: the XDG desktop portal, or copy-link with an AdwToast.",
      where_it_runs: "The system draws the share sheet. The button's color change runs on the compositor and the render server.",
      web_only: "The copy-link fallback (every native platform has a share sheet).",
      modern_replacement: nil)
  end

  def self.menu_entry : Entry
    actions = UI::MenuButton.new("Actions")
    actions.id = "actions"
    actions.is_pull_down = true
    ["Rename", "Duplicate", "Move to folder", "Export as PDF"].each { |label| actions.add_item(label) }
    actions.add_item("Delete", is_destructive: true)

    sort = UI::MenuButton.new("Sort by")
    sort.id = "sort"
    ["Newest first", "Oldest first", "Name", "Size"].each { |label| sort.add_item(label) }

    info = UI::Popover.new(UI::Label.new("Popovers use the same anchoring: they open below their button and flip above it near the bottom of the window."), :top)
    info.id = "info"
    info.trigger_label = "About this view"
    info.preferred_width = 280.0

    row = UI::HStack.new(spacing: 24.0)
    row << actions.as(UI::View)
    row << sort.as(UI::View)
    row << info.as(UI::View)
    above = UI::Popover.new(UI::Label.new("A popover with its arrow on its bottom edge opens above its button."))
    above.id = "above"
    above.trigger_label = "Opens above"
    above.preferred_width = 240.0
    row << above.as(UI::View)

    rtl_menu = UI::MenuButton.new("RTL menu")
    rtl_menu.id = "rtl-menu"
    rtl_menu.is_pull_down = true
    ["Open", "Share", "Rename"].each { |label| rtl_menu.add_item(label) }
    rtl_row = UI::HStack.new(spacing: 24.0)
    rtl_row << rtl_menu.as(UI::View)
    rtl = %(<div dir="rtl" data-demo="rtl">) + render(rtl_row) + "</div>"

    edges = String.build do |io|
      io << %(<div class="edge-stage" data-edge-stage="menu">)
      {"top-left", "top-right", "bottom-left", "bottom-right"}.each do |corner|
        menu = UI::MenuButton.new(corner.sub('-', ' ').capitalize)
        menu.id = "edge-#{corner}"
        menu.is_pull_down = true
        ["Open", "Share", "Rename", "Move", "Delete"].each { |label| menu.add_item(label) }
        io << %(<div class="edge edge--#{corner}">) << render(menu) << "</div>"
      end
      io << "</div>"
    end

    Entry.new(
      slug: "64-menu-stagger", survey_row: "64", title: "Menus that stay in the window",
      lede: "Menus and popovers drawn in the top layer and anchored to their button. They flip to the side that fits and cap their size to the window, so none spills out of view, and their items arrive one after another and leave in reverse.",
      list_of_demos: [
        Demo.new("Menus and a popover", "Click a button: the items come in a stagger-step apart. Click outside or press Escape: they leave last-first.", render(row), wide: true),
        Demo.new("Right to left", "In a right-to-left page a menu lines up with its button's right edge and opens below it.", rtl, wide: true),
        Demo.new("At the window's edges", "Each corner's menu opens toward the room it has (Seth's catalog note: menus and popovers stay fully visible).", edges, wide: true),
      ],
      list_of_timing_rows: [
        TimingRow.new("Menu enter (opacity, scale from 96 %)", "spring-snappy", spring("spring-snappy")),
        TimingRow.new("Between items", "stagger-step", ms(motion.stagger_step)),
        TimingRow.new("Menu exit", "duration-fast, ease-in", "#{ms(motion.duration_fast)}, after the items' reverse stagger"),
        TimingRow.new("Trigger chevron", "spring-snappy", spring("spring-snappy")),
      ],
      states: "Closed, opening, open, closing. Items have hover, pressed and focus looks; a destructive item uses the danger color; a pop-up menu marks its selected item.",
      reduced_motion: "The menu cross-fades in 100 ms with no scale; items arrive together with no rise.",
      native: "macOS: the system menu (NSMenu through SwiftUI Menu) and NSPopover, which the system keeps on screen and animates itself. The item stagger is not added to system menus. iOS: UIMenu and popover presentation, kept on screen by UIKit.",
      linux: "Static look: the trigger button. Once a GTK renderer exists: GtkPopoverMenu and GtkPopover, which GTK keeps on screen.",
      where_it_runs: RENDER_SERVER,
      web_only: "The item stagger (native platforms draw their system menus). Browsers without anchor positioning get ap-overlays.js placement, which flips and clamps the same way.",
      modern_replacement: nil)
  end

  def self.sheet_entry : Entry
    content = UI::VStack.new(spacing: 12.0, alignment: UI::Alignment::Leading)
    content << UI::Label.new("Welcome back").as(UI::View)
    content << UI::Label.new("Sign in to keep your projects in sync.").as(UI::View)
    ["Continue with Apple", "Continue with Google", "Continue with GitHub", "Continue with email"].each do |label|
      content << UI::Button.new(label).as(UI::View)
    end
    content << UI::Label.new("By continuing you agree to the terms and the privacy policy.").as(UI::View)
    sheet = UI::Sheet.new(content)
    sheet.accessibility_label = "Sign in"
    sheet.is_presented = true
    sheet.id = "sign-in-sheet"
    Entry.new(
      slug: "71-sign-in-sheet", survey_row: "71", title: "Sign-in sheet",
      lede: "A sheet that rises from the bottom edge with a title, a line of context and a column of full-width sign-in buttons. This is the layout only; the sign-in flow belongs to the app.",
      list_of_demos: [Demo.new("Sheet", "The sheet rises in on spring-smooth when presented. Reload the page to see it again.", %(<div class="sheet-frame">#{render(sheet)}</div>), wide: true)],
      list_of_timing_rows: [
        TimingRow.new("Rise in", "spring-smooth", spring("spring-smooth")),
        TimingRow.new("Leave", "duration-base, ease-in", ms(motion.duration_base)),
      ],
      states: "Hidden, rising, shown, leaving. The buttons use the ordinary button states.",
      reduced_motion: "The sheet cross-fades in 100 ms with no rise.",
      native: "macOS and iOS: the system sheet (SwiftUI .sheet over NSWindow sheets and UISheetPresentationController), which the system animates. Sign in with Apple uses ASAuthorizationAppleIDButton in the app.",
      linux: "Static look: the panel along the bottom edge. Once a GTK renderer exists: AdwDialog (libadwaita 1.5).",
      where_it_runs: RENDER_SERVER,
      web_only: "None.",
      modern_replacement: nil)
  end

  def self.list_of_entries : Array(Entry)
    [accordion_entry, toast_entry, tooltip_entry, menu_entry, cursor_entry, share_entry, sheet_entry]
  end

  STYLE = <<-CSS
    :root { font-family: var(--ap-font-sans); color: var(--ap-color-text-primary); background: var(--ap-color-surface-canvas); }
    body { margin: 0; background: var(--ap-color-surface-canvas); }
    main { width: min(100%, 75vw); margin: 0 auto; padding: var(--ap-space-8) 0 var(--ap-space-16); }
    @media (max-width: 720px) { main { width: auto; padding: var(--ap-space-6) var(--ap-space-4); } }
    h1 { font-size: var(--ap-type-headline-size); margin: 0 0 var(--ap-space-2); }
    h2 { font-size: var(--ap-type-title-size); margin: 0; }
    .lede, .prose { color: var(--ap-color-text-secondary); max-width: 70ch; }
    .lede { margin: 0 0 var(--ap-space-8); }
    nav.effects { display: flex; flex-wrap: wrap; gap: var(--ap-space-2) var(--ap-space-4); margin: 0 0 var(--ap-space-6); font-size: var(--ap-type-caption-size); }
    .demos { display: grid; grid-template-columns: repeat(auto-fill, minmax(min(100%, 30rem), 1fr)); gap: var(--ap-space-6); margin-bottom: var(--ap-space-8); }
    .demo { background: var(--ap-color-surface-panel); border: 1px solid var(--ap-color-border-subtle); border-radius: var(--ap-radius-card); padding: var(--ap-space-6); display: flex; flex-direction: column; gap: var(--ap-space-4); min-height: 14rem; }
    .demo--wide { grid-column: 1 / -1; }
    .demo > p { margin: 0; color: var(--ap-color-text-secondary); max-width: 70ch; }
    .stage { flex: 1; display: flex; flex-direction: column; align-items: stretch; justify-content: flex-start; gap: var(--ap-space-4); padding: var(--ap-space-4) var(--ap-space-2); }
    .row { display: flex; flex-wrap: wrap; gap: var(--ap-space-4); align-items: center; }
    .stage .am-button { font: inherit; padding: var(--ap-space-2) var(--ap-space-4); border-radius: var(--ap-radius-md); border: 1px solid var(--ap-color-border-default); background: var(--ap-color-surface-panel); color: var(--ap-color-text-primary); transition: background-color var(--ap-motion-duration-fast) var(--ap-motion-ease-standard); }
    .stage .am-button:hover:not(:disabled) { background: var(--ap-color-surface-sunken); transition: background-color var(--ap-motion-duration-fast) var(--ap-motion-ease-out); }
    .stage .am-button:disabled { opacity: 0.5; }
    .stage .am-button:focus-visible { outline: 2px solid var(--ap-color-border-focus); outline-offset: 2px; }
    .toast-inline .ap-toast { position: static; transform: none; inline-size: fit-content; }
    .catalog-button { font: inherit; padding: var(--ap-space-2) var(--ap-space-4); border-radius: var(--ap-radius-md); border: 1px solid var(--ap-color-border-default); background: var(--ap-color-surface-panel); color: var(--ap-color-text-primary); cursor: pointer; min-height: 44px; }
    .edge-stage { position: relative; min-height: 18rem; border: 1px dashed var(--ap-color-border-default); border-radius: var(--ap-radius-card); }
    .edge { position: absolute; }
    .edge--top-left { top: var(--ap-space-2); left: var(--ap-space-2); }
    .edge--top-right { top: var(--ap-space-2); right: var(--ap-space-2); }
    .edge--bottom-left { bottom: var(--ap-space-2); left: var(--ap-space-2); }
    .edge--bottom-right { bottom: var(--ap-space-2); right: var(--ap-space-2); }
    .sheet-frame .ap-sheet { max-inline-size: 28rem; margin-inline: auto; }
    .sheet-frame .ap-sheet__content > div { align-items: stretch !important; }
    .sheet-frame .ap-sheet__content > div > span:first-child { font-size: var(--ap-type-title-size) !important; font-weight: 600; }
    .sheet-frame .ap-sheet__content > div > span:not(:first-child) { font-size: var(--ap-type-body-size) !important; color: var(--ap-color-text-secondary) !important; }
    .sheet-frame .ap-sheet__content button { inline-size: 100%; min-block-size: 44px; font: inherit; border: 1px solid var(--ap-color-border-default); border-radius: var(--ap-radius-md); background: var(--ap-color-surface-panel); color: var(--ap-color-text-primary); cursor: pointer; transition: background-color var(--ap-motion-duration-fast) var(--ap-motion-ease-standard); }
    .sheet-frame .ap-sheet__content button:hover { background: var(--ap-color-surface-sunken); }
    .sheet-frame .ap-sheet__content button:focus-visible { outline: 2px solid var(--ap-color-border-focus); outline-offset: 2px; }
    .sheet-frame { position: relative; min-height: 26rem; overflow: hidden; transform: translateZ(0); border-radius: var(--ap-radius-card); background: var(--ap-color-surface-sunken); }
    table { border-collapse: collapse; width: 100%; margin: 0 0 var(--ap-space-8); }
    th, td { text-align: left; padding: var(--ap-space-2) var(--ap-space-3); border-bottom: 1px solid var(--ap-color-border-subtle); vertical-align: top; }
    th { font-weight: 600; color: var(--ap-color-text-secondary); width: 14rem; }
    td { max-width: 70ch; }
    code { font-family: var(--ap-font-mono); font-size: 0.92em; }
  CSS

  SHOW_TOAST_SCRIPT = <<-JS
    <script type="module">
      // The catalog's "Show" buttons present a toast again.
      import { showToast } from "../../../../public/js/ap-overlays.js";
      for (const button of document.querySelectorAll("[data-show-toast]")) {
        button.addEventListener("click", () => showToast(document.getElementById(button.dataset.showToast)));
      }
    </script>
  JS

  def self.escape(text : String) : String
    HTML.escape(text)
  end

  def self.page(entry : Entry, entries : Array(Entry), measured : MeasuredFile) : String
    String.build do |io|
      io << "<!doctype html>\n<html lang=\"en\">\n<head>\n<meta charset=\"utf-8\">\n"
      io << "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">\n"
      io << "<title>" << escape(entry.title) << "</title>\n"
      io << "<!-- GENERATED by scripts/regenerate_overlays_catalog.cr. Do not edit by hand. -->\n"
      io << "<link rel=\"stylesheet\" href=\"../../../../src/ui/design_tokens/dist/web_tokens.css\">\n"
      io << "<link rel=\"stylesheet\" href=\"../../../../public/css/ap-overlays.css\">\n"
      io << "<style>\n" << STYLE << "\n</style>\n</head>\n<body>\n<main>\n"
      io << "<nav class=\"effects\" aria-label=\"Disclosure, overlays and toasts\">"
      entries.each do |other|
        if other.slug == entry.slug
          io << "<strong>" << escape(other.title) << "</strong>"
        else
          io << "<a href=\"" << other.slug << ".html\">" << escape(other.title) << "</a>"
        end
      end
      io << "</nav>\n"
      io << "<h1>" << escape(entry.title) << "</h1>\n"
      row_text = entry.survey_row == "catalog" ? "From the catalog vision page." : "Survey row #{entry.survey_row}."
      io << "<p class=\"lede\">" << escape(entry.lede) << " " << row_text << "</p>\n"
      io << "<div class=\"demos\">\n"
      entry.list_of_demos.each do |demo|
        io << "<section class=\"demo" << (demo.wide ? " demo--wide" : "") << "\"><h2>" << escape(demo.title) << "</h2><p>" << escape(demo.note) << "</p>"
        io << "<div class=\"stage\">" << demo.html << "</div></section>\n"
      end
      io << "</div>\n"
      io << "<h2>Timing</h2>\n<table><tbody>\n"
      entry.list_of_timing_rows.each do |row|
        io << "<tr><th>" << escape(row.what) << "</th><td><code>" << escape(row.token) << "</code></td><td>" << escape(row.value) << "</td></tr>\n"
      end
      io << "</tbody></table>\n"
      io << "<h2>Behavior</h2>\n<table><tbody>\n"
      rows = [
        {"States", entry.states},
        {"Reduce Motion", entry.reduced_motion},
        {"Where it runs", entry.where_it_runs},
        {"macOS and iOS", entry.native},
        {"Linux (native)", entry.linux},
        {"Android and watchOS", "The static look."},
        {"Web only", entry.web_only},
      ]
      if replacement = entry.modern_replacement
        rows << {"Modern replacement", replacement}
      end
      rows.each { |label, text| io << "<tr><th>" << escape(label) << "</th><td>" << escape(text) << "</td></tr>\n" }
      io << "</tbody></table>\n"
      io << "<h2>Gate numbers</h2>\n"
      if measured_page = measured.pages[entry.slug]?
        io << "<p class=\"prose\">Measured " << escape(measured_page.measured_on) << " (" << escape(measured.source) << ").</p>\n"
        io << "<table><thead><tr><th>Gate</th><th>Limit</th><th>Web</th><th>macOS</th></tr></thead><tbody>\n"
        measured_page.list_of_gates.each do |gate|
          io << "<tr><td>" << escape(gate.gate) << "</td><td>" << escape(gate.limit) << "</td><td>" << escape(gate.web) << "</td><td>" << escape(gate.macos) << "</td></tr>\n"
        end
        io << "</tbody></table>\n"
      else
        io << "<p class=\"prose\">Not measured yet.</p>\n"
      end
      io << "</main>\n"
      io << SHOW_TOAST_SCRIPT << "\n" if entry.list_of_demos.any?(&.html.includes?("data-show-toast"))
      io << "<script type=\"module\" src=\"../../../../public/js/ap-controls.js\"></script>\n"
      io << "<script type=\"module\" src=\"../../../../public/js/ap-overlays.js\"></script>\n</body>\n</html>\n"
    end
  end

  # Every page, by file name.
  def self.pages : Hash(String, String)
    entries = list_of_entries
    measured = MeasuredFile.load
    entries.to_h { |entry| {"#{entry.slug}.html", page(entry, entries, measured)} }
  end
end
