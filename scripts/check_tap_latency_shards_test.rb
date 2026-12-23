# Unit tests for the sharded lane: the plan that splits a run's rows into
# whole-Mac jobs of at most 12 minutes, the collecting step that gives them one
# verdict, the redispatch limit, and the rules that hold across shards.
# Standard library only:
#
#   /usr/bin/ruby scripts/check_tap_latency_shards_test.rb
require "minitest/autorun"
require "rbconfig"
require "tmpdir"
require_relative "check_tap_latency_for_open_branches"

module TapLatencyShardFixtures
  SHA = "a" * 40
  PROBE = "b" * 64
  IDENTITY = { "commit" => SHA, "probe_sha256" => PROBE, "gate_files" => "c" * 64, "host" => "m4-mini-02" }.freeze

  def row(name, reference = nil, reference_only: false)
    { "name" => name, "baseline_row" => reference, "reference_only" => reference_only }
  end

  def plan(seconds_by_row, references = {})
    TapLatencyShardPlan.new(seconds_by_row.keys.map { |name| row(name, references[name]) }, seconds_by_row)
  end

  def shard_output(rows, crossed: [], pardoned: [], gates: 10, probe: PROBE)
    note = pardoned.empty? ? "" : "; #{pardoned.size} single-event #{pardoned.size == 1 ? "miss" : "misses"} pardoned after a re-run"
    verdict = crossed.empty? ? "PASS (#{gates} gates; 1 known failures held at baseline#{note})" : "FAIL (#{crossed.size} of #{gates} gates crossed#{note})"
    "probe sha256: #{probe}\n| Row | Status |\n|---|---|\n" + rows.map { |name| "| #{name} | ok |\n" }.join + "\n" +
      pardoned.map { |name| "pardoned: #{name} / stall_count: 1 in the first run, one event over; 0 in the re-run\n" }.join +
      "rows run: #{rows.join(",")}\n" +
      crossed.map { |gate| "gate crossed: #{gate}: measured 2, gate is <= 1\n" }.join + "tap-latency lane: #{verdict}\n"
  end

  def result(shard, output: nil, exit_ok: true, lost: nil, identity: {}, **lines)
    { shard: shard.number, identity: IDENTITY.merge(identity), held_the_mac: lost.nil?, lost_the_mac: lost, exit_ok: exit_ok,
      output: output || shard_output(shard.list_of_rows, **lines) }
  end

  # cluster-pool's own record, as history.jsonl on m4-mini-02 has it.
  def pool_record(outcome: "succeeded", released: false, whole_mac: true, label: "tap-latency")
    { "id" => "20261221T215856-6171b5", "label" => label, "outcome" => outcome, "whole_mac" => whole_mac, "isolation_released" => released }
  end
end

