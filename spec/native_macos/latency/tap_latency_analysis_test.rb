# Unit tests for the tap-latency analysis and the lane's gates, on rows.txt
# files built by hand. Standard library only:
#
#   /usr/bin/ruby spec/native_macos/latency/tap_latency_analysis_test.rb
require "minitest/autorun"
require "tmpdir"
require "yaml"
require_relative "tap_latency_analysis"
require_relative "run_tap_latency_lane"

class TapLatencyAnalysisTest < Minitest::Test
  ANALYSIS = TapLatencyAnalysis
  MS = 1_000_000

  # One tap every 300 ms. Within each tap (ms from its click post):
  # display-link ticks every 16 ms from 0; the mouse-down is dispatched at
  # `dispatch_ms`, its pass ends 1 ms later, and the pressed pixels show at
  # dispatch + `pixels_ms`; the mouse-up is posted at 100 and dispatched at
  # 100 + `dispatch_ms`; the action runs 1 ms after that, for 1 ms.
  def build_rows(tap_count, dispatch_ms: 2, pixels_ms: 3, skip_action: [], skip_pixels: [], extra_rows: [])
    rows = []
    tap_count.times do |index|
      base = 1_000 * MS + index * 300 * MS
      (0..18).each { |tick| rows << [ANALYSIS::VSYNC, base + tick * 16 * MS, 0] }
      down = base + dispatch_ms * MS
      rows << [ANALYSIS::MOUSE_DOWN_POSTED, base, 0] << [ANALYSIS::MOUSE_DOWN_DISPATCHED, down, 0]
      rows << [ANALYSIS::ITER_START, down, 0] << [ANALYSIS::ITER_END, down + 1 * MS, 0]
      rows << [ANALYSIS::PRESS_PIXELS, down + pixels_ms * MS, 0] unless skip_pixels.include?(index)
      up = base + (100 + dispatch_ms) * MS
      rows << [ANALYSIS::MOUSE_UP_POSTED, base + 100 * MS, 0] << [ANALYSIS::MOUSE_UP_DISPATCHED, up, 0]
      unless skip_action.include?(index)
        rows << [ANALYSIS::ACTION_START, up + 1 * MS, index] << [ANALYSIS::ACTION_END, up + 2 * MS, index + 1]
      end
    end
    rows + extra_rows
  end

  def analyze(rows)
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "rows.txt"), rows.shuffle(random: Random.new(1)).map { |row| row.join(" ") }.join("\n") + "\n")
      ANALYSIS.new(dir, "test").summary
    end
  end

  def test_every_tap_that_fires_is_counted
    summary = analyze(build_rows(20))
    assert_equal 20, summary["taps"]
    assert_equal 0, summary["pressed_missing_taps"]
    assert_equal 5.0, summary["pressed_p95_ms"]
    assert_equal 3.0, summary["pressed_from_dispatch_p95_ms"]
    assert_equal 1.0, summary["action_start_from_dispatch_p95_ms"]
    assert_equal 2.0, summary["input_queue_p50_ms"]
    assert_equal 2.0, summary["input_queue_mean_ms"]
    assert_equal 100.0, summary["pressed_within_16ms_percent"]
  end

  # Each cycle marks its settle wait just before its first click: 0 ms, 40 ms,
  # then one that hit the cap (written as -wait - 1 microseconds).
  def test_the_settle_wait_is_recorded_apart_from_the_input_latency
    settles = [[1_000 * MS - 1 * MS, 0], [1_300 * MS - 1 * MS, 40_000], [1_600 * MS - 1 * MS, -1_500_001]]
    summary = analyze(build_rows(3, extra_rows: settles.map { |time, value| [ANALYSIS::SETTLE, time, value] }))
    assert_equal 2.0, summary["input_queue_p50_ms"]
    assert_equal({ "n" => 3, "p50" => 40.0, "p95" => 1500.0, "max" => 1500.0 }, summary["settle_wait_ms"])
    assert_equal 1, summary["unsettled_cycles"]
  end

  def test_a_click_with_no_settle_mark_of_its_own_has_no_settle_wait
    summary = analyze(build_rows(2, extra_rows: [[ANALYSIS::SETTLE, 1_000 * MS - 1 * MS, 5_000]]))
    assert_equal({ "n" => 1, "p50" => 5.0, "p95" => 5.0, "max" => 5.0 }, summary["settle_wait_ms"])
    assert_equal 0, summary["unsettled_cycles"]
  end

  # Only the rows that tap seconds apart start each cycle on a settled main
  # run loop; the rows that tap every few hundred milliseconds keep the fixed
  # clock, so motion a tap leaves behind reaches their next click.
  def test_only_the_far_apart_rows_wait_for_the_main_run_loop_to_settle
    rows = YAML.load_file(File.join(__dir__, "thresholds.yml")).fetch("rows")
    settling = rows.select { |_, row| row.is_a?(Hash) && row.dig("probe", "settle") }.keys.sort
    assert_equal %w[double_tap double_tap_pending slow slow_failure toggle_failure], settling
    settling.each { |name| assert_operator rows[name]["probe"]["interval_ms"], :>=, 2000 }
  end

  # A switch's knob can first change after mouse-up (the held look starts late,
  # or only the flip shows): the mark still belongs to its own tap, until the
  # next mouse-down.
  def test_a_switch_press_seen_after_mouse_up_counts_for_its_own_tap
    summary = analyze(build_rows(3, skip_pixels: [0, 1, 2], extra_rows: [0, 1, 2].map { |index| [ANALYSIS::PRESS_PIXELS, 1_000 * MS + index * 300 * MS + 130 * MS, 0] }))
    assert_equal 0, summary["pressed_missing_taps"]
    assert_equal 128.0, summary["pressed_from_dispatch_p95_ms"]
  end

  def test_each_tap_records_which_read_saw_the_press_and_whether_it_came_after_mouse_up
    knob_mark = [ANALYSIS::PRESS_PIXELS, 1_000 * MS + 300 * MS + 130 * MS, -50_001]
    taps = Dir.mktmpdir do |dir|
      File.write(File.join(dir, "rows.txt"), build_rows(2, skip_pixels: [1], extra_rows: [knob_mark]).map { |row| row.join(" ") }.join("\n") + "\n")
      ANALYSIS.new(dir, "test").list_of_taps
    end
    assert_equal ["luma", "knob"], taps.map { |tap| tap["press_seen_by"] }
    assert_equal [false, true], taps.map { |tap| tap["press_after_mouse_up"] }
  end

  def test_the_values_behind_each_gate_are_kept
    samples = analyze(build_rows(4, pixels_ms: 3)).fetch("gate_samples")
    assert_equal 4, samples.fetch("pressed_p95_ms").size
    assert_equal samples.fetch("input_queue_p50_ms"), samples.fetch("input_queue_mean_ms")
    assert_equal [], samples.fetch("stall_p95_ms")
  end

  def test_a_tap_whose_handler_never_ran_is_not_counted
    summary = analyze(build_rows(20, skip_action: [7]))
    assert_equal 19, summary["taps"]
    assert_equal 20, summary["taps_posted"]
    # The other taps keep their own actions instead of shifting by one.
    assert_equal 1.0, summary["action_start_from_dispatch_p95_ms"]
  end

  def test_a_lost_event_fails_every_tap
    rows = build_rows(20).reject.with_index { |row, index| row[0] == ANALYSIS::MOUSE_UP_DISPATCHED && index > 50 && index < 80 }
    assert_equal 0, analyze(rows)["taps"]
  end

  # Phase 3: the first mount runs from its render's start (before the first
  # click) to the forced first layout and draw; a re-mount runs from a tap's
  # render start to the end of the pass after it.
  def test_the_first_mount_and_the_render_to_commit_time
    mount = [[ANALYSIS::RENDER_START, 500 * MS, 0], [ANALYSIS::RENDER_END, 530 * MS, 0],
             [ANALYSIS::FIRST_MOUNT_LAID_OUT, 541 * MS, 0]]
    renders = (0...10).flat_map do |index|
      up = 1_000 * MS + index * 300 * MS + 102 * MS
      [[ANALYSIS::RENDER_START, up + 1 * MS, index], [ANALYSIS::RENDER_END, up + 9 * MS, index],
       [ANALYSIS::ITER_START, up, 0], [ANALYSIS::ITER_END, up + 14 * MS, 0]]
    end
    summary = analyze(build_rows(10, extra_rows: mount + renders))
    assert_equal 41.0, summary["first_mount_ms"]
    assert_equal 13.0, summary["render_to_commit_p95_ms"]
    assert_equal 8.0, summary["apply_p95_ms"]
  end

  def test_no_first_mount_mark_reads_as_zero
    assert_equal 0.0, analyze(build_rows(5))["first_mount_ms"]
  end

  def test_a_missing_press_is_counted_and_kept_out_of_the_p95
    summary = analyze(build_rows(20, skip_pixels: [3, 4]))
    assert_equal 2, summary["pressed_missing_taps"]
    assert_equal 5.0, summary["pressed_p95_ms"]
    assert_equal 90.0, summary["pressed_within_16ms_percent"]
  end

  # Phase 2: in a screen-changing row the result label changes in the pass
  # after mouse-up; the view is on glass at the next tick. Each tap patches
  # the screen for 2 ms after its handler starts.
  def test_the_view_after_the_tap_and_the_time_to_apply_it
    extra = []
    20.times do |index|
      base = 1_000 * MS + index * 300 * MS
      up = base + 102 * MS
      extra << [ANALYSIS::RENDER_START, up + 1 * MS, 0] << [ANALYSIS::RENDER_END, up + 3 * MS, 0]
      # The 10th tap's view takes until 140 ms after its click post.
      extra << [ANALYSIS::RESULT_PIXELS, base + (index == 9 ? 140 : 108) * MS, 0] unless index == 4
    end
    summary = analyze(build_rows(20, extra_rows: extra))
    assert_equal 2.0, summary["apply_p95_ms"]
    # Post at 100, pixels at 108, next tick at 112: 12 ms; the slow tap's tick is at 144.
    assert_equal 12.0, summary["view_on_glass_after_up_ms"]["p50"]
    assert_equal 44.0, summary["view_on_glass_after_up_ms"]["max"]
    assert_equal 1, summary["view_missing_taps"]
    assert_equal 90.0, summary["view_on_glass_within_33ms_percent"]
  end

  def test_the_mount_before_the_first_click_is_not_a_tap_s_change
    extra = [[ANALYSIS::RENDER_START, 10 * MS, 0], [ANALYSIS::RENDER_END, 200 * MS, 0]]
    summary = analyze(build_rows(4, extra_rows: extra))
    assert_equal 0.0, summary["apply_p95_ms"]
    assert_equal 190.0, summary["render_ms"]["max"]
  end

  def test_on_glass_waits_for_the_next_tick
    # Pixels at 5 ms after the post; the next tick is at 16 ms.
    summary = analyze(build_rows(4))
    assert_equal 4, summary["pressed_on_glass_within_16ms_taps"]
    summary = analyze(build_rows(4, pixels_ms: 15))
    assert_equal 0, summary["pressed_on_glass_within_16ms_taps"]
  end

  # An action row: no main-thread handler marks; the worker's work starts
  # 1 ms after mouse-up dispatch and runs `work_ms`; busy shows `busy_ms`
  # after the mouse-up post and the result label `result_ms` after the work.
  def build_action_rows(tap_count, busy_ms: 101, result_ms: 3, work_ms: 1_000, skip_busy: [])
    rows = []
    tap_count.times do |index|
      base = 1_000 * MS + index * 2_000 * MS
      down = base + 1 * MS
      rows << [ANALYSIS::MOUSE_DOWN_POSTED, base, 0] << [ANALYSIS::MOUSE_DOWN_DISPATCHED, down, 0]
      rows << [ANALYSIS::ITER_START, down, 0] << [ANALYSIS::ITER_END, down + 1 * MS, 0] << [ANALYSIS::PRESS_PIXELS, down + 4 * MS, 0]
      up_posted = base + 80 * MS
      up = up_posted + 1 * MS
      rows << [ANALYSIS::MOUSE_UP_POSTED, up_posted, 0] << [ANALYSIS::MOUSE_UP_DISPATCHED, up, 0]
      rows << [ANALYSIS::BUSY_PIXELS, up_posted + busy_ms * MS, 0] unless skip_busy.include?(index)
      work_end = up + (1 + work_ms) * MS
      rows << [ANALYSIS::WORK_START, up + 1 * MS, 0] << [ANALYSIS::WORK_END, work_end, 0]
      rows << [ANALYSIS::RESULT_PIXELS, work_end + result_ms * MS, 0]
    end
    rows
  end

  def test_an_action_row_measures_busy_and_result
    summary = analyze(build_action_rows(20))
    assert_equal 20, summary["taps"]
    assert_equal 20, summary["work_starts"]
    assert_equal 100.0, summary["busy_within_120ms_percent"]
    assert_equal 0, summary["busy_missing_taps"]
    assert_equal 101.0, summary["busy_after_up_ms"]["p95"]
    assert_equal 100.0, summary["result_within_50ms_percent"]
    assert_equal 3.0, summary["result_after_work_ms"]["p95"]
  end

  def test_a_late_or_missing_busy_look_fails_the_share
    summary = analyze(build_action_rows(10, busy_ms: 125))
    assert_equal 0.0, summary["busy_within_120ms_percent"]
    summary = analyze(build_action_rows(10, skip_busy: [2]))
    assert_equal 1, summary["busy_missing_taps"]
    assert_equal 90.0, summary["busy_within_120ms_percent"]
  end

  def test_a_slow_result_fails_the_share
    assert_equal 0.0, analyze(build_action_rows(5, result_ms: 51))["result_within_50ms_percent"]
  end

  # The toggle_failure row: a switch whose action fails 600 ms in. After the
  # work ends (display refreshes every 16 ms from it), the error mark shows
  # at `error_ms`, the knob leaves its place at `first_ms` and moves every
  # 16 ms until `settle_ms`; the knob stays put for the taps in
  # `never_moves`, and no error mark shows for those in `no_error`.
  def build_revert_rows(tap_count, error_ms: 8, first_ms: 20, settle_ms: 310, never_moves: [], no_error: [])
    build_action_rows(tap_count, work_ms: 600).tap do |rows|
      rows.select { |kind, _time, _value| kind == ANALYSIS::WORK_END }.each_with_index do |(_kind, work_end, _value), index|
        (1..62).each { |tick| rows << [ANALYSIS::VSYNC, work_end + tick * 16 * MS, 0] }
        rows << [ANALYSIS::ERROR_MARK, work_end + error_ms * MS, 300] unless no_error.include?(index)
        next if never_moves.include?(index)
        rows << [ANALYSIS::REVERT_FIRST, work_end + first_ms * MS, 900]
        (first_ms + 16).step(settle_ms, 16).each { |at| rows << [ANALYSIS::REVERT_CHANGE, work_end + at * MS, 40] }
        rows << [ANALYSIS::REVERT_CHANGE, work_end + settle_ms * MS, 12]
      end
    end
  end

  def test_a_toggle_row_measures_the_revert_from_the_work_end
    summary = analyze(build_revert_rows(10))
    assert_equal 10, summary["revert_taps"]
    assert_equal 0, summary["revert_missing_taps"]
    assert_equal 0, summary["error_missing_taps"]
    # On glass: the refresh after each pass (every 16 ms from the work end).
    assert_equal 16.0, summary["error_visible_p95_ms"]
    assert_equal 32.0, summary["revert_visible_p95_ms"]
    assert_equal 320.0, summary["revert_settled_p95_ms"]
    assert_equal 290.0, summary["revert_motion_min_ms"]
  end

  def test_a_switch_whose_knob_never_moves_is_missing_even_with_the_error_mark
    summary = analyze(build_revert_rows(10, never_moves: [3], no_error: [5]))
    assert_equal 1, summary["revert_missing_taps"]
    assert_equal 1, summary["error_missing_taps"]
  end

  def test_a_revert_that_jumps_or_never_shows_is_caught
    jumped = analyze(build_revert_rows(10, first_ms: 20, settle_ms: 20))
    assert_equal 0.0, jumped["revert_motion_min_ms"]
    missing = analyze(build_revert_rows(10, never_moves: [4]))
    assert_equal 1, missing["revert_missing_taps"]
  end

  def test_a_revert_mark_after_the_next_click_belongs_to_that_tap
    rows = build_revert_rows(2, settle_ms: 310)
    # A stray change 1.5 s after the first tap's work end: after the second
    # click, so it is not the first tap's motion.
    first_work_end = rows.select { |kind, _, _| kind == ANALYSIS::WORK_END }.map { |_, time, _| time }.min
    rows << [ANALYSIS::REVERT_CHANGE, first_work_end + 1_500 * MS, 5]
    assert_equal 320.0, analyze(rows)["revert_settled_after_work_ms"]["max"]
  end

  def test_a_late_knob_read_is_recorded_on_its_own_tap_and_counted
    rows = build_revert_rows(3, never_moves: [1])
    # Tap 2's read ran 2.3 ms after its work end (the helper's timer was
    # late): the mark lands after the work end, before the next click.
    work_end = rows.select { |kind, _, _| kind == ANALYSIS::WORK_END }.map { |_, time, _| time }.sort[1]
    rows << [ANALYSIS::REVERT_LATE_READ, work_end + 2_300_000, 2_300]
    summary = Dir.mktmpdir do |dir|
      File.write(File.join(dir, "rows.txt"), rows.map { |row| row.join(" ") }.join("\n") + "\n")
      analysis = ANALYSIS.new(dir, "test")
      assert_equal [nil, 2.3, nil], analysis.list_of_taps.map { |tap| tap["revert_late_read_ms"] }
      analysis.summary
    end
    assert_equal 1, summary["revert_late_read_taps"]
    assert_equal 1, summary["revert_missing_taps"]
    assert_equal 0, analyze(build_revert_rows(3))["revert_late_read_taps"]
  end

  def test_start_up_passes_before_the_first_click_are_not_stalls
    start_up = [[ANALYSIS::ITER_START, 100 * MS, 0], [ANALYSIS::ITER_END, 140 * MS, 0]]
    during = [[ANALYSIS::ITER_START, 1_050 * MS, 0], [ANALYSIS::ITER_END, 1_080 * MS, 0]]
    assert_equal 0, analyze(build_rows(4, extra_rows: start_up))["stall_count"]
    assert_equal 1, analyze(build_rows(4, extra_rows: during))["stall_count"]
  end

  # A pass over 16 ms in which the display link's own thread also stopped,
  # with no app work in it, is a process pause, not a main-thread stall.
  def test_a_pass_the_display_link_also_missed_is_a_process_pause
    pause = [[ANALYSIS::ITER_START, 1_150 * MS, 0], [ANALYSIS::ITER_END, 1_230 * MS, 0]]
    rows = build_rows(1, extra_rows: pause).reject { |kind, time, _| kind == ANALYSIS::VSYNC && time > 1_150 * MS && time < 1_230 * MS }
    rows += [[ANALYSIS::VSYNC, 1_232 * MS, 0]]
    summary = analyze(rows)
    assert_equal 0, summary["stall_count"]
    assert_equal 1, summary["process_pause_count"]
    assert_equal [80.0], summary["process_pause_ms"]
  end

  def test_a_long_pass_with_the_display_link_ticking_stays_a_stall
    pass = [[ANALYSIS::ITER_START, 1_150 * MS, 0], [ANALYSIS::ITER_END, 1_230 * MS, 0]]
    ticks = (0..6).map { |tick| [ANALYSIS::VSYNC, 1_150 * MS + tick * 16 * MS, 0] }
    summary = analyze(build_rows(1, extra_rows: pass + ticks))
    assert_equal 1, summary["stall_count"]
    assert_equal 0, summary["process_pause_count"]
  end

  def test_a_pass_with_app_work_stays_a_stall_even_when_the_display_link_missed_it
    pass = [[ANALYSIS::ITER_START, 1_150 * MS, 0], [ANALYSIS::ITER_END, 1_230 * MS, 0],
            [ANALYSIS::GC_START, 1_160 * MS, 0], [ANALYSIS::GC_END, 1_170 * MS, 0]]
    rows = build_rows(1, extra_rows: pass).reject { |kind, time, _| kind == ANALYSIS::VSYNC && time > 1_150 * MS && time < 1_230 * MS }
    summary = analyze(rows + [[ANALYSIS::VSYNC, 1_232 * MS, 0]])
    assert_equal 1, summary["stall_count"]
    assert_equal 0, summary["process_pause_count"]
  end

  # A pass from 1150 to 1230 ms with the ticks inside it removed except
  # *kept*, plus a tick at 1232 ms (the next refresh).
  def paused_rows(kept: [], extra: [])
    pass = [[ANALYSIS::ITER_START, 1_150 * MS, 0], [ANALYSIS::ITER_END, 1_230 * MS, 0]]
    rows = build_rows(1, extra_rows: pass + extra).reject { |kind, time, _| kind == ANALYSIS::VSYNC && time > 1_150 * MS && time < 1_230 * MS }
    rows + kept.map { |ms| [ANALYSIS::VSYNC, ms * MS, 0] } + [[ANALYSIS::VSYNC, 1_232 * MS, 0]]
  end

  def test_ticks_missing_only_outside_the_pass_do_not_make_it_a_pause
    # A 25 ms pass ticking for its first 20 ms; the ticks then stop for 40 ms
    # after it. Only 5 ms of the pass had no tick.
    pass = [[ANALYSIS::ITER_START, 1_150 * MS, 0], [ANALYSIS::ITER_END, 1_175 * MS, 0]]
    rows = build_rows(1, extra_rows: pass).reject { |kind, time, _| kind == ANALYSIS::VSYNC && time > 1_170 * MS && time < 1_210 * MS }
    rows += [[ANALYSIS::VSYNC, 1_154 * MS, 0], [ANALYSIS::VSYNC, 1_170 * MS, 0], [ANALYSIS::VSYNC, 1_210 * MS, 0]]
    summary = analyze(rows)
    assert_equal [1, 0], [summary["stall_count"], summary["process_pause_count"]]
  end

  def test_a_long_pass_whose_ticking_part_is_over_a_frame_stays_a_stall
    # 80 ms pass: ticks stop for 56 ms of it, so 24 ms ran with the link
    # ticking, main-thread time a person would feel.
    summary = analyze(paused_rows(kept: [1_152, 1_168, 1_174]))
    assert_equal [1, 0], [summary["stall_count"], summary["process_pause_count"]]
  end

  # Three taps; the second (posted at 1300 ms) lands in an 80 ms process
  # pause: its pass runs 1301 to 1381 ms with no display-link tick, the
  # mouse-down is dispatched at 1382 and the pressed look shows at 1385
  # (85 ms after the post).
  def rows_with_a_tap_in_a_pause
    rows = build_rows(3).reject { |_kind, time, _| time >= 1_300 * MS && time < 1_600 * MS }
    base = 1_300 * MS
    rows += (0..18).map { |tick| [ANALYSIS::VSYNC, base + tick * 16 * MS, 0] }.reject { |_kind, time, _| time > base + 1 * MS && time < base + 81 * MS }
    rows + [[ANALYSIS::VSYNC, base + 82 * MS, 0],
            [ANALYSIS::MOUSE_DOWN_POSTED, base, 0], [ANALYSIS::ITER_START, base + 1 * MS, 0], [ANALYSIS::ITER_END, base + 81 * MS, 0],
            [ANALYSIS::MOUSE_DOWN_DISPATCHED, base + 82 * MS, 0], [ANALYSIS::ITER_START, base + 82 * MS, 0], [ANALYSIS::ITER_END, base + 83 * MS, 0],
            [ANALYSIS::PRESS_PIXELS, base + 85 * MS, 0],
            [ANALYSIS::MOUSE_UP_POSTED, base + 100 * MS, 0], [ANALYSIS::MOUSE_UP_DISPATCHED, base + 102 * MS, 0],
            [ANALYSIS::ACTION_START, base + 103 * MS, 1], [ANALYSIS::ACTION_END, base + 104 * MS, 2]]
  end

  def test_a_tap_whose_press_falls_in_a_process_pause_leaves_the_press_gates
    summary = analyze(rows_with_a_tap_in_a_pause)
    assert_equal 3, summary["taps"]
    assert_equal 1, summary["process_pause_count"]
    assert_equal 1, summary["taps_in_process_pause"]
    assert_equal 100.0, summary["pressed_within_16ms_percent"]
    assert_equal 5.0, summary["pressed_p95_ms"]
    assert_equal 3.0, summary["pressed_from_dispatch_p95_ms"]
    assert_equal 2.0, summary["input_queue_p50_ms"]
    assert_equal 2.0, summary["input_queue_mean_ms"]
    assert_equal [5.0, 5.0], summary["gate_samples"]["pressed_p95_ms"]
    assert_equal 0, summary["pressed_missing_taps"]
  end

  # The tap in the pause, with its pressed-look mark moved to *pixels_ms*
  # after the click post, or dropped (nil).
  def rows_with_the_paused_press_at(pixels_ms)
    rows = rows_with_a_tap_in_a_pause.reject { |kind, time, _| kind == ANALYSIS::PRESS_PIXELS && time == 1_385 * MS }
    pixels_ms ? rows + [[ANALYSIS::PRESS_PIXELS, (1_300 + pixels_ms) * MS, 0]] : rows
  end

  def test_a_press_slower_than_the_pause_explains_stays_in_the_press_gates
    # Pressed at 120 ms (past mouse-up, as a switch's can be): 40 ms of it lie
    # outside the 80 ms pause, so the app was slow too.
    summary = analyze(rows_with_the_paused_press_at(120))
    assert_equal 0, summary["taps_in_process_pause"]
    assert_equal 66.7, summary["pressed_within_16ms_percent"]
    assert_equal 120.0, summary["pressed_p95_ms"]
  end

  def test_a_press_that_misses_one_frame_only_by_the_pause_leaves_the_press_gates
    # 96 ms, of which 80 in the pause: 16 ms of it is the app's.
    summary = analyze(rows_with_the_paused_press_at(96))
    assert_equal 1, summary["taps_in_process_pause"]
    assert_equal 100.0, summary["pressed_within_16ms_percent"]
  end

  def test_a_tap_in_a_pause_with_no_pressed_look_still_counts_as_missing
    summary = analyze(rows_with_the_paused_press_at(nil))
    assert_equal 1, summary["pressed_missing_taps"]
    assert_equal 1, summary["taps_in_process_pause"]
    assert_equal 2.0, summary["input_queue_p50_ms"]
  end

  def test_a_pause_that_ends_at_the_click_post_leaves_the_tap_in
    pause = [[ANALYSIS::ITER_START, 1_220 * MS, 0], [ANALYSIS::ITER_END, 1_300 * MS, 0]]
    rows = build_rows(2, extra_rows: pause).reject { |kind, time, _| kind == ANALYSIS::VSYNC && time > 1_220 * MS && time < 1_300 * MS }
    summary = analyze(rows)
    assert_equal 1, summary["process_pause_count"]
    assert_equal 0, summary["taps_in_process_pause"]
  end

  def test_a_mouse_up_behind_a_paused_press_leaves_both_gates_and_counts_once
    # A 98 ms pause (1301 to 1399 ms), the mouse-down dispatched at 1399.5 ms
    # and the pressed look at 1410 ms, after
    # the mouse-up's post at 1400: 12 ms of the press is the app's, and the
    # mouse-up waited behind that press.
    rows = rows_with_a_tap_in_a_pause.reject do |kind, time, _|
      (kind == ANALYSIS::ITER_END && [1_381 * MS, 1_383 * MS].include?(time)) || (kind == ANALYSIS::PRESS_PIXELS && time == 1_385 * MS) ||
        ([ANALYSIS::MOUSE_DOWN_DISPATCHED, ANALYSIS::ITER_START].include?(kind) && time == 1_382 * MS) ||
        (kind == ANALYSIS::VSYNC && time > 1_301 * MS && time < 1_399 * MS)
    end
    rows += [[ANALYSIS::ITER_END, 1_399 * MS, 0], [ANALYSIS::MOUSE_DOWN_DISPATCHED, 1_399_500_000, 0],
             [ANALYSIS::ITER_START, 1_399_500_000, 0], [ANALYSIS::ITER_END, 1_400_500_000, 0], [ANALYSIS::PRESS_PIXELS, 1_410 * MS, 0]]
    summary = analyze(rows)
    assert_equal 1, summary["taps_in_process_pause"]
    assert_equal 2, summary["press_taps"]
    assert_equal 2, summary["gate_samples"]["action_start_p95_ms"].size
    # The same tap with its action 60 ms after the pressed look: the wait is
    # the app's, so the tap is back in the action-start gates.
    late = rows.reject { |kind, time, _| [ANALYSIS::ACTION_START, ANALYSIS::ACTION_END].include?(kind) && time >= 1_403 * MS && time < 1_405 * MS }
    summary = analyze(late + [[ANALYSIS::ACTION_START, 1_470 * MS, 1], [ANALYSIS::ACTION_END, 1_471 * MS, 2]])
    assert_equal 1, summary["taps_in_process_pause"]
    assert_equal 3, summary["gate_samples"]["action_start_p95_ms"].size
  end

  def test_a_pause_that_starts_at_the_pressed_look_leaves_the_tap_in
    pause = [[ANALYSIS::ITER_START, 1_005 * MS, 0], [ANALYSIS::ITER_END, 1_085 * MS, 0]]
    rows = build_rows(2, extra_rows: pause).reject { |kind, time, _| kind == ANALYSIS::VSYNC && time > 1_005 * MS && time < 1_085 * MS }
    summary = analyze(rows)
    assert_equal 1, summary["process_pause_count"]
    assert_equal 0, summary["taps_in_process_pause"]
  end

  def test_a_mouse_up_in_a_pause_leaves_the_action_start_gates
    # The second tap's mouse-up (posted at 1400 ms) waits out an 80 ms pause
    # (1401 to 1481 ms); it is dispatched at 1482 and the action starts at 1483.
    rows = build_rows(3).reject { |kind, time, _| time >= 1_400 * MS && time < 1_600 * MS && [ANALYSIS::MOUSE_UP_DISPATCHED, ANALYSIS::ACTION_START, ANALYSIS::ACTION_END, ANALYSIS::VSYNC].include?(kind) }
    rows += (6..18).map { |tick| [ANALYSIS::VSYNC, 1_300 * MS + tick * 16 * MS, 0] }.reject { |_kind, time, _| time > 1_401 * MS && time < 1_481 * MS }
    rows += [[ANALYSIS::VSYNC, 1_482 * MS, 0], [ANALYSIS::ITER_START, 1_401 * MS, 0], [ANALYSIS::ITER_END, 1_481 * MS, 0],
             [ANALYSIS::MOUSE_UP_DISPATCHED, 1_482 * MS, 0], [ANALYSIS::ACTION_START, 1_483 * MS, 1], [ANALYSIS::ACTION_END, 1_484 * MS, 2]]
    summary = analyze(rows)
    assert_equal 1, summary["process_pause_count"]
    assert_equal 1, summary["taps_in_process_pause"]
    assert_equal 3, summary["press_taps"]
    assert_equal [3.0, 3.0], summary["gate_samples"]["action_start_p95_ms"]
    # The same mouse-up with its action at 1520 ms: 40 ms beyond the pause is
    # the app's, so the tap stays in the action-start gates.
    slow = rows.reject { |kind, time, _| [ANALYSIS::ACTION_START, ANALYSIS::ACTION_END].include?(kind) && time >= 1_483 * MS && time < 1_485 * MS }
    summary = analyze(slow + [[ANALYSIS::ACTION_START, 1_520 * MS, 1], [ANALYSIS::ACTION_END, 1_521 * MS, 2]])
    assert_equal 0, summary["taps_in_process_pause"]
    assert_equal 3, summary["gate_samples"]["action_start_p95_ms"].size
  end

  def test_a_process_pause_outside_every_press_window_leaves_the_taps_in
    # The same 80 ms pause, between the first tap's mouse-up and the second
    # click: no press waited on it.
    pause = [[ANALYSIS::ITER_START, 1_150 * MS, 0], [ANALYSIS::ITER_END, 1_230 * MS, 0]]
    rows = build_rows(2, extra_rows: pause).reject { |kind, time, _| kind == ANALYSIS::VSYNC && time > 1_150 * MS && time < 1_230 * MS }
    summary = analyze(rows + [[ANALYSIS::VSYNC, 1_232 * MS, 0]])
    assert_equal 1, summary["process_pause_count"]
    assert_equal 0, summary["taps_in_process_pause"]
    assert_equal 2, summary["gate_samples"]["pressed_p95_ms"].size
  end

  def test_a_slow_press_with_no_pause_still_fails_the_press_gate
    # The same late press with the display link ticking through the 80 ms
    # pass: a main-thread stall, so the tap stays in the press gates.
    rows = rows_with_a_tap_in_a_pause + (1..4).map { |tick| [ANALYSIS::VSYNC, 1_300 * MS + tick * 16 * MS, 0] }
    summary = analyze(rows)
    assert_equal 0, summary["taps_in_process_pause"]
    assert_equal 1, summary["stall_count"]
    assert_equal 66.7, summary["pressed_within_16ms_percent"]
  end

  def test_a_pause_needs_more_than_two_frames_without_a_tick
    # Ticks stop for 32 ms (two frames) inside a 32 ms pass: a stall.
    pass = [[ANALYSIS::ITER_START, 1_120 * MS, 0], [ANALYSIS::ITER_END, 1_152 * MS, 0]]
    rows = build_rows(1, extra_rows: pass).reject { |kind, time, _| kind == ANALYSIS::VSYNC && time > 1_120 * MS && time < 1_152 * MS }
    summary = analyze(rows)
    assert_equal [1, 0], [summary["stall_count"], summary["process_pause_count"]]
  end

  def test_render_or_action_work_in_the_pass_keeps_it_a_stall
    [[ANALYSIS::RENDER_START, ANALYSIS::RENDER_END], [ANALYSIS::ACTION_START, ANALYSIS::ACTION_END]].each do |begin_kind, end_kind|
      summary = analyze(paused_rows(extra: [[begin_kind, 1_160 * MS, 0], [end_kind, 1_162 * MS, 0]]))
      assert_equal [1, 0], [summary["stall_count"], summary["process_pause_count"]], "work #{begin_kind}"
    end
    # Under 1 ms of app work does not.
    summary = analyze(paused_rows(extra: [[ANALYSIS::RENDER_START, 1_160 * MS, 0], [ANALYSIS::RENDER_END, 1_160 * MS + 500_000, 0]]))
    assert_equal [0, 1], [summary["stall_count"], summary["process_pause_count"]]
  end

  def test_a_row_with_no_ticks_counts_every_long_pass_as_a_stall
    pass = [[ANALYSIS::ITER_START, 1_150 * MS, 0], [ANALYSIS::ITER_END, 1_230 * MS, 0]]
    rows = build_rows(1, extra_rows: pass).reject { |kind, _, _| kind == ANALYSIS::VSYNC }
    summary = analyze(rows)
    assert_equal [1, 0], [summary["stall_count"], summary["process_pause_count"]]
  end

  def test_stalls_json_lists_stalls_and_pauses_with_their_tick_gap
    Dir.mktmpdir do |dir|
      rows = paused_rows + [[ANALYSIS::ITER_START, 1_050 * MS, 0], [ANALYSIS::ITER_END, 1_080 * MS, 0]]
      File.write(File.join(dir, "rows.txt"), rows.map { |row| row.join(" ") }.join("\n") + "\n")
      ANALYSIS.new(dir, "test").write_files
      passes = JSON.parse(File.read(File.join(dir, "stalls.json")))
      assert_equal [[30.0, false], [80.0, true]], passes.map { |pass| [pass["ms"], pass["process_pause"]] }.sort
      assert_equal 80.0, passes.find { |pass| pass["process_pause"] }["tick_gap_ms"]
    end
  end

  def test_a_frame_is_dropped_when_one_pass_covers_a_whole_refresh
    # Ticks every 16 ms from the click post; a pass from 20 to 60 ms covers
    # the refresh intervals 32-48 (ticks 32, 48 inside: one whole interval).
    pass = [[ANALYSIS::ITER_START, 1_020 * MS, 0], [ANALYSIS::ITER_END, 1_060 * MS, 0]]
    assert_equal 1, analyze(build_rows(1, extra_rows: pass))["dropped_frames"]
  end

  def test_a_frame_is_dropped_only_by_work_longer_than_the_measured_refresh
    # Ticks every 16 ms: the measured interval is 16 ms. A 15.5 ms pass makes
    # its refresh even across a tick; 16.5 ms of work in two passes 0.5 ms
    # apart is one stretch longer than the interval.
    within = [[ANALYSIS::ITER_START, 1_030 * MS, 0], [ANALYSIS::ITER_END, 1_030 * MS + 15_500_000, 0]]
    merged = [[ANALYSIS::ITER_START, 1_030 * MS, 0], [ANALYSIS::ITER_END, 1_038 * MS, 0],
              [ANALYSIS::ITER_START, 1_038 * MS + 500_000, 0], [ANALYSIS::ITER_END, 1_046 * MS + 500_000, 0]]
    summary = analyze(build_rows(1, extra_rows: within))
    assert_equal 16.0, summary["refresh_interval_ms"]
    assert_equal 0, summary["dropped_frames"]
    assert_equal 1, analyze(build_rows(1, extra_rows: merged))["dropped_frames"]
  end

  def test_with_fewer_than_two_ticks_no_interval_or_dropped_frames_are_reported
    no_ticks = build_rows(1).reject { |kind, _time, _value| kind == ANALYSIS::VSYNC }
    one_tick = no_ticks + [[ANALYSIS::VSYNC, 1_016 * MS, 0]]
    [no_ticks, one_tick].each do |rows|
      summary = analyze(rows)
      assert_nil summary["refresh_interval_ms"]
      assert_nil summary["dropped_frames"]
    end
  end

  def test_a_half_written_row_is_ignored
    summary = analyze(build_rows(4, extra_rows: [[ANALYSIS::GC_START, 0, 0], [ANALYSIS::GC_END, 1_500 * MS, 0]]))
    assert_equal 0, summary["gc_collections"]
  end
