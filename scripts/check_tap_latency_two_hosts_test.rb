# Unit tests for the CI poster's two-host rules: the host label, the claim
# that keeps two hosts off one commit, the per-host baseline and the carried
# single-host result. Standard library only:
#
#   /usr/bin/ruby scripts/check_tap_latency_two_hosts_test.rb
require "minitest/autorun"
require "tmpdir"
require_relative "check_tap_latency_for_open_branches"

class CheckTapLatencyTwoHostsTest < Minitest::Test
  CLAIM = CheckTapLatencyForOpenBranches::CLAIM_TEXT

  def setup
    @work = Dir.mktmpdir
    FileUtils.mkdir_p(%w[logs state investigations].map { |name| File.join(@work, name) })
  end

  def teardown
    FileUtils.rm_rf(@work)
  end

  def poster(*arguments)
    CheckTapLatencyForOpenBranches.new(["--work", @work] + arguments)
  end

  def status(id, at, description, state: "pending", context: CheckTapLatencyForOpenBranches::CONTEXT)
    { "id" => id, "created_at" => at, "description" => description, "state" => state, "context" => context }
  end

  def test_the_host_label_comes_from_the_option_then_the_file_then_the_default
    assert_equal "m4-mini-01", poster.instance_variable_get(:@host_label)
    File.write(File.join(@work, "host_label"), "m4-mini-02\n")
    assert_equal "m4-mini-02", poster.instance_variable_get(:@host_label)
    assert_equal "m4-mini-03", poster("--host", "m4-mini-03").instance_variable_get(:@host_label)
  end

  def test_a_host_label_that_could_leave_the_lane_folder_is_refused
    assert_raises(ArgumentError) { poster("--host", "../m4-mini-02") }
  end

  def test_every_host_posts_the_same_context
    assert_equal "tap-latency (our runner)", poster("--host", "m4-mini-02").instance_variable_get(:@context)
    assert_equal "tap-latency (our runner)", poster.instance_variable_get(:@context)
  end

  def test_the_earliest_claim_wins_and_the_later_one_leaves
    first = status(10, "2026-11-30T22:00:00Z", "m4-mini-01: #{CLAIM}")
    second = status(11, "2026-11-30T22:00:03Z", "m4-mini-02: #{CLAIM}")
    list_of_statuses = [second, first]
    assert poster.send(:claim_won?, list_of_statuses, first)
    refute poster("--host", "m4-mini-02").send(:claim_won?, list_of_statuses, second)
  end

  def test_claims_in_the_same_second_go_to_the_lower_id
    first = status(20, "2026-11-30T22:00:00Z", "m4-mini-02: #{CLAIM}")
    second = status(21, "2026-11-30T22:00:00Z", "m4-mini-01: #{CLAIM}")
    assert poster("--host", "m4-mini-02").send(:claim_won?, [second, first], first)
    refute poster.send(:claim_won?, [second, first], second)
  end

  def test_an_old_claim_and_other_pending_statuses_do_not_count
    old_claim = status(1, "2026-11-30T18:00:00Z", "m4-mini-01: #{CLAIM}")
    running = status(2, "2026-11-30T21:59:50Z", "m4-mini-01: Running make test-latency-macos")
    other_context = status(3, "2026-11-30T21:59:59Z", "m4-mini-01: #{CLAIM}", context: "other")
    own = status(4, "2026-11-30T22:00:00Z", "m4-mini-02: #{CLAIM}")
    assert poster("--host", "m4-mini-02").send(:claim_won?, [own, other_context, running, old_claim], own)
  end

  def test_the_own_claim_counts_before_the_list_shows_it
    own = status(5, "2026-11-30T22:00:00Z", "m4-mini-02: #{CLAIM}")
    assert poster("--host", "m4-mini-02").send(:claim_won?, [], own)
  end

  def checkout_with(files)
    checkout = File.join(@work, "checkout")
    files.each do |relative, contents|
      FileUtils.mkdir_p(File.dirname(File.join(checkout, relative)))
      File.write(File.join(checkout, relative), contents)
    end
    checkout
  end

  def resolve(host_poster, checkout, list_of_paths, main: [("c" * 40), nil])
    host_poster.instance_variable_set(:@checkout_dir, checkout)
    host_poster.instance_variable_set(:@lane_tmp, File.join(@work, "tmp").tap { |dir| FileUtils.mkdir_p(dir) })
    host_poster.define_singleton_method(:main_baseline) { main }
    host_poster.send(:resolve_baseline, list_of_paths)
  end

  def test_m4_mini_01_keeps_the_makefile_baseline
    checkout = checkout_with("Makefile" => "LATENCY_BASELINE ?= x\n")
    assert_equal [nil, "spec/native_macos/latency/baseline.json at this commit"], resolve(poster, checkout, [])
  end

  def test_another_host_uses_its_own_file_at_the_commit
    checkout = checkout_with("Makefile" => "LATENCY_BASELINE ?= x\n", "spec/native_macos/latency/baseline.m4-mini-02.json" => "{}")
    path, source = resolve(poster("--host", "m4-mini-02"), checkout, [])
    assert_equal File.join(checkout, "spec/native_macos/latency/baseline.m4-mini-02.json"), path
    assert_equal "spec/native_macos/latency/baseline.m4-mini-02.json at this commit", source
  end

  def test_another_host_falls_back_to_mains_copy
    checkout = checkout_with("Makefile" => "LATENCY_BASELINE ?= x\n")
    path, source = resolve(poster("--host", "m4-mini-02"), checkout, ["src/ui/view.cr"], main: ["d" * 40, "{\"rows\":{}}\n"])
    assert_equal "{\"rows\":{}}\n", File.read(path)
    assert_equal "spec/native_macos/latency/baseline.m4-mini-02.json from main at dddddddddddd", source
  end

  def test_a_commit_that_rebaselines_m4_mini_01_is_left_to_it
    checkout = checkout_with("Makefile" => "LATENCY_BASELINE ?= x\n")
    assert_nil resolve(poster("--host", "m4-mini-02"), checkout, ["spec/native_macos/latency/baseline.json"], main: ["d" * 40, "{}"])
  end

  def test_a_host_with_no_baseline_anywhere_leaves_the_commit
    checkout = checkout_with("Makefile" => "LATENCY_BASELINE ?= x\n")
    assert_nil resolve(poster("--host", "m4-mini-02"), checkout, [])
  end

  def test_a_makefile_that_cannot_take_another_baseline_leaves_the_commit
    checkout = checkout_with("Makefile" => "test-latency-macos:\n", "spec/native_macos/latency/baseline.m4-mini-02.json" => "{}")
    assert_nil resolve(poster("--host", "m4-mini-02"), checkout, [])
  end

  def test_a_single_host_result_is_carried_over_once
    host_poster = poster("--host", "m4-mini-02")
    posted = []
    host_poster.define_singleton_method(:github_post) { |path, body| posted << [path, body] }
    legacy = status(7, "2026-11-30T21:00:00Z", "tap-latency lane: FAIL (1 of 257 gates crossed)", state: "failure",
                    context: CheckTapLatencyForOpenBranches::LEGACY_CONTEXT)
    assert host_poster.send(:carry_legacy_status, "a" * 40, [legacy])
    assert_equal "failure", posted.first[1]["state"]
    assert_equal "tap-latency (our runner)", posted.first[1]["context"]
    assert_equal "m4-mini-01 (carried over): tap-latency lane: FAIL (1 of 257 gates crossed)", posted.first[1]["description"]
  end

  def test_a_pending_single_host_status_is_not_carried
    host_poster = poster
    host_poster.define_singleton_method(:github_post) { |*_arguments| flunk "nothing may be posted" }
    legacy = status(8, "2026-11-30T21:00:00Z", "Running make test-latency-macos", context: CheckTapLatencyForOpenBranches::LEGACY_CONTEXT)
    refute host_poster.send(:carry_legacy_status, "a" * 40, [legacy])
    refute host_poster.send(:carry_legacy_status, "a" * 40, [])
  end

  def test_a_pending_status_outlasts_a_pooled_lane
    assert_operator CheckTapLatencyForOpenBranches::STALE_PENDING_SECONDS, :>, CheckTapLatencyForOpenBranches::POOLED_LANE_DEADLINE_SECONDS
  end
end
