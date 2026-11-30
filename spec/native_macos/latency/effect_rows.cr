# The effect rows asset_pipeline registers in the macOS tap-latency lane:
# one line per effect (effect_row_registry.cr explains each choice). The
# row runs as `effect_<NN>_<slug>` on m4-mini-01 with every other lane row.
#
# Add an effect on a control:
#   TapLatencyProbe::EffectRows.add_effect 9, "digit_roll", on: :label, motion: :state, scenario: :patch { UI::Effects::DigitRoll.new }
# Add an effect that is a view of its own (scenario: :patch patches it on
# every tap, so its builder can follow TapLatencyProbe.tap_count):
#   TapLatencyProbe::EffectRows.add_view 30, "status_dot", motion: :loop { UI::StatusDot.new("Live", tone: :live) }
# Add an effect that is a control style rather than a UI::Effect (the probe
# puts its state probe effect on the tapped control, so the state gates
# still apply):
#   TapLatencyProbe::EffectRows.add_style 51, "drawn_check_mark", on: :toggle, motion: :state, scenario: :revert do |view| ... end

# The lane's own state probe: a tint per state on every row's button and on
# the tapped one, so the row measures the state hooks themselves (hover,
# pressed, focus, disabled and the action phases reach an effect).
TapLatencyProbe::EffectRows.add_effect 0, "state_probe", on: :button, motion: :state, hover: true { TapLatencyProbe::StateProbeEffect.new }

# Value roll and stroke draw (BUILD_PLAN C3). The digit roll goes on every
# label, and every tap changes the labels, so each patch rolls them; it runs
# on the 120-row screen too. The drawn check mark is the checkbox style of
# the switch whose action fails, so the row sees the mark undraw on revert.
# The stepper roll is a stepper added to every row whose value is the tap
# count, so every tap patches each stepper's value and its digits roll.
TapLatencyProbe::EffectRows.add_effect 9, "digit_roll", on: :label, motion: :state, scenario: :patch, lists: true { UI::Effects::DigitRoll.new }
TapLatencyProbe::EffectRows.add_style 51, "drawn_check_mark", on: :toggle, motion: :state, scenario: :revert do |view|
  view.style = UI::ToggleStyle::Checkbox if view.is_a?(UI::Toggle)
end
TapLatencyProbe::EffectRows.add_view 78, "stepper_roll", motion: :state, scenario: :patch do
  UI::Stepper.new(0.0, 99.0, (TapLatencyProbe.tap_count % 100).to_f)
end