end

class FrameHeldClickTest < Minitest::Test
  ANALYSIS = TapLatencyAnalysis
  MS = 1_000_000

  # Three taps, 300 ms apart; display-link ticks every 16 ms from each tap's
  # base. Taps 1 and 3 are quick (posted at base + 50, in AppKit's queue
  # 0.1 ms later, dispatched in the same pass, pressed 2 ms after dispatch).
  # Tap 2 is the measured frame hold, as the lane saw it on effect_17 and
  # effect_55 (ms from its base):
  #   16.05 to 16.2 the frame's update pass (one tick at 16);
  #   17 post, 17.03 to 17.15 the block's pass, 17.1 in AppKit's queue;
  #   32 the next tick; 32.5 the dispatching pass, 32.6 dispatch;
  #   34.6 pressed look (17.6 ms after the post, 2 ms after dispatch).
  # Keyword arguments move one piece to make each case the rule leaves out.
  def held_rows(post_ms: 17.0, queued_ms: nil, block_pass_end_ms: nil, update_pass: [16.05, 16.2], dispatch_pass_ms: 32.5,
                dispatch_ms: 32.6, pixels_after_dispatch_ms: 2.0, queued_marks: true, drop_ticks: [], extra_rows: [],
                up_held: false, action_after_up_dispatch_ms: 0.4)
    queued_ms ||= post_ms + 0.1
    block_pass_end_ms ||= post_ms + 0.15
    rows = []
    3.times do |index|
      base = 1_000 * MS + index * 300 * MS
      (0..18).each { |tick| rows << [ANALYSIS::VSYNC, base + tick * 16 * MS, 0] unless index == 1 && drop_ticks.include?(tick) }
      at = ->(ms) { base + (ms * MS).round }
      if index == 1
        extra_rows.each { |kind, ms| rows << [kind, at.(ms), 0] }
        rows << [ANALYSIS::ITER_START, at.(update_pass[0]), 0] << [ANALYSIS::ITER_END, at.(update_pass[1]), 0] if update_pass
        rows << [ANALYSIS::MOUSE_DOWN_POSTED, at.(post_ms), 0]
        rows << [ANALYSIS::ITER_START, at.(post_ms + 0.03), 0] << [ANALYSIS::ITER_END, at.(block_pass_end_ms), 0]
        rows << [ANALYSIS::MOUSE_DOWN_QUEUED, at.(queued_ms), 0] if queued_marks
        rows << [ANALYSIS::ITER_START, at.(dispatch_pass_ms), 0] << [ANALYSIS::MOUSE_DOWN_DISPATCHED, at.(dispatch_ms), 0]
        rows << [ANALYSIS::ITER_END, at.(dispatch_ms + 1.0), 0]
        rows << [ANALYSIS::PRESS_PIXELS, at.(dispatch_ms + pixels_after_dispatch_ms), 0]
      else
        rows << [ANALYSIS::MOUSE_DOWN_POSTED, at.(50), 0]
        rows << [ANALYSIS::ITER_START, at.(50.03), 0] << [ANALYSIS::MOUSE_DOWN_QUEUED, at.(50.1), 0] if queued_marks
        rows << [ANALYSIS::ITER_START, at.(50.03), 0] unless queued_marks
        rows << [ANALYSIS::MOUSE_DOWN_DISPATCHED, at.(50.2), 0] << [ANALYSIS::ITER_END, at.(51.2), 0]
        rows << [ANALYSIS::PRESS_PIXELS, at.(52.2), 0]
      end
      if index == 1 && up_held
        # The mouse-up held the same way: the frame's update at 112.05, posted at
        # 113 and queued at 113.1, dispatched at 128.6 after the tick at 128;
        # the action starts `action_after_up_dispatch_ms` after dispatch.
        rows << [ANALYSIS::ITER_START, at.(112.05), 0] << [ANALYSIS::ITER_END, at.(112.2), 0]
        rows << [ANALYSIS::MOUSE_UP_POSTED, at.(113), 0] << [ANALYSIS::ITER_START, at.(113.03), 0] << [ANALYSIS::ITER_END, at.(113.15), 0]
        rows << [ANALYSIS::MOUSE_UP_QUEUED, at.(113.1), 0] if queued_marks
        rows << [ANALYSIS::ITER_START, at.(128.5), 0] << [ANALYSIS::MOUSE_UP_DISPATCHED, at.(128.6), 0]
        start = 128.6 + action_after_up_dispatch_ms
        rows << [ANALYSIS::ACTION_START, at.(start), index] << [ANALYSIS::ACTION_END, at.(start + 1), index + 1] << [ANALYSIS::ITER_END, at.(start + 1.5), 0]
      else
        rows << [ANALYSIS::MOUSE_UP_POSTED, at.(120), 0] << [ANALYSIS::MOUSE_UP_DISPATCHED, at.(120.2), 0]
        rows << [ANALYSIS::MOUSE_UP_QUEUED, at.(120.1), 0] if queued_marks
        rows << [ANALYSIS::ITER_START, at.(120.1), 0] << [ANALYSIS::ITER_END, at.(122.5), 0]
        rows << [ANALYSIS::ACTION_START, at.(121), index] << [ANALYSIS::ACTION_END, at.(122), index + 1]
      end
    end
    rows
  end

  def analyze(rows)
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "rows.txt"), rows.shuffle(random: Random.new(3)).map { |row| row.join(" ") }.join("\n") + "\n")
      ANALYSIS.new(dir, "test").summary
    end
  end

  # The click is measured less its 15.5 ms hold: 0.1 ms to the queue plus
  # 2 ms from dispatch to the pressed look.
  def test_a_click_the_update_cycle_held_for_the_next_frame_is_measured_from_dispatch
    summary = analyze(held_rows)
    assert_equal 1, summary["frame_held_taps"]
    assert_equal [{ "tap" => 2, "hold_ms" => 15.5, "input_queue_ms" => 15.6, "pressed_from_dispatch_ms" => 2.0 }], summary["frame_held_clicks"]
    assert_equal({ "n" => 1, "p50" => 15.5, "p95" => 15.5, "max" => 15.5 }, summary["frame_hold_ms"])
    assert_equal 100.0, summary["pressed_within_16ms_percent"]
    assert_equal [2.1, 2.2, 2.2], summary["gate_samples"]["pressed_p95_ms"].sort
    assert_equal [0.1, 0.2, 0.2], summary["gate_samples"]["input_queue_p50_ms"].sort
    assert_equal 2.0, summary["pressed_from_dispatch_p95_ms"]
    assert_equal 3, summary["pressed_on_glass_within_16ms_taps"]
  end

  # Seth's pick C: the hold does not fail the click, the app's own delay on
  # top of it does (pressed 17 ms after dispatch).
  def test_a_slow_press_after_a_frame_hold_still_fails_the_press_gates
    summary = analyze(held_rows(pixels_after_dispatch_ms: 17.0))
    assert_equal 1, summary["frame_held_taps"]
    assert_equal 66.7, summary["pressed_within_16ms_percent"]
    assert_equal 17.1, summary["pressed_p95_ms"]
  end

  # Each case below fails one condition of the rule, so the click keeps its
  # whole wait: pressed 17.6 ms after the post, over the 16 ms gate.
  def assert_not_frame_held(rows, pressed_ms = 17.6)
    summary = analyze(rows)
    assert_equal 0, summary["frame_held_taps"]
    assert_equal [], summary["frame_held_clicks"]
    assert_equal 66.7, summary["pressed_within_16ms_percent"]
    assert_equal pressed_ms, summary["pressed_p95_ms"]
  end

  def test_a_late_wake_is_not_frame_held
    # The block reached AppKit's queue 2 ms after the post (main thread slow
    # to wake), past the 1 ms limit.
    assert_not_frame_held(held_rows(queued_ms: 19.0, block_pass_end_ms: 19.05))
  end

  def test_a_busy_main_thread_is_not_frame_held
    # The block's pass ran on to 25 ms: 7.9 ms of main-thread work while the
    # click waited.
    assert_not_frame_held(held_rows(block_pass_end_ms: 25.0))
  end

  def test_a_pass_running_over_the_vsync_is_not_frame_held
    # The dispatching pass started 0.5 ms before the tick at 32 (under the
    # 1 ms busy limit): the main thread was in a pass across the tick, so
    # the click came at that pass, not at the frame.
    assert_not_frame_held(held_rows(dispatch_pass_ms: 31.5))
  end

  def test_a_hold_that_ends_off_a_vsync_is_not_frame_held
    # Dispatched 3 ms after the tick at 32, past the 1.5 ms limit.
    assert_not_frame_held(held_rows(dispatch_pass_ms: 34.9, dispatch_ms: 35.0), 20.0)
  end

  def test_a_click_with_no_update_earlier_in_its_frame_is_not_frame_held
    assert_not_frame_held(held_rows(update_pass: nil))
  end

  def test_an_update_late_in_the_frame_does_not_count
    # Posted at 20.5; the only earlier pass started 3.5 ms after the frame's
    # tick, past the 3 ms limit (held clicks measured 0.001 to 2.3 ms).
    assert_not_frame_held(held_rows(post_ms: 20.5, update_pass: [19.5, 19.6], pixels_after_dispatch_ms: 4.0), 16.1)
  end

  def test_app_work_in_the_update_pass_is_not_frame_held
    # The pass before the post rendered (the app's own change): AppKit held
    # the click behind the app's work, so the app keeps the whole wait.
    assert_not_frame_held(held_rows(extra_rows: [[ANALYSIS::RENDER_START, 16.06], [ANALYSIS::RENDER_END, 16.15]]))
  end

  def test_a_long_update_pass_is_not_frame_held
    # The pass before the post ran 3.2 ms (AppKit's own: at most 2 ms), past
    # the 3 ms limit; posted at 20.5 so the click lands after it.
    assert_not_frame_held(held_rows(post_ms: 20.5, update_pass: [16.05, 19.25], pixels_after_dispatch_ms: 4.0), 16.1)
  end

  def test_a_hold_over_a_missed_tick_is_not_frame_held
    # No tick at 32: the next one is two refresh intervals after the frame's,
    # so the wait is not one frame hold.
    assert_not_frame_held(held_rows(drop_ticks: [2], dispatch_pass_ms: 48.5, dispatch_ms: 48.6), 33.6)
  end

  # A click at each limit is frame-held: queued 1 ms after the post, 1 ms of
  # main-thread passes before the vsync, the update pass 3 ms after the
  # frame's tick, dispatch 1.5 ms after the next tick.
  def test_a_click_at_each_limit_is_frame_held
    cases = { "queued" => held_rows(queued_ms: 18.0, block_pass_end_ms: 18.05),
              "busy" => held_rows(block_pass_end_ms: 18.1),
              "update" => held_rows(post_ms: 19.5, update_pass: [19.0, 19.1]),
              "dispatch" => held_rows(dispatch_pass_ms: 33.4, dispatch_ms: 33.5) }
    cases.each { |name, rows| assert_equal 1, analyze(rows)["frame_held_taps"], name }
  end

  # 0.2 ms past each limit, the click keeps its whole wait.
  def test_a_click_just_past_each_limit_is_not_frame_held
    cases = { "queued" => held_rows(queued_ms: 18.2, block_pass_end_ms: 18.25),
              "busy" => held_rows(block_pass_end_ms: 18.3),
              "update" => held_rows(post_ms: 19.5, update_pass: [19.2, 19.3]),
              "dispatch" => held_rows(dispatch_pass_ms: 33.6, dispatch_ms: 33.7) }
    cases.each { |name, rows| assert_equal 0, analyze(rows)["frame_held_taps"], name }
  end

  def test_app_work_running_into_the_frame_is_not_frame_held
    # A render started in a pass before the frame's tick and ran past it:
    # the frame's update was the app's.
    assert_not_frame_held(held_rows(update_pass: [16.6, 16.7], extra_rows: [[ANALYSIS::ITER_START, 14.0], [ANALYSIS::RENDER_START, 14.1],
                                                                             [ANALYSIS::RENDER_END, 16.4], [ANALYSIS::ITER_END, 16.5]]))
  end

  def test_a_long_pass_running_at_the_frames_tick_is_not_frame_held
    # A 4.5 ms pass (no marked app work) still running at the tick.
    assert_not_frame_held(held_rows(update_pass: [16.6, 16.7], extra_rows: [[ANALYSIS::ITER_START, 12.0], [ANALYSIS::ITER_END, 16.5]]))
  end

  def test_a_short_pass_across_the_frames_tick_keeps_the_click_frame_held
    # AppKit's own 0.07 ms pass across the tick (seen on held clicks).
    rows = held_rows(update_pass: [16.6, 16.7], extra_rows: [[ANALYSIS::ITER_START, 15.98], [ANALYSIS::ITER_END, 16.05]])
    assert_equal 1, analyze(rows)["frame_held_taps"]
  end

  def test_a_collection_while_the_click_waits_is_not_frame_held
    # A 0.5 ms collection after the post, inside the 1 ms busy limit.
    assert_not_frame_held(held_rows(extra_rows: [[ANALYSIS::ITER_START, 24.9], [ANALYSIS::GC_START, 25.0], [ANALYSIS::GC_END, 25.5], [ANALYSIS::ITER_END, 25.6]]))
  end

  def test_a_run_missing_one_queueing_mark_classifies_no_click
    rows = held_rows
    first_queued = rows.select { |kind, _, _| kind == ANALYSIS::MOUSE_DOWN_QUEUED }.min_by { |_, time, _| time }
    assert_not_frame_held(rows - [first_queued])
  end

  # A mouse-up the update cycle held: the action gates take it less its hold.
  def test_a_frame_held_mouse_up_is_measured_from_dispatch
    summary = analyze(held_rows(up_held: true))
    assert_equal 1, summary["frame_held_mouse_ups"]
    assert_equal({ "n" => 1, "p50" => 15.5, "p95" => 15.5, "max" => 15.5 }, summary["mouseup_frame_hold_ms"])
    assert_equal [0.5, 1.0, 1.0], summary["gate_samples"]["action_start_p95_ms"].sort
  end

  # App delay after a held mouse-up still fails: the action starts 16 ms
  # after dispatch, 16.1 ms against the 16 ms gate.
  def test_a_slow_action_after_a_held_mouse_up_still_fails
    summary = analyze(held_rows(up_held: true, action_after_up_dispatch_ms: 16.0))
    assert_equal 1, summary["frame_held_mouse_ups"]
    assert_equal 16.1, summary["action_start_p95_ms"]
  end

  def test_a_held_mouse_up_without_its_queueing_mark_keeps_its_whole_wait
    rows = held_rows(up_held: true).reject { |kind, _, _| kind == ANALYSIS::MOUSE_UP_QUEUED }
    summary = analyze(rows)
    assert_equal 0, summary["frame_held_mouse_ups"]
    assert_equal 16.0, summary["action_start_p95_ms"]
  end

  def test_a_probe_without_the_queueing_mark_classifies_no_click
    assert_not_frame_held(held_rows(queued_marks: false))
  end
