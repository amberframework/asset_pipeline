# The effect rows asset_pipeline registers in the macOS tap-latency lane:
# one line per effect (effect_row_registry.cr explains each choice). The
# row runs as `effect_<NN>_<slug>` on m4-mini-01 with every other lane row.
#
# Add an effect on a control:
#   TapLatencyProbe::EffectRows.add_effect 51, "drawn_check", on: :toggle, motion: :state, scenario: :revert { UI::Effects::StrokeDraw.new }
# Add an effect that is a view of its own:
#   TapLatencyProbe::EffectRows.add_view 30, "status_dot", motion: :loop { UI::StatusDot.new("Live", tone: :live) }

# The lane's own state probe: a tint per state on every row's button and on
# the tapped one, so the row measures the state hooks themselves (hover,
# pressed, focus, disabled and the action phases reach an effect).
TapLatencyProbe::EffectRows.add_effect 0, "state_probe", on: :button, motion: :state, hover: true { TapLatencyProbe::StateProbeEffect.new }

# BUILD_PLAN C4, busy indicators: each a view of its own in every row of the
# press screen, moving all the time. The skeleton and the status dot sit in
# list rows, so they also run on the 120-row screen. The staggered entrance
# plays once at mount, so it has no row; the web lane measures it.
TapLatencyProbe::EffectRows.add_view 5, "marquee", motion: :loop { UI::Marquee.new(["Nimbus", "Hexlab", "Quartz"], width: 120.0) }
TapLatencyProbe::EffectRows.add_view 18, "skeleton", motion: :loop, lists: true { UI::Skeleton.new(shape: :line, width: 80.0, height: 10.0) }
TapLatencyProbe::EffectRows.add_view 30, "status_dot", motion: :loop, lists: true { UI::StatusDot.new("Live", tone: :live) }
TapLatencyProbe::EffectRows.add_view 49, "dot_ring", motion: :loop { UI::DotRingLoader.new(diameter: 16.0) }
TapLatencyProbe::EffectRows.add_view 66, "thinking_bar", motion: :loop { UI::ThinkingBar.new(width: 80.0, height: 4.0) }

# Control shape and indicator motion (BUILD_PLAN C6b). The two effects go on
# every row's button and on the tapped one, and move on its press: the
# squeeze on spring-interactive in and spring-snappy out, the lit button's
# light flip and 1-point sink.
TapLatencyProbe::EffectRows.add_effect 56, "press_squeeze", on: :button, motion: :state { UI::Effects::PressSqueeze.new }
TapLatencyProbe::EffectRows.add_effect 36, "lit_button", on: :button, motion: :state { UI::Effects::LitButton.new }
# The three drawn controls and the expressive switch: each is added to every
# row, and is the control the probe taps, so every tap runs its motion on
# the press row's gates. The segmented controls are clicked on their first
# and last segments in turn, starting on the middle one, so every tap
# selects (the morph, the glide);
# the split button on its primary half (the press morph); the switch on its
# switch (the thumb grows, then flips). Each control's callback reports the
# tap to the probe (`record_tap`), as the probe button's action does.
TapLatencyProbe::EffectRows.add_view 16, "split_button", motion: :state, taps: true, click_at: {0.3, 0.3} do
  split = UI::SplitButton.new("Save") { TapLatencyProbe::EffectRows.record_tap }
  split.add_item("Save as…") { }
  split.as(UI::View)
end
TapLatencyProbe::EffectRows.add_view 17, "connected_buttons", motion: :state, taps: true, click_at: {0.17, 0.83} do
  control = UI::SegmentedControl.new(["Day", "Week", "Month"], 1) { |_| TapLatencyProbe::EffectRows.record_tap }
  control.style = UI::SegmentedControlStyle::Connected
  control.as(UI::View)
end
TapLatencyProbe::EffectRows.add_view 47, "expressive_switch", motion: :state, taps: true do
  toggle = UI::Toggle.new("Alerts", true) { |_| TapLatencyProbe::EffectRows.record_tap }
  toggle.style = UI::ToggleStyle::Expressive
  toggle.as(UI::View)
end
TapLatencyProbe::EffectRows.add_view 55, "gliding_indicator", motion: :state, taps: true, click_at: {0.17, 0.83} do
  control = UI::SegmentedControl.new(["Monthly", "Yearly", "Team"], 1) { |_| TapLatencyProbe::EffectRows.record_tap }
  control.style = UI::SegmentedControlStyle::Gliding
  control.as(UI::View)
