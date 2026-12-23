require "json"
require "../motion"

# Additional native roles for the two Amber appearances. Keys are the
# semantic references in the control renderers, never screen names.
module UI::DesignTokens
  # Maps native control roles to light and dark colors.
  class Amber
    NATIVE = {
      "canvas" => {"fff9ef", "14100e"}, "window" => {"fff9ef", "161210"},
      "sidebar" => {"fdf5e8", "1a1512"}, "bar" => {"fff7ec", "1b1613"},
      "sheet" => {"fffdf9", "1f1916"}, "surface" => {"fffdf9", "221b17"},
      "card" => {"fffdf9", "231c18"}, "panel" => {"fffcf7", "1c1613"},
      "field" => {"fffdf9", "14100e"}, "subtle" => {"fff0d7", "2e231d"},
      "flap" => {"fff0d7", "2c211b"}, "crease" => {"d9b489", "765038"},
      "ink" => {"211914", "fff8ef"}, "soft" => {"453930", "dfd2c8"},
      "muted" => {"695a50", "b9a99e"}, "line" => {"ebd8c0", "392c24"},
      "border" => {"e5ccb0", "563e2f"}, "strong" => {"d4a674", "7b533a"},
      "fieldLine" => {"e1c5a4", "4e3a2d"}, "accent" => {"f47a16", "ffad5c"},
      "link" => {"a93d08", "ffad5c"}, "hover" => {"c24c08", "ffbd74"},
      "press" => {"8c3105", "f47a16"}, "primary" => {"f47a16", "ffad5c"},
      "primaryEnd" => {"d95b0a", "f47a16"}, "terminal" => {"171311", "171311"},
      "buttonLine" => {"c54e08", "ffbd74"}, "second" => {"fffdf9", "2b221c"},
      "secondEnd" => {"fff6e8", "221a16"}, "secondLine" => {"dbb994", "644736"},
      "danger" => {"b83523", "b83726"}, "dangerEnd" => {"9b2a1b", "94271a"},
      "white" => {"ffffff", "fff8ef"}, "error" => {"9e2f1f", "ff9b87"},
      "warning" => {"fbeae7", "3b1d19"}, "track" => {"f8ebd7", "14100e"},
      "selected" => {"fffdf9", "35271f"}, "selectedEnd" => {"fffdf9", "2a1f19"},
      "off" => {"ead8c0", "171311"}, "on" => {"c24c08", "f47a16"},
      "idleThumb" => {"fffdf9", "a99180"}, "thumb" => {"fffdf9", "fff8ef"}, "rail" => {"efe0cb", "14100e"},
      "active" => {"fff0d9", "392319"}, "amber" => {"fff0d7", "382416"},
      "statusInk" => {"983506", "ffad5c"}, "green" => {"e8f6ee", "182d22"},
      "positiveInk" => {"1f5c37", "80d6a3"}, "greenLine" => {"92d6ad", "32674a"},
      "amberLine" => {"ffae69", "8f5325"}, "skeleton" => {"f3e6d3", "261e1a"},
      "shine" => {"fff7eb", "362a23"}, "shadow" => {"5d3214", "000000"},
      "success" => {"256c42", "80d6a3"}, "successEnd" => {"1d5735", "58b982"},
      "done" => {"ffffff", "122119"},
    }
  end
end

struct UI::Motion
  # Screen transitions and native control gestures share the same clock.
  def native_seconds : Hash(String, Float64)
    {"press" => delay_busy.total_seconds, "fast" => duration_fast.total_seconds,
     "resolve" => duration_base.total_seconds, "reduced" => duration_reduced_motion.total_seconds,
     "smooth" => spring_snappy.response_seconds, "push" => duration_slow.total_seconds,
     "sheet" => scale.duration_sheet_ms / 1000.0, "theme" => scale.duration_theme_ms / 1000.0,
     "step" => stagger_step.total_seconds, "busy" => hold_busy_min.total_seconds,
     "success" => hold_success.total_seconds, "spin" => loop_spin.total_seconds,
     "shimmer" => loop_shimmer.total_seconds}
  end
end