end

class FrameHeldTableTest < Minitest::Test
  def table(summaries)
    lane = RunTapLatencyLane.allocate
    rows = summaries.keys.to_h { |name| [name, {}] }
    lane.send(:frame_held_table, rows, summaries)
  end

  def test_the_lane_lists_each_rows_frame_held_clicks_apart_from_the_gates
    summaries = {
      "press" => { "taps" => 100, "press_taps" => 100, "frame_held_taps" => 0, "frame_held_clicks" => [], "frame_hold_ms" => {} },
      "effect_17_connected_buttons" => { "taps" => 100, "press_taps" => 99, "frame_held_taps" => 2, "frame_hold_ms" => { "n" => 2, "p50" => 9.1, "p95" => 15.5, "max" => 15.5 },
                                         "frame_held_clicks" => [{ "tap" => 12, "hold_ms" => 15.5, "input_queue_ms" => 15.6, "pressed_from_dispatch_ms" => 2.0 },
                                                                 { "tap" => 40, "hold_ms" => 9.1, "input_queue_ms" => 9.2, "pressed_from_dispatch_ms" => 1.4 }],
                                         "frame_held_mouse_ups" => 1, "mouseup_frame_hold_ms" => { "n" => 1, "p50" => 12.0, "p95" => 12.0, "max" => 12.0 } },
    }
    text = table(summaries)
    assert_includes text, "reported, not gated): 2 mouse-downs and 1 mouse-up in 1 row"
    assert_includes text, "| effect_17_connected_buttons | 2 of 99 | 9.1 / 15.5 / 15.5 | 12 (15.5, 2.0), 40 (9.1, 1.4) | 1 | 12.0 / 12.0 / 12.0 |"
    refute_includes text, "| press |"
  end

  def test_a_lane_with_no_frame_held_click_says_so
    assert_equal "frame-held clicks (macOS's update cycle held the click in AppKit's queue for the next frame; reported, not gated): 0 mouse-downs and 0 mouse-ups in 0 rows",
                 table("press" => { "frame_held_taps" => 0 })
  end
