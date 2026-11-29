# Unit tests for the busy indicators' per-frame cost gates and the effect
# rows' baseline_row, on rows.txt files built by hand. Standard library only:
#
#   /usr/bin/ruby spec/native_macos/latency/effect_frame_cost_test.rb
require "minitest/autorun"
require "tmpdir"
require "yaml"
require_relative "effect_frame_cost"
require_relative "run_tap_latency_lane"

class EffectFrameCostTest < Minitest::Test
  MS = 1_000_000
  COST = EffectFrameCost

  # 30 taps every 300 ms; a display tick every 16 ms; in each frame one
  # main-thread pass of `busy_ms` (a pass longer than a frame spans frames).
  def write_row(out_dir, name, busy_ms)
    row_dir = File.join(out_dir, name)
    FileUtils.mkdir_p(row_dir)
    lines = []
    base = 1_000 * MS
    30.times do |tap|
      at = base + tap * 300 * MS
      lines << "#{COST::MOUSE_DOWN_POSTED} #{at} 0"
      lines << "#{COST::MOUSE_UP_DISPATCHED} #{at + 100 * MS} 0"
    end
    window_end = base + 30 * 300 * MS + 400 * MS
    (base - 200 * MS).step(window_end, 16 * MS).with_index do |tick, index|
      lines << "#{COST::VSYNC} #{tick} #{index}"
      lines << "#{COST::ITER_START} #{tick + MS} 0"
      lines << "#{COST::ITER_END} #{tick + MS + (busy_ms * MS).round} 0"
    end
    File.write(File.join(row_dir, "rows.txt"), lines.join("\n") + "\n")
  end

  def statuses(out_dir, row_names)
    COST.gate_results(out_dir, row_names).to_h { |result| ["#{result[:row]}/#{result[:gate]}", result[:status]] }
  end

  def test_a_light_effect_row_passes_against_press
    Dir.mktmpdir do |out_dir|
      write_row(out_dir, "press", 1.0)
      write_row(out_dir, "effect_18_skeleton", 2.0)
      assert_equal({ "effect_18_skeleton/effect_added_p95_ms" => "PASS", "effect_18_skeleton/effect_frames_over_16ms" => "PASS" },
        statuses(out_dir, ["press", "effect_18_skeleton"]))
    end
  end

  def test_an_effect_row_adding_more_than_4_ms_a_frame_fails
    Dir.mktmpdir do |out_dir|
      write_row(out_dir, "press", 1.0)
      write_row(out_dir, "effect_30_status_dot", 6.0)
      assert_equal "FAIL", statuses(out_dir, ["press", "effect_30_status_dot"])["effect_30_status_dot/effect_added_p95_ms"]
    end
  end

  def test_a_frame_over_16_ms_fails
    Dir.mktmpdir do |out_dir|
      write_row(out_dir, "press", 1.0)
      write_row(out_dir, "effect_66_thinking_bar", 20.0)
      assert_equal "FAIL", statuses(out_dir, ["press", "effect_66_thinking_bar"])["effect_66_thinking_bar/effect_frames_over_16ms"]
    end
  end

  def test_an_effect_row_without_a_press_row_fails
    Dir.mktmpdir do |out_dir|
      write_row(out_dir, "effect_05_marquee", 1.0)
      results = COST.gate_results(out_dir, ["effect_05_marquee"])
      assert_equal ["FAIL"], results.map { |result| result[:status] }
      assert_match(/no press row/, results.first[:reason])
    end
  end

  def test_a_press_folder_left_by_an_earlier_run_does_not_count
    Dir.mktmpdir do |out_dir|
      write_row(out_dir, "press", 1.0)
      write_row(out_dir, "effect_05_marquee", 1.0)
      assert_equal ["FAIL"], COST.gate_results(out_dir, ["effect_05_marquee"]).map { |result| result[:status] }
    end
  end

  def test_a_run_without_effect_rows_adds_no_gates
    Dir.mktmpdir do |out_dir|
      write_row(out_dir, "press", 1.0)
      assert_empty COST.gate_results(out_dir, ["press"])
    end
  end

  def test_an_effect_row_takes_the_baseline_of_its_baseline_row
    lane = RunTapLatencyLane.allocate
    lane.instance_variable_set(:@thresholds, YAML.safe_load(File.read(File.join(RunTapLatencyLane::LANE_DIR, "thresholds.yml"))))
    assert_equal "press", lane.send(:baseline_row_name, "effect_05_marquee")
    assert_equal "rerender", lane.send(:baseline_row_name, "rerender")
  end
end
