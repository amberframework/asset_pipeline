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
