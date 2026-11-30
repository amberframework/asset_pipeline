# The macOS tap-latency probe: the program (tap_latency_probe_app.cr), the
# effect rows this shard registers (effect_rows.cr), and its start.
# `make test-latency-macos` builds it; README.md beside it explains the lane.
#
# A shard with effects of its own builds its own probe the same way: require
# asset_pipeline's tap_latency_probe_app.cr, then its own rows file, then
# call `TapLatencyProbe.run` (README, "Effect rows").
require "./tap_latency_probe_app"
require "./effect_rows"

TapLatencyProbe.run