class TapLatencyShardPlanTest < Minitest::Test
  include TapLatencyShardFixtures
  REPO_ROOT = File.expand_path("..", __dir__)
  # Each row counts twice, so this many seconds of rows fill a shard.
  FULL = TapLatencyShardPlan::ROOM_FOR_ROWS_SECONDS / 2.0

  def rows_of(plan)
    plan.list_of_shards.map(&:list_of_rows)
  end

  def test_a_shard_s_budget_is_twelve_minutes
    assert_equal 720, TapLatencyShardPlan::LIMIT_SECONDS
    assert_equal 720, TapLatencyShardPlan::SETTLE_SECONDS + TapLatencyShardPlan::FIXED_SECONDS + TapLatencyShardPlan::ROOM_FOR_ROWS_SECONDS
  end

  def test_one_row_is_one_shard
    assert_equal [["press"]], rows_of(plan("press" => 33.4))
  end

  def test_no_row_is_refused
    assert_equal "the lane listed no rows", assert_raises(TapLatencyShardPlan::Refused) { plan({}) }.message
  end

  def test_rows_that_fill_twelve_minutes_exactly_are_one_shard_and_one_row_more_is_two
    full = { "a" => FULL - 200, "b" => 100.0, "c" => 100.0 }
    assert_equal [%w[a b c]], rows_of(plan(full))
    more = rows_of(plan(full.merge("d" => 0.001)))
    assert_equal 2, more.size
    assert_equal %w[a b c d], more.flatten.sort
  end

  def test_a_single_row_may_fill_a_shard_and_not_pass_it
    assert_equal [["soak"]], rows_of(plan("soak" => FULL))
    error = assert_raises(TapLatencyShardPlan::Refused) { plan("soak" => FULL + 0.001) }
    assert_equal "row soak needs 660.002 s with its re-run; a shard has room for 660 s", error.message
  end

  # The limit holds for the seconds as given: the next number above 330 is
  # refused, although it would round to 330.000 s.
  def test_a_row_s_seconds_are_checked_before_they_are_rounded
    assert_equal [["soak"]], rows_of(plan("soak" => 330))
    assert_equal [["soak"]], rows_of(plan("soak" => 330.0.prev_float))
    error = assert_raises(TapLatencyShardPlan::Refused) { plan("soak" => 330.0.next_float) }
    assert_equal "row soak needs 660.0000000000001 s with its re-run; a shard has room for 660 s", error.message
    error = assert_raises(TapLatencyShardPlan::Refused) { plan("soak" => 1e300) }
    assert_equal "row soak needs 2.0e+300 s with its re-run; a shard has room for 660 s", error.message
  end

  # Nearest whole millisecond, a half up, 1 at least.
  def test_a_row_is_rounded_to_the_nearest_millisecond
    { 1.0004 => 1.0, 1.0005 => 1.001, 1.0006 => 1.001, 0.0004 => 0.001, 0.0015 => 0.002 }.each do |given, planned|
      assert_equal planned, plan("a" => given).list_of_shards.first.expected_seconds, given.to_s
    end
  end

  def test_the_rows_others_are_compared_with_lead_the_plan_and_must_fit_one_shard
    rows = { "slow" => 300.0, "press" => FULL - 30, "press_120" => 30.0, "effect" => 300.0 }
    references = { "effect" => "press", "slow" => "press_120" }
    assert_equal %w[press press_120], rows_of(plan(rows, references)).first
    error = assert_raises(TapLatencyShardPlan::Refused) { plan(rows.merge("press_120" => 30.001), references) }
    assert_equal "the rows others are compared with (press, press_120) do not fit in one shard", error.message
  end

  def test_a_row_listed_twice_is_refused
    error = assert_raises(TapLatencyShardPlan::Refused) { TapLatencyShardPlan.new([row("press"), row("press")], {}) }
    assert_equal "the lane listed a row twice", error.message
  end

  def test_a_row_with_no_measured_duration_is_planned_as_a_long_one
    listed = TapLatencyShardPlan.new([row("press"), row("new_row")], { "press" => 33.4 })
    assert_in_delta 33.4 + 125.0, listed.list_of_shards.first.expected_seconds, 0.001
  end

  def test_durations_that_cannot_be_read_are_unknown
    assert_equal({}, TapLatencyShardPlan.row_seconds(nil))
    assert_equal({}, TapLatencyShardPlan.row_seconds("not json"))
    assert_equal({ "a" => 1 }, TapLatencyShardPlan.row_seconds('{"rows":{"a":1,"b":0,"c":"2"}}'))
  end

  def test_only_a_positive_finite_number_is_a_duration
    { "0.0004" => 0.0004, "0.001" => 0.001, "330" => 330, "1e300" => 1e300 }.each do |text, seconds|
      assert_equal seconds, TapLatencyShardPlan.row_seconds(%({"rows":{"a":#{text}}}))["a"], text
    end
    # 1e306 s is finite, and its milliseconds are not.
    ["0", "-0.001", "-1", "1e306", "1e400", '"330"'].each do |text|
      seconds = TapLatencyShardPlan.row_seconds(%({"rows":{"a":#{text}}}))
      assert_nil seconds["a"], text
      listed = TapLatencyShardPlan.new([row("a")], seconds)
      assert_equal TapLatencyShardPlan::UNKNOWN_ROW_SECONDS, listed.list_of_shards.first.expected_seconds, text
    end
    ["[]", '{"rows":[]}', '{"rows":null}', "{}", "1"].each { |text| assert_equal({}, TapLatencyShardPlan.row_seconds(text), text) }
  end

  # The shortest row costs a millisecond, so it never slips into a full shard.
  def test_no_row_is_free
    assert_equal 1, plan("long" => FULL - 0.001, "short" => 0.0004).list_of_shards.size
    assert_equal 2, plan("long" => FULL, "short" => 0.0004).list_of_shards.size
    assert_equal 2, plan("long" => FULL, "short" => 0.001).list_of_shards.size
  end

  # The rows of this tree: thresholds.yml, and the effect rows with their
  # durations. Every one is in exactly one shard, in every row selection.
  def test_every_row_of_this_tree_is_in_exactly_one_shard
    seconds = JSON.parse(File.read(File.join(REPO_ROOT, TapLatencyShardPlan::ROW_SECONDS_PATH))).fetch("rows")
    thresholds = YAML.safe_load(File.read(File.join(REPO_ROOT, "spec/native_macos/latency/thresholds.yml"))).fetch("rows")
    list_of_rows = thresholds.map { |name, rule| row(name, reference_only: rule["reference_only"] ? true : false) } +
                   (seconds.keys - thresholds.keys).map { |name| row(name, name.end_with?("_120") ? "press_120" : "press") }
    [nil, thresholds.keys - ["press_120"], thresholds.keys - ["press_120"] + ["effect_18_skeleton_120"], ["persist"]].each do |selected|
      measured = TapLatencyShardPlan.rows_to_measure(list_of_rows, selected)
      plan = TapLatencyShardPlan.new(measured, seconds)
      names = measured.map { |listing| listing["name"] }
      assert_equal names.sort, rows_of(plan).flatten.sort
      plan.list_of_shards.each do |shard|
        budget = shard.expected_seconds * 2 + TapLatencyShardPlan::SETTLE_SECONDS + TapLatencyShardPlan::FIXED_SECONDS
        assert_operator budget, :<=, 720
        assert_equal names & shard.list_of_rows, shard.list_of_rows, "a shard keeps the lane's row order"
      end
      assert_equal rows_of(plan), rows_of(TapLatencyShardPlan.new(measured, seconds)), "the plan is the same every time"
    end
  end

  def test_every_row_of_this_tree_has_a_measured_duration
    seconds = JSON.parse(File.read(File.join(REPO_ROOT, TapLatencyShardPlan::ROW_SECONDS_PATH))).fetch("rows")
    tree = TapLatencyRowSelection::FolderTree.new(REPO_ROOT)
    selection = TapLatencyRowSelection.new([], head: tree, base: tree).perform
    assert_empty (selection.list_of_core_rows + selection.send(:head_entries).keys) - seconds.keys
  end

  def test_the_selected_rows_bring_the_rows_they_are_compared_with
    listed = [row("press"), row("press_120", reference_only: true), row("slow"), row("effect_120", "press_120")]
    assert_equal %w[press press_120 slow effect_120], TapLatencyShardPlan.rows_to_measure(listed, nil).map { |r| r["name"] }
    assert_equal %w[press slow], TapLatencyShardPlan.rows_to_measure(listed.first(3), nil).map { |r| r["name"] }
    assert_equal %w[press_120 effect_120], TapLatencyShardPlan.rows_to_measure(listed, %w[effect_120]).map { |r| r["name"] }
  end
end

class TapLatencyShardResultsTest < Minitest::Test
  include TapLatencyShardFixtures

  def setup
    @plan = plan({ "press" => 300.0, "slow" => 300.0, "gc" => 300.0 })
    @shards = @plan.list_of_shards
    assert_equal 3, @shards.size
    @results = TapLatencyShardResults.new(@plan, IDENTITY)
  end

  def add_all_but(*list_of_left_out)
    (@shards - list_of_left_out).each { |shard| assert_nil @results.add(result(shard)) }
  end

  def assert_not_run(expected, bad)
    add_all_but(@shards[1])
    assert_equal expected, @results.add(bad)
    state, verdict, output = @results.verdict
    assert_equal "error", state
    assert_equal "shard 2 of 3 did not run: #{expected}; dispatched 1 of 3 times", verdict
    assert_equal "", output, "nothing of an incomplete run reaches the pardon history"
  end

  def test_every_shard_passed_is_one_pass_with_the_counts_added_up
    add_all_but
    state, verdict, output = @results.verdict
    assert_equal ["success", "tap-latency lane: PASS (30 gates; 3 known failures held at baseline)"], [state, verdict]
    assert_equal ["rows run: press,slow,gc\n"], output.lines.grep(/\Arows run:/)
    assert_equal ["#{verdict}\n"], output.lines.grep(/\Atap-latency lane:/)
    assert_includes output, "| Row | Status |\n|---|---|\n| press | ok |\n| slow | ok |\n| gc | ok |\n"
  end

  def test_one_shard_that_crossed_a_gate_fails_the_run
    add_all_but(@shards[1], @shards[2])
    assert_nil @results.add(result(@shards[1], exit_ok: false, crossed: ["slow / stall_count"]))
    assert_nil @results.add(result(@shards[2], pardoned: ["gc"]))
    state, verdict, output = @results.verdict
    assert_equal ["failure", "tap-latency lane: FAIL (1 of 30 gates crossed; 1 single-event miss pardoned after a re-run)"], [state, verdict]
    assert_includes output, "gate crossed: slow / stall_count: measured 2"
    assert_includes output, "pardoned: gc / stall_count"
  end

  def test_a_missing_shard_is_not_run
    add_all_but(@shards[1])
    assert_equal ["error", "shard 2 of 3 did not run: no result"], @results.verdict.first(2)
  end

  def test_a_shard_released_from_isolation_is_not_run_even_when_it_passed
    lost = TapLatencyShardResults.loss_of_the_mac(pool_record(released: true))
    assert_not_run "released from isolation", result(@shards[1], lost: lost)
  end

  def test_a_canceled_shard_is_not_run
    assert_not_run "canceled", result(@shards[1], lost: TapLatencyShardResults.loss_of_the_mac(pool_record(outcome: "canceled")), exit_ok: false, output: "press 100 taps\n")
  end

  def test_a_timed_out_shard_is_not_run
    assert_not_run "timed out", result(@shards[1], lost: TapLatencyShardResults.loss_of_the_mac(pool_record(outcome: "timed_out")), exit_ok: false, output: "")
  end

  # The queue records a job taken out of its line as refused, not canceled
  # (m4-mini-02, job 20261222T005858-ae9f55).
  def test_a_withdrawn_shard_is_not_run
    record = pool_record(outcome: "refused").merge("list_of_reasons" => ["withdrawn while waiting: moved"])
    assert_not_run "withdrawn while waiting", result(@shards[1], lost: TapLatencyShardResults.loss_of_the_mac(record), exit_ok: false, output: "")
  end

  def test_a_shard_on_another_commit_probe_gate_files_or_host_is_not_run
    { "commit" => "d" * 40, "probe_sha256" => "e" * 64, "gate_files" => "f" * 64, "host" => "m4-mini-01" }.each do |name, other|
      setup
      assert_not_run "it ran with another #{name.tr("_", " ")} (#{other.inspect[0, 20]})", result(@shards[1], identity: { name => other })
    end
  end

  # Two missing values are equal, and prove nothing.
  def test_a_shard_that_does_not_say_what_it_ran_with_is_not_run
    IDENTITY.each_key do |name|
      setup
      assert_not_run "nothing says which #{name.tr("_", " ")} it ran with", result(@shards[1], identity: { name => nil })
      setup
      @results = TapLatencyShardResults.new(@plan, IDENTITY.merge(name => nil))
      assert_equal "nothing says which #{name.tr("_", " ")} it ran with", @results.add(result(@shards[0], identity: { name => nil }))
    end
  end

  def test_a_shard_with_no_word_on_the_mac_is_not_run
    [nil, false, "held"].each do |word|
      setup
      assert_not_run "no record says that it held the Mac", result(@shards[1]).merge(held_the_mac: word)
    end
    setup
    assert_not_run "no record says that it held the Mac", result(@shards[1]).reject { |name, _| name == :held_the_mac }
  end

  def test_a_duplicate_result_never_replaces_the_first
    add_all_but(@shards[1])
    assert_nil @results.add(result(@shards[1], exit_ok: false, crossed: ["slow / stall_count"]))
    assert_equal "shard 2 already has a complete result", @results.add(result(@shards[1]))
    assert_equal "failure", @results.verdict.first
  end

  def test_a_result_for_a_shard_the_plan_does_not_have_is_refused
    assert_equal "the plan has no shard 4", @results.add(result(TapLatencyShardPlan::Shard.new(4, ["press"], 1)))
    assert_equal "the plan has no shard 0", @results.add(result(TapLatencyShardPlan::Shard.new(0, ["press"], 1)))
  end

  def test_a_shard_without_its_verdict_or_with_other_rows_is_not_run
    [["it left no complete result", { output: "press 100 taps\n", exit_ok: false }],
     ["it left no complete result", { exit_ok: false }],
     ["it left no complete result", { output: shard_output(["slow"], crossed: ["slow / x"]), exit_ok: true }],
     ["it did not measure the plan's rows", { output: shard_output(%w[slow gc]) }],
     ["it did not measure the plan's rows", { output: shard_output([]) }]].each do |reason, options|
      setup
      assert_not_run reason, result(@shards[1], **options)
    end
  end

  # One job prints no row lines when a probe did not finish, so nothing of
  # the run reaches the pardon history; the same holds for the merged run.
  def test_a_probe_that_did_not_finish_fails_the_run_without_row_lines
    assert_nil @results.add(result(@shards[0], pardoned: ["press"]))
    refute @results.probe_unfinished?
    assert_nil @results.add(result(@shards[1], exit_ok: false, output: "probe sha256: #{PROBE}\nprobe failed: slow: exit 1\ntap-latency lane: FAIL (probe did not finish)\n"))
    assert @results.probe_unfinished?
    state, verdict, output = @results.verdict
    assert_equal ["failure", "tap-latency lane: FAIL (probe did not finish)"], [state, verdict]
    assert_empty output.lines.grep(/\A(rows run|pardoned|gate crossed):/)
    assert_includes output, "probe failed: slow: exit 1"
  end

  # The lane's own verdict (run_tap_latency_lane.rb, outside_load.rb): the
  # pool kept its jobs away, a program outside the pool did not stay away.
  def test_a_shard_that_failed_on_a_busy_mac_is_not_run
    busy = shard_output(["slow"], crossed: ["slow / first_mount_ms"]).sub(/^tap-latency lane: .*$/, "tap-latency lane: MAC BUSY (5.6 cores in use by other work; 1 of 10 gates crossed)")
    assert_not_run "the Mac was busy (5.6 cores in use by other work)", result(@shards[1], exit_ok: false, output: busy)
    setup
    assert_not_run "it left no complete result", result(@shards[1], exit_ok: true, output: busy)
  end

  def test_the_mac_was_held_only_by_cluster_pool_s_own_word
    assert_nil TapLatencyShardResults.loss_of_the_mac(pool_record)
    assert_nil TapLatencyShardResults.loss_of_the_mac(pool_record(outcome: "failed")), "a crossed gate exits 1 with the Mac held"
    assert_equal "released from isolation", TapLatencyShardResults.loss_of_the_mac(pool_record(outcome: "timed_out", released: true))
    assert_equal "it did not hold the whole Mac", TapLatencyShardResults.loss_of_the_mac(pool_record(whole_mac: false))
    assert_equal "cluster-pool has no record of it", TapLatencyShardResults.loss_of_the_mac(nil)
    assert_equal "refused", TapLatencyShardResults.loss_of_the_mac(pool_record(outcome: "refused"))
    unsaid = pool_record.reject { |name, _| name == "isolation_released" }
    assert_equal "cluster-pool did not say whether it held the Mac", TapLatencyShardResults.loss_of_the_mac(unsaid)
  end

  def test_a_shard_is_dispatched_up_to_the_limit
    shard = @shards.first
    2.times { @results.add(result(shard, lost: "canceled")) }
    assert @results.dispatch_again?(shard), "the third dispatch is allowed"
    @results.add(result(shard, lost: "canceled"))
    refute @results.dispatch_again?(shard), "a fourth is not"
  end
end

# The poster's run_lane and check_and_report over shards: run_shard is
# stubbed, everything that judges its results is the real code.
class CheckTapLatencyAcrossShardsTest < Minitest::Test
  include TapLatencyShardFixtures
  ROWS = %w[press slow gc].freeze

  def setup
    @work = Dir.mktmpdir
    FileUtils.mkdir_p(%w[logs state investigations runs].map { |name| File.join(@work, name) })
    @poster = CheckTapLatencyForOpenBranches.new(["--work", @work, "--host", "m4-mini-02"])
    @statuses = []
    @shard_runs = []
    @scripted = Hash.new { |hash, key| hash[key] = [] }
    wire
  end

  def teardown
    FileUtils.rm_rf(@work)
  end

  # @scripted[[run, shard]] holds the results of that shard's dispatches in
  # turn; a dispatch with none passes.
  def wire
    test = self
    work = @work
    poster = @poster
    poster.define_singleton_method(:already_reported?) { |_sha| false }
    poster.define_singleton_method(:list_of_changed_paths) { |_candidate| ["src/ui/native/button.cr"] }
    poster.define_singleton_method(:last_measured_main_sha) { nil }
    poster.define_singleton_method(:lane_waits_for_unpausable_job) { false }
    poster.define_singleton_method(:pool_jobs_waiting?) { false }
    poster.define_singleton_method(:lane_pool_path) { "/stand-in/cluster-pool" }
    poster.define_singleton_method(:toolchain_id) { "f" * 64 }
    poster.define_singleton_method(:machine_class) { "mini" }
    poster.define_singleton_method(:newer_head) { |_candidate| test.instance_variable_get(:@newer) }
    poster.define_singleton_method(:github_get) { |_path| { "state" => "open", "draft" => false, "head" => { "sha" => SHA } } }
    poster.define_singleton_method(:start_run) do |label|
      @run_id = "#{label}-#{test.instance_variable_set(:@folders, test.instance_variable_get(:@folders).to_i + 1)}"
      @checkout_dir = File.join(work, "lanes", @run_id, "checkout")
      @lane_tmp = File.join(work, "lanes", @run_id, "tmp")
      FileUtils.mkdir_p([@checkout_dir, @lane_tmp])
    end
    poster.define_singleton_method(:finish_run) { @run_id = nil }
    poster.define_singleton_method(:select_rows) { |_sha, _candidate, _paths| TapLatencyRowSelection.new(nil, head: nil, base: nil).perform }
    poster.define_singleton_method(:prepare_checkout) do |_sha, fetch: true|
      FileUtils.mkdir_p(File.join(@checkout_dir, "spec/native_macos/latency"))
      File.write(File.join(@checkout_dir, "spec/native_macos/latency/thresholds.yml"), "rows: {}\n")
      File.write(File.join(@checkout_dir, TapLatencyShardPlan::ROW_SECONDS_PATH), JSON.generate("rows" => ROWS.map { |name| [name, 300] }.to_h))
    end
    listing = ROWS.map { |name| row(name, name == "press" ? nil : "press") }
    poster.define_singleton_method(:prepare_probe) do |_sha|
      @probe_sha256 = PROBE
      @lane_row_listing = test.instance_variable_get(:@legacy) ? nil : listing
      nil
    end
    poster.define_singleton_method(:resolve_baseline) { |_paths| [nil, "baseline.m4-mini-02.json at this commit"] }
    poster.define_singleton_method(:claim) { |_sha| true }
    poster.define_singleton_method(:post_status) { |_sha, state, description, note = ""| test.instance_variable_get(:@statuses) << [state, description, note] }
    poster.define_singleton_method(:github_post) { |_path, _body| nil }
    poster.define_singleton_method(:run_shard) do |sha, _log_name|
      test.instance_variable_get(:@shard_runs) << [@run_number, @shard.number, @run_id, Dir.exist?(references_dir)]
      FileUtils.mkdir_p(File.join(@runs_dir, @run_id, "press")) if @shard.number == 1
      scripted = test.instance_variable_get(:@scripted)[[@run_number, @shard.number]].shift
      scripted = scripted.call if scripted.respond_to?(:call)
      test.result(@shard, **(scripted || {})).merge(identity: shard_identity(sha), held_seconds: 60.0)
    end
  end

  def check(pull_number = 56)
    @poster.send(:check_and_report, { sha: SHA, pull_number: pull_number, base_ref: "main" })
    @statuses.last
  end

  def crossed(*gates)
    { crossed: gates, exit_ok: false }
  end

  def history
    path = File.join(@work, "state", "pardon_history.json")
    File.file?(path) ? JSON.parse(File.read(path)) : {}
  end

  def test_a_run_is_one_status_one_log_and_one_entry_per_row
    @scripted[[1, 2]] = [{ pardoned: ["slow"] }]
    state, verdict, = check
    assert_equal ["success", "tap-latency lane: PASS (30 gates; 3 known failures held at baseline; 1 single-event miss pardoned after a re-run)"], [state, verdict]
    assert_equal [1, 2, 3], @shard_runs.map { |run| run[1] }
    assert_equal 3, @shard_runs.map { |run| run[2] }.uniq.size, "each shard has its own folders"
    assert_equal ROWS.sort, history.keys.sort
    assert_equal [1, 1, 1], history.values.map(&:size)
    assert_equal [true], history.fetch("slow").map { |entry| entry["pardoned"] }
    assert File.file?(File.join(@work, "logs", "#{SHA}.lane.log"))
    pending = @statuses.select { |status| status[0] == "pending" }.map { |status| status[1] }
    assert_equal ["Run 1, shard 1 of 3", "Run 1, shard 2 of 3", "Run 1, shard 3 of 3"], pending.last(3)
    assert_equal 180.0, JSON.parse(File.readlines(File.join(@work, "state", "lane_runs.jsonl")).last)["held_seconds"]
  end

  def test_later_shards_get_the_reference_rows_the_first_one_measured
    check
    assert_equal [false, true, true], @shard_runs.map(&:last)
  end

  def test_a_shard_that_lost_the_mac_is_dispatched_again_and_leaves_no_trace_in_the_verdict
    @scripted[[1, 2]] = [{ lost: "released from isolation", pardoned: ["slow"] }]
    assert_equal "success", check.first
    assert_equal [1, 2, 2, 3], @shard_runs.map { |run| run[1] }
    assert_equal [false], history.fetch("slow").map { |entry| entry["pardoned"] }
    records = File.readlines(File.join(@work, "state", "lane_shards.jsonl")).map { |line| JSON.parse(line) }
    assert_equal ["held", "released from isolation", "held", "held"], records.map { |record| record["isolation"] }
    assert_includes @statuses.map { |status| status[1] }, "Run 1, shard 2 of 3, dispatch 2 of 3"
  end

  def test_a_shard_that_failed_on_a_busy_mac_is_dispatched_again
    busy = { exit_ok: false, output: "gate crossed: slow / first_mount_ms: measured 90.1\ntap-latency lane: MAC BUSY (5.6 cores in use by other work; 1 of 10 gates crossed)\n" }
    @scripted[[1, 2]] = [busy]
    assert_equal "success", check.first
    assert_equal [1, 2, 2, 3], @shard_runs.map { |run| run[1] }
    refute_includes File.read(File.join(@work, "logs", "#{SHA}.lane.log")), "measured 90.1"
    setup
    @scripted[[1, 2]] = [busy, busy, busy]
    state, description = check
    assert_equal "error", state
    assert_includes description, "shard 2 of 3 did not run: the Mac was busy (5.6 cores in use by other work); dispatched 3 of 3 times"
  end

  def test_the_last_allowed_dispatch_may_complete_the_run
    @scripted[[1, 3]] = [{ lost: "canceled" }, { lost: "timed out" }]
    assert_equal "success", check.first
    assert_equal [1, 2, 3, 3, 3], @shard_runs.map { |run| run[1] }
  end

  def test_past_the_limit_the_status_is_an_error_naming_the_shard_and_the_reason
    @scripted[[1, 2]] = [{ lost: "canceled" }, { lost: "canceled" }, { lost: "released from isolation" }, {}]
    state, verdict, = check
    assert_equal "error", state
    assert_equal "shard 2 of 3 did not run: released from isolation; dispatched 3 of 3 times; see logs/#{SHA}.shard2.dispatch3.lane.log", verdict
    assert_equal [1, 2, 2, 2], @shard_runs.map { |run| run[1] }, "no fourth dispatch, and no later shard"
    assert_empty history
  end

  def test_a_gate_that_fails_in_two_runs_fails_the_commit_whichever_shard_measured_it
    @scripted[[1, 1]] = [crossed("press / stall_count")]
    @scripted[[1, 3]] = [crossed("gc / stall_count")]
    @scripted[[2, 3]] = [crossed("gc / stall_count")]
    state, verdict, = check
    assert_equal "failure", state
    assert_includes verdict, "FAIL by the 2-of-3 rule (1 gate failed in 2 of 2 runs: gc / stall_count; run 1 FAIL 2, run 2 FAIL 1)"
    assert_equal [[1, 1], [1, 2], [1, 3], [2, 1], [2, 2], [2, 3]], @shard_runs.map { |run| run.first(2) }
    assert_equal [nil, 2], history.fetch("press").map { |entry| entry["run"] }
  end

  def test_gates_of_different_shards_failing_once_each_pass_after_three_runs
    @scripted[[1, 1]] = [crossed("press / stall_count")]
    @scripted[[2, 3]] = [crossed("gc / stall_count")]
    state, verdict, = check
    assert_equal "success", state
    assert_includes verdict, "PASS by the 2-of-3 rule (run 1 FAIL 1, run 2 FAIL 1, run 3 PASS; no gate failed in 2 runs)"
    assert_equal 9, @shard_runs.size
  end

  def test_a_later_run_with_a_shard_that_never_ran_ends_the_series_with_an_error
    @scripted[[1, 1]] = [crossed("press / stall_count")]
    @scripted[[2, 2]] = Array.new(3) { { lost: "timed out" } }
    state, verdict, = check
    assert_equal "error", state
    assert_includes verdict, "run 2: shard 2 of 3 did not run: timed out"
  end

  def test_a_probe_that_did_not_finish_ends_the_run_as_a_failure
    unfinished = { exit_ok: false, output: "probe sha256: #{PROBE}\ntap-latency lane: FAIL (probe did not finish)\n" }
    @scripted[[1, 1]] = [unfinished]
    state, verdict, = check(nil)
    assert_equal ["failure", "tap-latency lane: FAIL (probe did not finish)"], [state, verdict]
    assert_equal 1, @shard_runs.size
    assert_empty history
  end

  def test_a_newer_head_between_shards_stops_the_run
    @scripted[[1, 1]] = [-> { @newer = "9" * 40; {} }]
    state, verdict, = check
    assert_equal "success", state
    assert_includes verdict, "Superseded by a newer head"
    assert_equal 1, @shard_runs.size
  end

  def test_a_commit_whose_lane_has_no_row_list_says_what_to_do
    @legacy = true
    assert_equal ["error", "this commit's lane cannot run in shards; merge main into the branch"], check.first(2)
    assert_empty @shard_runs
  end

  def test_the_pool_s_record_is_the_one_of_this_dispatch
    saved = ENV["HOME"]
    ENV["HOME"] = @work
    assert_nil @poster.send(:pool_record, "tap-latency aaaaaaaa shard 1 of 3 (r-2)")
    FileUtils.mkdir_p(File.join(@work, ".local/state/cluster-pool"))
    label = "tap-latency aaaaaaaa shard 1 of 3 (r-2)"
    records = [pool_record(label: label, released: true), pool_record(label: "tap-latency aaaaaaaa shard 1 of 3 (r-3)"), pool_record(label: "other, not #{label}")]
    File.write(File.join(@work, ".local/state/cluster-pool/history.jsonl"), records.map { |record| JSON.generate(record) }.join("\n") + "\n{torn #{label}\n")
    assert_equal true, @poster.send(:pool_record, label)["isolation_released"]
    assert_nil @poster.send(:pool_record, "tap-latency aaaaaaaa shard 1 of 3 (r-4)")
  ensure
    ENV["HOME"] = saved
  end

  # Only the end of the history is read: a record that fills it exactly is
  # found, and one that starts a byte earlier is not.
  def test_the_pool_s_record_is_looked_for_in_the_end_of_the_history
    saved = ENV["HOME"]
    ENV["HOME"] = @work
    label = "tap-latency aaaaaaaa shard 1 of 3 (r-2)"
    line = JSON.generate(pool_record(label: label)) + "\n"
    FileUtils.mkdir_p(File.join(@work, ".local/state/cluster-pool"))
    File.write(File.join(@work, ".local/state/cluster-pool/history.jsonl"), "{}\n" + line)
    with_history_limit(line.bytesize) { assert_equal label, @poster.send(:pool_record, label)["label"] }
    with_history_limit(line.bytesize - 1) { assert_nil @poster.send(:pool_record, label) }
    assert_equal 4 * 1024 * 1024, CheckTapLatencyForOpenBranches::POOL_HISTORY_TAIL_BYTES
  ensure
    ENV["HOME"] = saved
  end

  def with_history_limit(bytes)
    poster = CheckTapLatencyForOpenBranches
    saved = poster.send(:remove_const, :POOL_HISTORY_TAIL_BYTES)
    poster.const_set(:POOL_HISTORY_TAIL_BYTES, bytes)
    yield
  ensure
    poster.send(:remove_const, :POOL_HISTORY_TAIL_BYTES)
    poster.const_set(:POOL_HISTORY_TAIL_BYTES, saved)
  end

  def test_the_gate_files_digest_changes_with_a_gate_file_and_the_baseline
    @poster.send(:start_run, "aaaaaaaaaaaa")
    @poster.send(:prepare_checkout, SHA)
    before = @poster.send(:gate_files_digest)
    assert_equal before, @poster.send(:gate_files_digest)
    baseline = File.join(@work, "baseline.json")
    File.write(baseline, "{}")
    @poster.instance_variable_set(:@baseline_override, baseline)
    with_baseline = @poster.send(:gate_files_digest)
    refute_equal before, with_baseline
    File.write(File.join(@poster.instance_variable_get(:@checkout_dir), "spec/native_macos/latency/thresholds.yml"), "rows: { press: {} }\n")
    refute_equal with_baseline, @poster.send(:gate_files_digest)
  end
end

# Every way a check can end once its commit is claimed, and what follows from
# the collector's one field, "every planned row has a verdict": the record the
# next main commit is compared with, the verdict cache and the pardon history.
class CheckTapLatencyEndingsTest < CheckTapLatencyAcrossShardsTest
  def self.runnable_methods
    public_instance_methods(false).map(&:to_s).grep(/\Atest_/)
  end

  PARDONED_TWICE = Array.new(2) { { "sha" => "e" * 40, "pull" => nil, "at" => "2026-12-20T00:00:00Z", "pardoned" => true } }.freeze
  UNFINISHED = { exit_ok: false, output: "probe sha256: #{PROBE}\ntap-latency lane: FAIL (probe did not finish)\n" }.freeze
  NEVER_RAN = Array.new(3) { { lost: "canceled" } }.freeze
  CROSSED = { crossed: ["press / stall_count"], exit_ok: false }.freeze

  # on: "main" (one run), "pull" (up to three) or both. field: true or false as
  # recorded, nil when no record is written. rows: runs in the pardon history.
  ENDINGS = {
    # The collector's verdicts (TapLatencyShardResults#verdict).
    "every shard passed" => { on: %w[main pull], state: "success", field: true, rows: 1 },
    "a gate crossed" => { on: %w[main], shards: { [1, 1] => [CROSSED] }, state: "failure", field: true, rows: 1 },
    "a shard complete on its last dispatch" => { on: %w[main pull], shards: { [1, 2] => NEVER_RAN.first(2) }, state: "success", field: true, rows: 1 },
    "a third pardon refused" => { on: %w[main], shards: { [1, 1] => [{ pardoned: ["press"] }] }, history: true, state: "failure", field: true, rows: 3 },
    "a shard that never ran" => { on: %w[main pull], shards: { [1, 2] => NEVER_RAN }, state: "error", field: false, rows: 0 },
    "a probe that did not finish" => { on: %w[main], shards: { [1, 2] => [UNFINISHED] }, state: "failure", field: false, rows: 0 },
    "a probe that did not finish in the last shard" => { on: %w[main], shards: { [1, 3] => [UNFINISHED] }, state: "failure", field: false, rows: 0 },
    # run_lane without a collector.
    "no shard plan" => { on: %w[main pull], arrange: ->(test) { test.lane_rows([]) }, state: "error", field: false, rows: 0 },
    "no row list" => { on: %w[main pull], arrange: ->(test) { test.lane_rows(nil) }, state: "error", field: false, rows: 0 },
    "a newer head during a shard" => { on: %w[pull], shards: { [1, 1] => [->(test) { test.newer_head; {} }] }, state: "success", field: nil, rows: 0 },
    "a newer head between shards" => { on: %w[pull], shards: { [1, 1] => [{ lost: "canceled" }] }, newer_after: 1, state: "success", field: nil, rows: 0 },
    # Several runs of one commit (the 2-of-3 rule).
    "a gate crossed in two runs" => { on: %w[pull], shards: { [1, 1] => [CROSSED], [2, 1] => [CROSSED] }, state: "failure", field: true, rows: 2 },
    "three complete runs" => { on: %w[pull], shards: { [1, 1] => [CROSSED] }, state: "success", field: true, rows: 3 },
    "a second run that never ran" => { on: %w[pull], shards: { [1, 1] => [CROSSED], [2, 2] => NEVER_RAN }, state: "error", field: false, rows: 1 },
    "a second run whose probe did not finish" => { on: %w[pull], shards: { [1, 1] => [CROSSED], [2, 2] => [UNFINISHED] }, state: "success", field: false, rows: 2 },
    "a second run on a newer head" => { on: %w[pull], shards: { [1, 1] => [CROSSED], [2, 1] => [->(test) { test.newer_head; {} }] }, state: "success", field: nil, rows: 1 },
    "a newer head before the second run" => { on: %w[pull], shards: { [1, 1] => [CROSSED] }, head_moves: 2, state: "success", field: false, rows: 1 },
    "a first run whose probe did not finish" => { on: %w[pull], shards: { [1, 2] => [UNFINISHED] }, state: "success", field: false, rows: 2 },
    "two runs whose probe did not finish" => { on: %w[pull], shards: { [1, 1] => [UNFINISHED], [2, 1] => [UNFINISHED] }, state: "failure", field: false, rows: 0 },
    "a third run whose probe did not finish" => { on: %w[pull], shards: { [1, 1] => [CROSSED], [3, 1] => [UNFINISHED] }, state: "success", field: false, rows: 2 },
    "a third run that never ran" => { on: %w[pull], shards: { [1, 1] => [CROSSED], [3, 1] => NEVER_RAN }, state: "error", field: false, rows: 2 },
    "a newer head before the third run" => { on: %w[pull], shards: { [1, 1] => [CROSSED] }, head_moves: 3, state: "success", field: false, rows: 2 },
    "a third run on a newer head" => { on: %w[pull], shards: { [1, 1] => [CROSSED], [3, 1] => [->(test) { test.newer_head; {} }] }, state: "success", field: nil, rows: 2 },
    # check_and_report without a run.
    "a probe that did not build" => { on: %w[main pull], arrange: ->(test) { test.stub_poster(:prepare_probe) { |_sha| ["error", "the probe did not build"] } }, state: "error", field: nil, rows: 0 },
    "a newer head during the build" => { on: %w[pull], arrange: ->(test) { test.stub_poster(:prepare_probe) { |_sha| @superseded_by = "9" * 40; nil } }, state: "success", field: nil, rows: 0 },
    "an exception after the verdict" => { on: %w[pull], arrange: ->(test) { test.stub_poster(:comment_tables) { |*_arguments| raise "HTTP 502" } }, state: "error", field: nil, cached: true, rows: 1 },
    "an exception" => { on: %w[main pull], arrange: ->(test) { test.stub_poster(:run_shard) { |_sha, _log| raise "disk full" } }, state: "error", field: nil, rows: 0 },
    "no lane at the commit" => { on: %w[main pull], arrange: ->(test) { test.stub_poster(:prepare_checkout) { |_sha, **_options| nil } }, state: "success", field: nil, rows: 0 },
    "no change to the native UI" => { on: %w[main pull], arrange: ->(test) { test.stub_poster(:needs_the_lane?) { |_candidate, _paths| false } }, state: "success", field: nil, rows: 0 },
    "a cached verdict" => { on: %w[main pull], arrange: ->(test) { test.stub_poster(:post_cached_verdict) { |sha, _note| post_status(sha, "success", "(cached)"); true } }, state: "success", field: nil, rows: 0 },
  }.freeze

  def stub_poster(name, &body)
    @poster.define_singleton_method(name, &body)
  end

  def lane_rows(listing)
    stub_poster(:prepare_probe) { |_sha| @probe_sha256 = PROBE; @lane_row_listing = listing; nil }
  end

  def newer_head
    @newer = "9" * 40
    @poster.instance_variable_set(:@superseded_by, @newer)
  end

  def arrange(ending)
    teardown
    setup
    @newer = nil
    test = self
    ending.fetch(:shards, {}).each { |key, results| @scripted[key] = results.map { |result| result.respond_to?(:call) ? -> { result.call(test) } : result } }
    ending[:arrange]&.call(self)
    if ending[:newer_after]
      record = @poster.method(:record_shard)
      stub_poster(:record_shard) { |*arguments| test.instance_variable_set(:@newer, "9" * 40); record.call(*arguments) }
    end
    stub_poster(:still_the_head?) { |_candidate| @run_number < ending[:head_moves] } if ending[:head_moves]
    File.write(File.join(@work, "state", "pardon_history.json"), JSON.generate("press" => PARDONED_TWICE)) if ending[:history]
  end

  def verdict_records
    path = File.join(@work, "state", "lane_verdicts.jsonl")
    File.file?(path) ? File.readlines(path).map { |line| JSON.parse(line) } : []
  end

  def comparison_point(*list_of_shas)
    @poster.singleton_class.send(:remove_method, :last_measured_main_sha) if @poster.singleton_methods.include?(:last_measured_main_sha)
    stub_poster(:github_get) { |_path| list_of_shas.map { |sha| { "sha" => sha } } }
    @poster.send(:last_measured_main_sha)
  end

  def test_every_ending_leaves_a_comparison_point_a_cache_and_a_history_only_with_every_row
    ENDINGS.each do |name, ending|
      ending.fetch(:on).each do |on|
        arrange(ending)
        why = "#{name}, #{on}"
        assert_equal ending[:state], check(on == "main" ? nil : 56).first, why
        assert_equal [ending[:field]].compact, verdict_records.map { |record| record["every_row_has_a_verdict"] }, why
        complete = ending[:field] == true
        assert_equal ending.fetch(:cached, complete), File.file?(@poster.send(:verdict_cache_path)), "#{why}: cached"
        assert_equal ending[:rows], history.fetch("press", []).size, "#{why}: pardon history"
        if complete
          assert_equal SHA, comparison_point("f" * 40, SHA), why
        else
          assert_nil comparison_point("f" * 40, SHA), why
        end
      end
    end
  end

  # A record of fewer rows, or of a poster that did not keep the field, is no
  # comparison point, and the newest commit is never compared with itself.
  def test_only_a_record_of_every_row_moves_the_comparison_point
    records = [{ "sha" => "old", "row_set" => "every", "every_row_has_a_verdict" => true }, { "sha" => "narrow", "row_set" => "core+1", "every_row_has_a_verdict" => true },
               { "sha" => "before", "row_set" => "every", "state" => "success" }, { "sha" => "head", "row_set" => "every", "every_row_has_a_verdict" => true }]
    now = Time.now.utc.iso8601
    File.write(File.join(@work, "state", "lane_verdicts.jsonl"), records.map { |record| JSON.generate(record.merge("at" => now)) }.join("\n") + "\n{torn\n")
    assert_equal "old", comparison_point("head", "before", "narrow", "old")
    assert_nil comparison_point("old", "narrow")
  end

  # GitHub cuts the list of a comparison at 300 files, so 300 may be more.
  def test_a_comparison_as_long_as_github_lists_needs_the_lane
    stub_poster(:last_measured_main_sha) { "old" }
    { 0 => false, 299 => false, 300 => true }.each do |listed, needed|
      names = Array.new(listed) { |index| "docs/#{index}.md" }
      stub_poster(:github_get) { |_path| { "files" => names.map { |name| { "filename" => name } } } }
      assert_equal needed, @poster.send(:needs_the_lane?, { sha: SHA }, []), "main, #{listed}"
      assert_equal needed, @poster.send(:needs_the_lane?, { sha: SHA, release_branch: "release/1" }, names), "a release branch, #{listed}"
      refute @poster.send(:needs_the_lane?, { sha: SHA, pull_number: 56 }, names), "a pull request's list has pages"
    end
  end
end

# The whole path of a commit (check_and_report to run_shard and its records)
# with the pool's program missing, silent, or as it should be. Only GitHub, the
# checkout and what would touch this Mac are stand-ins.
class CheckTapLatencyWithoutClusterPoolTest < CheckTapLatencyAcrossShardsTest
  # Only this class's own tests, not the ones it would inherit.
  def self.runnable_methods
    public_instance_methods(false).map(&:to_s).grep(/\Atest_/)
  end

  NO_POOL = ["error", "no lane without cluster-pool: ~/.local/bin/cluster-pool is missing or not executable"].freeze

  def setup
    super
    @saved_home = ENV["HOME"]
    ENV["HOME"] = @work
    @pool = File.join(@work, ".local", "bin", "cluster-pool")
    @history = File.join(@work, ".local", "state", "cluster-pool", "history.jsonl")
    @measured = File.join(@work, "measured")
    [@pool, @history].each { |file| FileUtils.mkdir_p(File.dirname(file)) }
    @poster.singleton_class.send(:remove_method, :run_shard)
    @poster.singleton_class.send(:remove_method, :pool_jobs_waiting?)
    @poster.singleton_class.send(:remove_method, :lane_pool_path)
    @poster.instance_variable_set(:@sandbox_profile, File.join(@work, "lane.sb"))
    @poster.instance_variable_set(:@lane_output, @work)
    @poster.instance_variable_set(:@cache_dir, @work)
    @poster.define_singleton_method(:sweep_lane_processes) { nil }
    @poster.define_singleton_method(:keep_the_mac_quiet) { |_rows| nil }
  end

  def teardown
    ENV["HOME"] = @saved_home
    super
  end

  # `run` measures what --only names and, unless it is silent, records the job.
  def install_pool(records: true)
    File.write(@pool, <<~SCRIPT)
      #!#{RbConfig.ruby}
      require "json"
      if ARGV.first == "capacity"
        puts JSON.generate("mac_name" => "m4-mini-02", "list_of_waiting_tickets" => [])
        exit
      end
      rows = ARGV.join(" ")[/--only (\\S+)/, 1].split(",")
      File.open(#{@measured.inspect}, "a") { |file| file.puts(rows.join(",")) }
      puts "probe sha256: #{PROBE}", "| Row | Status |", "|---|---|", rows.map { |name| "| \#{name} | ok |" }, "rows run: \#{rows.join(",")}"
      puts "tap-latency lane: PASS (10 gates; 1 known failures held at baseline)"
      record = { "label" => ARGV[ARGV.index("--label") + 1], "outcome" => "succeeded", "whole_mac" => true, "isolation_released" => false }
      File.open(#{@history.inspect}, "a") { |file| file.puts(JSON.generate(record)) } if #{records}
    SCRIPT
    File.chmod(0o755, @pool)
  end

  def isolation_records
    path = File.join(@work, "state", "lane_shards.jsonl")
    File.file?(path) ? File.readlines(path).map { |line| JSON.parse(line)["isolation"] } : []
  end

  def logs_that_say_held
    Dir.glob(File.join(@work, "logs", "*")).select { |path| File.read(path).match?(/isolation: held|"isolation":"held"/) }
  end

  def without_a_usable_pool
    [-> {}, -> { install_pool; File.chmod(0o644, @pool) }, -> { FileUtils.mkdir_p(@pool) }].each do |arrange|
      teardown
      setup
      arrange.call
      yield
      refute File.exist?(@measured), "nothing was measured"
      assert_empty isolation_records
      assert_empty logs_that_say_held
      assert_empty history
    end
  end

  def test_a_missing_or_unusable_pool_program_ends_the_check_before_the_build
    without_a_usable_pool do
      @poster.singleton_class.send(:remove_method, :prepare_probe)
      assert_equal NO_POOL, check.first(2)
    end
  end

  def test_a_missing_or_unusable_pool_program_ends_the_check_of_a_kept_probe
    without_a_usable_pool { assert_equal NO_POOL, check.first(2) }
  end

  def test_a_pool_program_that_goes_away_between_two_shards_ends_the_check
    install_pool
    pool = @pool
    @poster.define_singleton_method(:record_shard) { |*arguments| super(*arguments); FileUtils.rm_f(pool) }
    assert_equal NO_POOL, check.first(2)
    assert_equal ["held"], isolation_records
    assert_equal ["press\n"], File.readlines(@measured)
  end

  def test_a_pool_program_that_goes_away_between_two_runs_ends_the_check
    install_pool
    pool = @pool
    @poster.define_singleton_method(:another_run_needed?) { |runs| FileUtils.rm_f(pool); runs.size < CheckTapLatencyForOpenBranches::MAXIMUM_SAME_TREE_RUNS }
    assert_equal NO_POOL, check.first(2)
    assert_equal %w[held held held], isolation_records
  end

  def test_held_is_written_from_the_pool_s_record
    install_pool
    assert_equal ["success", "tap-latency lane: PASS (30 gates; 3 known failures held at baseline)"], check.first(2)
    assert_equal %w[held held held], isolation_records
    assert_equal 3, logs_that_say_held.size
  end

  def test_a_shard_the_pool_has_no_record_of_is_never_held
    install_pool(records: false)
    state, verdict, = check
    assert_equal "error", state
    assert_equal "shard 1 of 3 did not run: cluster-pool has no record of it; dispatched 3 of 3 times; see logs/#{SHA}.shard1.dispatch3.lane.log", verdict
    assert_equal ["cluster-pool has no record of it"] * 3, isolation_records
    assert_empty logs_that_say_held
  end
end

# The claim over a whole check on a simulated clock, with every stretch at its
# longest: the queue and the measurement (POOLED_LANE_DEADLINE_SECONDS), the
# wait for a job that is never paused (POOL_YIELD_LIMIT_SECONDS) and a build
# (BUILD_DEADLINE_SECONDS). A second host reads the statuses as GitHub has them.
class CheckTapLatencyClaimClockTest < CheckTapLatencyAcrossShardsTest
  def self.runnable_methods
    public_instance_methods(false).map(&:to_s).grep(/\Atest_/)
  end

  POSTER = CheckTapLatencyForOpenBranches
  STARTED = Time.utc(2026, 12, 23)

  def setup
    super
    @clock = 0.0
    @posts = []
    @job_ends_at = nil
    @poster.instance_variable_set(:@cache_dir, @work)
    @wait_seconds = POSTER::POOL_YIELD_LIMIT_SECONDS
    test = self
    @poster.singleton_class.send(:remove_method, :post_status)
    @poster.singleton_class.send(:remove_method, :prepare_probe)
    @poster.define_singleton_method(:github_post) { |path, body| test.record_post(path, body) }
    @poster.define_singleton_method(:sleep) { |seconds| test.pass(seconds) }
    @poster.define_singleton_method(:lane_waits_for_unpausable_job) { test.job_runs? }
    measure = @poster.method(:run_shard)
    @poster.define_singleton_method(:run_shard) do |sha, log_name|
      test.pass(POSTER::POOLED_LANE_DEADLINE_SECONDS + POSTER::CANCEL_GRACE_SECONDS + POSTER::SWEEP_LIMIT_SECONDS)
      test.job_starts
      measure.call(sha, log_name)
    end
    @poster.define_singleton_method(:build_command) { |_sha| [] }
    @poster.define_singleton_method(:capture_lane) do |_environment, _command, deadline_seconds, **_options|
      test.pass(deadline_seconds + POSTER::CANCEL_GRACE_SECONDS + POSTER::SWEEP_LIMIT_SECONDS)
      target = File.join(@checkout_dir, POSTER::PROBE_TARGET)
      FileUtils.mkdir_p(File.dirname(target))
      File.write(target, "probe")
      File.write(lane_rows_path, JSON.generate(ROWS.map { |name| test.row(name, name == "press" ? nil : "press") }))
      ["", Struct.new(:success?).new(true)]
    end
    @second_host = POSTER.new(["--work", @work, "--host", "m4-mini-01"])
    @second_host.define_singleton_method(:github_get) { |_path| { "statuses" => [test.instance_variable_get(:@posts).last] } }
  end

  def record_post(path, body)
    return unless path.include?("/statuses/")
    assert @second_host.send(:already_reported?, SHA), "at #{(@clock / 60).round} min the second host would take the commit" if @posts.any?
    @posts << body.merge("created_at" => (STARTED + @clock).iso8601, "at" => @clock)
  end

  def pass(seconds)
    @clock += seconds
  end

  def job_starts
    @job_ends_at = @clock + @wait_seconds
  end

  def job_runs?
    !@job_ends_at.nil? && @clock < @job_ends_at
  end

  def on_the_simulated_clock
    test = self
    clock = Process.method(:clock_gettime)
    now = Time.method(:now)
    Process.define_singleton_method(:clock_gettime) { |*_arguments| test.instance_variable_get(:@clock) }
    Time.define_singleton_method(:now) { STARTED + test.instance_variable_get(:@clock) }
    yield
  ensure
    Process.define_singleton_method(:clock_gettime, clock)
    Time.define_singleton_method(:now, now)
  end

  def longest_gap
    @posts.each_cons(2).map { |earlier, later| later["at"] - earlier["at"] }.max
  end

  # Three runs, a shard dispatched twice, a wait after every shard, and a
  # build before every one, because the kept probe is gone each time.
  def test_the_claim_stays_fresh_through_a_check_of_the_longest_stretches
    @scripted[[1, 1]] = [crossed("press / stall_count")]
    @scripted[[1, 2]] = [{ lost: "canceled" }]
    @scripted[[2, 3]] = [crossed("gc / stall_count")]
    kept = File.join(@work, "probes.noindex")
    copy = @poster.method(:restore_kept_probe)
    @poster.define_singleton_method(:restore_kept_probe) { |*arguments| FileUtils.rm_rf(kept); copy.call(*arguments) }
    on_the_simulated_clock { @poster.send(:check_and_report, { sha: SHA, pull_number: 56, base_ref: "main" }) }
    assert_equal 10, @shard_runs.size
    assert_equal "success", @posts.last["state"]
    assert_operator @posts.last["at"], :>, 10 * (POSTER::POOLED_LANE_DEADLINE_SECONDS + POSTER::BUILD_DEADLINE_SECONDS) + 9 * POSTER::POOL_YIELD_LIMIT_SECONDS
    assert_equal POSTER::POOLED_LANE_DEADLINE_SECONDS + 60, longest_gap
    assert_operator longest_gap, :<, POSTER::STALE_PENDING_SECONDS
    descriptions = @posts.map { |post| post["description"].sub("m4-mini-02: ", "") }
    assert_equal ["Run 1, shard 1 of 3", "Yielding to another job before shard 2 of 3", "Building the probe", "Run 1, shard 2 of 3",
                  "Yielding to another job before shard 2 of 3", "Building the probe", "Run 1, shard 2 of 3, dispatch 2 of 3"], descriptions[3, 7]
    assert_includes descriptions, "Yielding to other jobs before run 2"
  end

  # The queue and the measurement together with the wait outlast a claim, so
  # it is the pending status between them that keeps it.
  def test_each_stretch_without_a_refresh_is_shorter_than_a_claim_and_two_are_not
    ending = POSTER::CANCEL_GRACE_SECONDS + POSTER::SWEEP_LIMIT_SECONDS
    stretches = { "a shard" => POSTER::POOLED_LANE_DEADLINE_SECONDS + ending, "a build" => POSTER::BUILD_DEADLINE_SECONDS + ending,
                  "a wait" => POSTER::POOL_YIELD_LIMIT_SECONDS + POSTER::HEAD_POLL_SECONDS }
    assert_equal 190 * 60, POSTER::STALE_PENDING_SECONDS
    stretches.each { |name, seconds| assert_operator seconds, :<, POSTER::STALE_PENDING_SECONDS, name }
    stretches.values.combination(2) { |pair| assert_operator pair.sum, :>, POSTER::STALE_PENDING_SECONDS }
  end

  def test_a_wait_past_its_limit_ends_the_check_with_an_error
    @wait_seconds = POSTER::POOL_YIELD_LIMIT_SECONDS + 1
    on_the_simulated_clock { @poster.send(:check_and_report, { sha: SHA, pull_number: 56, base_ref: "main" }) }
    assert_equal 1, @shard_runs.size
    assert_equal ["error", "m4-mini-02: The check itself failed (CheckTapLatencyForOpenBranches::CheckRefused); see status_check.log there"], @posts.last.values_at("state", "description")
    assert_includes File.read(File.join(@work, "logs", "status_check.log")), "Mac still busy after yielding for 2 hours"
    assert_equal POSTER::POOL_YIELD_LIMIT_SECONDS, @posts[-1]["at"] - @posts[-2]["at"]
  end

  # A claim of exactly 190 minutes is free, and one second less is taken.
  def test_the_second_host_takes_a_commit_only_when_its_claim_is_stale
    @posts << { "context" => POSTER::CONTEXT, "state" => "pending", "description" => "m4-mini-02: Run 1, shard 1 of 3", "created_at" => STARTED.iso8601 }
    on_the_simulated_clock do
      pass(POSTER::STALE_PENDING_SECONDS - 1)
      assert @second_host.send(:already_reported?, SHA)
      pass(1)
      refute @second_host.send(:already_reported?, SHA)
    end
  end
end
