# Unit tests for the CI poster's pardon history (3 pardons in a row's last 10
# runs fail the commit). Standard library only:
#
#   /usr/bin/ruby scripts/check_tap_latency_pardon_history_test.rb
require "minitest/autorun"
require "tmpdir"
require_relative "check_tap_latency_for_open_branches"

class CheckTapLatencyPardonHistoryTest < Minitest::Test
  def setup
    @work = Dir.mktmpdir
    @poster = CheckTapLatencyForOpenBranches.new(["--work", @work])
    FileUtils.mkdir_p(%w[logs state investigations].map { |name| File.join(@work, name) })
  end

  def teardown
    FileUtils.rm_rf(@work)
  end

  def output(pardoned_rows, verdict = "tap-latency lane: PASS (10 gates; 0 known failures held at baseline)")
    pardon_lines = pardoned_rows.map { |row| "pardoned: #{row} / stall_count: 1 in the first run, one event over; 0 in the re-run\n" }
    "#{pardon_lines.join}rows run: press,rerender\n#{verdict}\n"
  end

  def judge(pardoned_rows, state = "success")
    @poster.send(:apply_pardon_history, "a" * 40, 50, state, "tap-latency lane: PASS", output(pardoned_rows))
  end

  def history
    JSON.parse(File.read(File.join(@work, "state", "pardon_history.json")))
  end

  def test_two_pardons_in_ten_runs_pass
    2.times { assert_equal "success", judge(["press"]).first }
    assert_equal 2, history.fetch("press").count { |entry| entry["pardoned"] }
    assert_equal 2, history.fetch("rerender").size
  end

  def test_the_third_pardon_in_ten_runs_fails_and_opens_an_investigation
    2.times { judge(["press"]) }
    state, verdict = judge(["press"])
    assert_equal "failure", state
    assert_includes verdict, "press pardoned in 3 of its last 3 runs"
    assert File.exist?(File.join(@work, "investigations", "press.md"))
    refute File.exist?(File.join(@work, "investigations", "rerender.md"))
  end

  def test_a_pardon_older_than_ten_runs_drops_out
    2.times { judge(["press"]) }
    8.times { judge([]) }
    assert_equal "success", judge(["press"]).first
    assert_equal 10, history.fetch("press").size
  end

  def test_a_clean_run_never_fails_on_old_pardons
    3.times { judge(["press"]) }
    assert_equal "success", judge([]).first
  end

  def test_a_run_without_a_verdict_leaves_no_record
    @poster.send(:apply_pardon_history, "b" * 40, nil, "error", "", "")
    refute File.exist?(File.join(@work, "state", "pardon_history.json"))
  end
  def test_a_row_name_with_a_path_is_never_recorded_or_written
    text = "pardoned: ../../escaped / stall_count: x\nrows run: ../../escaped,press\ntap-latency lane: PASS\n"
    3.times { @poster.send(:apply_pardon_history, "c" * 40, 50, "success", "tap-latency lane: PASS", text) }
    assert_equal ["press"], history.keys
    assert_empty Dir.glob(File.join(@work, "**", "escaped.md"))
    assert_empty Dir.glob(File.join(File.dirname(@work), "escaped.md"))
  end

  def test_a_row_listed_twice_counts_once
    text = "rows run: press,press,press,press,press,press,press,press,press,press\ntap-latency lane: PASS\n"
    @poster.send(:apply_pardon_history, "d" * 40, 50, "success", "tap-latency lane: PASS", text)
    assert_equal 1, history.fetch("press").size
  end

  def test_a_commit_that_edits_its_gates_adds_only_its_pardons
    2.times { judge(["press"]) }
    10.times { @poster.send(:apply_pardon_history, "e" * 40, 50, "success", "tap-latency lane: PASS", output([]), edits_its_gates: true) }
    assert_equal 2, history.fetch("press").size
    assert_equal "failure", judge(["press"]).first
  end

  def test_a_refused_pardon_keeps_the_lane_s_own_failure
    2.times { judge(["press"]) }
    _state, verdict = @poster.send(:apply_pardon_history, "f" * 40, 50, "failure", "tap-latency lane: FAIL (1 of 9 gates crossed)", output(["press"]))
    assert verdict.start_with?("tap-latency lane: FAIL (1 of 9 gates crossed); press pardoned in 3")
  end

  def test_an_unreadable_history_fails_closed
    File.write(File.join(@work, "state", "pardon_history.json"), "{not json")
    assert_raises(CheckTapLatencyForOpenBranches::CheckRefused) { judge(["press"]) }
  end
end
