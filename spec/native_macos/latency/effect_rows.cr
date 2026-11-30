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