end

class TapLatencyGateTest < Minitest::Test
  def lane(baseline_rows)
    lane = RunTapLatencyLane.allocate
    lane.instance_variable_set(:@thresholds, YAML.safe_load(File.read(File.join(RunTapLatencyLane::LANE_DIR, "thresholds.yml"))))
    lane.instance_variable_set(:@baseline, { "rows" => baseline_rows })
    lane
  end

  def summary(overrides = {})
    { "taps" => 10, "pressed_within_16ms_percent" => 100.0, "pressed_p95_ms" => 5.0, "action_start_p95_ms" => 3.0,
      "pressed_missing_taps" => 0, "pressed_from_dispatch_p95_ms" => 4.0, "action_start_from_dispatch_p95_ms" => 1.0,
      "input_queue_p50_ms" => 8.0, "input_queue_mean_ms" => 8.0, "stall_count" => 0, "stall_p95_ms" => 0.0, "process_pause_count" => 0, "taps_in_process_pause" => 0, "collection_pause_p95_ms" => 0.0 }.merge(overrides)
  end

  def row(known_failures = [])
    { "probe" => { "taps" => 10 }, "known_failures" => known_failures }
  end

  def statuses(lane, summary, known_failures = [])
    lane.send(:evaluate_gates, { "r" => row(known_failures) }, { "r" => summary }).to_h { |result| [result[:gate], result[:status]] }
  end

  BASELINE = { "r" => { "pressed_from_dispatch_p95_ms" => 4.0, "action_start_from_dispatch_p95_ms" => 1.0, "input_queue_p50_ms" => 8.0, "input_queue_mean_ms" => 8.0, "pressed_p95_ms" => 20.0,
                        "pressed_within_16ms_percent" => 60.0, "stall_count" => 3 } }.freeze

  def test_a_clean_row_passes
    assert_equal ["PASS"], statuses(lane(BASELINE), summary).values.uniq
  end

  def test_a_row_may_hold_a_known_stall_count_with_no_slack
    # Baseline 3 stalls; the shared band would allow 5, the row's own allows 3.
    tight = row(["stall_count"]).merge("known_failure_tolerance" => { "stall_count" => { "relative" => 0.0, "absolute" => 0 } })
    status = ->(count, r) { lane(BASELINE).send(:evaluate_gates, { "r" => r }, { "r" => summary("stall_count" => count) }).find { |e| e[:gate] == "stall_count" }[:status] }
    assert_equal "KNOWN FAIL", status.(3, tight)
    assert_equal "FAIL", status.(4, tight)
    assert_equal "KNOWN FAIL", status.(5, row(["stall_count"]))
  end

  def test_a_row_may_hold_a_press_gate_with_no_slack
    # Baseline 60 % within 16 ms and pressed p95 20 ms: shared, these gates
    # only report while known; held with the row's own tolerance, any drop
    # in the share or rise in the p95 fails.
    zero = { "relative" => 0.0, "absolute" => 0.0 }
    known = %w[pressed_within_16ms_percent pressed_p95_ms]
    held = row(known).merge("known_failure_tolerance" => known.to_h { |gate| [gate, zero] })
    status = lambda do |gate, measured, gated_row|
      lane(BASELINE).send(:evaluate_gates, { "r" => gated_row }, { "r" => summary(gate => measured) })
        .find { |result| result[:gate] == gate }[:status]
    end
    assert_equal "KNOWN FAIL", status.("pressed_within_16ms_percent", 60.0, held)
    assert_equal "FAIL", status.("pressed_within_16ms_percent", 59.0, held)
    assert_equal "KNOWN FAIL", status.("pressed_within_16ms_percent", 10.0, row(known))
    assert_equal "KNOWN FAIL", status.("pressed_p95_ms", 20.0, held)
    assert_equal "FAIL", status.("pressed_p95_ms", 20.1, held)
    assert_equal "KNOWN FAIL", status.("pressed_p95_ms", 40.0, row(known))
  end

  def test_a_row_may_hold_a_regression_gate_at_its_own_value
    # The row's base row waits 8 ms (band 2 ms); the row itself is held at
    # 11 ms with no slack.
    baseline = { "base" => BASELINE.fetch("r"), "r" => BASELINE.fetch("r").merge("input_queue_mean_ms" => 11.0) }
    gated = lane(baseline)
    gated.instance_variable_get(:@thresholds).fetch("rows")["r"] = { "baseline_row" => "base" }
    held = row.merge("known_failure_tolerance" => { "input_queue_mean_ms" => { "relative" => 0.0, "absolute" => 0.0 } })
    status = lambda do |measured, gated_row|
      gated.send(:evaluate_gates, { "r" => gated_row }, { "r" => summary("input_queue_mean_ms" => measured) })
        .find { |result| result[:gate] == "input_queue_mean_ms" }[:status]
    end
    assert_equal "PASS", status.(11.0, held)
    assert_equal "FAIL", status.(11.1, held)
    assert_equal "FAIL", status.(11.0, row), "unheld, the row is compared with its base row"
    # A held value under the base row's band leaves the band in force.
    gated.instance_variable_get(:@baseline).fetch("rows")["r"] = BASELINE.fetch("r").merge("input_queue_mean_ms" => 1.0)
    assert_equal "PASS", status.(10.0, held)
    assert_equal "FAIL", status.(10.1, held)
    gated.instance_variable_get(:@baseline).fetch("rows").delete("r")
    assert_equal "FAIL", status.(1.0, held), "a held gate needs the row's own value"
  end

  def test_one_tap_in_a_process_pause_passes_and_two_fail
    status = ->(count) { statuses(lane(BASELINE), summary("taps_in_process_pause" => count))["taps_in_process_pause"] }
    assert_equal "PASS", status.(1)
    assert_equal "FAIL", status.(2)
  end

  def test_one_process_pause_passes_and_two_fail
    status = ->(count) { statuses(lane(BASELINE), summary("process_pause_count" => count))["process_pause_count"] }
    assert_equal "PASS", status.(1)
    assert_equal "FAIL", status.(2)
  end

  def test_a_dropped_tap_fails
    assert_equal "FAIL", statuses(lane(BASELINE), summary("taps" => 9))["taps_analyzed"]
  end

  def test_a_slower_pressed_look_fails_the_regression_gate
    # Baseline 4.0 ms; the band is max(25 %, 3 ms) = 3 ms.
    assert_equal "PASS", statuses(lane(BASELINE), summary("pressed_from_dispatch_p95_ms" => 7.0))["pressed_from_dispatch_p95_ms"]
    assert_equal "FAIL", statuses(lane(BASELINE), summary("pressed_from_dispatch_p95_ms" => 7.5))["pressed_from_dispatch_p95_ms"]
    assert_equal "FAIL", statuses(lane(BASELINE), summary("action_start_from_dispatch_p95_ms" => 4.5))["action_start_from_dispatch_p95_ms"]
  end

  def test_a_longer_wait_for_dispatch_fails
    # Baseline 8.0 ms; the band is max(25 %, 4 ms) = 4 ms.
    assert_equal "PASS", statuses(lane(BASELINE), summary("input_queue_p50_ms" => 12.0))["input_queue_p50_ms"]
    assert_equal "FAIL", statuses(lane(BASELINE), summary("input_queue_p50_ms" => 12.5))["input_queue_p50_ms"]
  end

  def test_a_longer_mean_wait_fails_while_the_p50_holds
    # Baseline 8.0 ms; the band is max(15 %, 2 ms) = 2 ms.
    assert_equal "PASS", statuses(lane(BASELINE), summary("input_queue_mean_ms" => 10.0))["input_queue_mean_ms"]
    held = statuses(lane(BASELINE), summary("input_queue_mean_ms" => 10.5))
    assert_equal "PASS", held["input_queue_p50_ms"]
    assert_equal "FAIL", held["input_queue_mean_ms"]
  end

  def test_a_missing_press_fails
    assert_equal "FAIL", statuses(lane(BASELINE), summary("pressed_missing_taps" => 1))["pressed_missing_taps"]
  end

  def test_a_reported_known_failure_stays_known
    known = %w[pressed_within_16ms_percent pressed_p95_ms]
    result = statuses(lane(BASELINE), summary("pressed_within_16ms_percent" => 10.0, "pressed_p95_ms" => 40.0), known)
    assert_equal "KNOWN FAIL", result["pressed_within_16ms_percent"]
    assert_equal "KNOWN FAIL", result["pressed_p95_ms"]
  end

  def test_a_banded_known_failure_fails_past_its_band
    # stall_count baseline 3; band max(15 %, 2) = 2.
    assert_equal "KNOWN FAIL", statuses(lane(BASELINE), summary("stall_count" => 5), ["stall_count"])["stall_count"]
    assert_equal "FAIL", statuses(lane(BASELINE), summary("stall_count" => 6), ["stall_count"])["stall_count"]
  end

  def test_a_regression_gate_cannot_be_a_known_failure
    assert_equal "FAIL", statuses(lane(BASELINE), summary, ["pressed_from_dispatch_p95_ms"])["pressed_from_dispatch_p95_ms"]
  end

  def test_a_regression_gate_without_a_baseline_fails
    assert_equal "FAIL", statuses(lane({ "r" => {} }), summary)["pressed_from_dispatch_p95_ms"]
  end
