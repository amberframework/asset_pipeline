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

# Scroll and grid layout (BUILD_PLAN C7).
#
# Row 25: a small scroll view with a collapsing header in every row; each
# tap scrolls the first mounted one by 40 pt in 8 frame steps (about 133 ms)
# (half its 80 pt collapse distance: 0, 40, 80, 40, 0, ...), so every tap
# changes the header and its per-frame main-thread write (height, title
# scale, tint) runs on most frames of the 30 s loop, on the 40-row and
# 120-row screens.
TapLatencyProbe::EffectRows.add_view 25, "collapsing_header", motion: :loop, lists: true,
  drive: ->(view : Void*, tap_number : Int32) { TapLatencyProbe::ScrollLayoutRowViews.drive_header(view, tap_number) } do
  TapLatencyProbe::ScrollLayoutRowViews.collapsing_header
end
# Rows 39 and 69: a sideways carousel that snaps (mandatory, 10 pt of
# leading scroll padding; proximity for 69). Each tap scrolls it partway as
# a live scroll and ends it, so it settles on its spring.
TapLatencyProbe::EffectRows.add_view 39, "scroll_snap", motion: :state,
  drive: ->(view : Void*, tap_number : Int32) { TapLatencyProbe::ScrollLayoutRowViews.drive_carousel(view, tap_number) } do
  TapLatencyProbe::ScrollLayoutRowViews.carousel(UI::ScrollSnap::Mandatory)
end
TapLatencyProbe::EffectRows.add_view 69, "scroll_padding", motion: :state,
  drive: ->(view : Void*, tap_number : Int32) { TapLatencyProbe::ScrollLayoutRowViews.drive_carousel(view, tap_number) } do
  TapLatencyProbe::ScrollLayoutRowViews.carousel(UI::ScrollSnap::Proximity)
end
# Row 03: a small masonry grid, placed once at mount.
TapLatencyProbe::EffectRows.add_view 3, "masonry", motion: :static, lists: true { TapLatencyProbe::ScrollLayoutRowViews.masonry }
# The plan's C7 done-test: the 120-row screen with visible rows on, scrolled
# through the 30 s loop. Each tap scrolls the probe screen's own list by
# 48 pt in 8 frame steps (to the end, then back), so visible-row
# mounting runs on the frames of the scroll while the stall and
# per-frame gates read the screen. The added view is a 1 pt spacer, so the
# row measures the scrolling itself against `press_120`.
TapLatencyProbe::EffectRows.add_view 0, "visible_rows_scroll", motion: :loop, lists: true,
  drive: ->(view : Void*, tap_number : Int32) { TapLatencyProbe::ScrollLayoutRowViews.drive_list(view, tap_number) } do
  UI::Spacer.new(min_length: 1.0).as(UI::View)
end

module TapLatencyProbe
  # The small views the scroll and grid layout rows add to every row.
  module ScrollLayoutRowViews
    # Points the visible-rows row scrolls the probe's list per tap.
    LIST_SCROLL_STEP = 48.0

    def self.collapsing_header : UI::View
      list = UI::VStack.new(spacing: 0.0)
      12.times { |index| list << UI::Label.new("Message #{index + 1}").as(UI::View) }
      scroller = UI::ScrollView.new(list)
      scroller.frame_width = 160.0
      scroller.frame_height = 160.0
      scroller.collapsing_header = UI::CollapsingHeader.new("Inbox", expanded_height: 120.0, collapsed_height: 40.0,
        expanded_title_size: 22.0, collapsed_title_size: 15.0)
      scroller
    end

    # Row 25's tap: the header's next scroll target, then a scroll there in
    # 8 timed steps on successive display frames (about 133 ms, ending well
    # before the next click).
    def self.drive_header(view : Void*, tap_number : Int32) : Int32
      target = 0.0
      status = LibSwiftKitScrollLayoutAppKit.apsk_collapsing_header_drive(view, tap_number, pointerof(target))
      LibTapLatencyProbe.probe_scroll_in_steps(view, target, 0) if status == 1
      status
    end

    # The visible-rows row's tap: the list's next scroll target, then the same
    # stepped scroll of the probe screen's own list.
    def self.drive_list(view : Void*, tap_number : Int32) : Int32
      target = 0.0
      status = LibSwiftKitScrollLayoutAppKit.apsk_scroll_enclosing_step(view, tap_number, LIST_SCROLL_STEP, pointerof(target))
      LibTapLatencyProbe.probe_scroll_in_steps(view, target, 1) if status == 1
      status
    end

    def self.carousel(snap : UI::ScrollSnap) : UI::View
      strip = UI::HStack.new(spacing: 0.0)
      5.times do |index|
        panel = UI::ZStack.new
        panel.minimum_width = 60.0
        panel.maximum_width = 60.0
        panel.minimum_height = 40.0
        panel.background = UI::LayoutMath.hsl_color(UI::LayoutMath.cycle_hue_degrees(index, 5), 0.55, 0.6)
        strip << panel.as(UI::View)
      end
      scroller = UI::ScrollView.new(strip)
      scroller.scroll_horizontal = true
      scroller.scroll_vertical = false
      scroller.frame_width = 100.0
      scroller.frame_height = 40.0
      scroller.snap = snap
      scroller.scroll_padding = UI::EdgeInsets.new(leading: 10.0)
      scroller
    end

    # A live scroll to a point between snap points (15, 45, ... 195 pt; the
    # points are 50, 110, 170 and 230), ended so the carousel settles.
    def self.drive_carousel(view : Void*, tap_number : Int32) : Int32
      LibSwiftKitScrollLayoutAppKit.apsk_scroll_view_live_scroll_to(view, 15.0 + 30.0 * (tap_number % 7), 1)
    end

    def self.masonry : UI::View
      grid = UI::Grid.new([UI::Grid::Column.new, UI::Grid::Column.new, UI::Grid::Column.new])
      grid.packing = UI::GridPacking::Masonry
      grid.row_spacing = 4.0
      grid.column_spacing = 4.0
      grid.minimum_width = 96.0
      grid.maximum_width = 96.0
      {18.0, 10.0, 14.0, 8.0, 16.0, 12.0}.each_slice(3) do |heights|
        grid.add_row(heights.map { |height| masonry_cell(height) })
      end
      grid
    end

    private def self.masonry_cell(height : Float64) : UI::View
      cell = UI::ZStack.new
      cell.minimum_height = height
      cell.maximum_height = height
      cell.corner_radius = 3.0
      cell.background = UI::Color.new(r: 0.36, g: 0.42, b: 0.95, a: 1.0)
      cell.as(UI::View)
    end
  end
end
