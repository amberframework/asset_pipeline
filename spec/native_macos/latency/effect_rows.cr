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

# BUILD_PLAN C2, layout utilities: drawn once, so each row only proves no
# regression (40 taps). Each adds a view carrying the utility to every row of
# the press screen. Labels with collapsed whitespace sit in list rows, so that
# row also runs on the 120-row screen.
TapLatencyProbe::EffectRows.add_view 13, "aspect_ratio", motion: :static { UI::Rectangle.new(32.0, 18.0).aspect_ratio(16, 9) }
TapLatencyProbe::EffectRows.add_view 44, "whitespace_collapse", motion: :static, lists: true { UI::Label.new("Name:   Ada\nRole:   Admin").tap { |label| label.whitespace = UI::Whitespace::PreserveBreaks } }
TapLatencyProbe::EffectRows.add_view 46, "pass_hits_through", motion: :static { UI::Label.new("Offer").pass_hits_through }
TapLatencyProbe::EffectRows.add_view 52, "formal_numerals", motion: :static { UI::Label.new("#{UI::CounterStyle::SimpChineseFormal.marker(12)}Rice") }
TapLatencyProbe::EffectRows.add_view 67, "centered_in_stack", motion: :static { UI::ZStack.new.tap { |stack| stack << UI::Label.new("Centered") } }
