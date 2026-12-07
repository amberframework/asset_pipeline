# The per-frame cost check for effect rows (BUILD_PLAN section 2.5): from each
# effect row's rows.txt, the main thread's busy time in every refresh
# interval of the tap window, compared with the row it is built on (its
# baseline_row), measured in the same lane run. The refresh interval is the
# display's own, measured from the probe's display link (frame_gate.rb). An
# effect row passes when it adds at most 4 ms at p95 and has no stretch of
# main-thread work longer than one measured refresh interval beyond the ones
# its reference row has (none, for the press row).
# run_tap_latency_lane.rb adds these as gates.
#
# Adapted from the C4 wave's busy-indicator check (asset_pipeline#57), with
# the reference row taken from each effect row instead of always `press`.
require "json"
require_relative "frame_gate"
require_relative "tap_latency_analysis"

module EffectFrameCost
  ITER_START = 1
  ITER_END = 2
  VSYNC = 3
  MOUSE_DOWN_POSTED = 10
  MOUSE_UP_DISPATCHED = 13
  LEAD_NS = 100_000_000
  TAIL_NS = 300_000_000
  ADDED_P95_LIMIT_MS = 4.0

  # The frame-cost gates a row may carry as a known failure (thresholds.yml
  # `effect_rows:`); a row that does not list one keeps it strict.
  KNOWN_FAILURE_GATES = ["effect_added_p95_ms", "effect_frames_over_refresh"].freeze

  module_function

  # The known-failure-at-baseline rule of the contract gates, for the
  # frame-cost gates of *results*: a row listing the gate under
  # `known_failures` (*known_failures_by_row*) stays green while its value is
  # no worse than its own baseline (*baseline_rows*, keyed by the effect
  # row's name) plus max(baseline * relative, absolute) from the gate's
  # tolerance (*row_tolerances*[row][gate] when the row sets one, else
  # *tolerances*[gate]); past that it fails, and a value back under the limit
  # is a notice. A listed gate with no baseline value or no tolerance fails.
  def band_known_failures(results, known_failures_by_row, baseline_rows, tolerances, row_tolerances = {})
    results.map do |result|
      next result unless KNOWN_FAILURE_GATES.include?(result[:gate])
      next result unless known_failures_by_row.fetch(result[:row], []).include?(result[:gate])
      next result if result[:measured].nil?
      baseline_value = baseline_rows.dig(result[:row], result[:gate])
      if baseline_value.nil?
        next result.merge(status: "FAIL", reason: "known failure has no baseline value in the baseline file")
      end
      next result.merge(status: "NOW PASSES", baseline: baseline_value) if result[:status] == "PASS"
      tolerance = row_tolerances.fetch(result[:row], {})[result[:gate]] || tolerances[result[:gate]]
      next result.merge(status: "FAIL", reason: "known failure has no tolerance in thresholds.yml") if tolerance.nil?
      slack = [baseline_value.abs * tolerance.fetch("relative"), tolerance.fetch("absolute")].max
      ceiling = baseline_value + slack
      result.merge(status: result[:measured] > ceiling ? "FAIL" : "KNOWN FAIL", baseline: baseline_value, ceiling: ceiling,
                   reason: "worse than the baseline #{baseline_value} (allowed <= #{ceiling.round(2)}); #{result[:reason]}")
    end
  end

  def percentile(sorted, fraction)
    return 0.0 if sorted.empty?
    sorted[((sorted.size - 1) * fraction).round]
  end

  # Main-thread busy milliseconds in each refresh interval of the tap window
  # (tick to tick of the display link), the measured interval, and the
  # stretches of main-thread work in the window longer than it; nil when the
  # row left no tap window or no display ticks.
  def frame_costs(row_dir)
    path = File.join(row_dir, "rows.txt")
    return nil unless File.exist?(path)
    rows = File.readlines(path).map { |line| line.split.map(&:to_i) }
    times = Hash.new { |hash, kind| hash[kind] = [] }
    rows.select { |_kind, time, _value| time > 0 }.sort_by { |row| row[1] }.each { |kind, time, _value| times[kind] << time }
    return nil if times[MOUSE_DOWN_POSTED].empty? || times[MOUSE_UP_DISPATCHED].empty?
    interval_ns = FrameGate.refresh_interval_ns(times[VSYNC]) or return nil
    passes = []
    ends = times[ITER_END]
    end_index = 0
    times[ITER_START].each do |start|
      end_index += 1 while end_index < ends.size && ends[end_index] < start
      break if end_index >= ends.size
      passes << [start, ends[end_index]]
      end_index += 1
    end
    window_start = times[MOUSE_DOWN_POSTED].first - LEAD_NS
    window_end = times[MOUSE_UP_DISPATCHED].last + TAIL_NS
    ticks = times[VSYNC].select { |time| time.between?(window_start, window_end) }
    busy = ticks.each_cons(2).map do |frame_start, frame_end|
      passes.sum { |pass_start, pass_end| [[pass_end, frame_end].min - [pass_start, frame_start].max, 0].max } / 1_000_000.0
    end.sort
    # Only passes that overlap the tap window form stretches, so work before
    # or after it never lengthens a stretch inside it. A process pause (the
    # display link stopped too and the app did no work, as
    # TapLatencyAnalysis#list_of_process_pauses classifies it) is the process
    # or the display stopping, not the app's work, so it is left out of the
    # stretches; the 4 ms p95 bins still count it.
    pause_starts = TapLatencyAnalysis.new(row_dir).list_of_process_pause_starts_ns.to_h { |start| [start, true] }
    window_passes = passes.select { |start, finish| finish >= window_start && start <= window_end && !pause_starts[start] }
    stretches = FrameGate.stretches(window_passes)
    lengths_ms = stretches.map { |start, finish| (finish - start) / 1_000_000.0 }
    { "frames" => busy.size, "p50_ms" => percentile(busy, 0.5).round(3), "p95_ms" => percentile(busy, 0.95).round(3),
      "max_ms" => (busy.last || 0.0).round(3), "refresh_interval_ms" => (interval_ns / 1_000_000.0).round(3),
      "frames_over_refresh" => stretches.count { |start, finish| finish - start > interval_ns },
      "longest_work_ms" => (lengths_ms.max || 0.0).round(3) }
  end

  # Gate results, in run_tap_latency_lane.rb's shape, for each effect row:
  # *effect_rows* maps an effect row's name to its reference row's name,
  # and *run_rows* names the rows this run measured under *out_dir*. Each
  # result carries the row's measured refresh interval. A re-run's effect
  # row sits in its own folder (OUT/rerun) and is compared with the
  # reference row of the lane's first pass, in *reference_dir*.
  def gate_results(out_dir, effect_rows, run_rows, reference_dir: out_dir)
    effect_rows.flat_map do |name, reference_name|
      # Only a reference row from this same run counts, never a folder left
      # by an earlier run.
      reference = run_rows.include?(reference_name) ? frame_costs(File.join(reference_dir, reference_name)) : nil
      cost = frame_costs(File.join(out_dir, name))
      if reference.nil? || cost.nil?
        missing = reference.nil? ? "the run has no #{reference_name} row to compare with" : "the row left no tap window or display ticks in rows.txt"
        next [{ row: name, gate: "effect_added_p95_ms", limit: ADDED_P95_LIMIT_MS, measured: nil, status: "FAIL", reason: missing }]
      end
      interval = cost["refresh_interval_ms"]
      added = (cost["p95_ms"] - reference["p95_ms"]).round(3)
      [{ row: name, gate: "effect_added_p95_ms", limit: ADDED_P95_LIMIT_MS, measured: added, refresh_interval_ms: interval,
         status: added <= ADDED_P95_LIMIT_MS ? "PASS" : "FAIL",
         reason: "main-thread time per #{interval} ms refresh interval at p95 is #{cost["p95_ms"]} ms against #{reference["p95_ms"]} ms in #{reference_name}" },
       # No stretch of work longer than one refresh interval beyond the ones
       # the reference row already has (0 for press; a patch row carries its
       # known AppKit display passes).
       { row: name, gate: "effect_frames_over_refresh", limit: reference["frames_over_refresh"], measured: cost["frames_over_refresh"],
         refresh_interval_ms: interval,
         status: cost["frames_over_refresh"] <= reference["frames_over_refresh"] ? "PASS" : "FAIL",
         reason: "#{cost["frames_over_refresh"]} stretches of main-thread work ran longer than one measured refresh interval (#{interval} ms; " \
                 "longest #{cost["longest_work_ms"]} ms; #{reference["frames_over_refresh"]} in #{reference_name})" }]
    end
  end
end
