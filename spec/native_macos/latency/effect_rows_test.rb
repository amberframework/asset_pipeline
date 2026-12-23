# Unit tests for the effect rows of the tap-latency lane (BUILD_PLAN 2.5):
# how a registered effect becomes lane rows, which gates and rows it takes
# from its baseline row, the per-frame cost check, and the hover, busy-floor
# and motion measures, on rows.txt files built by hand. Standard library only:
#
#   /usr/bin/ruby spec/native_macos/latency/effect_rows_test.rb
require "minitest/autorun"
require "open3"
require "rbconfig"
require "tmpdir"
require "fileutils"
require "yaml"
require_relative "run_tap_latency_lane"

class EffectRowsTest < Minitest::Test
  MS = 1_000_000

  def listing(overrides = {})
    { "row_name" => "effect_18_skeleton", "slug" => "skeleton", "target" => "added_view", "motion" => "loop",
      "scenario" => "press", "base_row_name" => "press", "used_in_lists" => false, "reacts_to_hover" => false, "on_tapped_control" => false }.merge(overrides)
  end

  # A lane object with the real thresholds.yml and these registered rows,
  # without running a probe.
  def lane(list_of_listings, selected = nil)
    lane = RunTapLatencyLane.allocate
    thresholds = YAML.safe_load(File.read(File.join(RunTapLatencyLane::LANE_DIR, "thresholds.yml")))
    lane.instance_variable_set(:@thresholds, thresholds)
    thresholds["rows"] = thresholds["rows"].merge(lane.send(:effect_rows, list_of_listings))
    lane.instance_variable_set(:@list_of_selected_rows, selected)
    lane
  end

  def rows_of(lane)
    lane.instance_variable_get(:@thresholds).fetch("rows")
  end

  def test_a_loop_effect_runs_100_taps_on_the_press_row
    row = rows_of(lane([listing])).fetch("effect_18_skeleton")
    assert_equal "press", row["baseline_row"]
    assert_equal 100, row.dig("probe", "taps")
    assert_equal 300, row.dig("probe", "interval_ms")
    assert_equal "effect_18_skeleton", row.dig("probe", "effect_row")
  end

  # C6c row 62: a row that spaces its taps (the failing slider waits out
  # its action and revert between taps).
  def test_a_row_with_its_own_tap_interval_keeps_it
    row = rows_of(lane([listing("row_name" => "effect_62_slider_failure_screen_cost", "motion" => "state", "tap_interval_ms" => 1200)])).fetch("effect_62_slider_failure_screen_cost")
    assert_equal 1200, row.dig("probe", "interval_ms")
    assert_equal 100, row.dig("probe", "taps")
  end

  def test_a_static_effect_runs_40_taps
    row = rows_of(lane([listing("row_name" => "effect_35_line_clamp", "motion" => "static")])).fetch("effect_35_line_clamp")
    assert_equal 40, row.dig("probe", "taps")
  end

  def test_an_effect_used_in_lists_also_runs_on_the_120_row_screen
    rows = rows_of(lane([listing("used_in_lists" => true)]))
    assert_equal "press_120", rows.fetch("effect_18_skeleton_120")["baseline_row"]
    assert_equal 120, rows.fetch("effect_18_skeleton_120").dig("probe", "rows")
  end

  def test_a_busy_effect_keeps_its_base_rows_shape_and_known_failures
    rows = rows_of(lane([listing("row_name" => "effect_01_glow", "target" => "button", "scenario" => "slow_failure", "base_row_name" => "slow_failure")]))
    row = rows.fetch("effect_01_glow")
    assert_equal rows.fetch("slow_failure").dig("probe", "taps"), row.dig("probe", "taps")
    assert_equal rows.fetch("slow_failure")["known_failures"], row["known_failures"]
  end

  # An effect row on a settle row (busy, failure, revert) waits for the main
  # run loop to settle before each cycle, as its base row does, and takes the
  # unsettled-cycles gate; a loop effect never lets the loop settle, so its
  # row clicks through the loop on the fixed clock. Press-screen rows never
  # settle.
  def test_effect_rows_on_settle_rows_settle_unless_their_effect_loops
    bases = { "slow" => "slow", "slow_failure" => "slow_failure", "toggle_failure" => "toggle_failure" }
    listings = bases.flat_map do |scenario, base|
      %w[state loop].map do |motion|
        listing("row_name" => "effect_0#{motion == "state" ? 1 : 2}_#{scenario}", "target" => scenario == "toggle_failure" ? "toggle" : "button",
                "motion" => motion, "scenario" => scenario, "base_row_name" => base)
      end
    end
    lane = lane(listings + [listing("row_name" => "effect_03_press", "motion" => "state")])
    rows = rows_of(lane)
    bases.each_key do |scenario|
      state_row, loop_row = "effect_01_#{scenario}", "effect_02_#{scenario}"
      assert_equal true, rows.fetch(state_row).dig("probe", "settle"), "#{state_row} inherits settle: true"
      assert_includes lane.send(:gates_for_row, state_row).keys, "unsettled_cycles"
      assert_equal false, rows.fetch(loop_row).dig("probe", "settle"), "#{loop_row}: a loop never settles"
      refute_includes lane.send(:gates_for_row, loop_row).keys, "unsettled_cycles"
    end
    refute rows.fetch("effect_03_press").dig("probe", "settle"), "a press-screen effect row keeps the fixed clock"
    refute_includes lane.send(:gates_for_row, "effect_03_press").keys, "unsettled_cycles"
  end

  def test_thresholds_can_add_known_failures_for_one_effect_row
    lane = RunTapLatencyLane.allocate
    thresholds = YAML.safe_load(File.read(File.join(RunTapLatencyLane::LANE_DIR, "thresholds.yml")))
    thresholds["effect_rows"] = { "effect_18_skeleton" => { "known_failures" => ["stall_count"] } }
    lane.instance_variable_set(:@thresholds, thresholds)
    row = lane.send(:effect_rows, [listing]).fetch("effect_18_skeleton")
    assert_includes row["known_failures"], "stall_count"
  end

  def test_a_full_recording_keeps_the_reference_rows
    recording = lane([listing])
    recording.instance_variable_set(:@records_baseline, true)
    assert_includes recording.send(:rows_to_run).keys, "press_120"
  end

  def test_another_shards_thresholds_add_known_failures_for_its_rows
    Dir.mktmpdir do |dir|
      overlay = File.join(dir, "premium_thresholds.yml")
      File.write(overlay, { "effect_rows" => { "effect_23_holographic_ticket" => { "known_failures" => ["stall_count"] } } }.to_yaml)
      lane = RunTapLatencyLane.allocate
      lane.instance_variable_set(:@thresholds, YAML.safe_load(File.read(File.join(RunTapLatencyLane::LANE_DIR, "thresholds.yml"))))
      lane.send(:merge_effect_thresholds, overlay)
      row = lane.send(:effect_rows, [listing("row_name" => "effect_23_holographic_ticket")]).fetch("effect_23_holographic_ticket")
      assert_includes row["known_failures"], "stall_count"
    end
  end

  def test_an_only_recording_keeps_the_baselines_header_and_names_where_its_rows_came_from
    existing = { "asset_pipeline_commit" => "a303191d", "note" => "gc exception", "rows" => { "press" => { "x" => 1 }, "quick" => { "x" => 2 } } }
    recording = { "recorded_on" => "2026-11-30T00:00:00Z", "asset_pipeline_commit" => "3c931053", "runs" => 3, "note" => "plain", "rows" => { "quick" => { "x" => 3 } } }
    merged = RunTapLatencyLane.allocate.send(:merge_into_baseline, existing, recording)
    assert_equal "gc exception", merged["note"]
    assert_equal "a303191d", merged["asset_pipeline_commit"]
    assert_equal({ "press" => { "x" => 1 }, "quick" => { "x" => 3 } }, merged["rows"])
    assert_equal "3c931053", merged.dig("rows_recorded_at", "quick", "asset_pipeline_commit")
  end

  def test_only_brings_the_base_row_and_reference_rows_run_only_when_needed
    plain = lane([listing])
    refute_includes plain.send(:rows_to_run).keys, "press_120", "no effect is used in lists"
    selected = lane([listing("used_in_lists" => true)], ["effect_18_skeleton_120"])
    assert_equal ["press_120", "effect_18_skeleton_120"].sort, selected.send(:rows_to_run).keys.sort
  end

  def test_an_effect_row_takes_its_base_rows_gates_and_the_hover_gate_only_when_it_hovers
    lane = lane([listing("row_name" => "effect_02_reveal", "target" => "button", "reacts_to_hover" => true, "on_tapped_control" => true),
                 listing("row_name" => "effect_05_marquee", "base_row_name" => "quick", "scenario" => "quick", "target" => "button")])
    hover_gates = lane.send(:gates_for_row, "effect_02_reveal").keys
    assert_includes hover_gates, "hover_first_change_p95_ms"
    assert_includes hover_gates, "first_mount_ms", "press's first-mount gate (no regression on the screen)"
    quick_gates = lane.send(:gates_for_row, "effect_05_marquee").keys
    assert_includes quick_gates, "busy_min_hold_ms"
    refute_includes quick_gates, "hover_first_change_p95_ms"
    refute_includes lane.send(:gates_for_row, "press").keys, "hover_first_change_p95_ms"
    assert_includes hover_gates, "effect_state_missing_taps", "the tapped button carries the effect"
    refute_includes lane.send(:gates_for_row, "press").keys, "effect_state_missing_taps"
  end

  def test_only_a_row_that_drives_its_added_view_takes_the_undriven_gate
    lane = lane([listing("row_name" => "effect_48_accordion", "motion" => "state", "drives_added_view" => true),
                 listing("row_name" => "effect_04_anchored_tooltip", "motion" => "static", "drives_added_view" => false)])
    assert_equal true, rows_of(lane).fetch("effect_48_accordion").dig("probe", "drives_added_view")
    assert_includes lane.send(:gates_for_row, "effect_48_accordion").keys, "undriven_taps"
    refute_includes lane.send(:gates_for_row, "effect_04_anchored_tooltip").keys, "undriven_taps"
    refute_includes lane.send(:gates_for_row, "press").keys, "undriven_taps"
  end

  # rows.txt of three taps that reach the handler, with *driven* marks.
  def write_driven_row(out_dir, driven)
    lines = []
    (0..60).each { |frame| lines << "1 #{frame * 16 * MS + MS} 0" << "2 #{frame * 16 * MS + 3 * MS} 0" << "3 #{frame * 16 * MS} #{frame}" }
    [100, 400, 700].each_with_index do |start, index|
      lines << "10 #{start * MS} 0" << "11 #{(start + 1) * MS} 0" << "12 #{(start + 80) * MS} 0" << "13 #{(start + 81) * MS} 0"
      lines << "14 #{(start + 4) * MS} 0" << "20 #{(start + 82) * MS} 0" << "21 #{(start + 83) * MS} 0"
      lines << "29 #{(start + 83) * MS} #{driven[index]}" unless driven[index].nil?
    end
    File.write(File.join(out_dir, "rows.txt"), lines.join("\n") + "\n")
  end

  def test_every_tap_that_drove_its_view_leaves_no_undriven_taps
    Dir.mktmpdir do |out_dir|
      write_driven_row(out_dir, [1, 1, 1])
      summary = TapLatencyAnalysis.new(out_dir).summary
      assert_equal 3, summary["taps"]
      assert_equal 3, summary["driven_taps"]
      assert_equal 0, summary["undriven_taps"]
    end
  end

  def test_taps_that_changed_nothing_or_left_no_mark_are_undriven
    Dir.mktmpdir do |out_dir|
      write_driven_row(out_dir, [1, 0, nil])
      summary = TapLatencyAnalysis.new(out_dir).summary
      assert_equal 1, summary["driven_taps"]
      assert_equal 2, summary["undriven_taps"], "one changed nothing, one was never driven"
    end
  end

  def test_an_effect_row_is_compared_with_its_base_rows_baseline
    lane = lane([listing])
    assert_equal "press", lane.send(:baseline_row_name, "effect_18_skeleton")
    assert_equal "rerender", lane.send(:baseline_row_name, "rerender")
  end

  # rows.txt for 30 taps every 300 ms, a display tick every *tick_ms*, and in
  # each frame one main-thread pass of *busy_ms* (none when nil), plus *extra_passes*
  # ([start_ms, finish_ms] after the first tap).
  # Display ticks inside each *quiet* span ([start_ms, finish_ms]) are left
  # out, as when the display link's thread stopped.
  def write_row(out_dir, name, busy_ms, tick_ms: 16.0, extra_passes: [], quiet: [])
    row_dir = File.join(out_dir, name)
    FileUtils.mkdir_p(row_dir)
    lines = []
    base = 1_000 * MS
    30.times do |tap|
      at = base + tap * 300 * MS
      lines << "10 #{at} 0" << "13 #{at + 100 * MS} 0"
    end
    window_end = base + 30 * 300 * MS + 400 * MS
    tick_ns = (tick_ms * MS).round
    (base - 200 * MS).step(window_end, tick_ns).with_index do |tick, index|
      quiet_tick = quiet.any? { |start_ms, finish_ms| tick > base + start_ms * MS && tick < base + finish_ms * MS }
      lines << "3 #{tick} #{index}" unless quiet_tick
      lines << "1 #{tick + MS} 0" << "2 #{tick + MS + (busy_ms * MS).round} 0" if busy_ms
    end
    extra_passes.each { |start_ms, finish_ms| lines << "1 #{base + (start_ms * MS).round} 0" << "2 #{base + (finish_ms * MS).round} 0" }
    File.write(File.join(row_dir, "rows.txt"), lines.join("\n") + "\n")
  end

  def frame_statuses(out_dir, run_rows)
    EffectFrameCost.gate_results(out_dir, { "effect_18_skeleton" => "press" }, run_rows).to_h { |result| [result[:gate], result[:status]] }
  end

  def test_a_light_effect_passes_the_frame_cost_check
    Dir.mktmpdir do |out_dir|
      write_row(out_dir, "press", 1.0)
      write_row(out_dir, "effect_18_skeleton", 2.0)
      assert_equal({ "effect_added_p95_ms" => "PASS", "effect_frames_over_refresh" => "PASS" }, frame_statuses(out_dir, ["press", "effect_18_skeleton"]))
    end
  end

  def test_an_effect_adding_more_than_4_ms_a_frame_fails
    Dir.mktmpdir do |out_dir|
      write_row(out_dir, "press", 1.0)
      write_row(out_dir, "effect_18_skeleton", 6.0)
      assert_equal "FAIL", frame_statuses(out_dir, ["press", "effect_18_skeleton"])["effect_added_p95_ms"]
    end
  end

  def test_work_longer_than_the_refresh_beyond_the_base_rows_fails
    Dir.mktmpdir do |out_dir|
      write_row(out_dir, "press", 1.0)
      write_row(out_dir, "effect_18_skeleton", 20.0)
      assert_equal "FAIL", frame_statuses(out_dir, ["press", "effect_18_skeleton"])["effect_frames_over_refresh"]
    end
  end

  # Seth's pick 2026-12-01 (option A): a row may hold effect_added_p95_ms as
  # a known failure at its own baseline. His pick 2026-12-02 (option A): the
  # visible-rows rows also hold stretches over a refresh, with no slack.
  TOLERANCES = { "effect_added_p95_ms" => { "relative" => 0.0, "absolute" => 0.5 } }.freeze
  NO_SLACK = { "effect_00_visible_rows_scroll" => { "effect_frames_over_refresh" => { "relative" => 0.0, "absolute" => 0 } } }.freeze

  def banded(added_ms, over_refresh: 0, known: ["effect_added_p95_ms"], baseline: 5.5, held_over_refresh: nil, row_tolerances: NO_SLACK)
    results = [{ row: "effect_00_visible_rows_scroll", gate: "effect_added_p95_ms", limit: 4.0, measured: added_ms,
                 status: added_ms <= 4.0 ? "PASS" : "FAIL", reason: "r" },
               { row: "effect_00_visible_rows_scroll", gate: "effect_frames_over_refresh", limit: 0, measured: over_refresh,
                 status: over_refresh <= 0 ? "PASS" : "FAIL", reason: "r" }]
    values = {}
    values["effect_added_p95_ms"] = baseline if baseline
    values["effect_frames_over_refresh"] = held_over_refresh if held_over_refresh
    EffectFrameCost.band_known_failures(results, { "effect_00_visible_rows_scroll" => known }, { "effect_00_visible_rows_scroll" => values },
                                        TOLERANCES, row_tolerances).to_h { |result| [result[:gate], result[:status]] }
  end

  def test_a_known_frame_cost_at_its_baseline_stays_green
    assert_equal "KNOWN FAIL", banded(5.9)["effect_added_p95_ms"]
  end

  def test_a_known_frame_cost_worse_than_its_baseline_fails
    assert_equal "FAIL", banded(6.1)["effect_added_p95_ms"]
  end

  def test_a_known_frame_cost_that_passes_is_a_notice
    assert_equal "NOW PASSES", banded(3.5)["effect_added_p95_ms"]
  end

  def test_a_known_frame_cost_needs_a_baseline_value
    assert_equal "FAIL", banded(5.0, baseline: nil)["effect_added_p95_ms"]
  end

  def test_a_row_without_the_mark_fails_past_4_ms
    assert_equal "FAIL", banded(5.0, known: [])["effect_added_p95_ms"]
  end

  def test_stretches_over_a_refresh_stay_strict_on_a_row_that_does_not_list_them
    assert_equal "FAIL", banded(5.0, over_refresh: 1, held_over_refresh: 3)["effect_frames_over_refresh"]
  end

  def test_held_stretches_stay_green_up_to_the_held_count_and_fail_past_it
    known = ["effect_added_p95_ms", "effect_frames_over_refresh"]
    assert_equal "KNOWN FAIL", banded(5.0, over_refresh: 3, known: known, held_over_refresh: 3)["effect_frames_over_refresh"]
    assert_equal "FAIL", banded(5.0, over_refresh: 4, known: known, held_over_refresh: 3)["effect_frames_over_refresh"]
    assert_equal "NOW PASSES", banded(5.0, over_refresh: 0, known: known, held_over_refresh: 3)["effect_frames_over_refresh"]
  end

  def test_held_stretches_need_a_held_count_and_a_tolerance
    known = ["effect_added_p95_ms", "effect_frames_over_refresh"]
    assert_equal "FAIL", banded(5.0, over_refresh: 1, known: known)["effect_frames_over_refresh"]
    assert_equal "FAIL", banded(5.0, over_refresh: 1, known: known, held_over_refresh: 3, row_tolerances: {})["effect_frames_over_refresh"]
  end

  # The held stall gates read the effect row's own value in each host's
  # baseline file (not press / press_120's): at the held value the row is a
  # known failure, one more fails, and with no held value it fails.
  def test_the_visible_rows_rows_hold_stalls_at_their_own_value_on_each_mini
    visible = listing("row_name" => "effect_00_visible_rows_scroll", "slug" => "visible_rows_scroll", "used_in_lists" => true)
    %w[baseline.json baseline.m4-mini-02.json].each do |file|
      held_file = JSON.parse(File.read(File.join(RunTapLatencyLane::LANE_DIR, file)))
      %w[effect_00_visible_rows_scroll effect_00_visible_rows_scroll_120].each do |name|
        held = held_file.fetch("rows").fetch(name)
        status = lambda do |metric, measured, baseline_rows|
          gated = lane([visible])
          gated.instance_variable_set(:@baseline, { "rows" => baseline_rows })
          only = gated.instance_variable_get(:@thresholds).fetch("gates").select { |gate, _| gate == metric }
          gated.define_singleton_method(:gates_for_row) { |_name| only }
          row = rows_of(gated).fetch(name)
          summary = { "taps" => row.fetch("probe").fetch("taps"), metric => measured }
          gated.send(:evaluate_gates, { name => row }, { name => summary }).find { |result| result[:gate] == metric }[:status]
        end
        %w[stall_count stall_p95_ms].each do |metric|
          value = held.fetch(metric)
          over = metric == "stall_count" ? value + 1 : [value, 16.0].max + 0.1
          assert_equal "FAIL", status.(metric, over, held_file.fetch("rows")), "#{file} #{name} #{metric} one past the held value"
          assert_equal "FAIL", status.(metric, over, held_file.fetch("rows").merge(name => held.reject { |key, _| key == metric })),
                       "#{file} #{name} #{metric} with no held value"
          next if value <= (metric == "stall_count" ? 0 : 16.0)
          assert_equal "KNOWN FAIL", status.(metric, value, held_file.fetch("rows")), "#{file} #{name} #{metric} at the held value"
        end
      end
    end
  end

  # Seth's pick 2026-12-06 (option A): both m4-mini-02 scroll levels
  # re-recorded from main ce076cf9, the worst of three runs.
  def test_m4_mini_02_holds_the_scroll_rows_added_frame_time_at_the_2026_12_06_recording
    rows = JSON.parse(File.read(File.join(RunTapLatencyLane::LANE_DIR, "baseline.m4-mini-02.json"))).fetch("rows")
    assert_equal 5.514, rows.fetch("effect_00_visible_rows_scroll").fetch("effect_added_p95_ms")
    assert_equal 8.913, rows.fetch("effect_00_visible_rows_scroll_120").fetch("effect_added_p95_ms")
  end

  def test_the_visible_rows_rows_hold_stalls_stretches_and_presses_with_no_slack
    lane = RunTapLatencyLane.allocate
    lane.instance_variable_set(:@thresholds, YAML.safe_load(File.read(File.join(RunTapLatencyLane::LANE_DIR, "thresholds.yml"))))
    %w[effect_00_visible_rows_scroll effect_00_visible_rows_scroll_120].each do |name|
      held = lane.instance_variable_get(:@thresholds).fetch("effect_rows").fetch(name)
      assert_equal %w[effect_added_p95_ms stall_count stall_p95_ms effect_frames_over_refresh pressed_within_16ms_percent pressed_p95_ms].sort,
                   held.fetch("known_failures").sort
      expected = %w[effect_frames_over_refresh input_queue_mean_ms pressed_from_dispatch_p95_ms pressed_p95_ms pressed_within_16ms_percent stall_count stall_p95_ms]
      # Seth's pick 2026-12-03 (option A): the 120-row's held effect_added_p95_ms has no slack either.
      expected = (expected + ["effect_added_p95_ms"]).sort if name == "effect_00_visible_rows_scroll_120"
      assert_equal expected, held.fetch("known_failure_tolerance").keys.sort
      held.fetch("known_failure_tolerance").each_value do |tolerance|
        assert_equal 0, tolerance.fetch("absolute")
        assert_equal 0, tolerance.fetch("relative")
      end
      %w[baseline.json baseline.m4-mini-02.json].each do |file|
        values = JSON.parse(File.read(File.join(RunTapLatencyLane::LANE_DIR, file))).fetch("rows").fetch(name)
        (held.fetch("known_failures") + held.fetch("known_failure_tolerance").keys).uniq.each do |gate|
          refute_nil values[gate], "#{file} holds no #{gate} for #{name}"
        end
      end
    end
  end

  # The refresh interval is the display link's, and a stretch of work fails
  # only when it is longer than one interval.
  def frame_results(out_dir)
    EffectFrameCost.gate_results(out_dir, { "effect_18_skeleton" => "press" }, ["press", "effect_18_skeleton"])
                   .find { |result| result[:gate] == "effect_frames_over_refresh" }
  end

  def test_a_16_2_ms_stretch_on_a_60_hz_display_makes_its_refresh
    Dir.mktmpdir do |out_dir|
      write_row(out_dir, "press", nil, tick_ms: 16.667)
      write_row(out_dir, "effect_18_skeleton", nil, tick_ms: 16.667, extra_passes: [[50.0, 66.2]])
      result = frame_results(out_dir)
      assert_equal 16.667, result[:refresh_interval_ms]
      assert_equal 0, result[:measured]
      assert_equal "PASS", result[:status]
    end
  end

  def test_a_stretch_longer_than_the_refresh_fails
    Dir.mktmpdir do |out_dir|
      write_row(out_dir, "press", nil, tick_ms: 16.667)
      write_row(out_dir, "effect_18_skeleton", nil, tick_ms: 16.667, extra_passes: [[50.0, 67.0]])
      result = frame_results(out_dir)
      assert_equal 1, result[:measured]
      assert_equal "FAIL", result[:status]
    end
  end

  def test_passes_less_than_1_ms_apart_are_one_stretch
    assert_equal [[0, 18_500_000]], FrameGate.stretches([[0, 9_000_000], [9_500_000, 18_500_000]])
    assert_equal 2, FrameGate.stretches([[0, 9_000_000], [11_000_000, 20_000_000]]).size
    Dir.mktmpdir do |out_dir|
      write_row(out_dir, "press", nil, tick_ms: 16.667)
      write_row(out_dir, "effect_18_skeleton", nil, tick_ms: 16.667, extra_passes: [[50.0, 59.0], [59.5, 68.5]])
      result = frame_results(out_dir)
      assert_equal 1, result[:measured], "two 9 ms passes 0.5 ms apart are one 18.5 ms stretch"
      assert_equal "FAIL", result[:status]
    end
    Dir.mktmpdir do |out_dir|
      write_row(out_dir, "press", nil, tick_ms: 16.667)
      write_row(out_dir, "effect_18_skeleton", nil, tick_ms: 16.667, extra_passes: [[50.0, 59.0], [61.0, 70.0]])
      assert_equal "PASS", frame_results(out_dir)[:status], "2 ms apart they are two stretches"
    end
  end

  def test_a_120_hz_display_sets_an_8_33_ms_interval
    Dir.mktmpdir do |out_dir|
      write_row(out_dir, "press", nil, tick_ms: 8.333)
      write_row(out_dir, "effect_18_skeleton", nil, tick_ms: 8.333, extra_passes: [[50.0, 60.0]])
      result = frame_results(out_dir)
      assert_equal 8.333, result[:refresh_interval_ms]
      assert_equal "FAIL", result[:status], "10 ms of work misses a 120 Hz refresh"
    end
    Dir.mktmpdir do |out_dir|
      write_row(out_dir, "press", nil, tick_ms: 16.667)
      write_row(out_dir, "effect_18_skeleton", nil, tick_ms: 16.667, extra_passes: [[50.0, 60.0]])
      assert_equal "PASS", frame_results(out_dir)[:status], "the same work makes a 60 Hz refresh"
    end
  end

  # The tap window opens 100 ms before the first mouse-down (-100 ms here).
  # A pass that ends before it never joins a stretch inside it; a pass that
  # overlaps it counts whole.
  def test_only_passes_in_the_tap_window_form_stretches
    Dir.mktmpdir do |out_dir|
      write_row(out_dir, "press", nil, tick_ms: 16.667)
      write_row(out_dir, "effect_18_skeleton", nil, tick_ms: 16.667, extra_passes: [[-120.0, -105.0], [-104.5, -95.0]])
      result = frame_results(out_dir)
      assert_equal "PASS", result[:status], "15 ms before the window and 9.5 ms across its edge are not one 25 ms stretch"
    end
    Dir.mktmpdir do |out_dir|
      write_row(out_dir, "press", nil, tick_ms: 16.667)
      write_row(out_dir, "effect_18_skeleton", nil, tick_ms: 16.667, extra_passes: [[-120.0, -90.0]])
      assert_equal "FAIL", frame_results(out_dir)[:status], "a 30 ms pass across the window edge counts whole"
    end
  end

  # An 80 ms pass with no app work in it: with the display link stopped
  # across it, TapLatencyAnalysis calls it a process pause and the frame
  # gate leaves it out; with the ticks running it is the app's work.
  def test_a_process_pause_is_left_out_of_the_frame_gate
    Dir.mktmpdir do |out_dir|
      write_row(out_dir, "press", nil, tick_ms: 16.667)
      write_row(out_dir, "effect_18_skeleton", nil, tick_ms: 16.667, extra_passes: [[50.0, 130.0]], quiet: [[50.0, 130.0]])
      assert_equal 1, TapLatencyAnalysis.new(File.join(out_dir, "effect_18_skeleton")).list_of_process_pauses.size
      result = frame_results(out_dir)
      assert_equal 0, result[:measured]
      assert_equal "PASS", result[:status]
    end
    Dir.mktmpdir do |out_dir|
      write_row(out_dir, "press", nil, tick_ms: 16.667)
      write_row(out_dir, "effect_18_skeleton", nil, tick_ms: 16.667, extra_passes: [[50.0, 130.0]])
      assert_equal 0, TapLatencyAnalysis.new(File.join(out_dir, "effect_18_skeleton")).list_of_process_pauses.size
      result = frame_results(out_dir)
      assert_equal 1, result[:measured]
      assert_equal "FAIL", result[:status]
    end
  end

  def test_the_refresh_interval_is_the_median_of_the_tick_gaps
    assert_nil FrameGate.refresh_interval_ns([])
    assert_nil FrameGate.refresh_interval_ns([5 * MS])
    assert_equal 16 * MS, FrameGate.refresh_interval_ns([0, 0, 16 * MS, 16 * MS, 32 * MS]), "duplicate ticks are ignored"
    assert_equal 8 * MS, FrameGate.refresh_interval_ns([0, 8 * MS, 16 * MS, 24 * MS, 50 * MS])
  end

  def test_stretches_merge_overlapping_nested_and_unsorted_passes
    assert_equal [[0, 30]], FrameGate.stretches([[10, 20], [0, 30]]), "a nested pass"
    assert_equal [[0, 25 * MS]], FrameGate.stretches([[10 * MS, 25 * MS], [0, 15 * MS]]), "overlapping passes"
    passes = [[0, 5 * MS], [5_500_000, 9 * MS], [20 * MS, 30 * MS]]
    assert_equal FrameGate.stretches(passes), FrameGate.stretches(passes.reverse)
    assert_equal [[0, 9 * MS], [20 * MS, 30 * MS]], FrameGate.stretches(passes)
    assert_equal [[20 * MS, 30 * MS]], FrameGate.stretches_over(passes, 9_500_000)
    assert_equal [], FrameGate.stretches([])
  end

  def test_a_row_with_no_display_ticks_fails_the_frame_gate
    Dir.mktmpdir do |out_dir|
      write_row(out_dir, "press", 1.0)
      write_row(out_dir, "effect_18_skeleton", 1.0)
      path = File.join(out_dir, "effect_18_skeleton", "rows.txt")
      File.write(path, File.readlines(path).reject { |line| line.start_with?("3 ") }.join)
      results = EffectFrameCost.gate_results(out_dir, { "effect_18_skeleton" => "press" }, ["press", "effect_18_skeleton"])
      assert_equal ["FAIL"], results.map { |result| result[:status] }
      assert_match(/no tap window or display ticks/, results.first[:reason])
    end
  end

  def test_a_base_row_left_by_an_earlier_run_does_not_count
    Dir.mktmpdir do |out_dir|
      write_row(out_dir, "press", 1.0)
      write_row(out_dir, "effect_18_skeleton", 1.0)
      results = EffectFrameCost.gate_results(out_dir, { "effect_18_skeleton" => "press" }, ["effect_18_skeleton"])
      assert_equal ["FAIL"], results.map { |result| result[:status] }
      assert_match(/no press row/, results.first[:reason])
    end
  end

  # A re-run's effect row (OUT/rerun) is compared with the first pass's
  # reference row, which the lane does not re-run.
  def test_a_re_run_is_measured_against_the_reference_row_of_the_first_pass
    Dir.mktmpdir do |out_dir|
      write_row(out_dir, "press", nil, tick_ms: 16.667)
      write_row(out_dir, "effect_18_skeleton", nil, tick_ms: 16.667, extra_passes: [[50.0, 67.0]])
      rerun_dir = File.join(out_dir, "rerun")
      write_row(rerun_dir, "effect_18_skeleton", nil, tick_ms: 16.667)
      lane = RunTapLatencyLane.allocate
      lane.instance_variable_set(:@out_dir, out_dir)
      row = { "effect" => { "number" => 18 }, "baseline_row" => "press" }
      first_pass = ["press", "effect_18_skeleton"]
      results = lane.send(:rerun_frame_cost_results, "effect_18_skeleton", row, rerun_dir, first_pass).to_h { |result| [result[:gate], result] }
      assert_equal 0, results["effect_frames_over_refresh"][:measured]
      assert_equal "PASS", results["effect_frames_over_refresh"][:status]
      assert_equal "PASS", results["effect_added_p95_ms"][:status]
      assert_empty lane.send(:rerun_frame_cost_results, "press", { "baseline_row" => "press" }, rerun_dir, first_pass)
    end
  end

  # Shards (the poster splits a run into short jobs): an effect row whose
  # reference row an earlier shard measured is compared with that one
  # measurement, first pass and re-run alike, with the numbers of one job.
  def test_a_shard_compares_with_the_reference_row_an_earlier_shard_measured
    Dir.mktmpdir do |dir|
      whole, earlier, shard = %w[whole earlier shard].map { |name| File.join(dir, name) }
      [whole, earlier].each { |out_dir| write_row(out_dir, "press", 1.0) }
      [whole, shard].each { |out_dir| write_row(out_dir, "effect_18_skeleton", 3.0) }
      write_row(File.join(shard, "rerun"), "effect_18_skeleton", 3.0)
      row = { "effect" => { "number" => 18 }, "baseline_row" => "press" }
      one_job = RunTapLatencyLane.allocate
      one_job.instance_variable_set(:@out_dir, whole)
      expected = one_job.send(:first_pass_frame_costs, { "press" => {}, "effect_18_skeleton" => row }, %w[press effect_18_skeleton])
      sharded = RunTapLatencyLane.allocate
      sharded.instance_variable_set(:@out_dir, shard)
      sharded.instance_variable_set(:@reference_dir, earlier)
      assert_equal expected, sharded.send(:first_pass_frame_costs, { "effect_18_skeleton" => row }, %w[effect_18_skeleton])
      assert_equal expected, sharded.send(:rerun_frame_cost_results, "effect_18_skeleton", row, File.join(shard, "rerun"), %w[effect_18_skeleton])
      FileUtils.rm_rf(File.join(earlier, "press"))
      missing = sharded.send(:first_pass_frame_costs, { "effect_18_skeleton" => row }, %w[effect_18_skeleton])
      assert_equal [["FAIL", "the run has no press row to compare with"]], missing.map { |result| [result[:status], result[:reason]] }
    end
  end

  def test_a_shard_measures_a_reference_row_only_when_no_earlier_shard_did
    Dir.mktmpdir do |earlier|
      shard = lane([listing], ["effect_18_skeleton"])
      shard.instance_variable_set(:@reference_dir, earlier)
      assert_equal %w[press effect_18_skeleton], shard.send(:rows_to_run).keys
      write_row(earlier, "press", 1.0)
      assert_equal %w[effect_18_skeleton], shard.send(:rows_to_run).keys
    end
  end

  def test_the_row_list_names_each_row_and_what_it_is_compared_with
    listed = JSON.parse(capture_io { assert_equal 0, lane([listing("used_in_lists" => true)]).send(:list_rows) }.first).map { |row| [row["name"], row] }.to_h
    assert_equal rows_of(lane([listing("used_in_lists" => true)])).keys, listed.keys
    assert_equal({ "name" => "effect_18_skeleton_120", "baseline_row" => "press_120", "reference_only" => false }, listed["effect_18_skeleton_120"])
    assert_equal({ "name" => "press_120", "baseline_row" => nil, "reference_only" => true }, listed["press_120"])
  end

  # The wait ends after SETTLED_SECONDS idle seconds in a row, one busy
  # second starts the count again, and the cap ends it on a busy Mac.
  def test_a_shard_waits_for_a_settled_mac_up_to_the_cap
    { [85, 85, 85] => [3, /settled after/], [85, 85, 84, 85, 85, 85] => [6, /settled after/], [84] * 40 => [30, /had not settled after 30 s/],
      [nil] => [1, /cannot be read/] }.each do |readings, (seconds, text)|
      shard = lane([listing])
      now = Time.at(0)
      shard.define_singleton_method(:idle_percent) { now += 1; readings.shift }
      Time.stub(:now, -> { now }) { assert_match text, shard.send(:wait_for_a_settled_mac) }
      assert_equal seconds, now.to_i
    end
  end

  def lane_from_options(*arguments)
    Dir.mktmpdir do |dir|
      probe = File.join(dir, "probe")
      File.write(probe, "#!/bin/sh\necho '[]'\n")
      File.chmod(0o755, probe)
      return RunTapLatencyLane.new(["--probe", probe, *arguments]).instance_variable_get(:@shard)
    end
  end

  def test_the_shard_option_takes_1_to_m_and_nothing_outside
    assert_nil lane_from_options
    { "1/1" => "1/1", "1/7" => "1/7", "7/7" => "7/7", "01/7" => "1/7" }.each { |given, shard| assert_equal shard, lane_from_options("--shard", given) }
    %w[0/7 8/7 1/0 0/0].each do |given|
      _output, error = capture_io { assert_equal 1, assert_raises(SystemExit) { lane_from_options("--shard", given) }.status }
      assert_equal "run_tap_latency_lane.rb: --shard #{given}: N must be from 1 to M\n", error
    end
    ["-1/7", "1", "1/", "/7", "a/7", "1/7/7", "1.5/7"].each do |given|
      error = assert_raises(OptionParser::InvalidArgument) { lane_from_options("--shard=#{given}") }
      assert_equal "invalid argument: --shard=#{given}", error.message
    end
  end

  def test_only_a_shard_after_the_first_warms_the_probe_up
    Dir.mktmpdir do |out_dir|
      probe = File.join(out_dir, "probe")
      File.write(probe, "#!/bin/sh\necho \"$PROBE_SCENARIO $PROBE_TAPS\" > \"$PROBE_OUT/ran\"\n")
      File.chmod(0o755, probe)
      { "1/3" => false, "2/3" => true, "10/12" => true }.each do |number, warms_up|
        shard = lane([listing])
        shard.define_singleton_method(:wait_for_a_settled_mac) { "settled" }
        { :@shard => number, :@probe_path => probe, :@out_dir => File.join(out_dir, number.tr("/", "-")) }.each { |name, value| shard.instance_variable_set(name, value) }
        output, = capture_io { shard.send(:start_shard) }
        assert_equal warms_up, output.include?("warm-up run of 5 taps finished")
        ran = File.join(out_dir, number.tr("/", "-"), "warm_up", "ran")
        assert_equal warms_up, File.file?(ran)
        assert_equal "press 5\n", File.read(ran) if warms_up
      end
    end
  end

  # Other work beside a shard (outside_load.rb), read from iostat as
  # m4-mini-02 prints it: 10 cores, 5 s a reading.
  def test_busy_cores_are_read_from_iostat
    assert_equal 1.4, OutsideLoad.busy_cores("  9  5 86  5.61 6.37 11.9\n", 10)
    assert_equal 0.0, OutsideLoad.busy_cores("  0  0 100  5.61 6.37 11.9\n", 10)
    assert_nil OutsideLoad.busy_cores("      cpu    load average\n", 10)
    assert_nil OutsideLoad.busy_cores(" us sy id   1m   5m   15m\n", 10)
  end

  def outside_load(*readings)
    OutsideLoad.new(10).tap { |load| readings.each_with_index { |cores, index| load.add(Time.at((index + 1) * 5), cores) } }
  end

  def test_two_cores_of_other_work_are_allowed_and_more_is_too_busy
    assert_equal 2.0, outside_load(2.0, 2.0, 2.0).between(Time.at(0), Time.at(15), 0)
    refute OutsideLoad.too_busy?(2.0)
    assert OutsideLoad.too_busy?(2.1)
    refute OutsideLoad.too_busy?(nil), "a Mac nobody measured excuses nothing"
  end

  def test_the_load_of_a_row_is_its_busiest_stretch_less_the_probe
    load = outside_load(9.0, 1.0, 1.0, 1.0, 7.0, 1.0, 9.0)
    assert_equal 3.0, load.between(Time.at(5), Time.at(30), 0), "15 s of 1, 7 and 1; the readings outside the row do not count"
    assert_equal 2.5, load.between(Time.at(5), Time.at(30), 12.5), "the probe used half a core itself"
    assert_equal 4.0, load.between(Time.at(20), Time.at(30), 0), "a short row takes the readings it has"
    assert_equal 0.0, load.between(Time.at(5), Time.at(20), 60)
    assert_nil load.between(Time.at(6), Time.at(10), 0), "no whole reading fell in the row"
  end

  # On a host without macOS's iostat nothing is read, which excuses nothing.
  def test_a_reading_loop_that_runs_iostat_ends_when_told
    load = OutsideLoad.new
    load.start
    load.stop
    assert_nil load.between(Time.at(0), Time.now, 0), "the first line covers the time since the Mac started"
  end

  # iostat may end before it is told to; the pipe is closed all the same.
  def test_a_reading_loop_whose_iostat_already_ended_is_closed
    load = OutsideLoad.new(10)
    ended = IO.popen(["true"])
    { :@iostat => ended, :@reader => Thread.new { ended.read } }.each { |name, value| load.instance_variable_set(name, value) }
    Process.stub(:kill, ->(*_arguments) { raise Errno::ESRCH }) { load.stop }
    assert ended.closed?
  end

  # perform with the measuring stubbed: press crossed a gate, on a Mac with
  # these many busy cores in its first run and its re-run. *again* is how the
  # re-run ended (RE_RUNS).
  def lane_verdict(shard: "2/7", first: 5.6, rerun: nil, quiet_row_crossed: false, again: "completed, crossed again")
    Dir.mktmpdir do |out_dir|
      lane = lane([], %w[press gc])
      crossings = [{ row: "press", gate: "first_mount_ms", status: "FAIL", measured: 90.1, limit: 50.0, reason: "gate is <= 50.0" }]
      crossings << crossings.first.merge(row: "gc") if quiet_row_crossed
      cores = { [out_dir, "press"] => first, [out_dir, "gc"] => 2.0, [File.join(out_dir, "rerun"), "press"] => rerun || nil }
      { :@out_dir => out_dir, :@probe_path => "/usr/bin/true", :@shard => shard, :@outside_cores => cores }.each { |name, value| lane.instance_variable_set(name, value) }
      lane.define_singleton_method(:start_shard) { @outside_load = OutsideLoad.new(10).tap { |load| load.define_singleton_method(:start) { nil } } }
      lane.define_singleton_method(:run_rows) { |rows, _dir| [rows.transform_values { {} }, []] }
      lane.define_singleton_method(:write_baseline) { |_summaries, _path| nil }
      lane.define_singleton_method(:first_pass_frame_costs) { |_rows, _names| [] }
      lane.define_singleton_method(:baseline) { {} }
      lane.define_singleton_method(:single_event_miss?) { |_result, _summary| !rerun.nil? }
      ended = RE_RUNS.fetch(again)
      re_run = false
      lane.define_singleton_method(:run_repeated_row) { |_name, _row, _dir| re_run = true; ended.key?(:raises) ? raise(ended[:raises]) : ended[:run] }
      lane.define_singleton_method(:evaluate_gates) do |rows, _summaries|
        re_run ? ended[:gates].map { |gate, status| crossings.first.merge(gate: gate, status: status) } : crossings.select { |result| rows.key?(result[:row]) }.map(&:dup)
      end
      status = nil
      output, = capture_io { status = lane.perform }
      kept = File.join(out_dir, "rerun", "decisions.jsonl")
      return [status, output.lines.last.strip, output, File.file?(kept) ? File.readlines(kept).map { |line| JSON.parse(line) } : []]
    end
  end

  def test_a_shard_that_crossed_its_gates_on_a_busy_mac_says_so
    status, verdict, output = lane_verdict
    assert_equal [3, "tap-latency lane: MAC BUSY (5.6 cores in use by other work; 1 of 1 gates crossed)"], [status, verdict]
    assert_includes output, "cores other work kept busy during each row: press 5.6, gc 2.0\n"
    assert_includes output, "gate crossed: press / first_mount_ms: measured 90.1"
    assert_equal 3, lane_verdict(first: 2.1).first
  end

  def test_a_gate_crossed_on_a_quiet_mac_still_fails
    { "at the limit" => { first: 2.0 }, "not measured" => { first: nil }, "one of two gates crossed on a quiet Mac" => { quiet_row_crossed: true },
      "its re-run was quiet" => { rerun: 1.2 }, "a run that is not a shard has no such verdict" => { shard: nil } }.each do |why, options|
      status, verdict, = lane_verdict(**options)
      assert_equal 1, status, why
      assert_match(/\Atap-latency lane: FAIL \(\d of \d gates crossed\)\z/, verdict, why)
    end
  end

  # Every way a re-run can end (pardon_single_event_misses), and which run
  # decides the gate then.
  RE_RUNS = {
    "completed, crossed again" => { run: [{}, nil], gates: { "first_mount_ms" => "FAIL" }, decides: :rerun },
    "completed, held" => { run: [{}, nil], gates: { "first_mount_ms" => "PASS" }, decides: :pardon },
    "completed, held, and a gate that held in the first run crossed" => { run: [{}, nil], gates: { "first_mount_ms" => "PASS", "stall_count" => "FAIL" }, decides: :pardon,
                                                                          says: "re-run of press crossed stall_count (90.1), which held in the first run\n" },
    "failed (killed, exited, left no samples, or one of its repeats did)" => { run: [nil, "press: exit 9"], gates: {}, decides: :first },
    "failed (its samples could not be read)" => { raises: ArgumentError, decides: :first },
    "missing (the gate was not measured)" => { run: [{}, nil], gates: { "taps_analyzed" => "PASS" }, decides: :first },
    "incomplete (it lost a tap)" => { run: [{}, nil], gates: { "first_mount_ms" => "PASS", "taps_analyzed" => "FAIL" }, decides: :first,
                                     says: "re-run of press crossed taps_analyzed (90.1), which held in the first run\n" },
  }.freeze

  def test_the_load_that_decides_belongs_to_the_run_that_decides
    RE_RUNS.each do |again, ended|
      [1.2, 5.6].product([1.2, 5.6]).each do |first, rerun|
        status, verdict, output = lane_verdict(first: first, rerun: rerun, again: again)
        why = "#{again}; first run #{first}, re-run #{rerun}"
        assert_equal ended.key?(:says), output.include?(ended.fetch(:says, "which held in the first run")), why
        next assert_equal([0, "tap-latency lane: PASS (1 gates; 0 known failures held at baseline; 1 single-event miss pardoned after a re-run)"], [status, verdict], why) if ended[:decides] == :pardon
        deciding = ended[:decides] == :rerun ? rerun : first
        expected = deciding == 1.2 ? [1, "tap-latency lane: FAIL (1 of 1 gates crossed)"] : [3, "tap-latency lane: MAC BUSY (5.6 cores in use by other work; 1 of 1 gates crossed)"]
        assert_equal expected, [status, verdict], why
      end
    end
  end

  # What a later reader needs to repeat the decision, in the log and on disk.
  def test_both_loads_of_a_re_run_gate_and_the_deciding_run_are_printed_and_kept
    { [5.6, 1.2, "completed, crossed again"] => ["re-run", "5.6 in the first run, 1.2 in the re-run"], [1.2, 5.6, "completed, crossed again"] => ["re-run", "1.2 in the first run, 5.6 in the re-run"],
      [1.2, 5.6, "failed (its samples could not be read)"] => ["first run", "1.2 in the first run, 5.6 in the re-run"],
      [5.6, false, "completed, crossed again"] => ["re-run", "5.6 in the first run, not measured in the re-run"] }.each do |(first, rerun, again), (run, loads)|
      _status, _verdict, output, decisions = lane_verdict(first: first, rerun: rerun, again: again)
      assert_includes output, "decided by the #{run}: press / first_mount_ms; cores other work kept busy: #{loads}\n"
      assert_equal [{ "row" => "press", "gate" => "first_mount_ms", "decided_by" => run, "first_run_cores" => first, "re_run_cores" => rerun || nil }], decisions
    end
  end

  # One gate of the row is retried, another crossed at first and never was.
  def test_a_gate_that_crossed_at_first_is_not_called_new_in_the_re_run
    Dir.mktmpdir do |out_dir|
      lane = lane([], %w[press])
      { :@out_dir => out_dir, :@outside_load => OutsideLoad.new(10), :@outside_cores => { [out_dir, "press"] => 1.2, [File.join(out_dir, "rerun"), "press"] => 5.6 } }.each { |name, value| lane.instance_variable_set(name, value) }
      crossing = { row: "press", status: "FAIL", measured: 2, limit: 0, reason: "gate is <= 0" }
      results = [crossing.merge(gate: "stall_count", measured: 1), crossing.merge(gate: "pressed_missing_taps")]
      lane.define_singleton_method(:run_repeated_row) { |_name, _row, _dir| [{}, nil] }
      lane.define_singleton_method(:evaluate_gates) { |_rows, _summaries| [crossing.merge(gate: "stall_count", status: "PASS", measured: 0), crossing.merge(gate: "pressed_missing_taps"), crossing.merge(gate: "stall_p95_ms")] }
      output, = capture_io { lane.send(:pardon_single_event_misses, lane.send(:rows_to_run), { "press" => {} }, results) }
      assert_equal ["re-run of press crossed stall_p95_ms (2), which held in the first run\n"], output.lines.grep(/held in the first run/)
      assert_equal %w[PARDONED FAIL], results.map { |result| result[:status] }
      refute lane.send(:measured_on_a_busy_mac?, results.last(1)), "the gate that took no re-run keeps the first run's load"
    end
  end

  # The same with a real run of a probe that ends badly: the first run's load
  # stays, and the gate stays crossed.
  def test_a_re_run_that_ends_badly_leaves_the_first_run_to_decide
    { "exit 9" => /press: exit 9/, "exit 0" => /press: exit 0/, "echo torn > $PROBE_OUT/rows.txt" => /the re-run could not be read \(TypeError\)/ }.each do |ending, reason|
      Dir.mktmpdir do |out_dir|
        probe = File.join(out_dir, "probe")
        File.write(probe, "#!/bin/sh\n#{ending}\n")
        File.chmod(0o755, probe)
        lane = lane([], %w[press])
        { :@out_dir => out_dir, :@probe_path => probe, :@outside_load => OutsideLoad.new(10), :@outside_cores => { [out_dir, "press"] => 1.2 } }.each { |name, value| lane.instance_variable_set(name, value) }
        crossed = [{ row: "press", gate: "pressed_missing_taps", status: "FAIL", measured: 1, limit: 0, reason: "gate is <= 0" }]
        lane.define_singleton_method(:note_outside_cores) { |dir, name, _started, _cpu| @outside_cores[[dir, name]] = 5.6 }
        capture_io { assert_empty lane.send(:pardon_single_event_misses, lane.send(:rows_to_run), { "press" => {} }, crossed) }
        assert_equal ["FAIL", 1.2], crossed.first.values_at(:status, :deciding_cores), ending
        assert_match reason, crossed.first[:reason]
        refute lane.send(:measured_on_a_busy_mac?, crossed), ending
      end
    end
  end

  # A re-run that left no rows.txt, or a first pass without the reference
  # row, measures nothing, so the lane has no re-run value to pardon with.
  def test_a_re_run_with_nothing_to_measure_gives_no_frame_results
    Dir.mktmpdir do |out_dir|
      write_row(out_dir, "press", nil, tick_ms: 16.667)
      write_row(out_dir, "effect_18_skeleton", nil, tick_ms: 16.667, extra_passes: [[50.0, 67.0]])
      rerun_dir = File.join(out_dir, "rerun")
      FileUtils.mkdir_p(File.join(rerun_dir, "effect_18_skeleton"))
      lane = RunTapLatencyLane.allocate
      lane.instance_variable_set(:@out_dir, out_dir)
      row = { "effect" => { "number" => 18 }, "baseline_row" => "press" }
      assert_empty lane.send(:rerun_frame_cost_results, "effect_18_skeleton", row, rerun_dir, ["press", "effect_18_skeleton"])
      write_row(rerun_dir, "effect_18_skeleton", nil, tick_ms: 16.667)
      assert_empty lane.send(:rerun_frame_cost_results, "effect_18_skeleton", row, rerun_dir, ["effect_18_skeleton"])
    end
  end

  # rows.txt of one hover tap, one busy span and two motions.
  def test_the_analysis_reads_hover_the_busy_hold_and_motion
    Dir.mktmpdir do |out_dir|
      lines = []
      (0..100).each { |frame| lines << "1 #{frame * 16 * MS + MS} 0" << "2 #{frame * 16 * MS + 3 * MS} 0" << "3 #{frame * 16 * MS} #{frame}" }
      lines << "5 #{100 * MS} 0" << "6 #{101 * MS} 0" << "7 #{115 * MS} 0"      # pointer posted, dispatched, look changed
      lines << "10 #{200 * MS} 0" << "11 #{201 * MS} 0" << "12 #{280 * MS} 0" << "13 #{281 * MS} 0" << "14 #{204 * MS} 0"
      lines << "20 #{282 * MS} 0" << "21 #{283 * MS} 0"
      lines << "8 #{201 * MS} 2"                                                # pressed
      lines << "8 #{400 * MS} 6" << "8 #{705 * MS} 7"                           # busy, then success
      lines << "9 #{400 * MS} 150000" << "9 #{705 * MS} 160000"                 # 150 ms (a token) and 160 ms (10 off)
      File.write(File.join(out_dir, "rows.txt"), lines.join("\n") + "\n")
      summary = TapLatencyAnalysis.new(out_dir).summary
      assert_equal 15.0, summary["hover_first_change_p95_ms"], "from the posted arrival"
      assert_equal 0, summary["hover_missing_taps"]
      assert_equal 304.0, summary["busy_min_hold_ms"], "pass end after busy (403 ms) to pass end after success (707 ms)"
      assert_equal 10.0, summary["motion_duration_error_ms"]
      assert_equal 0, summary["effect_state_missing_taps"], "the tap reached the effect as pressed"
    end
  end

  def test_the_motion_tokens_come_from_the_generated_web_tokens
    tokens = TapLatencyAnalysis.motion_token_ms
    [80.0, 150.0, 240.0, 420.0, 735.0].each { |token| assert_includes tokens, token }
    refute_includes tokens, 100.0, "the reduced fade now shares the fast duration"
    refute_includes tokens, 1000.0, "holds and delays are not motion"
  end
