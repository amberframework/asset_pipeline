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
