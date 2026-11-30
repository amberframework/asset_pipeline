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

# Control shape and indicator motion (BUILD_PLAN C6b). The two effects go on
# every row's button and on the tapped one, and move on its press: the
# squeeze on spring-interactive in and spring-snappy out, the lit button's
# light flip and 1-point sink.
TapLatencyProbe::EffectRows.add_effect 56, "press_squeeze", on: :button, motion: :state { UI::Effects::PressSqueeze.new }
TapLatencyProbe::EffectRows.add_effect 36, "lit_button", on: :button, motion: :state { UI::Effects::LitButton.new }
# The three drawn controls and the expressive switch, one on every row: the
# rows prove they mount and sit on screen with no regression on the press
# row. Their own presses and selections are measured by the Swift tests and
# the web lane's control-shape pages.
TapLatencyProbe::EffectRows.add_view 16, "split_button", motion: :static do
  split = UI::SplitButton.new("Save") { }
  split.add_item("Save as…") { }
  split.as(UI::View)
end
TapLatencyProbe::EffectRows.add_view 17, "connected_buttons", motion: :static do
  control = UI::SegmentedControl.new(["Day", "Week", "Month"], 1) { |_| }
  control.style = UI::SegmentedControlStyle::Connected
  control.as(UI::View)
end
TapLatencyProbe::EffectRows.add_view 47, "expressive_switch", motion: :static do
  toggle = UI::Toggle.new("Alerts", true)
  toggle.style = UI::ToggleStyle::Expressive
  toggle.as(UI::View)
end
TapLatencyProbe::EffectRows.add_view 55, "gliding_indicator", motion: :static do
  control = UI::SegmentedControl.new(["Monthly", "Yearly"], 0) { |_| }
  control.style = UI::SegmentedControlStyle::Gliding
  control.as(UI::View)
end