end

class TapLatencyActionGateTest < Minitest::Test
  def lane
    lane = RunTapLatencyLane.allocate
    lane.instance_variable_set(:@thresholds, YAML.safe_load(File.read(File.join(RunTapLatencyLane::LANE_DIR, "thresholds.yml"))))
    lane.instance_variable_set(:@baseline, { "rows" => {} })
    lane
  end

  def statuses(name, row, summary)
    lane.send(:evaluate_gates, { name => row }, { name => summary }).to_h { |result| [result[:gate], result[:status]] }
  end

  def action_summary(overrides = {})
    { "taps" => 20, "busy_within_120ms_percent" => 100.0, "busy_missing_taps" => 0, "result_within_50ms_percent" => 100.0 }.merge(overrides)
  end

  def test_action_gates_apply_to_action_rows_only
    gates = lane.send(:gates_for_row, "slow").keys
    assert_includes gates, "busy_within_120ms_percent"
    refute_includes lane.send(:gates_for_row, "press").keys, "busy_within_120ms_percent"
  end

  def test_a_second_tap_that_starts_an_action_fails
    row = { "probe" => { "taps" => 20, "second_tap_ms" => 400 }, "known_failures" => [] }
    gates = lane.send(:gates_for_row, "double_tap")
    summaries = lambda do |clicks|
      action_summary("taps" => clicks.size).merge(gates.keys.to_h { |gate| [gate, 0] })
        .merge(action_summary("taps" => clicks.size, "clicks_that_started_work" => clicks))
    end
    status = ->(clicks) { lane.send(:evaluate_gates, { "double_tap" => row }, { "double_tap" => summaries.(clicks) }).find { |entry| entry[:gate] == "extra_actions_started" }[:status] }
    first_clicks = (1..39).step(2).to_a
    assert_equal "PASS", status.(first_clicks)
    assert_equal "FAIL", status.(first_clicks + [4])
    # A lost first click and a second click that started work still fail.
    assert_equal "FAIL", status.(first_clicks - [3] + [4])
  end

  def test_a_settle_row_fails_when_a_cycle_never_settled
    gates = lane.send(:gates_for_row, "slow").keys
    assert_includes gates, "unsettled_cycles"
    refute_includes lane.send(:gates_for_row, "press").keys, "unsettled_cycles"
    row = { "probe" => { "taps" => 20, "settle" => true }, "known_failures" => [] }
    status = lambda do |unsettled|
      summary = action_summary.merge(gates.to_h { |gate| [gate, 0] }).merge(action_summary, "unsettled_cycles" => unsettled)
      lane.send(:evaluate_gates, { "slow" => row }, { "slow" => summary }).find { |entry| entry[:gate] == "unsettled_cycles" }[:status]
    end
    assert_equal "PASS", status.(0)
    assert_equal "FAIL", status.(1)
  end

  def test_revert_gates_apply_to_the_toggle_row_only
    assert_includes lane.send(:gates_for_row, "toggle_failure").keys, "revert_motion_min_ms"
    refute_includes lane.send(:gates_for_row, "slow_failure").keys, "revert_motion_min_ms"
  end

  def test_a_slow_jumping_or_missing_revert_fails
    row = { "probe" => { "taps" => 10 }, "known_failures" => [] }
    gates = lane.send(:gates_for_row, "toggle_failure")
    passing = gates.keys.to_h { |gate| [gate, 0] }.merge("taps" => 10, "pressed_within_16ms_percent" => 100.0,
                                                         "error_visible_p95_ms" => 16.0, "error_missing_taps" => 0,
                                                         "revert_visible_p95_ms" => 48.0, "revert_settled_p95_ms" => 320.0,
                                                         "revert_motion_min_ms" => 280.0, "revert_missing_taps" => 0)
    status = lambda do |overrides|
      lane.send(:evaluate_gates, { "toggle_failure" => row }, { "toggle_failure" => passing.merge(overrides) })
        .to_h { |entry| [entry[:gate], entry[:status]] }
    end
    assert_equal "PASS", status.({})["revert_motion_min_ms"]
    assert_equal "FAIL", status.("error_visible_p95_ms" => 51.0)["error_visible_p95_ms"]
    assert_equal "FAIL", status.("error_missing_taps" => 1)["error_missing_taps"]
    assert_equal "FAIL", status.("revert_visible_p95_ms" => 101.0)["revert_visible_p95_ms"]
    assert_equal "FAIL", status.("revert_settled_p95_ms" => 501.0)["revert_settled_p95_ms"]
    assert_equal "FAIL", status.("revert_motion_min_ms" => 16.0)["revert_motion_min_ms"]
    assert_equal "FAIL", status.("revert_missing_taps" => 1)["revert_missing_taps"]
  end

  def test_a_soak_row_needs_every_run
    row = { "probe" => { "taps" => 20 }, "repeat" => 20, "known_failures" => [] }
    gates = lane.send(:gates_for_row, "persist")
    summary = gates.keys.to_h { |gate| [gate, 0] }.merge("taps" => 20, "runs_completed" => 19)
    result = lane.send(:evaluate_gates, { "persist" => row }, { "persist" => summary })
    assert_equal "FAIL", result.find { |entry| entry[:gate] == "runs_completed" }[:status]
  end
