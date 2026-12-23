# Runs the macOS tap-latency lane: every row in thresholds.yml, and every
# effect row the probe registers (effect_row_registry.cr), as one probe run, then prints the measurements table and the gate table, and exits
# nonzero when a gate is crossed. `make test-latency-macos` builds the probe
# and calls this script; see README.md beside it.
#
#   /usr/bin/ruby run_tap_latency_lane.rb --probe PATH --out DIR [options]
#     --only ROW[,ROW]     run only these rows (an effect row brings its baseline_row)
#     --record-baseline    write the baseline from several runs (no gating); with
#                          --only, only those rows' entries change
#     --baseline PATH      compare against this baseline (default: beside this file)
#     --baseline-runs N    runs to take the worst value from when recording (default 3)
#     --effect-thresholds PATH  another shard's own `effect_rows:` known failures
#                          (its probe's rows), merged over this file's
#     --list-rows          print every row as JSON (name, the row it is compared with,
#                          whether it runs only as a reference) and exit
#     --shard N/M          this is shard N of M of one run (the CI poster splits a
#                          run into short jobs): wait for a settled Mac first, and
#                          from shard 2 on warm the probe up, as the row before did.
#                          When every crossed gate was measured while other work
#                          kept more than 2 cores busy (outside_load.rb), the
#                          verdict is MAC BUSY and the exit code 3: the poster
#                          runs the shard again
#     --reference-dir DIR  compare effect rows with the reference rows an earlier
#                          shard of the same run measured into DIR, and do not
#                          measure those rows again
#     --report-only        print both tables and never fail on timing; still exit 2
#                          when a probe does not finish (hosts whose timing is not
#                          steady enough to gate)
#
# A crossed gate that one event explains (one late or missing tap, one stall
# or one stretch of work longer than a refresh interval, or a p95, p50 or
# mean that holds without its worst value) re-runs its row
# once, and the gate fails only if it is crossed again. Every limit stays
# the same. Each pardon is printed as a `pardoned:` line and counted in the
# verdict; the CI poster keeps them per row across runs and refuses a row's
# third pardon in ten runs (scripts/check_tap_latency_for_open_branches.rb).
require "json"
require "yaml"
require "optparse"
require "fileutils"
require "time"
require "digest"
require_relative "tap_latency_analysis"
require_relative "effect_frame_cost"
require_relative "pet_tracker_latency"
require_relative "outside_load"

class RunTapLatencyLane
  LANE_DIR = File.expand_path(__dir__)
  EXIT_GATE_CROSSED = 1
  EXIT_PROBE_FAILED = 2
  # Only with --shard. make reports any failure as 2, so what reads a lane
  # through make reads the verdict line.
  EXIT_MAC_BUSY = 3
  # Gates no single slow event explains: a tap that never reached its
  # handler, a run that hung, a second tap that started a second action.
  LIST_OF_GATES_NEVER_PARDONED = %w[taps_analyzed runs_completed extra_actions_started].freeze
  # Gates that count events, so one event is one more than the limit.
  # effect_frames_over_refresh counts the same long passes stall_count does,
  # by the measured refresh interval (effect_frame_cost.rb).
  LIST_OF_COUNT_GATES = %w[stall_count process_pause_count taps_in_process_pause effect_frames_over_refresh].freeze

  # Effect rows (BUILD_PLAN 2.5): how many taps each kind of motion runs on
  # the press screen, every 300 ms. Static effects only prove no regression;
  # a loop runs 30 s of motion with taps through it.
  EFFECT_ROW_TAPS = { "static" => 40, "state" => 100, "loop" => 100 }.freeze
  EFFECT_ROW_INTERVAL_MS = 300
  # The longest a cycle waits for the main run loop to settle before its first
  # event (SETTLE_CAP_MS in tap_latency_probe_helper.m).
  SETTLE_CAP_S = 1.5

  # Between two shards other jobs use the Mac, so a shard first waits until
  # the processors were at least this idle for this many seconds in a row,
  # and measures anyway at the cap.
  SETTLED_IDLE_PERCENT = 85
  SETTLED_SECONDS = 3
  SETTLED_WAIT_CAP_SECONDS = 30
  WARM_UP_TAPS = 5

  GATE_LABELS = {
    "effect_added_p95_ms" => "main-thread time the effect adds per frame over its baseline row, p95 (ms)",
    "effect_frames_over_refresh" => "stretches of main-thread work longer than one measured refresh interval",
    "hover_first_change_p95_ms" => "hover look committed after the pointer arrived, p95 (ms)",
    "hover_missing_taps" => "taps whose hover look never appeared",
    "undriven_taps" => "taps that did not act on the added view they drive",
    "busy_min_hold_ms" => "shortest time busy stayed on screen (ms)",
    "effect_state_missing_taps" => "taps whose control's effects were not sent pressed",
    "motion_duration_error_ms" => "effect motion length off the nearest motion token, worst (ms)",
    "taps_analyzed" => "taps that reached the handler",
    "error_visible_p95_ms" => "error color on the switch after the work, p95 (ms)",
    "error_missing_taps" => "failed taps whose switch never showed the error color",
    "revert_visible_p95_ms" => "knob started back after the work, p95 (ms)",
    "revert_settled_p95_ms" => "knob settled after the work, p95 (ms)",
    "revert_motion_min_ms" => "shortest knob slide (ms)",
    "revert_missing_taps" => "failed taps whose knob never moved",
    "unsettled_cycles" => "cycles posted while the main run loop still turned after the 1.5 s settle cap",
    "pressed_within_16ms_percent" => "pressed look committed within 16 ms of the click (% of taps)",
    "pressed_p95_ms" => "pressed look committed after the click, p95 (ms)",
    "pressed_missing_taps" => "taps whose pressed look never appeared",
    "pressed_from_dispatch_p95_ms" => "pressed look after AppKit dispatched the click, p95 (ms, vs baseline)",
    "action_start_p95_ms" => "action start after mouse-up, p95 (ms)",
    "action_start_from_dispatch_p95_ms" => "action start after AppKit dispatched mouse-up, p95 (ms, vs baseline)",
    "input_queue_p50_ms" => "click wait before AppKit dispatches it, p50 (ms, vs baseline)",
    "input_queue_mean_ms" => "click wait before AppKit dispatches it, mean (ms, vs baseline)",
    "stall_count" => "main-thread stalls over 16 ms",
    "process_pause_count" => "process pauses over 16 ms (main thread and display link both stopped)",
    "taps_in_process_pause" => "taps whose press fell in a process pause (left out of the press gates)",
    "stall_p95_ms" => "main-thread stall length, p95 (ms)",
    "collection_pause_p95_ms" => "collection pause, p95 (ms)",
    "busy_within_120ms_percent" => "busy look committed within 120 ms of touch-up (% of taps)",
    "busy_missing_taps" => "taps whose busy look never appeared",
    "result_within_50ms_percent" => "result visible within 50 ms of the work finishing (% of taps)",
    "extra_actions_started" => "second taps during busy that started an action",
    "runs_completed" => "runs in a row that finished (no hang)",
    "apply_p95_ms" => "main-thread time to apply a tap's change, p95 (ms)",
    "view_on_glass_p95_ms" => "view after the tap on glass after touch-up, p95 (ms)",
    "view_missing_taps" => "taps whose changed view never appeared",
  }.freeze

  def initialize(argv)
    @probe_path = nil
    @out_dir = File.join(Dir.pwd, "build", "latency-macos", Time.now.utc.strftime("%Y%m%dT%H%M%SZ"))
    @list_of_selected_rows = nil
    @records_baseline = false
    @baseline_run_count = 3
    @reports_only = false
    @baseline_path = File.join(LANE_DIR, "baseline.json")
    OptionParser.new do |options|
      options.on("--pet-tracker PATH") { |path| @pet_tracker = File.expand_path(path) }
      options.on("--probe PATH") { |path| @probe_path = File.expand_path(path) }
      options.on("--out DIR") { |dir| @out_dir = File.expand_path(dir) }
      options.on("--only ROWS") { |rows| @list_of_selected_rows = rows.split(",") }
      options.on("--record-baseline") { @records_baseline = true }
      options.on("--baseline-runs N", Integer) { |count| @baseline_run_count = count }
      options.on("--baseline PATH") { |path| @baseline_path = File.expand_path(path) }
      options.on("--list-rows") { @lists_rows = true }
      options.on("--shard N/M", %r{\A\d+/\d+\z}) { |shard| @shard = checked_shard(shard) }
      options.on("--reference-dir DIR") { |dir| @reference_dir = File.expand_path(dir) }
      options.on("--report-only") { @reports_only = true }
      options.on("--effect-thresholds PATH") { |path| @effect_thresholds_path = File.expand_path(path) }
    end.parse!(argv)
    story_only = @list_of_selected_rows == ["pet_tracker"] && !@records_baseline
    abort "run_tap_latency_lane.rb: --probe PATH is required" unless story_only || (@probe_path && File.executable?(@probe_path))
    @thresholds = YAML.safe_load(File.read(File.join(LANE_DIR, "thresholds.yml")))
    merge_effect_thresholds(@effect_thresholds_path) if @effect_thresholds_path
    @thresholds["rows"] = @thresholds.fetch("rows").merge(effect_rows(registered_effect_rows)) unless story_only
  end

