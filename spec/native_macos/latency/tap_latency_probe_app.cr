# Tap-latency probe for asset_pipeline's AppKit renderer: the program, less
# its rows file and its start (tap_latency_probe.cr). Another shard builds
# its own probe from this file, its own rows file, and `TapLatencyProbe.run`
# (README, "Effect rows").
#
# Renders a screen through `UI::AppKit::Renderer` and keeps it mounted
# (`UI::MountedScreen`): a state change builds the tree again and patches the
# mounted native views (PROBE_UPDATE=rebuild instead replaces the window's
# content view with a new tree, as apps did before phase 2 of the view-layer
# plan). It clicks the first button with synthetic mouse events posted
# from a background thread, and writes every timestamp to `rows.txt`, which
# `tap_latency_analysis.rb` reads.
#
# The probe is a standalone program, not a spec: `make test-latency-macos`
# builds it and `run_tap_latency_lane.rb` runs it once per scenario. The
# environment is the probe's command line, read once in `ProbeSettings`.
#
#   PROBE_SCENARIO     press | rerender | slow | slow_failure | double_tap | gc | persist |
#                      toggle_failure | quick (a 90 ms action)
#   PROBE_ROWS         rows of (Label, Button, Toggle) under the probe button
#   PROBE_TAPS         taps in the click plan
#   PROBE_INTERVAL_MS  time between taps
#   PROBE_HOLD_MS      time between mouse-down and mouse-up
#   PROBE_SECOND_TAP_MS  double_tap: a second click this long after each first one
#   PROBE_RETAIN       resident records of 100 strings (gc scenario heap)
#   PROBE_UPDATE       patch (default) | rebuild: how a state change reaches the window
#   PROBE_CHANGED_ROWS rows whose label a tap changes (default: every row)
#   PROBE_EFFECT_ROW   an effect row's name (effect_row_registry.cr): its effect on
#                      every row and on the tapped control
#   PROBE_HOVER        1 = move the pointer onto the tapped control before each
#                      tap and watch for its hover look
#   PROBE_SETTLE       1 = start each cycle once the main run loop has settled
#                      (the helper's settle_before); rows that tap far apart
#   PROBE_LIST_EFFECT_ROWS  1 = print the registered effect rows as JSON and exit
#   PROBE_OUT          output directory
#   PROBE_CAPTURE_TAP  evidence only: write PNG frames of this tap (1-based)
#                      into PROBE_OUT/frames; the capture costs main-thread
#                      time, so a gated run never sets it
{% unless flag?(:macos) %}
  {% raise "tap_latency_probe.cr drives the AppKit renderer: build it with -Dmacos (make test-latency-macos)" %}
{% end %}

require "json"
require "../../../src/ui"
require "./effect_row_registry"

# The helper (tap_latency_probe_helper.m) uses AppKit and QuartzCore; the
# bridge archive brings the rest through its own @[Link] annotations.
@[Link(framework: "AppKit")]
@[Link(framework: "QuartzCore")]
lib LibTapLatencyProbe
  # Scrolls the list enclosing *view* one step of a walk to its end and back,
  # over 8 display frames; returns an `EffectRow::DriveStatus` value.
  fun probe_scroll_list_step(view : Void*, tap_number : Int32, step : Float64) : Int32
  fun probe_now_ns : UInt64
  fun probe_mark(kind : Int32, v : Int64) : Void
  fun probe_create_window(w : Float64, h : Float64) : Void*
  fun probe_set_content(view : Void*) : Void
  fun probe_set_targets(target : Void*, result_target : Void*) : Void
  fun probe_set_click_fractions(first : Float64, second : Float64) : Void
  fun probe_lay_out_window(marks_first_mount : Int32) : Void
  fun probe_reset_rest : Void
  fun probe_set_settle(settles : Int32) : Void
  fun probe_watch_busy_coverage(on : Int32) : Void
  fun probe_watch_revert_slider(on : Int32) : Void
  fun probe_start(count : Int32, interval_ms : Float64, hold_ms : Float64, second_tap_ms : Float64, watch_pixels : Int32, hovers : Int32, done : ->) : Void
  fun probe_watch_action : Void
  fun probe_watch_result : Void
  fun probe_watch_revert(work_end_kind : Int32) : Void
  fun probe_watch_effect_states : Void
  fun probe_capture_tap(directory : UInt8*, tap_number : Int32) : Void
  fun probe_dump(path : UInt8*) : Void
  fun probe_run_app : Void
  fun usleep(microseconds : UInt32) : Int32