end

# --reference-dir DIR of the lane's runner: an effect row's reference row is
# left to the earlier shard that measured it only when DIR holds its samples.
class ReferenceDirCommandTest < Minitest::Test
  RUNNER = File.expand_path("run_tap_latency_lane.rb", __dir__)
  EFFECT = { "row_name" => "effect_test", "slug" => "test", "target" => "added_view", "motion" => "loop", "scenario" => "press", "base_row_name" => "press",
             "used_in_lists" => false, "reacts_to_hover" => false, "on_tapped_control" => false }.freeze

  def setup
    @work = Dir.mktmpdir
    @earlier = File.join(@work, "earlier")
    @probe = File.join(@work, "probe")
    # Lists the effect row; as a measurement it ends at once, which the lane
    # reports with the row's name.
    File.write(@probe, "#!/bin/sh\n[ -n \"$PROBE_LIST_EFFECT_ROWS\" ] || exit 9\necho '#{JSON.generate([EFFECT])}'\n")
    File.chmod(0o755, @probe)
  end

  def teardown
    FileUtils.rm_rf(@work)
  end

  def run_lane(*arguments)
    output, status = Open3.capture2e(RbConfig.ruby, RUNNER, "--probe", @probe, "--out", File.join(@work, "out"), "--only", "effect_test", *arguments, chdir: @work)
    [status.exitstatus, output]
  end

  def measured_rows(*arguments)
    code, output = run_lane(*arguments)
    assert_equal 2, code, output
    output.scan(/^(\S+) +exit 9$/).flatten
  end

  def samples(row)
    FileUtils.mkdir_p(File.join(@earlier, row))
    File.write(File.join(@earlier, row, "rows.txt"), "")
  end

  def test_without_the_option_the_reference_row_is_measured_here
    assert_equal %w[press effect_test], measured_rows
  end

  def test_a_folder_with_the_reference_rows_samples_saves_measuring_it
    samples("press")
    assert_equal %w[effect_test], measured_rows("--reference-dir", @earlier)
    assert_equal %w[effect_test], measured_rows("--reference-dir", "earlier"), "relative to the working folder"
  end

  def test_a_folder_without_its_samples_never_stands_for_a_measurement
    assert_equal %w[press effect_test], measured_rows("--reference-dir", @earlier), "no folder"
    FileUtils.mkdir_p(File.join(@earlier, "press"))
    assert_equal %w[press effect_test], measured_rows("--reference-dir", @earlier), "no samples"
    samples("press_120")
    assert_equal %w[press effect_test], measured_rows("--reference-dir", @earlier), "another row's samples"
    file = File.join(@work, "file")
    File.write(file, "")
    assert_equal %w[press effect_test], measured_rows("--reference-dir", file), "a file"
  end

  def test_the_option_needs_a_value
    code, output = run_lane("--reference-dir")
    assert_equal 1, code
    assert_includes output, "missing argument: --reference-dir"
  end
end