# Adds the `effect_rows:` known failures of another shard's thresholds
# file (--effect-thresholds), for effect rows it registers itself.
def merge_effect_thresholds(path)
  overlay = YAML.safe_load(File.read(path)) || {}
  @thresholds["effect_rows"] = (@thresholds["effect_rows"] || {}).merge(overlay.fetch("effect_rows", nil) || {})
end

  def perform
    return list_rows if @lists_rows
    FileUtils.mkdir_p(@out_dir)
    # The probe's hash names exactly what was measured (the SwiftKit and bridge
    # archives are linked into it), so a stale build shows up in the log.
    if @probe_path
      probe_sha256 = Digest::SHA256.file(@probe_path).hexdigest
      File.write(File.join(@out_dir, "probe.sha256"), "#{probe_sha256}  #{@probe_path}\n")
      puts "probe sha256: #{probe_sha256}"
    end
    selected = rows_to_run
    rows = selected.reject { |name, _| name == "pet_tracker" }
    return record_baseline(rows) if @records_baseline

    start_shard if @shard
    @outside_load.start if @outside_load
    summaries, probe_failures = rows.empty? ? [{}, []] : run_rows(rows, @out_dir)
    # What --record-baseline would write from this one run, kept with every
    # run so a new runner image can be baselined from its output.
    write_baseline([summaries], File.join(@out_dir, "candidate_baseline.json")) if probe_failures.empty? && !rows.empty?

    results = evaluate_gates(rows, summaries)
    # BUILD_PLAN 2.5: the main-thread time each effect row adds per frame.
    # A row may hold a frame-cost gate as a known failure at its baseline,
    # as the contract gates do (thresholds.yml `effect_rows:`).
    frame_costs = first_pass_frame_costs(rows, summaries.keys)
    results.concat(EffectFrameCost.band_known_failures(frame_costs, rows.transform_values { |row| row.fetch("known_failures", []) },
                                                       baseline.fetch("rows", {}), @thresholds.fetch("tolerance"),
                                                       rows.transform_values { |row| row.fetch("known_failure_tolerance", {}) }))
    pardoned = probe_failures.empty? && !@reports_only ? pardon_single_event_misses(rows, summaries, results) : []
    if selected.key?("pet_tracker")
      begin
        results.concat(run_pet_tracker)
      rescue SystemCallError, ArgumentError, CSV::MalformedCSVError, FloatDomainError => error
        probe_failures << "pet_tracker: #{error.message}"
      end
    end
    @outside_load.stop if @outside_load
    puts gate_table(results)
    # The hardware runner publishes table rows, but not the process log.
    # Keep an incomplete probe distinct from an over-budget measurement.
    probe_failures.each do |failure|
      next unless failure.start_with?("pet_tracker: ")
      reason = failure.delete_prefix("pet_tracker: ").gsub(@out_dir, "output").tr("|\r\n", " ")
      puts "| pet_tracker | probe | complete | #{reason} | n/a | | FAIL |"
    end
    puts
    crossed = results.select { |result| result[:status] == "FAIL" }
    notices = results.select { |result| result[:status] == "NOW PASSES" }
    notices.each do |result|
      puts "notice: #{result[:row]} / #{result[:gate]} passed in this run; once it passes on repeated runs, remove it from known_failures in thresholds.yml"
    end
    if @reports_only
      probe_failures.each { |failure| puts "probe failed: #{failure}" }
      puts "tap-latency lane: REPORT ONLY (#{crossed.size} of #{results.size} gates would be crossed, " \
           "#{probe_failures.size} probe runs did not finish; timing on this host is not gated)"
      return probe_failures.empty? ? 0 : EXIT_PROBE_FAILED
    end
    abort_with(EXIT_PROBE_FAILED, probe_failures) unless probe_failures.empty?
    pardoned.each do |result|
      puts "pardoned: #{result[:row]} / #{result[:gate]}: #{result[:reason]}"
    end
    puts "cores other work kept busy during each row: #{selected.keys.map { |name| "#{name} #{outside_cores(name) || "not measured"}" }.join(", ")}" if @outside_load
    puts "rows run: #{selected.keys.join(",")}"
    pardon_note = pardoned.empty? ? "" : "; #{pardoned.size} single-event #{pardoned.size == 1 ? "miss" : "misses"} pardoned after a re-run"
    if crossed.empty?
      puts "tap-latency lane: PASS (#{results.size} gates; #{results.count { |result| result[:status] == "KNOWN FAIL" }} known failures held at baseline#{pardon_note})"
      0
    else
      crossed.each do |result|
        puts "gate crossed: #{result[:row]} / #{result[:gate]}: measured #{format_value(result[:measured])}, #{result[:reason]}"
      end
      if measured_on_a_busy_mac?(crossed)
        most = crossed.map { |result| deciding_cores(result) }.max
        puts "tap-latency lane: MAC BUSY (#{most} cores in use by other work; #{crossed.size} of #{results.size} gates crossed)"
        return EXIT_MAC_BUSY
      end
      puts "tap-latency lane: FAIL (#{crossed.size} of #{results.size} gates crossed#{pardon_note})"
      EXIT_GATE_CROSSED
    end
  end

  private

  def list_rows
    puts JSON.generate(@thresholds.fetch("rows").map do |name, row|
      { "name" => name, "baseline_row" => row["effect"] ? row.fetch("baseline_row") : nil, "reference_only" => row["reference_only"] ? true : false }
    end)
    0
  end

  # A gate that crossed while the Mac was quiet is a crossed gate, whatever
  # else ran during the other rows: only when every crossed gate was decided
  # on a busy Mac does the shard say so instead of failing.
  def measured_on_a_busy_mac?(crossed)
    !@outside_load.nil? && crossed.all? { |result| OutsideLoad.too_busy?(deciding_cores(result)) }
  end

  # Of a gate's first measurement and its re-run's ({ result:, cores: }), the
  # one that decides it, with the load it was measured under: the re-run's
  # when it measured the gate, and otherwise the first (no re-run, or one that
  # failed, was broken or left the gate unmeasured: its result is nil).
  def deciding_measurement(first, second)
    second && second[:result] ? second : first
  end

  # Prints both loads of a gate that took a re-run and which run decided it,
  # and keeps the same in OUT/rerun/decisions.jsonl.
  def note_decision(result, first_run, re_run, deciding)
    puts "decided by the #{deciding[:run]}: #{result[:row]} / #{result[:gate]}; cores other work kept busy: " +
         [first_run, re_run].map { |measurement| "#{measurement[:cores] || "not measured"} in the #{measurement[:run]}" }.join(", ")
    FileUtils.mkdir_p(File.join(@out_dir, "rerun"))
    File.write(File.join(@out_dir, "rerun", "decisions.jsonl"), JSON.generate("row" => result[:row], "gate" => result[:gate], "decided_by" => deciding[:run],
                                                                            "first_run_cores" => first_run[:cores], "re_run_cores" => re_run[:cores]) + "\n", mode: "a")
  end

  # The cores other work kept busy during the measurement that decided a gate.
  def deciding_cores(result)
    result.fetch(:deciding_cores) { outside_cores(result[:row]) }
  end

  def outside_cores(name, row_dir = nil)
    (@outside_cores || {})[[row_dir || @out_dir, name]]
  end

  # --shard N/M: M is at least 1 and N one of its shards.
  def checked_shard(shard)
    number, count = shard.split("/").map(&:to_i)
    abort "run_tap_latency_lane.rb: --shard #{shard}: N must be from 1 to M" unless number.between?(1, count)
    "#{number}/#{count}"
  end

  # The start of a shard. In a run that is one job, only the first row follows
  # other work on the Mac; every other row follows a probe run. The wait and
  # the warm-up run (measured by no gate) keep it so for every shard.
  def start_shard
    @outside_load = OutsideLoad.new
    puts "shard #{@shard}: #{wait_for_a_settled_mac}"
    return if @shard.start_with?("1/")
    row = @thresholds.fetch("rows").fetch("press")
    warm_up = row.merge("probe" => row.fetch("probe").merge("taps" => WARM_UP_TAPS))
    environment = probe_environment(warm_up, File.join(@out_dir, "warm_up"))
    FileUtils.mkdir_p(environment.fetch("PROBE_OUT"))
    pid = Process.spawn(environment, @probe_path, out: File::NULL, err: File::NULL)
    status = wait_for(pid, Time.now + SETTLED_WAIT_CAP_SECONDS)
    puts "shard #{@shard}: warm-up run of #{WARM_UP_TAPS} taps #{status && status.success? ? "finished" : "did not finish"}"
  end

  def wait_for_a_settled_mac
    started = Time.now
    idle_seconds = 0
    while Time.now - started < SETTLED_WAIT_CAP_SECONDS
      idle = idle_percent
      return "the processors' idle share cannot be read; measuring now" if idle.nil?
      idle_seconds = idle >= SETTLED_IDLE_PERCENT ? idle_seconds + 1 : 0
      return format("the Mac settled after %.0f s (%d%% idle)", Time.now - started, idle) if idle_seconds >= SETTLED_SECONDS
    end
    "the Mac had not settled after #{SETTLED_WAIT_CAP_SECONDS} s; measuring now"
  end

  # The processors' idle share over the next second, from iostat's second
  # report (its first covers the time since the Mac started).
  def idle_percent
    columns = command_output("/usr/sbin/iostat", "-n", "0", "-w", "1", "-c", "2").lines.last.to_s.split
    columns.size >= 3 && columns[2].match?(/\A\d+\z/) ? columns[2].to_i : nil
  end

  # The rows this run measures: every row of thresholds.yml and every effect
  # row, less the reference-only rows no selected effect row is built on;
  # with --only, the named rows and the rows their effect rows are built on.
  def rows_to_run
    all_rows = @thresholds.fetch("rows")
    if @list_of_selected_rows
      unknown = @list_of_selected_rows - all_rows.keys
      abort "run_tap_latency_lane.rb: no row named #{unknown.join(", ")}" unless unknown.empty?
      selected = all_rows.select { |name, _| @list_of_selected_rows.include?(name) }
    elsif @records_baseline
      # A full recording keeps every row's baseline, reference rows included.
      selected = all_rows
    else
      selected = all_rows.reject { |_, row| row["reference_only"] }
    end
    needed = selected.select { |_, row| row["effect"] }.map { |_, row| row.fetch("baseline_row") }
    needed = needed.reject { |name| measured_by_an_earlier_shard?(name) }
    all_rows.select { |name, _| selected.key?(name) || needed.include?(name) }
  end

  # The effect rows the probe registers, as `PROBE_LIST_EFFECT_ROWS=1`
  # prints them.
  def registered_effect_rows
    output = IO.popen({ "PROBE_LIST_EFFECT_ROWS" => "1" }, [@probe_path], err: File::NULL, &:read)
    abort "run_tap_latency_lane.rb: the probe did not list its effect rows (exit #{$?.exitstatus})" unless $?.success?
    JSON.parse(output.lines.last.to_s)
  end

  # One lane row per registered effect, on the row its scenario is built on
  # (`baseline_row`), and a second on the 120-row screen for an effect used
  # in lists. A row inherits its baseline row's known failures, plus any
  # thresholds.yml lists under `effect_rows:` for it.
  def effect_rows(list_of_listings)
    base_rows = @thresholds.fetch("rows")
    overrides = @thresholds.fetch("effect_rows", nil) || {}
    list_of_listings.each_with_object({}) do |listing, rows|
      variants = [[listing.fetch("row_name"), listing.fetch("base_row_name")]]
      if listing.fetch("used_in_lists")
        variants << ["#{listing.fetch("row_name")}_120", "#{listing.fetch("base_row_name")}_120"]
      end
      variants.each do |name, base_name|
        base = base_rows[base_name] or abort "run_tap_latency_lane.rb: #{name} is built on #{base_name}, which thresholds.yml does not define"
        rows[name] = effect_row(name, base_name, base, listing, overrides.fetch(name, nil) || {})
      end
    end
  end

  def effect_row(name, base_name, base, listing, override)
    probe = base.fetch("probe").merge("effect_row" => listing.fetch("row_name"), "hover" => listing.fetch("reacts_to_hover"),
      "watches_effect_states" => listing.fetch("on_tapped_control"),
      "drives_added_view" => listing.fetch("drives_added_view", false))
    if listing.fetch("scenario") == "press"
      # C6c row 62: a row may space its taps further apart (tap_interval_ms).
      interval_ms = listing.fetch("tap_interval_ms", nil) || EFFECT_ROW_INTERVAL_MS
      probe = probe.merge("taps" => EFFECT_ROW_TAPS.fetch(listing.fetch("motion")), "interval_ms" => interval_ms)
    end
    # A loop effect keeps the main run loop turning for as long as it shows,
    # so its clicks land in that motion by design and its cycles start on
    # the fixed clock; any other effect row keeps its base row's `settle:`.
    probe = probe.merge("settle" => false) if listing.fetch("motion") == "loop"
    placement = listing.fetch("target") == "added_view" ? "added to every row" : "on every row's #{listing.fetch("target")} and the tapped one"
    placement += ", the first one acted on with each tap" if listing.fetch("drives_added_view", false)
    {
      "description" => "#{listing.fetch("slug")} (#{listing.fetch("motion")}) #{placement}, #{probe.fetch("rows")}-row screen, " \
                       "#{probe.fetch("taps")} taps every #{probe.fetch("interval_ms")} ms#{listing.fetch("reacts_to_hover") ? ", pointer onto it before each" : ""}",
      "probe" => probe,
      "baseline_row" => base_name,
      "known_failures" => (base.fetch("known_failures", []) + override.fetch("known_failures", [])).uniq,
      # A row may hold a known failure with its own tolerance (thresholds.yml
      # `effect_rows:`), at its own value in the baseline file; the shared
      # tolerance and the base row's value apply otherwise.
      "known_failure_tolerance" => override.fetch("known_failure_tolerance", {}),
      "effect" => listing,
    }
  end

  # Each effect row in *rows* and the row its per-frame cost is compared with.
  def effect_reference_rows(rows)
    rows.select { |_, row| row["effect"] }.map { |name, row| [name, row.fetch("baseline_row")] }.to_h
  end

  def measured_by_an_earlier_shard?(name)
    !@reference_dir.nil? && File.file?(File.join(@reference_dir, name, "rows.txt"))
  end

  # The frame-cost gates of the first pass. An effect row is compared with
  # the reference row this run measured, or else with the one an earlier
  # shard of the same run did (--reference-dir), so every shard shares one
  # measurement of each reference row, as the rows of one job do.
  def first_pass_frame_costs(rows, list_of_measured_rows)
    effect_reference_rows(rows).flat_map do |name, reference_name|
      frame_costs_against(@out_dir, name, reference_name, list_of_measured_rows)
    end
  end

  def frame_costs_against(row_dir, name, reference_name, first_pass_rows)
    if first_pass_rows.include?(reference_name)
      EffectFrameCost.gate_results(row_dir, { name => reference_name }, [name, reference_name], reference_dir: @out_dir)
    elsif measured_by_an_earlier_shard?(reference_name)
      EffectFrameCost.gate_results(row_dir, { name => reference_name }, [name, reference_name], reference_dir: @reference_dir)
    else
      EffectFrameCost.gate_results(row_dir, { name => reference_name }, [name])
    end
  end

  # Gives each crossed gate one event explains one re-run of its row, in
  # OUT/rerun; the gate becomes PARDONED when the re-run does not cross it,
  # and stays FAIL (with the re-run's value) when it does. Returns the
  # pardoned results; `results` is updated in place.
  def pardon_single_event_misses(rows, summaries, results)
    list_of_candidates = results.select { |result| result[:status] == "FAIL" && single_event_miss?(result, summaries.fetch(result[:row])) }
    list_of_pardoned = []
    list_of_candidates.group_by { |result| result[:row] }.each do |name, list_of_crossed|
      puts "re-running #{name}: #{list_of_crossed.map { |result| result[:gate] }.join(", ")} crossed by one event"
      rerun_dir = File.join(@out_dir, "rerun")
      crossed_at_first = results.select { |result| result[:row] == name && result[:status] == "FAIL" }.map { |result| result[:gate] }
      begin
        summary, failure = run_repeated_row(name, rows.fetch(name), rerun_dir)
        again = summary ? (evaluate_gates({ name => rows.fetch(name) }, { name => summary }) + rerun_frame_cost_results(name, rows.fetch(name), rerun_dir, summaries.keys)).to_h { |result| [result[:gate], result] } : {}
      rescue StandardError => error # samples that cannot be read
        summary, failure, again = nil, "the re-run could not be read (#{error.class})", {}
      end
      if summary
        FileUtils.mkdir_p(rerun_dir)
        File.write(File.join(rerun_dir, "#{name}_summary.json"), JSON.pretty_generate(summary))
        newly_crossed = again.values.select { |result| result[:status] == "FAIL" && !crossed_at_first.include?(result[:gate]) }
        newly_crossed.each { |result| puts "re-run of #{name} crossed #{result[:gate]} (#{format_value(result[:measured])}), which held in the first run" }
      end
      # A re-run that lost a tap, hung or started a second action proves
      # nothing about the first run: no gate of the row is pardoned.
      broken = again.values.find { |result| LIST_OF_GATES_NEVER_PARDONED.include?(result[:gate]) && result[:status] == "FAIL" }
      failure ||= "the re-run crossed #{broken[:gate]}" if broken
      list_of_crossed.each do |result|
        second = again[result[:gate]] unless broken
        first_run = { run: "first run", result: result, cores: outside_cores(name) }
        re_run = { run: "re-run", result: second, cores: outside_cores(name, rerun_dir) }
        deciding = deciding_measurement(first_run, re_run)
        result[:deciding_cores] = deciding[:cores]
        note_decision(result, first_run, re_run, deciding)
        if second && second[:status] != "FAIL"
          result[:status] = "PARDONED"
          result[:reason] = "#{format_value(result[:measured])} in the first run, one event over; #{format_value(second[:measured])} in the re-run"
          list_of_pardoned << result
        else
          why = if !second then failure || "the re-run did not measure #{result[:gate]}"
                else "crossed again in the re-run (#{format_value(second[:measured])})"
                end
          result[:reason] = "#{result[:reason]}; not pardoned: #{why}"
        end
      end
    end
    list_of_pardoned
  end

  # The frame-cost gates (effect_frame_cost.rb) of an effect row's re-run,
  # against the reference row of the lane's first pass (*first_pass_rows*
  # names the rows it measured), which is not re-run; none for a row that is
  # not an effect row. A gate the re-run could not measure is left out, so it
  # is not pardoned and is not reported as newly crossed.
  def rerun_frame_cost_results(name, row, rerun_dir, first_pass_rows)
    return [] unless row["effect"]
    frame_costs_against(rerun_dir, name, row.fetch("baseline_row"), first_pass_rows).reject { |result| result[:measured].nil? }
  end

  # True when the gate would hold with one event taken out: one late tap in a
  # share, one missing tap, one stall or one stretch of work longer than a
  # refresh interval in a count, or the worst value of a p95, p50 or mean.
  # Known failures compare with their band.
  def single_event_miss?(result, summary)
    gate = result[:gate]
    return false if LIST_OF_GATES_NEVER_PARDONED.include?(gate)
    allowed = result[:ceiling] || result[:limit]
    return false if allowed.nil? || result[:measured].nil?
    if gate.end_with?("_percent")
      # The press share leaves out taps that waited out a process pause.
      taps = (gate.start_with?("pressed_") ? summary.fetch("press_taps", summary["taps"]) : summary["taps"]).to_i
      return false if taps < 2
      (result[:measured] + 100.0 / taps).round(1) >= allowed
    elsif gate.end_with?("_missing_taps") || LIST_OF_COUNT_GATES.include?(gate)
      result[:measured] - 1 <= allowed
    elsif (samples = summary.dig("gate_samples", gate))
      return false if samples.empty?
      rest = samples.sort[0...-1]
      without = if gate.end_with?("_mean_ms") then TapLatencyAnalysis.mean(rest)
                elsif gate.end_with?("_p50_ms") then TapLatencyAnalysis.stat(rest).fetch("p50", 0.0)
                else TapLatencyAnalysis.stat(rest).fetch("p95", 0.0)
                end
      result[:higher_is_better] ? without >= allowed : without <= allowed
    else
      false
    end
  end

  # Runs every row once into out_dir and prints the measurements table.
  def run_rows(rows, out_dir)
    summaries = {}
    probe_failures = []
    rows.each do |name, row|
      summary, failure = run_repeated_row(name, row, out_dir)
      summaries[name] = summary if summary
      probe_failures << failure if failure
    end
    puts
    puts measurements_table(rows, summaries)
    puts
    puts frame_held_table(rows, summaries)
    puts
    # The deadline of the dropped-frame rule: measured from the display link
    # in every row, never assumed (frame_gate.rb).
    list_of_intervals = summaries.values.map { |summary| summary["refresh_interval_ms"] }.compact
    interval_text = if list_of_intervals.empty?
                      "not measured"
                    elsif list_of_intervals.min == list_of_intervals.max
                      "#{list_of_intervals.min} ms across #{list_of_intervals.size} rows"
                    else
                      "#{list_of_intervals.min} to #{list_of_intervals.max} ms across #{list_of_intervals.size} rows"
                    end
    puts "refresh interval of the display under test: #{interval_text} (display-link median per row)"
    puts
    action_rows = rows.select { |name, _| summaries.dig(name, "work_starts").to_i > 0 }
    unless action_rows.empty?
      puts action_table(action_rows, summaries)
      puts
    end
    revert_rows = rows.select { |name, row| summaries[name] && row.dig("probe", "scenario") == "toggle_failure" }
    unless revert_rows.empty?
      puts revert_table(revert_rows, summaries)
      puts
    end
    update_rows = rows.select { |name, _| summaries.dig(name, "view_on_glass_after_up_ms", "n").to_i > 0 }
    unless update_rows.empty?
      puts update_table(update_rows, summaries)
      puts
    end
    File.write(File.join(out_dir, "lane_summary.json"), JSON.pretty_generate(summaries))
    [summaries, probe_failures]
  end

  # Runs the lane several times and keeps, per gate, the worst value seen, so
  # a known failure that varies from run to run is not baselined at its best.
  def record_baseline(rows)
    list_of_summaries = (1..@baseline_run_count).map do |run_number|
      puts "--- baseline run #{run_number} of #{@baseline_run_count}"
      run_dir = File.join(@out_dir, "run#{run_number}")
      FileUtils.mkdir_p(run_dir)
      summaries, probe_failures = run_rows(rows, run_dir)
      abort_with(EXIT_PROBE_FAILED, probe_failures) unless probe_failures.empty?
      summaries
    end
    write_baseline(list_of_summaries, @baseline_path)
    puts "Baseline (worst of #{@baseline_run_count} runs) written to #{@baseline_path}"
    0
  end

  def abort_with(code, failures)
    failures.each { |failure| puts "probe failed: #{failure}" }
    puts "tap-latency lane: FAIL (probe did not finish)"
    exit(code)
  end

  def probe_environment(row, row_out_dir)
    probe = row.fetch("probe")
    {
      "PROBE_SCENARIO" => probe.fetch("scenario"),
      "PROBE_ROWS" => probe.fetch("rows").to_s,
      "PROBE_TAPS" => probe.fetch("taps").to_s,
      "PROBE_INTERVAL_MS" => probe.fetch("interval_ms").to_s,
      "PROBE_RETAIN" => probe.fetch("retain", 0).to_s,
      "PROBE_SECOND_TAP_MS" => probe.fetch("second_tap_ms", 0).to_s,
      "PROBE_HOLD_MS" => probe.fetch("hold_ms", 80).to_s,
      "PROBE_CHANGED_ROWS" => probe.fetch("changed_rows", probe.fetch("rows")).to_s,
      "PROBE_UPDATE" => probe.fetch("update", "patch"),
      "PROBE_OUT" => row_out_dir,
      "PROBE_EFFECT_ROW" => probe.fetch("effect_row", "").to_s,
      "PROBE_HOVER" => probe.fetch("hover", false) ? "1" : "0",
      "PROBE_SETTLE" => probe.fetch("settle", false) ? "1" : "0",
    }
  end

  # A row with `repeat: N` (the persist soak) runs N times in a row, each in
  # its own folder, and stops at the first run that does not finish; its
  # summary is the last run's, with `runs_completed` added. A baseline
  # recording runs it once.
  def run_repeated_row(name, row, out_dir)
    return run_row(name, row, out_dir) unless row.key?("repeat")
    repeat = @records_baseline ? 1 : row.fetch("repeat")
    summary = nil
    repeat.times do |run_index|
      run_summary, failure = run_row(name, row, out_dir, File.join(name, format("run%02d", run_index + 1)))
      return [nil, "#{failure} (run #{run_index + 1} of #{repeat}; #{run_index} in a row finished before it)"] if failure
      summary = run_summary.merge("runs_completed" => run_index + 1)
    end
    [summary, nil]
  end

  # Runs one probe under a deadline; a hung probe is sampled, then killed.
  def run_row(name, row, out_dir, relative_dir = name)
    row_out_dir = File.join(out_dir, relative_dir)
    label = relative_dir
    FileUtils.rm_rf(row_out_dir) # never analyze a previous run's rows.txt
    FileUtils.mkdir_p(row_out_dir)
    env = probe_environment(row, row_out_dir)
    # On a settle row each cycle may also wait up to the probe's settle cap
    # (SETTLE_CAP_MS in the helper) for the main run loop to settle.
    settle_s = env["PROBE_SETTLE"] == "1" ? SETTLE_CAP_S : 0
    budget = env["PROBE_TAPS"].to_i * (env["PROBE_INTERVAL_MS"].to_f / 1000 + settle_s) + 45
    started = Time.now
    cpu_before = children_cpu_seconds
    pid = Process.spawn(env, @probe_path, out: File.join(row_out_dir, "stdout.txt"), err: File.join(row_out_dir, "stderr.txt"))
    status = wait_for(pid, started + budget) do
      system("/usr/bin/sample", pid.to_s, "2", "-file", File.join(row_out_dir, "hang_sample.txt"), out: File::NULL, err: File::NULL)
    end
    note_outside_cores(out_dir, name, started, cpu_before)
    unless status
      puts format("%-16s killed after %.0f s (hang sample in %s)", label, budget, row_out_dir)
      return [nil, "#{label}: no exit within #{budget.round} s"]
    end
    unless status.success? && File.exist?(File.join(row_out_dir, "rows.txt"))
      puts format("%-16s exit %s", label, status.exitstatus.inspect)
      return [nil, "#{label}: exit #{status.exitstatus.inspect}, see #{row_out_dir}/stderr.txt"]
    end
    analysis = TapLatencyAnalysis.new(row_out_dir, name)
    analysis.write_files
    puts format("%-16s %3d taps in %.1f s", label, analysis.summary["taps"], Time.now - started)
    [analysis.summary, nil]
  end

  # The Pet Tracker story, with the cores other work kept busy beside it.
  def run_pet_tracker
    started = Time.now
    cpu_before = children_cpu_seconds
    results = PetTrackerLatency.run(@pet_tracker, @out_dir)
    puts format("%-16s %3d actions in %.1f s", "pet_tracker", PetTrackerLatency::STORY.size, Time.now - started)
    results
  ensure
    note_outside_cores(@out_dir, "pet_tracker", started, cpu_before)
  end

  # The last run of a repeated row stands, as its summary does.
  def note_outside_cores(out_dir, name, started, cpu_before)
    return unless @outside_load
    (@outside_cores ||= {})[[out_dir, name]] = @outside_load.between(started, Time.now, children_cpu_seconds - cpu_before)
  end

  # What finished child processes used: across one run, the probe.
  def children_cpu_seconds
    times = Process.times
    times.cutime + times.cstime
  end

  # Wake on exit instead of sleeping up to 250 ms after every probe. Only
  # the waiter reaps the child, including after a timeout or failed sample.
  def wait_for(pid, deadline)
    waiter = Process.detach(pid)
    return waiter.value if waiter.join([deadline - Time.now, 0].max)
    begin
      yield if block_given? && waiter.alive?
    ensure
      begin
        Process.kill("KILL", pid) if waiter.alive?
      rescue Errno::ESRCH
        # The probe exited while it was being sampled.
      end
      waiter.join
    end
    nil
  end

  def triple(stat)
    return "n/a" if stat.nil? || stat.empty?
    [stat["p50"], stat["p95"], stat["max"]].map { |value| format_value(value) }.join(" / ")
  end

  def format_value(value)
    return "n/a" if value.nil?
    return value.to_s if value.is_a?(Integer)
    value >= 100 ? value.round.to_s : format("%.1f", value)
  end

  # The MEASUREMENTS.md table: times in ms, p50 / p95 / max.
  def measurements_table(rows, summaries)
    header = ["Row (taps)", "Click waits for the app", "Pressed look committed after click", "Committed within 16 ms", "On glass within 16 ms",
              "Pressed look never appeared", "Pressed look after dispatch", "Action start after mouse-up", "Action start after mouse-up dispatch",
              "First visible change after mouse-up", "Final view after mouse-up",
              "Main-thread stalls > 16 ms (count; p50 / p95 / max)", "Collections (count; pause p50 / p95 / max)", "Refresh interval (ms)", "Dropped frames"]
    lines = ["| #{header.join(" | ")} |", "|#{header.map { "---" }.join("|")}|"]
    rows.each do |name, row|
      summary = summaries[name]
      unless summary
        lines << "| #{name}: #{row["description"]} | #{(["probe did not finish"] * (header.size - 1)).join(" | ")} |"
        next
      end
      taps = summary["taps"]
      stall = summary["stall_ms"]
      stall_text = stall.empty? ? "0" : "#{summary["stall_count"]}; #{triple(stall)}"
      pauses = summary.fetch("process_pause_count", 0)
      stall_text += " (+#{pauses} process pause#{pauses == 1 ? "" : "s"}: #{summary["process_pause_ms"].join(", ")} ms)" if pauses > 0
      paused_taps = summary.fetch("taps_in_process_pause", 0)
      stall_text += " (#{paused_taps} tap#{paused_taps == 1 ? "" : "s"} in a pause)" if paused_taps > 0
      press_taps = summary.fetch("press_taps", taps)
      in_pause = taps - press_taps
      press_note = in_pause > 0 ? " (+#{in_pause} in a pause)" : ""
      held = summary.fetch("frame_held_taps", 0)
      press_note += " (#{held} frame-held)" if held > 0
      pause = summary["gc_pause_ms"]
      gc_text = pause.empty? ? "0" : "#{summary["gc_collections"]}; #{triple(pause)}"
      cells = [
        "#{name}: #{row["description"]} (#{taps})", triple(summary["input_queue_ms"]), triple(summary["press_pixels_from_post_ms"]),
        "#{summary["pressed_within_16ms_taps"]} of #{press_taps}#{press_note}", "#{summary["pressed_on_glass_within_16ms_taps"]} of #{press_taps}#{press_note}",
        summary["pressed_missing_taps"], triple(summary["press_pixels_from_dispatch_ms"]), triple(summary["action_start_after_up_ms"]),
        format_value(summary["action_start_from_dispatch_p95_ms"]) + " (p95)", triple(summary["first_change_after_up_ms"]),
        triple(summary["final_view_after_up_ms"]), stall_text, gc_text, format_value(summary["refresh_interval_ms"]), format_value(summary["dropped_frames"]),
      ]
      lines << "| #{cells.join(" | ")} |"
    end
    lines.join("\n")
  end

  # Frame-held clicks (tap_latency_analysis.rb, README "Frame-held clicks"):
  # reported here, never gated. The press gates above measure each of these
  # clicks less its hold, so any delay the app adds still fails them.
  def frame_held_table(rows, summaries)
    held_rows = rows.keys.select { |name| summaries.dig(name, "frame_held_taps").to_i + summaries.dig(name, "frame_held_mouse_ups").to_i > 0 }
    total = held_rows.sum { |name| summaries[name]["frame_held_taps"].to_i }
    ups = held_rows.sum { |name| summaries[name]["frame_held_mouse_ups"].to_i }
    title = "frame-held clicks (macOS's update cycle held the click in AppKit's queue for the next frame; reported, not gated): " \
            "#{total} mouse-down#{total == 1 ? "" : "s"} and #{ups} mouse-up#{ups == 1 ? "" : "s"} in #{held_rows.size} row#{held_rows.size == 1 ? "" : "s"}"
    return title if held_rows.empty?
    header = ["Row", "Frame-held mouse-downs", "Hold in AppKit's queue (ms; p50 / p95 / max)", "Each mouse-down: tap (hold, pressed look after dispatch, ms)",
              "Frame-held mouse-ups", "Mouse-up hold (ms; p50 / p95 / max)"]
    lines = [title, "", "| #{header.join(" | ")} |", "|#{header.map { "---" }.join("|")}|"]
    held_rows.each do |name|
      summary = summaries[name]
      clicks = summary.fetch("frame_held_clicks", []).map do |click|
        "#{click["tap"]} (#{format_value(click["hold_ms"])}, #{format_value(click["pressed_from_dispatch_ms"])})"
      end
      lines << "| #{name} | #{summary["frame_held_taps"]} of #{summary.fetch("press_taps", summary["taps"])} | " \
               "#{triple(summary["frame_hold_ms"])} | #{clicks.join(", ")} | #{summary["frame_held_mouse_ups"].to_i} | #{triple(summary["mouseup_frame_hold_ms"])} |"
    end
    lines.join("\n")
  end

  # The gates that apply to a row: every gate, less the ones whose `rows:`
  # list leaves it out (the action gates apply to the action rows only); an
  # effect row takes the gates of the row it is built on. A gate with
  # `probe_flag:` applies only to rows whose probe sets that flag (`hover`).
  def gates_for_row(name)
    base_name = baseline_row_name(name)
    probe = @thresholds.dig("rows", name, "probe") || {}
    @thresholds.fetch("gates").select do |_metric, rule|
      in_rows = rule["rows"].nil? || rule["rows"].include?(name) || rule["rows"].include?(base_name)
      flagged = rule["probe_flag"].nil? || probe[rule["probe_flag"]]
      in_rows && flagged
    end
  end

  # The row whose baseline an effect row is compared with; a row of
  # thresholds.yml is its own.
  def baseline_row_name(name)
    @thresholds.dig("rows", name, "baseline_row") || name
  end

  # Rows whose button runs an `action:` off the main thread: the busy look
  # after touch-up and the result after the work, times in ms, p50 / p95 / max.
  def action_table(rows, summaries)
    header = ["Row (taps)", "Busy look after touch-up", "Busy within 120 ms", "Busy after mouse-up dispatch",
              "Result after the work finished", "Result within 50 ms", "Actions started", "Main-thread stalls > 16 ms"]
    lines = ["| #{header.join(" | ")} |", "|#{header.map { "---" }.join("|")}|"]
    rows.each do |name, row|
      summary = summaries[name]
      taps = summary["taps"]
      cells = [
        "#{name}: #{row["description"]} (#{taps})", triple(summary["busy_after_up_ms"]),
        "#{summary["busy_within_120ms_taps"]} of #{taps}", triple(summary["busy_after_up_dispatch_ms"]),
        triple(summary["result_after_work_ms"]), "#{summary["result_within_50ms_taps"]} of #{taps}",
        summary["work_starts"], summary["stall_count"],
      ]
      lines << "| #{cells.join(" | ")} |"
    end
    lines.join("\n")
  end

  # The toggle_failure row: the error color and the knob's slide back after
  # the failed work, in ms from the end of the work (on glass), p50 / p95 /
  # max.
  def revert_table(rows, summaries)
    header = ["Row (taps)", "Error color after the work", "Knob started back after the work", "Knob settled after the work",
              "Knob slide", "No error color", "Knob never moved", "Main-thread stalls > 16 ms"]
    lines = ["| #{header.join(" | ")} |", "|#{header.map { "---" }.join("|")}|"]
    rows.each do |name, row|
      summary = summaries[name]
      cells = [
        "#{name}: #{row["description"]} (#{summary["taps"]})", triple(summary["error_visible_after_work_ms"]),
        triple(summary["revert_visible_after_work_ms"]), triple(summary["revert_settled_after_work_ms"]),
        triple(summary["revert_motion_ms"]), summary["error_missing_taps"], summary["revert_missing_taps"], summary["stall_count"],
      ]
      lines << "| #{cells.join(" | ")} |"
    end
    lines.join("\n")
  end

  # Rows whose tap changes the screen (phase 2, patch instead of rebuild):
  # the changed view on glass after touch-up and the main-thread time to
  # apply the change, in ms, p50 / p95 / max.
  def update_table(rows, summaries)
    header = ["Row (taps)", "View after the tap, on glass after touch-up", "On glass within 33 ms", "View never appeared",
              "Main-thread time to apply the change", "Main-thread stalls > 16 ms"]
    lines = ["| #{header.join(" | ")} |", "|#{header.map { "---" }.join("|")}|"]
    rows.each do |name, row|
      summary = summaries[name]
      taps = summary["taps"]
      within = (summary["view_on_glass_within_33ms_percent"] * taps / 100.0).round
      cells = [
        "#{name}: #{row["description"]} (#{taps})", triple(summary["view_on_glass_after_up_ms"]),
        "#{within} of #{taps}", summary["view_missing_taps"], triple(summary["apply_ms"]), summary["stall_count"],
      ]
      lines << "| #{cells.join(" | ")} |"
    end
    lines.join("\n")
  end

  def baseline
    @baseline ||= File.exist?(@baseline_path) ? JSON.parse(File.read(@baseline_path)) : { "rows" => {} }
  end

  # Three kinds of gate (thresholds.yml):
  #   contract     at_least / at_most; a known failure stays green while it is
  #                no worse than baseline + tolerance
  #   reported     contract gates marked report_while_known: while the row is a
  #                known failure the value is reported, not banded; once it
  #                passes, the mark comes off and the gate is hard
  #   regression   regression: true; never a known failure, always compared
  #                with the row's baseline + tolerance, so a slower tap fails
  #                even when the row meets the contract
  def evaluate_gates(rows, summaries)
    tolerances = @thresholds.fetch("tolerance")
    rows.flat_map do |name, row|
      summary = summaries[name] or next []
      known_failures = row.fetch("known_failures", [])
      # Every planned tap must reach the handler; a tap that never fires would
      # otherwise drop out of every per-tap gate.
      planned_taps = row.fetch("probe").fetch("taps")
      taps_result = { row: name, gate: "taps_analyzed", limit: planned_taps, measured: summary["taps"], higher_is_better: true,
                      status: summary["taps"] >= planned_taps ? "PASS" : "FAIL",
                      reason: "only #{summary["taps"]} of #{planned_taps} planned taps reached the handler" }
      row_results = [taps_result]
      second_tap_ms = row.fetch("probe").fetch("second_tap_ms", 0)
      if second_tap_ms > 0
        # Each cycle clicks twice (clicks 1 and 2, 3 and 4, ...); only its
        # first click may start an action. Counted per click, so a lost first
        # click cannot hide a second click that started work.
        extra = summary.fetch("clicks_that_started_work", []).count(&:even?)
        row_results << { row: name, gate: "extra_actions_started", limit: 0, measured: extra, higher_is_better: false,
                         status: extra.zero? ? "PASS" : "FAIL", reason: "#{extra} second taps started a second action" }
      end
      if (repeat = row["repeat"]) && !@records_baseline
        completed = summary.fetch("runs_completed", 0)
        row_results << { row: name, gate: "runs_completed", limit: repeat, measured: completed, higher_is_better: true,
                         status: completed >= repeat ? "PASS" : "FAIL", reason: "only #{completed} of #{repeat} runs finished" }
      end
      row_results + gates_for_row(name).map do |metric, rule|
        # A gate on a measure the row may not produce (an effect that starts
        # no motion) applies only when there is a value.
        measured = rule["when_measured"] ? summary[metric] : summary.fetch(metric)
        next nil if measured.nil?
        if rule["regression"]
          next evaluate_regression(name, metric, measured, tolerances.fetch(metric), known_failures,
                                   row.fetch("known_failure_tolerance", {})[metric])
        end
        higher_is_better = rule.key?("at_least")
        limit = higher_is_better ? rule["at_least"] : rule["at_most"]
        passes = higher_is_better ? measured >= limit : measured <= limit
        result = { row: name, gate: metric, limit: limit, measured: measured, higher_is_better: higher_is_better }
        if known_failures.include?(metric)
          # A gate the row holds with its own tolerance (thresholds.yml
          # `effect_rows:`, known_failure_tolerance) is held at the row's own
          # value in the host's baseline file, not its base row's.
          held_name = row.fetch("known_failure_tolerance", {}).key?(metric) ? name : baseline_row_name(name)
          baseline_value = baseline.dig("rows", held_name, metric)
          if baseline_value.nil?
            result.merge(status: "FAIL", reason: "known failure has no baseline value in baseline.json")
          elsif passes
            result.merge(status: "NOW PASSES", baseline: baseline_value)
          elsif rule["report_while_known"] && !row.fetch("known_failure_tolerance", {}).key?(metric)
            # A row that holds the gate with its own tolerance fails when
            # it gets worse; otherwise a report-while-known gate only reports.
            result.merge(status: "KNOWN FAIL", baseline: baseline_value, reason: "reported while known")
          else
            tolerance = row.fetch("known_failure_tolerance", {})[metric] || tolerances.fetch(metric)
            slack = [baseline_value.abs * tolerance.fetch("relative"), tolerance.fetch("absolute")].max
            ceiling = higher_is_better ? baseline_value - slack : baseline_value + slack
            regressed = higher_is_better ? measured < ceiling : measured > ceiling
            result.merge(status: regressed ? "FAIL" : "KNOWN FAIL", baseline: baseline_value, ceiling: ceiling,
                         reason: "worse than the baseline #{format_value(baseline_value)} (allowed #{higher_is_better ? ">=" : "<="} #{format_value(ceiling.round(2))})")
          end
        else
          result.merge(status: passes ? "PASS" : "FAIL",
                       reason: "gate is #{higher_is_better ? ">=" : "<="} #{format_value(limit)}")
        end
      end.compact
    end
  end
  
  # A row that holds a regression gate with its own tolerance (thresholds.yml
  # `effect_rows:` known_failure_tolerance, Seth's floor rule) may also reach
  # its own value in the host's baseline file plus that tolerance: the gate
  # fails only past both that and the base row's band.
  def evaluate_regression(name, metric, measured, tolerance, known_failures, held_tolerance = nil)
    result = { row: name, gate: metric, measured: measured, higher_is_better: false, regression: true }
    if known_failures.include?(metric)
      return result.merge(status: "FAIL", reason: "a regression gate cannot be a known failure (thresholds.yml)")
    end
    baseline_value = baseline.dig("rows", baseline_row_name(name), metric)
    return result.merge(status: "FAIL", reason: "regression gate has no baseline value in baseline.json") if baseline_value.nil?
    ceiling = baseline_value + [baseline_value.abs * tolerance.fetch("relative"), tolerance.fetch("absolute")].max
    if held_tolerance
      held_value = baseline.dig("rows", name, metric)
      return result.merge(status: "FAIL", reason: "held regression gate has no value of its own in baseline.json") if held_value.nil?
      held_ceiling = held_value + [held_value.abs * held_tolerance.fetch("relative"), held_tolerance.fetch("absolute")].max
      if held_ceiling > ceiling
        baseline_value = held_value
        ceiling = held_ceiling
      end
    end
    result.merge(status: measured <= ceiling ? "PASS" : "FAIL", baseline: baseline_value, ceiling: ceiling, limit: ceiling,
                 reason: "slower than the baseline #{format_value(baseline_value)} (allowed <= #{format_value(ceiling.round(2))})")
  end
  
  def gate_table(results)
    header = ["Row", "Gate", "Limit", "Measured", "Baseline", "Allowed while known", "Status"]
    lines = ["| #{header.join(" | ")} |", "|#{header.map { "---" }.join("|")}|"]
    results.each do |result|
      comparison = result[:higher_is_better] ? ">=" : "<="
      lines << "| #{result[:row]} | #{GATE_LABELS.fetch(result[:gate], result[:gate])} | #{comparison} #{format_value(result[:limit])} | " \
               "#{format_value(result[:measured])} | #{format_value(result[:baseline])} | " \
               "#{result[:ceiling] ? "#{comparison} #{format_value(result[:ceiling].round(2))}" : ""} | #{result[:status]} |"
    end
    lines.join("\n")
  end

  def command_output(*command)
    IO.popen(command, err: File::NULL, &:read).to_s.strip
  rescue SystemCallError
    ""
  end

  def machine_description
    memory_gb = command_output("/usr/sbin/sysctl", "-n", "hw.memsize").to_i / (1024**3)
    {
      "model" => command_output("/usr/sbin/sysctl", "-n", "hw.model"),
      "chip" => command_output("/usr/sbin/sysctl", "-n", "machdep.cpu.brand_string"),
      "cores" => command_output("/usr/sbin/sysctl", "-n", "hw.ncpu").to_i,
      "memory_gb" => memory_gb,
      "macos" => "#{command_output("/usr/bin/sw_vers", "-productVersion")} (#{command_output("/usr/bin/sw_vers", "-buildVersion")})",
    }
  end

  # The compiler package that crystal-alpha resolves to, read from its Cellar
  # path (e.g. agent-crystal 1.22.3-incremental-6).
  def compiler_package(compiler)
    path = command_output("/usr/bin/which", compiler)
    return "" if path.empty?
    cellar_parts = File.realpath(path).split("/Cellar/").last.to_s.split("/")
    cellar_parts.size >= 2 ? "#{cellar_parts[0]} #{cellar_parts[1]}" : ""
  rescue SystemCallError
    ""
  end

  # *recording* (a document of selected rows) laid over the *existing*
  # baseline: the existing header stays, the recorded rows replace theirs,
  # and `rows_recorded_at` names each recorded row's date, commit and runs.
  def merge_into_baseline(existing, recording)
    provenance = recording.slice("recorded_on", "asset_pipeline_commit", "runs")
    recorded_at = recording["rows"].keys.map { |name| [name, provenance] }.to_h
    existing.merge(
      "rows" => existing.fetch("rows", {}).merge(recording["rows"]),
      "rows_recorded_at" => existing.fetch("rows_recorded_at", {}).merge(recorded_at),
    )
  end

  # Per row and gate, the worst value across the given runs.
  def write_baseline(list_of_summaries, path)
    compiler = ENV.fetch("LATENCY_CRYSTAL", "crystal-alpha")
    # Effect rows are compared with the rows they are built on, so they
    # need no entry of their own.
    row_names = list_of_summaries.map(&:keys).flatten.uniq.reject { |name| @thresholds.dig("rows", name, "effect") }
    rows = row_names.map do |name|
      values = gates_for_row(name).map do |metric, rule|
        measured = list_of_summaries.map { |summaries| summaries.dig(name, metric) }.compact
        [metric, rule.key?("at_least") ? measured.min : measured.max]
      end
      [name, values.to_h]
    end.to_h
    document = {
      "recorded_on" => Time.now.utc.iso8601,
      "machine" => machine_description,
      "compiler" => command_output(compiler, "--version").lines.first.to_s.strip,
      "compiler_package" => compiler_package(compiler),
      "asset_pipeline_commit" => ENV.fetch("LATENCY_SOURCE_COMMIT") { command_output("git", "-C", LANE_DIR, "rev-parse", "HEAD") },
      "runs" => list_of_summaries.size,
      "note" => "Recorded by `make record-latency-baseline-macos`: per row and gate, the worst value of the runs. Full summaries are in each run's lane_summary.json.",
      "rows" => rows,
    }
    # A recording of selected rows (--only) keeps the file's header and
    # every other row's entry, and notes where the new rows came from under
    # `rows_recorded_at`.
    if @list_of_selected_rows && path == @baseline_path && File.exist?(path)
      document = merge_into_baseline(JSON.parse(File.read(path)), document)
    end
    File.write(path, JSON.pretty_generate(document) + "\n")
  end
end

exit(RunTapLatencyLane.new(ARGV).perform) if $PROGRAM_NAME == __FILE__