end

module TapLatencyProbe
  # Mark kinds written from Crystal; 1..19 belong to the Objective-C helper.
  MARK_ACTION_START = 20
  MARK_ACTION_END   = 21
  MARK_RENDER_START = 22
  MARK_RENDER_END   = 23
  MARK_HEAP         = 24
  MARK_WORK_START   = 25 # an action's perform began (ui-work thread)
  MARK_WORK_END     = 26 # an action's perform returned (ui-work thread)
  MARK_BUILD_START  = 27 # the screen's view tree is built again (app code)
  MARK_BUILD_END    = 28
  MARK_DRIVEN       = 29 # an effect row's drive: acted on the added view (1) or changed nothing (0)
  MARK_GC_BASE      = 30

  LIST_OF_SCENARIOS    = {"press", "rerender", "slow", "slow_failure", "double_tap", "gc", "persist", "toggle_failure", "quick"}
  LIST_OF_UPDATE_MODES = {"patch", "rebuild"}

  # The probe's command line, read once at program start.
  record ProbeSettings,
    scenario : String,
    row_count : Int32,
    tap_count : Int32,
    interval_ms : Float64,
    hold_ms : Float64,
    second_tap_ms : Float64,
    retained_record_count : Int32,
    output_directory : String,
    capture_tap : Int32,
    update_mode : String,
    changed_row_count : Int32,
    effect_row_name : String?,
    hovers : Bool,
    settles : Bool do
    def self.from_environment : ProbeSettings
      scenario = ENV["PROBE_SCENARIO"]? || "rerender"
      unless LIST_OF_SCENARIOS.includes?(scenario)
        raise ArgumentError.new("PROBE_SCENARIO must be one of #{LIST_OF_SCENARIOS.join(", ")}, got #{scenario}")
      end
      update_mode = ENV["PROBE_UPDATE"]? || "patch"
      unless LIST_OF_UPDATE_MODES.includes?(update_mode)
        raise ArgumentError.new("PROBE_UPDATE must be one of #{LIST_OF_UPDATE_MODES.join(", ")}, got #{update_mode}")
      end
      new(
        scenario: scenario,
        row_count: (ENV["PROBE_ROWS"]? || "40").to_i,
        tap_count: (ENV["PROBE_TAPS"]? || "30").to_i,
        interval_ms: (ENV["PROBE_INTERVAL_MS"]? || "600").to_f,
        hold_ms: (ENV["PROBE_HOLD_MS"]? || "80").to_f,
        second_tap_ms: (ENV["PROBE_SECOND_TAP_MS"]? || "0").to_f,
        retained_record_count: (ENV["PROBE_RETAIN"]? || "0").to_i,
        output_directory: ENV["PROBE_OUT"]? || ".",
        capture_tap: (ENV["PROBE_CAPTURE_TAP"]? || "0").to_i,
        update_mode: update_mode,
        changed_row_count: (ENV["PROBE_CHANGED_ROWS"]? || (ENV["PROBE_ROWS"]? || "40")).to_i,
        effect_row_name: ENV["PROBE_EFFECT_ROW"]?.presence,
        hovers: ENV["PROBE_HOVER"]? == "1",
        settles: ENV["PROBE_SETTLE"]? == "1",
      )
    end

    # The gc scenario adds a background thread that allocates continuously.
    def runs_background_allocation? : Bool
      scenario == "gc"
    end

    # The action rows tap a button whose `action:` runs a 1 s blocking call
    # on a ui-work thread, and patch the result label from the outcome.
    def runs_an_action? : Bool
      {"slow", "slow_failure", "double_tap", "quick"}.includes?(scenario)
    end

    # The quick row's action ends 90 ms after touch-up, 10 ms into busy, so
    # busy holds for `hold-busy-min` (the design guide's 300 ms floor).
    def action_milliseconds : Int32
      scenario == "quick" ? 90 : 1_000
    end

    # The toggle_failure row taps a switch whose `action:` fails after
    # 600 ms; the toggle puts its old value back with motion.
    def reverts_a_toggle? : Bool
      scenario == "toggle_failure"
    end

    # The rows whose tap changes the screen (and so the result label).
    def updates_the_screen? : Bool
      {"rerender", "persist"}.includes?(scenario)
    end

    def rebuilds? : Bool
      update_mode == "rebuild"
    end
  end

  SETTINGS = ProbeSettings.from_environment

  # The lane's own effects (SwiftKit `Effects/APSKProbeEffect.swift`). They
  # live with the probe, not in `UI::Effects`: no app uses them.
  @[Link(framework: "QuartzCore")]
  lib LibLaneEffects
    fun apsk_effect_probe_attach(layer : Void*, effect_name : UInt8*)
    fun apsk_effect_state_probe_attach(layer : Void*, effect_name : UInt8*)
  end

  # Draws nothing; on the quick row's tapped button it makes the control's
  # states reach the lane's state listener (busy_min_hold_ms).
  struct SeamProbeEffect < UI::Effect
    runs_on :render_server

    def web_attributes : UI::Effect::WebAttributes
      UI::Effect::WebAttributes.new("lane-seam-probe")
    end

    def attach_native(layer : Void*) : Nil
      LibLaneEffects.apsk_effect_probe_attach(layer, "lane-seam-probe")
    end

    def reduced_motion_form : UI::Effect::ReducedMotionForm
      UI::Effect::ReducedMotionForm::CrossFade
    end

    def linux_fallback : UI::Effect::LinuxFallback
      UI::Effect::LinuxFallback.new(static_look: "nothing drawn", gtk_technique: "none: a lane instrument")
    end
  end

  # Tints its control a different shade in each state, fading over
  # `duration-fast`: the effect row `effect_00_state_probe` measures the
  # state hooks end to end with it.
  struct StateProbeEffect < UI::Effect
    runs_on :render_server

    def web_attributes : UI::Effect::WebAttributes
      UI::Effect::WebAttributes.new("lane-state-probe")
    end

    def attach_native(layer : Void*) : Nil
      LibLaneEffects.apsk_effect_state_probe_attach(layer, "lane-state-probe")
    end

    def reduced_motion_form : UI::Effect::ReducedMotionForm
      UI::Effect::ReducedMotionForm::CrossFade
    end

    def linux_fallback : UI::Effect::LinuxFallback
      UI::Effect::LinuxFallback.new(static_look: "nothing drawn", gtk_technique: "none: a lane instrument")
    end
  end

  @@effect_row_looked_up = false
  @@effect_row : EffectRow? = nil

  # The effect row this run measures (PROBE_EFFECT_ROW), or nil. Looked up
  # once, after the rows file registered its rows.
  def self.effect_row : EffectRow?
    return @@effect_row if @@effect_row_looked_up
    @@effect_row_looked_up = true
    if row_name = SETTINGS.effect_row_name
      @@effect_row = EffectRows.find(row_name) || raise ArgumentError.new("PROBE_EFFECT_ROW #{row_name} is not registered; registered: #{EffectRows.list_of_rows.map(&.row_name).join(", ")}")
    end
  end

  # Main-thread state only: every reader and writer runs on the AppKit main
  # thread (the tap handler, mount, finish), so no lock is needed.
  @@tap_count = 0
  @@renderer = UI::AppKit::Renderer.new
  # The window's screen; holding it keeps the native views reachable, so the
  # collector cannot free them while AppKit shows them.
  @@mounted_screen : UI::MountedScreen? = nil
  # The warm-up screen, kept so its native views outlive the window's hold.
  @@warm_up_screen : UI::MountedScreen? = nil
  @@list_of_retained_records = [] of Array(String)
  # The label an action's outcome patches (action rows).
  @@result_label = UI::Label.new("Taps: 0")
  @@persisted_state = {} of String => String

  # The action rows' work: a blocking call (a network request or a query)
  # of *milliseconds*, on a ui-work thread.
  class SaveAfterDelay < UI::Action
    def initialize(@fails : Bool, @milliseconds : Int32 = 1_000)
    end

    def perform : UI::ActionOutcome
      LibTapLatencyProbe.probe_mark(MARK_WORK_START, 0_i64)
      LibTapLatencyProbe.usleep(@milliseconds.to_u32 * 1_000)
      LibTapLatencyProbe.probe_mark(MARK_WORK_END, 0_i64)
      return UI::ActionOutcome::Failure.new("Could not save") if @fails
      UI::ActionOutcome::Success.new("Saved")
    end
  end

  def self.build_screen : UI::View
    root = UI::VStack.new(spacing: 6.0)
    if SETTINGS.reverts_a_toggle? && (reverting = effect_row.try(&.reverting_view))
      # C6c row 62: a reverting view (the expressive slider) is tapped in
      # place of the switch; its action fails after 600 ms and it springs back.
      root << reverting
    elsif SETTINGS.reverts_a_toggle?
      # The switch shows its new value at once; the save fails after 600 ms
      # (after the knob's slide ends) and the toggle slides back.
      root << with_row_effect(UI::Toggle.new("Sync", false,
        action_builder: Proc(Bool, UI::Action).new { |_is_on| SaveAfterDelay.new(true, 600) },
        on_outcome: ->(outcome : UI::ActionOutcome) { show_outcome(outcome) }))
    elsif SETTINGS.runs_an_action?
      button = UI::Button.new("Tap me (#{SETTINGS.scenario})", action: SaveAfterDelay.new(SETTINGS.scenario == "slow_failure", SETTINGS.action_milliseconds),
        on_outcome: ->(outcome : UI::ActionOutcome) { show_outcome(outcome) })
      button.with_effect(SeamProbeEffect.new) if SETTINGS.scenario == "quick"
      root << with_row_effect(button)
    elsif (row = effect_row) && row.taps_added_view? && (tapped_view = row.added_view)
      # A drawn control is the tapped control itself: every tap presses it.
      root << tapped_view
    else
      root << under_row_overlay(with_row_effect(UI::Button.new("Tap me (#{SETTINGS.scenario})") { handle_tap }))
    end
    @@result_label = with_row_effect(UI::Label.new("Taps: #{@@tap_count}"))
    root << @@result_label
    list = UI::VStack.new(spacing: 6.0)
    SETTINGS.row_count.times do |index|
      row = UI::HStack.new(spacing: 8.0)
      # The first changed_row_count rows show the tap count, so a tap changes
      # their label; the rest stay the same from tap to tap.
      changes = index < SETTINGS.changed_row_count ? @@tap_count : 0
      row << with_row_effect(UI::Label.new("Row #{index} · item #{index * 7 + changes}"))
      row << with_row_effect(UI::Button.new("Edit #{index}") { })
      row << with_row_effect(UI::Toggle.new("On", index.even?))
      if (row_of_effect = effect_row) && !row_of_effect.over_tapped_control? && (added = row_of_effect.added_view)
        row << added
      end
      list << row
    end
    scroller = UI::ScrollView.new(list)
    scroller.frame_height = 760.0
    root << scroller
    root
  end

  # The tapped *control*, or, for an effect row whose view lies over the
  # tapped control, a `UI::ZStack` with *control* beneath that view. The
  # stack is then the root's first child, so the clicks land on its center
  # and reach the button only through the view on top.
  def self.under_row_overlay(control : UI::View) : UI::View
    row = effect_row
    return control unless row && row.over_tapped_control?
    overlay = row.added_view
    return control unless overlay
    stack = UI::ZStack.new
    stack << control
    stack << overlay
    stack
  end

  # *view* with the effect row's effect, when the row puts it on views of
  # that kind (PROBE_EFFECT_ROW).
  def self.with_row_effect(view : T) : T forall T
    effect_row.try(&.apply_effect(view))
    view
  end

  # Mounts the screen (the first time, or every time with PROBE_UPDATE=rebuild)
  # and shows it in the window. The screen it replaces is torn down on a later
  # main-queue turn, as a navigation releases the screen it leaves (the tap's
  # own control may still be on the stack, see `UI::MountedScreen`).
  def self.mount_screen : Nil
    previous_screen = @@mounted_screen
    LibTapLatencyProbe.probe_mark(MARK_RENDER_START, @@tap_count.to_i64)
    mounted_screen = UI::MountedScreen.new(@@renderer, build_screen)
    show_root(mounted_screen)
    @@mounted_screen = mounted_screen
    LibTapLatencyProbe.probe_mark(MARK_RENDER_END, @@tap_count.to_i64)
    UI::MainQueue.post { previous_screen.teardown! } if previous_screen
  end

  # A state change: builds the tree again and patches the mounted screen
  # (or, with PROBE_UPDATE=rebuild, mounts it again).
  def self.update_screen : Nil
    mounted_screen = @@mounted_screen
    return mount_screen if SETTINGS.rebuilds? || mounted_screen.nil?
    LibTapLatencyProbe.probe_mark(MARK_BUILD_START, @@tap_count.to_i64)
    view = build_screen
    LibTapLatencyProbe.probe_mark(MARK_BUILD_END, @@tap_count.to_i64)
    # The render marks bracket the patch alone: the main-thread time to apply it.
    LibTapLatencyProbe.probe_mark(MARK_RENDER_START, @@tap_count.to_i64)
    summary = mounted_screen.update(view)
    show_root(mounted_screen) if summary.root_replaced?
    LibTapLatencyProbe.probe_mark(MARK_RENDER_END, @@tap_count.to_i64)
  end

  private def self.show_root(mounted_screen : UI::MountedScreen) : Nil
    root = mounted_screen.native_view
    LibTapLatencyProbe.probe_set_content(root.handle.ptr!)
    # The probe button and the result label are the root stack's first two
    # children (build_screen), whatever native view backs each. Under a row
    # overlay the button is the stack's first child: the probe watches the
    # button's pixels and clicks its center, which the stack covers, so each
    # click still passes through the overlay's hit test.
    tapped = root.children[0]
    if (row = effect_row) && row.over_tapped_control?
      tapped = tapped.children[0]
    end
    LibTapLatencyProbe.probe_set_targets(tapped.handle.ptr!, root.children[1].handle.ptr!)
    if row = effect_row
      first, second = row.click_fractions
      LibTapLatencyProbe.probe_set_click_fractions(first, second)
    end
    LibTapLatencyProbe.probe_reset_rest
  end

  # Main thread, after the button showed the outcome: patch the result label
  # in place (its reactive setter), with no rebuild.
  def self.show_outcome(outcome : UI::ActionOutcome) : Nil
    @@tap_count += 1
    @@result_label.text = "#{outcome.message} (#{@@tap_count})"
  end

  # Taps counted so far; an effect row's view can follow it (`scenario: :patch`).
  def self.tap_count : Int32
    @@tap_count
  end

  def self.handle_tap : Nil
    LibTapLatencyProbe.probe_mark(MARK_ACTION_START, @@tap_count.to_i64)
    @@tap_count += 1
    case SETTINGS.scenario
    when "press", "gc"
      # No rerender: isolates the toolkit's own pressed-state path. An
      # effect row registered with `drive:` acts on its first added view
      # here, so the row measures what that action adds.
      drive_first_added_view
    when "persist"
      # Happy Coach's persist!: the app state written to disk on the main
      # thread on every change, then a rebuild. Opening the file is a
      # Fiber.syscall, where Crystal used to move the main fiber off the
      # main thread (UI::MainThread pins it).
      200.times { |index| @@persisted_state["key_#{index}"] = "value #{index} at tap #{@@tap_count}" }
      File.write(File.join(SETTINGS.output_directory, "state.json"), @@persisted_state.to_json)
      update_screen
    else
      update_screen
    end
    LibTapLatencyProbe.probe_mark(MARK_HEAP, GC.stats.heap_size.to_i64)
    LibTapLatencyProbe.probe_mark(MARK_ACTION_END, @@tap_count.to_i64)
  end

  # Where build_screen puts the list among the native children: root >
  # scroll view > list. Each row's added view is its fourth child.
  LIST_PATH        = {2, 0}
  ADDED_VIEW_INDEX = 3

  # Hands the first mounted row's added view to the effect row's driver
  # with the tap number, and marks whether the tap drove it: the lane's
  # `undriven_taps` gate counts the taps that did not.
  def self.drive_first_added_view : Nil
    row = effect_row
    return unless row && row.drives_added_view?
    mounted_screen = @@mounted_screen
    return unless mounted_screen
    list = mounted_screen.native_view
    LIST_PATH.each do |index|
      list = list.children[index]? || raise ArgumentError.new("#{row.row_name}: the screen has no mounted list")
    end
    # The first mounted row: a row that scrolled far out of view is a
    # placeholder with no children (visible-row mounting), so a drive that
    # scrolls the list moves on to the first row still mounted.
    added = list.children.each.compact_map(&.children[ADDED_VIEW_INDEX]?).first?
    raise ArgumentError.new("#{row.row_name}: no mounted row has an added view to drive") unless added
    drove = row.drive_added_view(added.handle.ptr!, @@tap_count)
    LibTapLatencyProbe.probe_mark(MARK_DRIVEN, drove ? 1_i64 : 0_i64)
  end

  # Mounts and shows a one-row screen first, so the measured first mount is
  # the first mount of this screen in a running app: AppKit's and SwiftUI's
  # one-time start-up (loading the frameworks, the first hosting view, the
  # fonts) happens here instead, as it does before an app's second screen.
  def self.warm_up_the_toolkit : Nil
    warm_up_screen = UI::VStack.new(spacing: 6.0)
    row = UI::HStack.new(spacing: 8.0)
    row << UI::Label.new("Warm-up")
    row << UI::Button.new("Warm-up") { }
    row << UI::Toggle.new("On", true)
    warm_up_screen << row
    mounted_screen = UI::MountedScreen.new(@@renderer, warm_up_screen)
    LibTapLatencyProbe.probe_set_content(mounted_screen.native_view.handle.ptr!)
    LibTapLatencyProbe.probe_lay_out_window(0)
    @@warm_up_screen = mounted_screen
  end

  # A resident model the size of a modest app cache (PROBE_RETAIN x 100 strings).
  def self.retain_resident_model : Nil
    SETTINGS.retained_record_count.times do |index|
      @@list_of_retained_records << Array(String).new(100) { |column| "record #{index}-#{column}" }
    end
  end

  # Background work that allocates (parsing, sync): its collections stop the main thread too.
  def self.start_background_allocation : Nil
    Fiber::ExecutionContext::Isolated.new("tap-latency-churn") do
      loop do
        scratch = Array(String).new(2_000) { |index| "churn #{index}" }
        LibTapLatencyProbe.usleep(2_000) if scratch.size > 0
      end
    end
  end

  def self.finish : Nil
    output_directory = SETTINGS.output_directory
    LibTapLatencyProbe.probe_dump(File.join(output_directory, "rows.txt").to_unsafe)
    stats = GC.prof_stats
    File.write(File.join(output_directory, "gc.txt"),
      "gc_no=#{stats.gc_no} heap=#{stats.heap_size} markers=#{stats.markers_m1 + 1} taps=#{@@tap_count}\n")
    exit(0)
  end

  def self.run : Nil
    if ENV["PROBE_LIST_EFFECT_ROWS"]? == "1"
      STDOUT.puts EffectRows.to_json
      exit(0)
    end
    LibGC.set_on_collection_event(->(event : LibGC::EventType) {
      LibTapLatencyProbe.probe_mark(MARK_GC_BASE + event.value, 0_i64)
    })
    EffectRows.on_tap { handle_tap }
    retain_resident_model
    start_background_allocation if SETTINGS.runs_background_allocation?
    LibTapLatencyProbe.probe_create_window(520.0, 900.0)
    warm_up_the_toolkit
    # C6c row 62: only a row that reverts a view of its own (the expressive
    # slider) has the helper watch the slider as its reverting control.
    if (row = effect_row) && row.reverts_a_view_of_its_own?
      LibTapLatencyProbe.probe_watch_revert_slider(1)
    end
    mount_screen
    LibTapLatencyProbe.probe_lay_out_window(1)
    LibTapLatencyProbe.probe_watch_action if SETTINGS.runs_an_action?
    LibTapLatencyProbe.probe_watch_revert(MARK_WORK_END) if SETTINGS.reverts_a_toggle?
    # The effect rows and the quick row read the states the tapped control's
    # effects receive, and the motion each one starts.
    LibTapLatencyProbe.probe_watch_effect_states if effect_row || SETTINGS.scenario == "quick"
    # The screen-changing rows watch the result label too: the first pass
    # after mouse-up whose label picture changed is when the new view was
    # committed ("view after the tap" in the measurements table).
    LibTapLatencyProbe.probe_watch_result if SETTINGS.updates_the_screen?
    if SETTINGS.capture_tap > 0
      frames_directory = File.join(SETTINGS.output_directory, "frames")
      Dir.mkdir_p(frames_directory)
      LibTapLatencyProbe.probe_capture_tap(frames_directory.to_unsafe, SETTINGS.capture_tap)
    end
    # Every row watches the pressed pixels: the pressed gate counts a tap only
    # when the target view visibly changed. After a rebuild, mount_screen
    # retargets the new view and the helper reads its rest look at the next
    # mouse-down.
    LibTapLatencyProbe.probe_set_settle(SETTINGS.settles ? 1 : 0)
    # C6c row 79: only a row whose effect closes the control's shape for busy
    # reads busy from the drawn surface as well as the label ink.
    if (row = effect_row) && row.busy_closes_shape?
      LibTapLatencyProbe.probe_watch_busy_coverage(1)
    end
    LibTapLatencyProbe.probe_start(SETTINGS.tap_count, SETTINGS.interval_ms, SETTINGS.hold_ms,
      SETTINGS.second_tap_ms, 1, SETTINGS.hovers ? 1 : 0, -> { TapLatencyProbe.finish })
    UI::MainQueue.install_run_loop_turns
    LibTapLatencyProbe.probe_run_app
  end
end
