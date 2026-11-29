# C4 per-frame cost check (BUILD_PLAN 2.5): from each lane row's rows.txt,
# the main thread's busy time in every display frame of the tap window, and
# for each effect row the time it adds over the press row of the same run.
#   /usr/bin/ruby spec/native_macos/latency/effect_frame_cost.rb RUN_DIR [RUN_DIR...]
# Pass: added p95 <= 4 ms and no frame with more than 16 ms of main-thread work.
require "json"

ITER_START = 1; ITER_END = 2; VSYNC = 3; MOUSE_DOWN_POSTED = 10; MOUSE_UP_DISPATCHED = 13
RENDER_START = 22; RENDER_END = 23
LEAD_NS = 100_000_000; TAIL_NS = 300_000_000

def percentile(sorted, fraction)
  return 0.0 if sorted.empty?
  sorted[((sorted.size - 1) * fraction).round]
end

def frame_costs(row_dir)
  rows = File.readlines(File.join(row_dir, "rows.txt")).map { |line| line.split.map(&:to_i) }.reject { |_k, t, _v| t <= 0 }.sort_by { |r| r[1] }
  times = Hash.new { |h, k| h[k] = [] }
  rows.each { |kind, t, _v| times[kind] << t }
  starts = times[ITER_START]; ends = times[ITER_END]
  passes = []
  ei = 0
  starts.each do |s|
    ei += 1 while ei < ends.size && ends[ei] < s
    break if ei >= ends.size
    passes << [s, ends[ei]]
    ei += 1
  end
  window_start = times[MOUSE_DOWN_POSTED].first - LEAD_NS
  window_end = times[MOUSE_UP_DISPATCHED].last + TAIL_NS
  ticks = times[VSYNC].select { |t| t >= window_start && t <= window_end }
  busy = ticks.each_cons(2).map do |a, b|
    passes.sum { |s, e| [[e, b].min - [s, a].max, 0].max } / 1_000_000.0
  end
  mount = times[RENDER_START].first && times[RENDER_END].first ? (times[RENDER_END].first - times[RENDER_START].first) / 1_000_000.0 : nil
  sorted = busy.sort
  { "frames" => sorted.size, "p50_ms" => percentile(sorted, 0.5).round(3), "p95_ms" => percentile(sorted, 0.95).round(3),
    "max_ms" => (sorted.last || 0.0).round(3), "frames_over_16ms" => sorted.count { |ms| ms > 16.0 },
    "first_mount_ms" => mount&.round(2) }
end

ARGV.each do |run_dir|
  results = {}
  Dir.glob(File.join(run_dir, "*", "rows.txt")).sort.each do |path|
    results[File.basename(File.dirname(path))] = frame_costs(File.dirname(path))
  end
  press = results["press"]
  press_120 = results["press_120"]
  puts "== #{run_dir}"
  puts format("%-26s %7s %8s %8s %8s %6s %10s %10s  %s", "row", "frames", "p50", "p95", "max", ">16", "added p95", "mount ms", "verdict")
  results.each do |name, cost|
    reference = name.end_with?("_120") ? press_120 : press
    added = reference ? (cost["p95_ms"] - reference["p95_ms"]).round(3) : nil
    cost["added_p95_ms"] = added
    passes = name.start_with?("effect_") ? (added.to_f <= 4.0 && cost["frames_over_16ms"].zero?) : nil
    cost["passes"] = passes
    verdict = passes.nil? ? "reference" : (passes ? "pass" : "FAIL")
    puts format("%-26s %7d %8.3f %8.3f %8.3f %6d %10s %10s  %s", name, cost["frames"], cost["p50_ms"], cost["p95_ms"], cost["max_ms"],
      cost["frames_over_16ms"], added.nil? ? "-" : format("%.3f", added), cost["first_mount_ms"].to_s, verdict)
  end
  File.write(File.join(run_dir, "effect_frame_cost.json"), JSON.pretty_generate(results))
end
