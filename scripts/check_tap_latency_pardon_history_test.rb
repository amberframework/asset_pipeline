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
end