end
# The expressive switch whose action fails (toggle_failure): it shows its new
# value, the save fails after 600 ms, and it slides back on spring-smooth
# with the error mark. Every toggle on the screen takes the style.
TapLatencyProbe::EffectRows.add_switch_style 47, "expressive_switch_revert", UI::ToggleStyle::Expressive, scenario: :revert

# Wave C6a: the disclosure, overlay and toast rows. Each added view mounts
# beside the probe's controls so its first frame and per-frame cost are
# measured with the rest of the screen. Rows 48 and 80 also act on the first
# row's view on every tap, as the person would: 48 clicks a header (the
# other section each time, so every tap opens one and closes one), and 80
# closes the toast with its X on odd taps and presents it again on even
# ones; each row gates the main-thread time that action adds.
TapLatencyProbe::EffectRows.add_view 48, "accordion", motion: :state,
  drive: ->(view : Void*, tap_number : Int32) { LibSwiftKitOverlays.apsk_accordion_click_header(view, tap_number % 2) } do
  accordion = UI::Accordion.new(group_name: "probe-accordion", open_index: 0)
  accordion.add_section("Shipping") { |section| section.content << UI::Label.new("Ships in two days.") }
  accordion.add_section("Returns") { |section| section.content << UI::Label.new("Free returns for 30 days.") }
  accordion.as(UI::View)
end
TapLatencyProbe::EffectRows.add_view 80, "toast_close", motion: :state,
  drive: ->(view : Void*, tap_number : Int32) {
    if tap_number.odd?
      LibSwiftKitOverlays.apsk_toast_leave(view, 0)
    else
      LibSwiftKitOverlays.apsk_toast_present(view)
    end
  } do
  toast = UI::Snackbar.new("Draft saved")
  toast.action_label = "Undo"
  toast.is_presented = true
  toast.dismiss_after = nil
  toast.as(UI::View)
end
TapLatencyProbe::EffectRows.add_view 4, "anchored_tooltip", motion: :static do
  tooltip = UI::Tooltip.new("Copies the link")
  tooltip.content = UI::Button.new("Copy")
  tooltip.as(UI::View)
end
TapLatencyProbe::EffectRows.add_view 19, "share_button", motion: :static do
  UI::ShareButton.new("https://example.com/report", label: "Share").as(UI::View)
end
# The pointer is drawn by the window server, so a cursor change paints no
# window pixels; the row measures taps on controls that carry the effect,
# and the hover pointer itself is proven by spec/native_macos/overlays_spec.cr.
TapLatencyProbe::EffectRows.add_effect 15, "state_cursor", on: :button, motion: :state do
  UI::Effects::StateCursor.new(UI::Effects::StateCursor::Cursor::PointingHand)
end

# Surfaces (BUILD_PLAN C5). Each is drawn once and moves with no control
# state: a frosted panel (rows 08 and 61, one material layer), a squircle
# tile (rows 14 and 57, the corner shape token), a pattern canvas (row 43)
# and an avatar whose photo is decoded and cropped by Apple Vision on a
# ui-work worker (row 45). All four run on the 120-row screen too, where a
# list would carry them.
TapLatencyProbe::EffectRows.add_view 8, "frosted_material", motion: :static, lists: true { TapLatencyProbe::SurfaceRowViews.frosted_panel }
TapLatencyProbe::EffectRows.add_view 14, "squircle_corners", motion: :static, lists: true { TapLatencyProbe::SurfaceRowViews.squircle_tile }
TapLatencyProbe::EffectRows.add_view 43, "background_patterns", motion: :static, lists: true { TapLatencyProbe::SurfaceRowViews.pattern_canvas }
TapLatencyProbe::EffectRows.add_view 45, "face_crop_avatar", motion: :static, lists: true { TapLatencyProbe::SurfaceRowViews.avatar }