end

class TapLatencyPardonTest < Minitest::Test
  # A lane whose re-run returns the given summary (nil: the re-run hung).
  class LaneWithRerun < RunTapLatencyLane
    attr_accessor :rerun_summary, :reruns, :rerun_frame_results

    def rerun_frame_cost_results(_name, _row, _rerun_dir, _first_pass_rows)
      @rerun_frame_results || []
    end

    def run_repeated_row(name, _row, _out_dir)
      (@reruns ||= []) << name
      @rerun_summary ? [@rerun_summary, nil] : [nil, "#{name}: no exit"]
    end
  end

  BASELINE = { "r" => { "pressed_from_dispatch_p95_ms" => 4.0, "action_start_from_dispatch_p95_ms" => 1.0, "input_queue_p50_ms" => 8.0, "input_queue_mean_ms" => 8.0 } }.freeze

  def lane(rerun_summary = nil)
    lane = LaneWithRerun.allocate
    lane.instance_variable_set(:@thresholds, YAML.safe_load(File.read(File.join(RunTapLatencyLane::LANE_DIR, "thresholds.yml"))))
    lane.instance_variable_set(:@baseline, { "rows" => BASELINE })
    lane.instance_variable_set(:@out_dir, Dir.tmpdir)
    lane.rerun_summary = rerun_summary
    lane
  end

  def summary(overrides = {})
    { "taps" => 100, "pressed_within_16ms_percent" => 100.0, "pressed_p95_ms" => 5.0, "action_start_p95_ms" => 3.0,
      "pressed_missing_taps" => 0, "pressed_from_dispatch_p95_ms" => 4.0, "action_start_from_dispatch_p95_ms" => 1.0,
      "input_queue_p50_ms" => 8.0, "input_queue_mean_ms" => 8.0, "stall_count" => 0, "stall_p95_ms" => 0.0, "process_pause_count" => 0, "taps_in_process_pause" => 0, "collection_pause_p95_ms" => 0.0,
      "gate_samples" => { "stall_p95_ms" => [] } }.merge(overrides)
  end

  def rows
    { "r" => { "probe" => { "taps" => 100 }, "known_failures" => [] } }
  end

  # Runs the pardon step and keeps what it prints ("re-running r: ...",
  # "re-run of r crossed ...") out of the test's output: the lane log holds
  # this test's output, and the poster reads lines of that shape as the lane's.
  def pardon(lane, first, results)
    @printed, = capture_io { lane.send(:pardon_single_event_misses, rows, { "r" => first }, results) }
  end

  # Runs the gates and the pardon step; returns gate => status and the lane.
  def judge(first, rerun)
    lane = lane(rerun)
    results = lane.send(:evaluate_gates, rows, { "r" => first })
    pardon(lane, first, results)
    [results.to_h { |result| [result[:gate], result[:status]] }, lane]
  end

  def one_stall
    summary("stall_count" => 1, "stall_p95_ms" => 18.0, "gate_samples" => { "stall_p95_ms" => [18.0] })
  end

  def test_one_stall_that_does_not_repeat_is_pardoned
    statuses, lane = judge(one_stall, summary)
    assert_equal "PARDONED", statuses["stall_count"]
    assert_equal "PARDONED", statuses["stall_p95_ms"]
    assert_equal ["r"], lane.reruns
  end

  def test_a_second_process_pause_is_re_run_and_pardoned_when_it_does_not_repeat
    statuses, lane = judge(summary("process_pause_count" => 2), summary("process_pause_count" => 0))
    assert_equal "PARDONED", statuses["process_pause_count"]
    assert_equal ["r"], lane.reruns
    statuses, lane = judge(summary("process_pause_count" => 3), summary("process_pause_count" => 0))
    assert_equal "FAIL", statuses["process_pause_count"]
    assert_nil lane.reruns
  end

  def test_a_second_tap_in_a_process_pause_is_re_run_and_pardoned_when_it_does_not_repeat
    statuses, lane = judge(summary("taps_in_process_pause" => 2), summary("taps_in_process_pause" => 0))
    assert_equal "PARDONED", statuses["taps_in_process_pause"]
    assert_equal ["r"], lane.reruns
    statuses, = judge(summary("taps_in_process_pause" => 3), summary("taps_in_process_pause" => 0))
    assert_equal "FAIL", statuses["taps_in_process_pause"]
  end

  def test_one_late_press_beside_a_tap_in_a_pause_is_still_one_event_in_a_short_row
    # A 10-tap row with one tap in a pause: 8 of the 9 counted presses made it.
    lane = lane(summary)
    result = { gate: "pressed_within_16ms_percent", limit: 100.0, measured: 88.9 }
    assert lane.send(:single_event_miss?, result, summary("taps" => 10, "press_taps" => 9))
    refute lane.send(:single_event_miss?, result.merge(measured: 77.8), summary("taps" => 10, "press_taps" => 9))
  end

  def test_one_stall_that_repeats_fails
    statuses, = judge(one_stall, one_stall)
    assert_equal "FAIL", statuses["stall_count"]
    assert_equal "FAIL", statuses["stall_p95_ms"]
  end

  def test_one_late_press_in_a_hundred_is_one_event
    statuses, = judge(summary("pressed_within_16ms_percent" => 99.0), summary)
    assert_equal "PARDONED", statuses["pressed_within_16ms_percent"]
  end

  def test_two_late_presses_are_not_re_run
    statuses, lane = judge(summary("pressed_within_16ms_percent" => 98.0), summary)
    assert_equal "FAIL", statuses["pressed_within_16ms_percent"]
    assert_nil lane.reruns
  end

  def test_a_p95_that_holds_without_its_worst_value_is_one_event
    few = summary("pressed_p95_ms" => 30.0, "gate_samples" => { "pressed_p95_ms" => [5.0] * 9 + [30.0] })
    assert_equal "PARDONED", judge(few, summary).first["pressed_p95_ms"]
    many = summary("pressed_p95_ms" => 30.0, "gate_samples" => { "pressed_p95_ms" => [5.0] * 90 + [30.0] * 10 })
    assert_equal "FAIL", judge(many, summary).first["pressed_p95_ms"]
  end

  def test_a_regression_mean_moved_by_one_click_is_one_event
    # Baseline 8.0 ms; band 2 ms; one 300 ms wait in 100 lifts the mean to 10.9.
    samples = [7.9] * 99 + [300.0]
    first = summary("input_queue_mean_ms" => TapLatencyAnalysis.mean(samples), "gate_samples" => { "input_queue_mean_ms" => samples })
    assert_equal "PARDONED", judge(first, summary).first["input_queue_mean_ms"]
  end

  def test_a_lost_tap_and_a_hung_re_run_are_never_pardoned
    statuses, lane = judge(summary("taps" => 99), summary)
    assert_equal "FAIL", statuses["taps_analyzed"]
    assert_nil lane.reruns
    assert_equal "FAIL", judge(one_stall, nil).first["stall_count"]
  end

  def test_a_re_run_that_loses_a_tap_pardons_nothing
    statuses, = judge(one_stall, summary("taps" => 99))
    assert_equal "FAIL", statuses["stall_count"]
    assert_equal "FAIL", statuses["stall_p95_ms"]
    assert_includes @printed, "re-run of r crossed taps_analyzed (99), which held in the first run"
  end

  # The dropped-frame gate of an effect row (effect_frame_cost.rb) counts
  # stretches of work longer than one refresh interval beyond its reference
  # row's, so one stretch over is one event, as one stall is.
  def frame_gate(measured, limit = 0)
    { row: "r", gate: "effect_frames_over_refresh", limit: limit, measured: measured, status: measured <= limit ? "PASS" : "FAIL", reason: "stretches" }
  end

  def judge_frames(first_count, rerun_count)
    lane = lane(summary)
    lane.rerun_frame_results = rerun_count ? [frame_gate(rerun_count)] : []
    results = lane.send(:evaluate_gates, rows, { "r" => summary }) + [frame_gate(first_count)]
    pardon(lane, summary, results)
    [results.find { |result| result[:gate] == "effect_frames_over_refresh" }, lane]
  end

  def test_one_stretch_over_the_refresh_that_does_not_repeat_is_pardoned
    result, lane = judge_frames(1, 0)
    assert_equal "PARDONED", result[:status]
    assert_equal ["r"], lane.reruns
  end

  def test_one_stretch_over_the_refresh_that_repeats_fails
    assert_equal "FAIL", judge_frames(1, 1).first[:status]
  end

  def test_two_stretches_over_the_refresh_are_not_re_run
    result, lane = judge_frames(2, 0)
    assert_equal "FAIL", result[:status]
    assert_nil lane.reruns
  end

  def test_a_re_run_without_frame_results_does_not_pardon_the_frame_gate
    result, = judge_frames(1, nil)
    assert_equal "FAIL", result[:status]
    assert_match(/not pardoned: the re-run did not measure effect_frames_over_refresh/, result[:reason])
  end

  def test_a_gate_without_samples_is_not_re_run
    statuses, lane = judge(summary("pressed_p95_ms" => 30.0, "gate_samples" => {}), summary)
    assert_equal "FAIL", statuses["pressed_p95_ms"]
    assert_nil lane.reruns
  end
