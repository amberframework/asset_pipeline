# The C6b catalog pages (BUILD_PLAN C6b, control shape and indicator
# motion): the split button, connected buttons, lit button, expressive
# switch, gliding indicator and press squeeze. Each demo is rendered by
# `UI::Web::Renderer` from the same views a native app builds.

module EffectsCatalog
  def self.segmented(list_of_segments : Array(String), selected : Int32, style : UI::SegmentedControlStyle, label : String, element_id : String? = nil) : UI::SegmentedControl
    control = UI::SegmentedControl.new(list_of_segments, selected)
    control.style = style
    control.accessibility_label = label
    control.id = element_id
    control
  end

  def self.expressive_toggle(label : String, is_on : Bool, disabled : Bool = false) : UI::Toggle
    toggle = UI::Toggle.new(label, is_on)
    toggle.style = UI::ToggleStyle::Expressive
    toggle.disabled = disabled
    toggle
  end

  def self.list_of_control_shape_entries : Array(Entry)
    save = UI::SplitButton.new("Save") { }
    save.id = "split-save"
    save.add_item("Save as…") { }
    save.add_item("Save a copy") { }
    save.add_item("Export") { }
    send = UI::SplitButton.new("Send") { }
    send.add_item("Schedule send") { }
    send.add_item("Send without tracking") { }
    send.add_item("Discard draft", is_destructive: true) { }

    range = segmented(["Day", "Week", "Month"], 1, :connected, "Range", "connected-range")
    alignment = segmented(["Left", "Center", "Right", "Justify"], 0, :connected, "Alignment")

    lit_row = UI::HStack.new(spacing: 24.0, alignment: UI::Alignment::Center)
    lit_row << UI::Button.new("Get started").tap(&.id=("lit-default")).with_effect(UI::Effects::LitButton.new).as(UI::View)
    lit_row << UI::Button.new("Upgrade").with_effect(UI::Effects::LitButton.new(color: UI::Color.new(r: 0.357, g: 0.357, b: 0.941))).as(UI::View)
    lit_squeeze = UI::Button.new("Hold to talk").with_effect(UI::Effects::LitButton.new(corner_radius: 22.0)).with_effect(UI::Effects::PressSqueeze.new(scale: 0.94))

    switches = UI::VStack.new(spacing: 8.0, alignment: UI::Alignment::Leading)
    switches << expressive_toggle("Wi-Fi", true).tap(&.id=("expressive-on")).as(UI::View)
    switches << expressive_toggle("Bluetooth", false).tap(&.id=("expressive-off")).as(UI::View)
    switches << expressive_toggle("Airplane mode (disabled)", false, disabled: true).as(UI::View)
    side_by_side = UI::VStack.new(spacing: 8.0, alignment: UI::Alignment::Leading)
    side_by_side << UI::Toggle.new("Default switch", true).as(UI::View)
    side_by_side << expressive_toggle("Expressive switch", true).as(UI::View)

    billing = segmented(["Monthly", "Yearly", "Team"], 0, :gliding, "Billing period", "gliding-billing")
    sections = segmented(["Overview", "Activity", "Members", "Settings"], 2, :gliding, "Section")

    squeeze_row = UI::HStack.new(spacing: 24.0, alignment: UI::Alignment::Center)
    squeeze_row << UI::Button.new("Send").tap(&.id=("squeeze-default")).with_effect(UI::Effects::PressSqueeze.new).as(UI::View)
    squeeze_row << UI::Button.new("Archive").with_effect(UI::Effects::PressSqueeze.new).as(UI::View)
    squeeze_large = UI::Button.new("Hold to record").with_effect(UI::Effects::PressSqueeze.new(scale: 0.94))

    press_curves = "Press-in on spring-interactive (#{ms(motion.spring_interactive.response)} response, 90 % in #{(motion.spring_interactive.seconds_to_reach(0.9) * 1000).round.to_i} ms)"

    [
      Entry.new(
        slug: "16-split-button", survey_row: "16", title: "Split button",
        lede: "A pill cut in two: the leading half runs the action, the trailing half opens a menu of related actions under the pill. While the menu is open, the menu half becomes a circle and its chevron turns over.",
        list_of_demos: [
          Demo.new("Save with options", "Press either half: it darkens at once and its inner corners round. Open the menu: it sits under the pill, leading edges aligned.", render(save)),
          Demo.new("Near the edge", "The menu flips above or to the other side when it would leave the screen, so it is always fully visible.", render(send)),
        ],
        list_of_timing_rows: [
          TimingRow.new("Press in", "spring-interactive", "#{press_curves}; the darker fill lands in the first frame"),
          TimingRow.new("Release", "spring-snappy", "#{ms(motion.spring_snappy.settle_duration)} to settle; fill back over duration-fast, ease-out"),
          TimingRow.new("Menu half to circle, chevron turn", "spring-snappy", "on open and on close"),
        ],
        states: "Rest, hover, pressed (per half), open (menu showing), focus (a ring per half). The primary half follows the button's action contract when the app gives it one.",
        reduced_motion: "Web: the corner and chevron changes take 100 ms with no overshoot. macOS: the new shape shows with a 100 ms cross-fade. The press color still lands in the first frame.",
        native: "macOS: an AppKit view drawn with layers, each half a CAShapeLayer whose per-corner path morphs on a CASpringAnimation; the chevron turns by transform.rotation; the menu is a native NSMenu, started on the next run-loop turn so the open motion commits first. iOS and the SwiftUI facade: a button and a pull-down menu button side by side.",
        where_it_runs: "macOS: Core Animation on the render server. Web: the chevron turns on the compositor; the corner radii take one style and paint pass per frame on the main thread; the web lane measures that time on this page.",
        effect: nil,
        web_only: "None. The web uses a popover and CSS anchor positioning with position-try fallbacks; a browser without anchor positioning shows the popover centered.",
        modern_replacement: nil,
        view_linux_fallback: UI::Effect::LinuxFallback.new(
          static_look: "a button and a menu button side by side",
          gtk_technique: "AdwSplitButton with a GtkPopoverMenu; GTK CSS rotate on the arrow")),
      Entry.new(
        slug: "17-connected-buttons", survey_row: "17", title: "Connected buttons",
        lede: "A row of buttons cut from one pill, the Material 3 replacement for the segmented control. The selected one rounds into its own pill; a pressed one's inner corners tighten under the finger.",
        list_of_demos: [
          Demo.new("Range", "Pick a range: the new one morphs into a pill, the old one goes back to the row.", render(range)),
          Demo.new("Alignment", "Four pieces; only the outer corners of the row are round.", render(alignment)),
        ],
        list_of_timing_rows: [
          TimingRow.new("Press in", "spring-interactive", "#{press_curves}; inner corners 8 to 4 points, fill darkens in the first frame"),
          TimingRow.new("Release and selection", "spring-snappy", "#{ms(motion.spring_snappy.settle_duration)} to settle, overshoot #{(motion.spring_snappy.overshoot * 100).round(1)} %"),
          TimingRow.new("Fill and text color", "duration-fast", "#{ms(motion.duration_fast)}, ease-out"),
        ],
        states: "Rest, hover, pressed, selected, focus. Selection is optimistic: it shows at once, and on_change runs once per change.",
        reduced_motion: "Web: shape changes take 100 ms with no overshoot. macOS: the new shape shows with a 100 ms cross-fade. Colors fade as usual.",
        native: "macOS: one CAShapeLayer per segment with a per-corner rounded path (APSKShapeMorph) that morphs on a CASpringAnimation, text in CATextLayers, VoiceOver as a radio group. iOS and the default style keep the system segmented control.",
        where_it_runs: "macOS: Core Animation on the render server (a path morph). Web: the corner radii and colors take one style and paint pass per frame on the main thread; the web lane measures that time on this page.",
        effect: nil,
        web_only: "None. Radio inputs in labels give the browser's own arrow keys and accessibility.",
        modern_replacement: nil,
        view_linux_fallback: UI::Effect::LinuxFallback.new(
          static_look: "a linked box of toggle buttons with the selected one filled",
          gtk_technique: "GTK CSS per-corner border-radius with a transition on :checked and :active children of a .linked box")),
      Entry.new(
        slug: "36-lit-button", survey_row: "36", title: "Lit button",
        lede: "A filled button that looks lit from above: a soft gradient, a line of light on the top edge, a shade on the bottom edge, a tight contact shadow and a glow in its own color. On press the light flips and the button sinks 1 point.",
        list_of_demos: [
          Demo.new("Brand and custom color", "Press and hold: the highlight and glow go and an inner shadow presses in, all in the first frame.", render(lit_row)),
          Demo.new("With the press squeeze", "The two effects combine: the light flips and the button shrinks to 0.94.", render(lit_squeeze)),
        ],
        list_of_timing_rows: [
          TimingRow.new("Pressed light", "none", "no transition: fully on screen in the first frame"),
          TimingRow.new("Sink 1 point", "spring-interactive", press_curves),
          TimingRow.new("Light back", "duration-fast", "#{ms(motion.duration_fast)}, ease-out"),
          TimingRow.new("Rise back", "spring-snappy", "#{ms(motion.spring_snappy.settle_duration)} to settle"),
        ],
        states: "Rest (lit), pressed (flipped). Hover, focus, disabled and the action phases keep the button's own looks.",
        reduced_motion: "The light still flips and the button does not sink. macOS: the light comes back with a 100 ms cross-fade. Web: the shadows fade back over duration-fast (150 ms) and the gradient returns at once.",
        native: "macOS: the AppKit button hands its surface to the effect (APSKEffectSurfaceHost): it turns borderless, keeps its push-button size and draws its title in white over the effect's layers (a CAGradientLayer fill with 1 and 2 point edge layers, shadow layers with shadowPath for the contact shadow and the glow, an inner shadow from a clipped ring). A view that cannot hand over its surface gets the glow and contact shadow only.",
        where_it_runs: "macOS: Core Animation on the render server. Web: the sink is a compositor translate; the light flips in one frame and its shadows fade with one paint pass per frame on the main thread; the web lane measures that time on this page.",
        effect: UI::Effects::LitButton.new,
        web_only: "None.",
        modern_replacement: nil),
      Entry.new(
        slug: "47-expressive-switch", survey_row: "47", title: "Expressive switch",
        lede: "The Material 3 switch: a small quiet thumb when off, a larger thumb with a check mark when on, and a still larger one while pressed. It is an extra style, toggle style :expressive; the default switch stays the platform's own.",
        list_of_demos: [
          Demo.new("States", "On, off, and disabled. Press and hold: the thumb grows to 28 points and stays visible.", render(switches)),
          Demo.new("Beside the default switch", "The default stays NSSwitch on macOS and the system switch elsewhere.", render(side_by_side)),
        ],
        list_of_timing_rows: [
          TimingRow.new("Press in: thumb to 28", "spring-interactive", press_curves),
          TimingRow.new("Flip: thumb slides and resizes", "spring-snappy", "#{ms(motion.spring_snappy.settle_duration)} to settle"),
          TimingRow.new("Track fill and outline", "duration-fast", "#{ms(motion.duration_fast)}, ease-out"),
          TimingRow.new("Check mark draws in", "spring-smooth", "90 % in #{(motion.spring_smooth.seconds_to_reach(0.9) * 1000).round.to_i} ms"),
          TimingRow.new("Revert after a failure", "spring-smooth, duration-slow", "held to #{ms(motion.duration_slow)}, so at least 300 ms of motion"),
        ],
        states: "Off, on, pressed (thumb 28, always visible), focus (ring around the track), disabled (0.5 opacity), busy (spinner in the slot beside it), error (the thumb slides back and the track takes the error color until the next flip).",
        reduced_motion: "macOS: every move and resize becomes its end state with a 100 ms cross-fade. Web: the thumb moves and resizes in 100 ms with no overshoot. The error color still shows.",
        native: "macOS: APSKExpressiveSwitch, an NSControl drawn with a track, a thumb and a check-mark CAShapeLayer; the thumb's size and place spring on CASpringAnimation. It sits in the same toggle view as NSSwitch, so the busy slot, error ring, revert and effect state hooks are shared. iOS and the SwiftUI facade keep the system switch.",
        where_it_runs: "macOS: Core Animation on the render server. Web: the thumb's left, width and height take one layout and paint pass per frame on the main thread; the web lane measures that time on this page.",
        effect: nil,
        web_only: "None.",
        modern_replacement: nil,
        view_linux_fallback: UI::Effect::LinuxFallback.new(
          static_look: "the system GtkSwitch",
          gtk_technique: "a custom widget, or GtkSwitch style classes with CSS transitions on min-width, min-height and margin for the slider")),
      Entry.new(
        slug: "55-gliding-indicator", survey_row: "55", title: "Gliding indicator",
        lede: "One pill behind the selected item that glides to the next selection, for segmented controls, tab bars and pricing switches. The glowing hover-following look is premium; this is the core mechanism.",
        list_of_demos: [
          Demo.new("Billing period", "Pick Yearly: the pill glides; nothing is measured in script.", render(billing)),
          Demo.new("Sections", "Four items of different widths: the pill takes each one's width as it glides.", render(sections)),
        ],
        list_of_timing_rows: [
          TimingRow.new("Glide", "spring-snappy", "#{ms(motion.spring_snappy.settle_duration)} to settle, 90 % in #{(motion.spring_snappy.seconds_to_reach(0.9) * 1000).round.to_i} ms"),
          TimingRow.new("Text color", "duration-fast", "#{ms(motion.duration_fast)}, ease-out"),
          TimingRow.new("Press", "none", "a light tint on the pressed item in the first frame"),
        ],
        states: "Rest, pressed (tint), selected (the pill), focus (ring).",
        reduced_motion: "The pill moves in 100 ms with no overshoot (web) or cross-fades to its new place (macOS).",
        native: "macOS: one indicator layer (APSKGlidingIndicator) whose bounds, position and corner radius move on a CASpringAnimation to the selected segment's frame; the frames are known from layout, so nothing is measured per frame. iOS and the default style keep the system segmented control.",
        where_it_runs: "macOS: Core Animation on the render server. Web: the indicator's anchored insets take one layout and paint pass per frame on the main thread; the web lane measures that time on this page.",
        effect: nil,
        web_only: "None. CSS anchor positioning places the pill; a browser without it fills the selected item instead.",
        modern_replacement: nil,
        view_linux_fallback: UI::Effect::LinuxFallback.new(
          static_look: "the selected item filled, with no glide",
          gtk_technique: "a custom container that draws the pill in its snapshot and moves its rectangle with an AdwSpringAnimation")),
      Entry.new(
        slug: "56-press-squeeze", survey_row: "56", title: "Press squeeze",
        lede: "A control shrinks a little while it is held and springs back when let go. Core ships it at control scale (0.97 by default, the design guide's press scale); the full-screen squeeze with rounder corners is premium.",
        list_of_demos: [
          Demo.new("Buttons", "Press and hold: the button shrinks to 0.97 and springs back with a small overshoot.", render(squeeze_row)),
          Demo.new("A larger target", "Scale 0.94, as in the survey video.", render(squeeze_large)),
        ],
        list_of_timing_rows: [
          TimingRow.new("Press in", "spring-interactive", "#{press_curves}, inside the timing table's 100 ms for a scale"),
          TimingRow.new("Release", "spring-snappy", "#{ms(motion.spring_snappy.settle_duration)} to settle, overshoot #{(motion.spring_snappy.overshoot * 100).round(1)} %"),
        ],
        states: "Pressed (squeezed); every other state leaves the size alone.",
        reduced_motion: "No scale: the control dims to 85 % while held and fades back, each over 100 ms.",
        native: "macOS and iOS: the view's sublayerTransform scales its content around the center on CASpringAnimation, so the view's frame and the layout never move.",
        where_it_runs: "macOS and iOS: Core Animation on the render server. Web: the compositor (scale and opacity); no main-thread work per frame.",
        effect: UI::Effects::PressSqueeze.new,
        web_only: "None.",
        modern_replacement: nil),
    ]
  end
end
