# The busy indicators' per-frame cost (BUILD_PLAN 2.5 and C4): from each
# effect row's rows.txt, the main thread's busy time in every display frame
# of the tap window, compared with the press row of the same run. An effect
# row passes when it adds at most 4 ms at p95 and no frame carries more than
# 16 ms of main-thread work. run_tap_latency_lane.rb adds these as gates;
# on its own:
#   /usr/bin/ruby spec/native_macos/latency/effect_frame_cost.rb RUN_DIR
# exits 1 when a gate is crossed or the run has no press row.
require "json"

module EffectFrameCost
  ITER_START = 1
  ITER_END = 2
  VSYNC = 3
  MOUSE_DOWN_POSTED = 10
  MOUSE_UP_DISPATCHED = 13
  RENDER_START = 22
  RENDER_END = 23
  LEAD_NS = 100_000_000
  TAIL_NS = 300_000_000
  ADDED_P95_LIMIT_MS = 4.0
  FRAME_LIMIT_MS = 16.0
  REFERENCE_ROW = "press"
  EFFECT_ROW_PREFIX = "effect_"

  module_function

  def percentile(sorted, fraction)
    return 0.0 if sorted.empty?
    sorted[((sorted.size - 1) * fraction).round]
  end

  # Main-thread busy milliseconds in each display frame of the tap window.
  def frame_costs(row_dir)
    rows = File.readlines(File.join(row_dir, "rows.txt")).map { |line| line.split.map(&:to_i) }
    times = Hash.new { |hash, kind| hash[kind] = [] }
    rows.select { |_kind, time, _value| time > 0 }.sort_by { |row| row[1] }.each { |kind, time, _value| times[kind] << time }
    passes = []
    ends = times[ITER_END]
    end_index = 0
    times[ITER_START].each do |start|
      end_index += 1 while end_index < ends.size && ends[end_index] < start
      break if end_index >= ends.size
      passes << [start, ends[end_index]]
      end_index += 1
    end
    return nil if times[MOUSE_DOWN_POSTED].empty? || times[MOUSE_UP_DISPATCHED].empty?
    window_start = times[MOUSE_DOWN_POSTED].first - LEAD_NS
    window_end = times[MOUSE_UP_DISPATCHED].last + TAIL_NS
    ticks = times[VSYNC].select { |time| time.between?(window_start, window_end) }
    busy = ticks.each_cons(2).map do |frame_start, frame_end|
      passes.sum { |pass_start, pass_end| [[pass_end, frame_end].min - [pass_start, frame_start].max, 0].max } / 1_000_000.0
    end.sort
    mount = times[RENDER_START].first && times[RENDER_END].first ? (times[RENDER_END].first - times[RENDER_START].first) / 1_000_000.0 : nil
    { "frames" => busy.size, "p50_ms" => percentile(busy, 0.5).round(3), "p95_ms" => percentile(busy, 0.95).round(3),
      "max_ms" => (busy.last || 0.0).round(3), "frames_over_16ms" => busy.count { |ms| ms > FRAME_LIMIT_MS },
      "first_mount_ms" => mount&.round(2) }
  end

  # Gate results, in run_tap_latency_lane.rb's shape, for every effect row in
  # *row_names* measured under *out_dir*.
  def gate_results(out_dir, row_names)
    effect_rows = row_names.select { |name| name.start_with?(EFFECT_ROW_PREFIX) }
    return [] if effect_rows.empty?
    # Only a press row from this same run counts, never a folder left by an
    # earlier run.
    reference_dir = File.join(out_dir, REFERENCE_ROW)
    reference = row_names.include?(REFERENCE_ROW) && File.exist?(File.join(reference_dir, "rows.txt")) ? frame_costs(reference_dir) : nil
    effect_rows.flat_map do |name|
      row_dir = File.join(out_dir, name)
      cost = File.exist?(File.join(row_dir, "rows.txt")) ? frame_costs(row_dir) : nil
      if reference.nil? || cost.nil?
        missing = reference.nil? ? "the run has no #{REFERENCE_ROW} row to compare with" : "the row left no tap window in rows.txt"
        next [{ row: name, gate: "effect_added_p95_ms", limit: ADDED_P95_LIMIT_MS, measured: nil, status: "FAIL", reason: missing }]
      end
      added = (cost["p95_ms"] - reference["p95_ms"]).round(3)
      [{ row: name, gate: "effect_added_p95_ms", limit: ADDED_P95_LIMIT_MS, measured: added,
         status: added <= ADDED_P95_LIMIT_MS ? "PASS" : "FAIL",
         reason: "main-thread time per frame at p95 is #{cost["p95_ms"]} ms against #{reference["p95_ms"]} ms in #{REFERENCE_ROW}" },
       { row: name, gate: "effect_frames_over_16ms", limit: 0, measured: cost["frames_over_16ms"],
         status: cost["frames_over_16ms"].zero? ? "PASS" : "FAIL",
         reason: "#{cost["frames_over_16ms"]} frames carried more than #{FRAME_LIMIT_MS} ms of main-thread work (largest #{cost["max_ms"]} ms)" }]
    end
  end
end

if $PROGRAM_NAME == __FILE__
  out_dir = ARGV.fetch(0) { abort "usage: effect_frame_cost.rb RUN_DIR" }
  row_names = Dir.children(out_dir).select { |name| File.directory?(File.join(out_dir, name)) }.sort
  results = EffectFrameCost.gate_results(out_dir, row_names)
  abort "no effect rows under #{out_dir}" if results.empty?
  results.each { |result| puts format("%-24s %-24s %10s  %s  %s", result[:row], result[:gate], result[:measured].inspect, result[:status], result[:reason]) }
  exit(results.all? { |result| result[:status] == "PASS" } ? 0 : 1)
end
