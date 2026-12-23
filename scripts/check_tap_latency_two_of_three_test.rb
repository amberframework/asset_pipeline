# Unit tests for the 2-of-3 rule (Seth's ruling of 2026-12-05): a pull
# request head runs the lane up to three times, run 2 only after run 1 fails,
# run 3 only when runs 1 and 2 disagree on a gate, and a gate fails the
# commit only when it failed in two runs. Standard library only:
#
#   /usr/bin/ruby scripts/check_tap_latency_two_of_three_test.rb
require "minitest/autorun"
require "tmpdir"
require_relative "check_tap_latency_for_open_branches"

class CheckTapLatencyTwoOfThreeTest < Minitest::Test
  SHA = "a" * 40
  ROWS = "rows run: press,rerender,toggle\n"

  def setup
    @work = Dir.mktmpdir
    FileUtils.mkdir_p(%w[logs state investigations].map { |name| File.join(@work, name) })
    @poster = CheckTapLatencyForOpenBranches.new(["--work", @work, "--host", "m4-mini-02"])
    @statuses = []
    @comments = []
    @table_comments = []
    @starts = 0
    @head = SHA
    wire(@poster)
  end

  def teardown
    FileUtils.rm_rf(@work)
  end

  # Stubs everything around the lane; the lane's outputs come from @outputs,
  # one per run, and apply_pardon_history is the real one.
  def wire(poster)
    test = self
    work = @work
    poster.define_singleton_method(:already_reported?) { |_sha| false }
    poster.define_singleton_method(:list_of_changed_paths) { |_candidate| ["src/ui/native/button.cr"] }
    poster.define_singleton_method(:touches_native_ui?) { |_paths| true }
    poster.define_singleton_method(:last_measured_main_sha) { nil }
    poster.define_singleton_method(:lane_waits_for_unpausable_job) { false }
    poster.define_singleton_method(:lane_pool_path) { "/stand-in/cluster-pool" }
    poster.define_singleton_method(:pool_jobs_waiting?) { false }
    poster.define_singleton_method(:start_run) do |label|
      test.instance_variable_set(:@starts, test.instance_variable_get(:@starts) + 1)
      @run_id = "#{label}-#{test.instance_variable_get(:@starts)}"
      @checkout_dir = File.join(work, "lanes", @run_id, "checkout")
      @lane_tmp = File.join(work, "lanes", @run_id, "tmp")
      FileUtils.mkdir_p([@checkout_dir, @lane_tmp])
    end
    poster.define_singleton_method(:finish_run) { @run_id = nil }
    poster.define_singleton_method(:prepare_probe) { |_sha| nil }
    poster.define_singleton_method(:toolchain_id) { "f" * 64 }
    poster.define_singleton_method(:select_rows) { |_sha, _candidate, _paths| TapLatencyRowSelection.new(nil, head: nil, base: nil).perform }
    poster.define_singleton_method(:prepare_checkout) do |_sha, fetch: true|
      test.instance_variable_get(:@events) << [:checkout, fetch]
      FileUtils.mkdir_p(File.join(@checkout_dir, "spec/native_macos/latency"))
      File.write(File.join(@checkout_dir, "spec/native_macos/latency/thresholds.yml"), "rows: {}\n")
    end
    poster.define_singleton_method(:resolve_baseline) do |_paths|
      copy = File.join(@lane_tmp, "baseline.m4-mini-02.json")
      File.write(copy, "{\"from\": \"main\"}\n")
      [copy, "baseline.m4-mini-02.json from main at 0123456789ab"]
    end
    poster.define_singleton_method(:claim) { |_sha| true }
    poster.define_singleton_method(:paths_against_main) { |_candidate, paths| paths }
    poster.define_singleton_method(:still_the_head?) { |_candidate| test.instance_variable_get(:@head) == SHA }
    poster.define_singleton_method(:post_status) do |sha, state, description, note = ""|
      test.instance_variable_get(:@statuses) << [sha, state, description, note]
      test.instance_variable_get(:@events) << [:status, state]
    end
    poster.define_singleton_method(:run_lane) do |_sha|
      test.instance_variable_get(:@baselines) << File.read(@baseline_override) if @baseline_override
      output = test.instance_variable_get(:@outputs).shift || raise("no lane output left for run #{@run_number}")
      File.write(File.join(@log_dir, lane_log_name(SHA, @run_number)), output)
      verdict = output.lines.reverse.find { |line| line.start_with?("tap-latency lane:") }.to_s.strip
      return ["error", "the lane did not finish", "", output] if verdict.empty?
      state = verdict.start_with?("tap-latency lane: PASS") ? "success" : "failure"
      tables = output.lines.select { |line| line.start_with?("|", "gate crossed:", "pardoned:") }.join
      [state, verdict, tables, output, output.include?("rows run:")]
    end
    poster.define_singleton_method(:comment_tables) do |*arguments|
      test.instance_variable_get(:@table_comments) << arguments
    end
    poster.define_singleton_method(:github_post) do |path, body|
      test.instance_variable_get(:@comments) << [path, body["body"]]
    end
    @baselines = []
    @events = []
  end

  def pass(pardoned = [])
    pardon_lines = pardoned.map { |row| "pardoned: #{row} / stall_count: 1 in the first run, one event over; 0 in the re-run\n" }
    "| press | ok |\n#{pardon_lines.join}#{ROWS}tap-latency lane: PASS (90 gates; 0 known failures held at baseline)\n"
  end

  def failed_run(*gates)
    crossed = gates.map { |gate| "gate crossed: #{gate}: measured 2, gate is <= 1; not pardoned: crossed again in the re-run (2)\n" }
    "| press | crossed |\n#{ROWS}#{crossed.join}tap-latency lane: FAIL (#{gates.size} of 90 gates crossed)\n"
  end

  def check(pull_number = 56)
    @poster.send(:check_and_report, { sha: SHA, pull_number: pull_number, base_ref: "main" })
  end

  def final_status
    @statuses.last
  end

  def history
    JSON.parse(File.read(File.join(@work, "state", "pardon_history.json")))
  end

  def test_pool_queue_yields_between_both_retries_without_losing_a_run
    @outputs = [failed_run("press / stall_count"), pass, pass]
    events = []
    waiting = [true, true, false, true, false]
    @poster.define_singleton_method(:pool_jobs_waiting?) do
      events << [:queue, @run_number]
      waiting.shift
    end
    @poster.define_singleton_method(:sleep) { |_seconds| events << [:yield, @run_number] }
    check
    assert_equal [[:queue, 2], [:yield, 2], [:queue, 2], [:yield, 2], [:queue, 2],
                  [:queue, 3], [:yield, 3], [:queue, 3]], events
    assert_equal 3, @starts
    assert_equal [nil, 2, 3], history.fetch("press").map { |entry| entry["run"] }
    assert_equal 1, @baselines.uniq.size
    assert_equal "success", final_status[1]
    assert_includes final_status[2], "run 1 FAIL 1, run 2 PASS, run 3 PASS"
  end

  def test_pool_queue_rechecks_the_head_after_yielding_before_run_two
    @outputs = [failed_run("press / stall_count"), pass, pass]
    waiting = [true, false]
    @poster.define_singleton_method(:pool_jobs_waiting?) { waiting.shift }
    test = self
    @poster.define_singleton_method(:sleep) { |_seconds| test.instance_variable_set(:@head, "b" * 40) }
    check
    assert_equal 1, @starts
    assert_equal "success", final_status[1]
    assert_includes final_status[2], "Superseded by a newer head; no verdict"
  end

  def test_pool_queue_clear_at_zero_seconds_retries_without_sleeping
    @outputs = [failed_run("press / stall_count"), pass, pass]
    events = []
    @poster.define_singleton_method(:pool_jobs_waiting?) do
      events << [:queue, @run_number]
      false
    end
    @poster.define_singleton_method(:sleep) { |_seconds| events << [:yield, @run_number] }
    Process.stub(:clock_gettime, ->(_clock) { 0 }) { check }
    assert_equal [[:queue, 2], [:queue, 3]], events
    assert_equal 3, @starts
    assert_equal "success", final_status[1]
  end

  def test_pool_queue_clearing_one_second_before_the_wait_limit_finishes_the_retry
    @outputs = [failed_run("press / stall_count"), pass, pass]
    elapsed = 0
    waiting = [true, true, false, false]
    events = []
    @poster.define_singleton_method(:pool_jobs_waiting?) do
      events << [:queue, @run_number, elapsed]
      waiting.shift
    end
    @poster.define_singleton_method(:sleep) do |_seconds|
      events << [:yield, @run_number, elapsed]
      # Hold the clock at the last valid second for both the busy and clear polls.
      elapsed = CheckTapLatencyForOpenBranches::POOL_YIELD_LIMIT_SECONDS - 1
    end
    Process.stub(:clock_gettime, ->(_clock) { elapsed }) { check }
    assert_equal [[:queue, 2, 0], [:yield, 2, 0], [:queue, 2, 7199], [:yield, 2, 7199],
                  [:queue, 2, 7199], [:queue, 3, 7199]], events
    assert_equal 3, @starts
    assert_equal "success", final_status[1]
  end

  def test_pool_queue_at_the_wait_limit_keeps_the_claim_and_reports_an_error
    @outputs = [failed_run("press / stall_count"), pass, pass]
    @poster.define_singleton_method(:pool_jobs_waiting?) { true }
    elapsed = 0
    @poster.define_singleton_method(:sleep) { |seconds| elapsed += seconds }
    Process.stub(:clock_gettime, ->(_clock) { elapsed }) { check }
    assert_equal 7200, elapsed
    assert_equal 1, @starts
    assert_equal ["pending", "Yielding to other jobs before run 2"], @statuses[-2][1..2]
    assert_equal "error", final_status[1]
    assert_includes File.read(File.join(@work, "logs/status_check.log")), "CheckRefused: Mac still busy after yielding for 2 hours"
  end

  def test_a_first_run_that_passes_is_the_only_run
    @outputs = [pass]
    check
    assert_equal 1, @starts
    assert_equal "success", final_status[1]
    assert_equal "tap-latency lane: PASS (90 gates; 0 known failures held at baseline)", final_status[2]
    assert_equal 1, @table_comments.size
    assert_empty @comments
  end

  def test_the_same_gates_failing_twice_fail_after_two_runs
    @outputs = [failed_run("press / stall_count"), failed_run("press / stall_count")]
    check
    assert_equal 2, @starts
    assert_equal "failure", final_status[1]
    assert_includes final_status[2], "FAIL by the 2-of-3 rule (1 gate failed in 2 of 2 runs: press / stall_count; run 1 FAIL 1, run 2 FAIL 1)"
    assert_includes @comments.last.last, "| `press / stall_count` | failed | failed | 2 of 2 (fails) |"
  end

  def test_a_miss_in_one_run_of_three_passes
    @outputs = [failed_run("press / stall_count"), pass, pass]
    check
    assert_equal 3, @starts
    assert_equal "success", final_status[1]
    assert_includes final_status[2], "PASS by the 2-of-3 rule (run 1 FAIL 1, run 2 PASS, run 3 PASS; no gate failed in 2 runs)"
    body = @comments.last.last
    assert_includes body, "| `press / stall_count` | failed | held | held | 1 of 3 |"
    assert_includes body, "**Run 1** (log `logs/#{SHA}.lane.log` on m4-mini-02): tap-latency lane: FAIL (1 of 90 gates crossed)"
    assert_includes body, "- gate crossed: press / stall_count: measured 2"
    assert_includes body, "**Run 3** (log `logs/#{SHA}.run3.lane.log` on m4-mini-02)"
  end

  def test_a_gate_fails_only_when_two_runs_fail_it
    @outputs = [failed_run("press / stall_count"), failed_run("toggle / p95_ms"), failed_run("press / stall_count")]
    check
    assert_equal 3, @starts
    assert_equal "failure", final_status[1]
    assert_includes final_status[2], "1 gate failed in 2 of 3 runs: press / stall_count;"
    refute_includes final_status[2], "toggle / p95_ms;"
  end

  def test_a_real_slowdown_fails_every_run_and_the_commit
    @outputs = [failed_run("press / p95_ms", "toggle / stall_count"), failed_run("press / p95_ms")]
    check
    # press / p95_ms failed in runs 1 and 2: run 3 cannot change the verdict.
    assert_equal 2, @starts
    assert_equal "failure", final_status[1]
    assert_includes final_status[2], "1 gate failed in 2 of 2 runs: press / p95_ms;"
    assert_includes final_status[2], "press / p95_ms"
  end

  def test_runs_that_agree_on_every_gate_need_no_third_run
    @outputs = [failed_run("press / stall_count", "toggle / p95_ms"), failed_run("toggle / p95_ms", "press / stall_count")]
    check
    assert_equal 2, @starts
    assert_includes final_status[2], "2 gates failed in 2 of 2 runs"
  end

  def test_release_heads_keep_pardons_without_counting_them_as_main
    @poster.define_singleton_method(:release_head) { |candidate| candidate[:sha] }
    @outputs = [pass(["toggle"]), pass(["toggle"]), pass(["toggle"]), failed_run("effect_01 / stall_count")]
    4.times { @poster.send(:check_and_report, { sha: SHA, pull_number: nil, release_branch: "release/1" }) }
    assert_equal 4, @starts
    assert_equal ["release/1"] * 4, history.fetch("toggle").map { |entry| entry["branch"] }
    assert_equal 3, history.fetch("toggle").count { |entry| entry["pardoned"] }
    record = JSON.parse(File.read(File.join(@work, "state", "investigations.json"))).fetch("toggle")
    assert_empty @poster.send(:list_of_main_runs, record)
    refute File.exist?(File.join(@work, "state", "effect_regressions_on_main.jsonl"))
    assert_empty @comments
    assert_empty @table_comments
  end

  def test_main_runs_once
    @outputs = [failed_run("press / stall_count")]
    check(nil)
    assert_equal 1, @starts
    assert_equal "failure", final_status[1]
    assert_equal "tap-latency lane: FAIL (1 of 90 gates crossed)", final_status[2]
    assert_empty @comments
  end

  def test_each_run_gets_fresh_folders_the_same_baseline_and_a_pending_status
    @outputs = [failed_run("press / stall_count"), pass, pass]
    check
    assert_equal ["{\"from\": \"main\"}\n"] * 3, @baselines
    pending = @statuses.select { |status| status[1] == "pending" }.map { |status| status[2] }
    assert_includes pending, "Run 2 of up to 3 (a gate fails only in 2 runs); run 1 FAIL 1"
    assert_includes pending, "Run 3 of up to 3 (a gate fails only in 2 runs); run 1 FAIL 1, run 2 PASS"
    assert File.file?(File.join(@work, "logs", "#{SHA}.run2.lane.log"))
  end

  def test_runs_two_and_three_post_pending_before_any_git_work_and_reuse_the_fetched_commit
    @outputs = [failed_run("press / stall_count"), pass, pass]
    check
    checkouts = @events.each_index.select { |index| @events[index].first == :checkout }
    assert_equal [true, false, false], checkouts.map { |index| @events[index].last }
    checkouts.drop(1).each { |index| assert_equal [:status, "pending"], @events[index - 1] }
  end

  def test_every_run_counts_on_its_own_in_the_pardon_history
    @outputs = [failed_run("press / stall_count"), pass(["toggle"]), pass]
    check
    entries = history.fetch("toggle")
    assert_equal 3, entries.size
    assert_equal [nil, 2, 3], entries.map { |entry| entry["run"] }
    assert_equal [false, true, false], entries.map { |entry| entry["pardoned"] }
  end

  def test_a_refused_pardon_is_a_gate_of_its_own
    3.times { @poster.send(:apply_pardon_history, "b" * 40, 50, "success", "tap-latency lane: PASS", pass(["toggle"])) }
    5.times { @poster.send(:apply_pardon_history, "c" * 40, 50, "success", "tap-latency lane: PASS", pass) }
    # toggle has 3 pardons in its last 8 runs: one more is refused in run 1.
    @outputs = [pass(["toggle"]), pass, pass]
    check
    assert_equal 3, @starts
    assert_equal "success", final_status[1]
    assert_includes @comments.last.last, "| `toggle / pardon refused` | failed | held | held | 1 of 3 |"
  end

  # A head replaced between runs ends the series with a final neutral status
  # (success, marked superseded): no verdict, and the check reaches an end.
  def test_a_new_head_ends_the_series_without_a_verdict
    @outputs = [failed_run("press / stall_count")]
    @head = "f" * 40
    check
    assert_equal 1, @starts
    assert_equal "success", final_status[1]
    assert_includes final_status[2], "Superseded by a newer head; no verdict: run 2 did not run (run 1 FAIL 1)"
    assert_equal "", final_status[3]
  end

  def test_a_run_that_breaks_ends_the_series_with_an_error
    @outputs = [failed_run("press / stall_count"), "make: *** [test-latency-macos] Error 2\n"]
    check
    assert_equal 2, @starts
    assert_equal "error", final_status[1]
    assert_includes final_status[2], "run 2: the lane did not finish (run 1 FAIL 1, run 2 ERROR)"
  end

  # A run that stopped early says nothing of the gates it never reached.
  def test_the_tally_calls_a_gate_held_only_in_a_run_of_every_row
    runs = [["failure", ["gc / stall_count"], true], ["failure", [CheckTapLatencyForOpenBranches::NO_GATE_LINE], false], ["success", [], true], ["error", [], false]]
    runs = runs.each_with_index.map { |(state, failing, complete), index| { number: index + 1, state: state, verdict: "", tables: "", tracked: [], failing: failing, every_row_has_a_verdict: complete } }
    @poster.singleton_class.send(:remove_method, :comment_runs) if @poster.singleton_methods.include?(:comment_runs)
    body = nil
    @poster.define_singleton_method(:github_post) { |_path, posted| body = posted["body"] }
    @poster.send(:comment_runs, 56, SHA, "verdict", runs, [])
    assert_includes body, "| `gc / stall_count` | failed | no result | held | no result | 1 of 4 |"
  end

  def test_a_failed_run_with_no_gate_line_counts_as_one_failed_entry
    @outputs = ["#{ROWS}tap-latency lane: FAIL (probe did not finish)\n"] * 2
    check
    assert_equal 2, @starts
    assert_equal "failure", final_status[1]
    assert_includes final_status[2], CheckTapLatencyForOpenBranches::NO_GATE_LINE
  end

  def test_another_run_needed_follows_the_rule
    poster = @poster
    one = ->(state, failing) { { state: state, failing: failing } }
    refute poster.send(:another_run_needed?, [one.call("success", [])])
    assert poster.send(:another_run_needed?, [one.call("failure", ["a / b"])])
    refute poster.send(:another_run_needed?, [one.call("failure", ["a / b"]), one.call("failure", ["a / b"])])
    assert poster.send(:another_run_needed?, [one.call("failure", ["a / b"]), one.call("success", [])])
    refute poster.send(:another_run_needed?, [one.call("failure", ["a / b"]), one.call("error", [])])
    refute poster.send(:another_run_needed?, [one.call("failure", ["a / b"]), one.call("success", []), one.call("failure", ["c / d"])])
    # A gate failed in both runs decides the commit; run 3 would change nothing.
    refute poster.send(:another_run_needed?, [one.call("failure", ["a / b", "c / d"]), one.call("failure", ["a / b"])])
  end
end