module TapLatencyProbe
  # The small views the surfaces rows add to every row of the probe screen.
  module SurfaceRowViews
    PORTRAIT = File.expand_path("../../fixtures/images/avatar_portrait.jpg", __DIR__)

    def self.frosted_panel : UI::View
      panel = UI::ZStack.new
      panel.minimum_width = 64.0
      panel.maximum_width = 64.0
      panel.minimum_height = 24.0
      panel.corner_radius = 8.0
      panel.with_effect(UI::Effects::FrostedMaterial.new(thickness: :thin))
    end

    def self.squircle_tile : UI::View
      tile = UI::ZStack.new
      tile.minimum_width = 24.0
      tile.maximum_width = 24.0
      tile.minimum_height = 24.0
      tile.corner_radius = 7.0
      tile.corner_shape = UI::CornerShape::Squircle
      tile.background = UI::Color.new(r: 0.36, g: 0.42, b: 0.95, a: 1.0)
      tile
    end

    def self.pattern_canvas : UI::View
      canvas = UI::ZStack.new
      canvas.minimum_width = 48.0
      canvas.maximum_width = 48.0
      canvas.minimum_height = 24.0
      canvas.with_effect(UI::Effects::BackgroundPattern.new(:dots))
    end

    def self.avatar : UI::View
      UI::Avatar.new(PORTRAIT, diameter: 24.0, initials: "MR")
    end
  end
end

# Theme and color utilities (BUILD_PLAN C1). Each is drawn once: colors are
# baked when tokens are built and set at mount, so nothing runs per frame.
# The rows prove the themed controls add no cost to a tap: an option
# checkbox (row 10, state bound in code where the web uses :has()), a text
# field with the brand caret (rows 21 and 73), a fill with its baked hover
# and pressed tints (row 40), a text area with brand selection (row 42), a
# slider in the control accent (row 72), a label whose color is picked for
# its fill (row 74) and a label in appearance-following colors (row 76).
TapLatencyProbe::EffectRows.add_view 10, "has_state_binding", motion: :static { UI::Checkbox.new("Option", true) }
TapLatencyProbe::EffectRows.add_view 21, "caret_color", motion: :static, lists: true { UI::TextField.new("Search", text: "Caret") }
TapLatencyProbe::EffectRows.add_view 40, "color_mix_tints", motion: :static, lists: true { TapLatencyProbe::ThemeRowViews.tinted_fill }
TapLatencyProbe::EffectRows.add_view 42, "brand_selection", motion: :static { UI::TextArea.new("Notes") }
TapLatencyProbe::EffectRows.add_view 72, "accent_color", motion: :static { UI::Slider.new(0.0, 1.0, 0.6) }
TapLatencyProbe::EffectRows.add_view 74, "contrast_label", motion: :static, lists: true { TapLatencyProbe::ThemeRowViews.label_on_fill }
TapLatencyProbe::EffectRows.add_view 76, "light_dark", motion: :static { TapLatencyProbe::ThemeRowViews.scheme_label }

module TapLatencyProbe
  # The small views the theme rows add to every row of the probe screen.
  module ThemeRowViews
    # Worked out once for the whole screen; every row reads the stored
    # colors, as an app reads its theme.
    class_getter theme : UI::DesignTokens::ThemeColors do
      UI::DesignTokens::ThemeColors.for(UI::DesignTokens::Tokens.default, :light)
    end

    class_getter danger_fill : UI::DesignTokens::FillColors do
      theme.fill_colors_for("danger", UI::DesignTokens::Tokens.default.colors_light.danger)
    end

    class_getter warning_fill : UI::DesignTokens::FillColors do
      theme.fill_colors_for("warning", UI::DesignTokens::Tokens.default.colors_light.warning)
    end

    def self.ui_color(color : UI::DesignTokens::Color) : UI::Color
      UI::Color.new(r: color.r, g: color.g, b: color.b, a: color.alpha)
    end

    # A danger fill in its pressed tint: the baked mix, not a runtime one.
    def self.tinted_fill : UI::View
      danger = danger_fill
      tile = UI::ZStack.new
      tile.minimum_width = 32.0
      tile.maximum_width = 32.0
      tile.minimum_height = 20.0
      tile.corner_radius = 6.0
      tile.background = ui_color(danger.pressed)
      tile
    end

    # "Aa" on the warning fill, in the label color picked by WCAG contrast.
    def self.label_on_fill : UI::View
      warning = warning_fill
      label = UI::Label.new("Aa")
      label.text_color_role = nil
      label.text_color = ui_color(warning.label)
      label.background = ui_color(warning.fill)
      label
    end

    # A label in the primary text role, which follows light and dark.
    def self.scheme_label : UI::View
      UI::Label.new("Theme")
    end
  end
end