end

class ProbeWaitTest < Minitest::Test
  def setup
    @lane = RunTapLatencyLane.allocate
    @sleeps = []
    sleeps = @sleeps
    @lane.define_singleton_method(:sleep) { |seconds| sleeps << seconds; Kernel.sleep(seconds) }
  end

  def teardown
    return unless @pid
    Process.kill("KILL", @pid) unless Process.waitpid(@pid, Process::WNOHANG)
    Process.wait(@pid)
  rescue Errno::ESRCH, Errno::ECHILD
    nil
  end

  def test_exit_wakes_the_lane_without_polling_and_preserves_success_and_failure
    [0, 1].each do |code|
      @pid = Process.spawn("/bin/sh", "-c", "sleep 0.03; exit #{code}")
      status = @lane.send(:wait_for, @pid, Time.now + 5) { flunk "a completed probe must not be sampled" }
      assert_equal code, status.exitstatus
      assert_raises(Errno::ECHILD) { Process.wait(@pid) }
      assert_empty @sleeps
    end
  end

  def test_expired_deadline_samples_the_live_probe_then_stops_and_reaps_it
    @pid = Process.spawn("/bin/sleep", "10")
    sampled = []
    status = @lane.send(:wait_for, @pid, Time.now) { sampled << Process.kill(0, @pid) }
    assert_nil status
    assert_equal [1], sampled
    assert_raises(Errno::ECHILD) { Process.waitpid(@pid, Process::WNOHANG) }
    assert_empty @sleeps
  end

  def test_a_failed_sample_still_reaps_the_probe
    @pid = Process.spawn("/bin/sleep", "10")
    error = assert_raises(IOError) { @lane.send(:wait_for, @pid, Time.now - 1) { raise IOError, "sample failed" } }
    assert_equal "sample failed", error.message
    assert_raises(Errno::ECHILD) { Process.waitpid(@pid, Process::WNOHANG) }
  end

  def test_expired_deadline_without_a_block_stops_and_reaps_the_probe
    @pid = Process.spawn("/bin/sleep", "10")
    assert_nil @lane.send(:wait_for, @pid, Time.now)
    assert_raises(Errno::ECHILD) { Process.waitpid(@pid, Process::WNOHANG) }
    assert_empty @sleeps
  end
end
