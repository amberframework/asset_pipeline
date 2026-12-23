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

  def test_a_stale_claim_and_another_context_do_not_count
    stale_claim = status(1, "2026-11-30T18:00:00Z", "m4-mini-01: #{CLAIM}")
    other_context = status(3, "2026-11-30T21:59:59Z", "m4-mini-01: #{CLAIM}", context: "other")
    own = status(4, "2026-11-30T22:00:00Z", "m4-mini-02: #{CLAIM}")
    assert poster("--host", "m4-mini-02").send(:claim_won?, [own, other_context, stale_claim], own)
  end

  def test_an_earlier_claim_wins_however_long_ago_it_was_fresh
    # A slow checkout put this host's claim ten minutes after the other's.
    earlier = status(1, "2026-11-30T21:50:00Z", "m4-mini-01: #{CLAIM}")
    own = status(2, "2026-11-30T22:00:00Z", "m4-mini-02: #{CLAIM}")
    refute poster("--host", "m4-mini-02").send(:claim_won?, [own, earlier], own)
  end

  def test_a_fresh_run_or_a_result_before_the_claim_means_the_commit_is_taken
    own = status(5, "2026-11-30T22:00:00Z", "m4-mini-02: #{CLAIM}")
    running = status(4, "2026-11-30T21:59:59Z", "m4-mini-01: Running make test-latency-macos")
    result = status(4, "2026-11-30T21:59:59Z", "m4-mini-01: tap-latency lane: PASS", state: "success")
    refute poster("--host", "m4-mini-02").send(:claim_won?, [own, running], own)
    refute poster("--host", "m4-mini-02").send(:claim_won?, [own, result], own)
  end

  def test_a_stale_run_before_the_claim_leaves_the_commit_free
    stale_running = status(4, "2026-11-30T18:00:00Z", "m4-mini-01: Running make test-latency-macos")
    own = status(5, "2026-11-30T22:00:00Z", "m4-mini-02: #{CLAIM}")
    assert poster("--host", "m4-mini-02").send(:claim_won?, [own, stale_running], own)
  end

  def test_a_claim_loses_when_another_host_starts_after_it
    own = status(5, "2026-11-30T22:00:00Z", "m4-mini-02: #{CLAIM}")
    running = status(6, "2026-11-30T22:00:05Z", "m4-mini-01: Running make test-latency-macos")
    refute poster("--host", "m4-mini-02").send(:claim_won?, [running, own], own)
  end

  def test_the_own_claim_counts_before_the_list_shows_it
    own = status(5, "2026-11-30T22:00:00Z", "m4-mini-02: #{CLAIM}")
    assert poster("--host", "m4-mini-02").send(:claim_won?, [], own)
  end

  def test_a_losing_claim_that_covers_a_result_puts_it_back
    host_poster = poster("--host", "m4-mini-02")
    posted = []
    host_poster.define_singleton_method(:github_post) { |path, body| posted << body }
    result = status(4, "2026-11-30T21:59:59Z", "m4-mini-01: tap-latency lane: PASS (257 gates)", state: "success")
    own = status(5, "2026-11-30T22:00:00Z", "m4-mini-02: #{CLAIM}")
    host_poster.send(:restore_covered_result, "a" * 40, [own, result], own)
    assert_equal [{ "state" => "success", "context" => "tap-latency (our runner)", "description" => "m4-mini-01: tap-latency lane: PASS (257 gates)" }], posted
  end

  def test_a_losing_claim_under_a_newer_status_posts_nothing
    host_poster = poster("--host", "m4-mini-02")
    host_poster.define_singleton_method(:github_post) { |*_arguments| flunk "nothing may be posted" }
    earlier = status(4, "2026-11-30T21:59:59Z", "m4-mini-01: #{CLAIM}")
    own = status(5, "2026-11-30T22:00:00Z", "m4-mini-02: #{CLAIM}")
    running = status(6, "2026-11-30T22:00:20Z", "m4-mini-01: Running make test-latency-macos")
    host_poster.send(:restore_covered_result, "a" * 40, [running, own, earlier], own)
    host_poster.send(:restore_covered_result, "a" * 40, [own, earlier], own)
  end

  def checkout_with(files)
    checkout = File.join(@work, "checkout")
    files.each do |relative, contents|
      FileUtils.mkdir_p(File.dirname(File.join(checkout, relative)))
      File.write(File.join(checkout, relative), contents)
    end
    checkout
  end

  def resolve(host_poster, checkout, list_of_paths, main: [("c" * 40), nil], lane_host_on_main: false)
    host_poster.instance_variable_set(:@checkout_dir, checkout)
    host_poster.define_singleton_method(:main_has_baseline?) { |_path| lane_host_on_main }
    host_poster.instance_variable_set(:@lane_tmp, File.join(@work, "tmp").tap { |dir| FileUtils.mkdir_p(dir) })
    host_poster.define_singleton_method(:main_baseline) { main }
    host_poster.send(:resolve_baseline, list_of_paths)
  end

  def test_m4_mini_01_keeps_the_makefile_baseline
    checkout = checkout_with("Makefile" => "\t--baseline $(LATENCY_BASELINE)\n")
    assert_equal [nil, "spec/native_macos/latency/baseline.json at this commit"], resolve(poster, checkout, [])
  end

  def test_the_lane_host_is_m4_mini_02_unless_work_lane_host_names_another
    assert_equal "m4-mini-02", poster.instance_variable_get(:@lane_host)
    File.write(File.join(@work, "lane_host"), "any\n")
    assert_equal "any", poster.instance_variable_get(:@lane_host)
    File.write(File.join(@work, "lane_host"), "../elsewhere\n")
    assert_equal "m4-mini-02", poster.instance_variable_get(:@lane_host)
  end

  def test_m4_mini_01_leaves_a_commit_the_lane_host_can_measure_with_its_own_file
    checkout = checkout_with("Makefile" => "\t--baseline $(LATENCY_BASELINE)\n", "spec/native_macos/latency/baseline.m4-mini-02.json" => "{}")
    host_poster = poster
    assert_nil resolve(host_poster, checkout, ["src/ui/view.cr"])
    assert_equal "m4-mini-02", host_poster.instance_variable_get(:@left_to)
  end

  def test_m4_mini_01_leaves_a_commit_the_lane_host_measures_from_mains_copy
    checkout = checkout_with("Makefile" => "\t--baseline $(LATENCY_BASELINE)\n")
    assert_nil resolve(poster, checkout, ["src/ui/view.cr"], lane_host_on_main: true)
  end

  def test_m4_mini_01_takes_a_commit_that_rebaselines_only_m4_mini_01
    checkout = checkout_with("Makefile" => "\t--baseline $(LATENCY_BASELINE)\n", "spec/native_macos/latency/baseline.m4-mini-02.json" => "{}")
    assert_equal [nil, "spec/native_macos/latency/baseline.json at this commit"],
                 resolve(poster, checkout, ["spec/native_macos/latency/baseline.json"], lane_host_on_main: true)
  end

  def test_m4_mini_01_takes_a_commit_whose_makefile_only_reads_baseline_json
    checkout = checkout_with("Makefile" => "test-latency-macos:\n")
    assert_equal [nil, "spec/native_macos/latency/baseline.json at this commit"], resolve(poster, checkout, [], lane_host_on_main: true)
  end

  def test_every_host_takes_lanes_when_work_lane_host_says_any
    File.write(File.join(@work, "lane_host"), "any\n")
    checkout = checkout_with("Makefile" => "\t--baseline $(LATENCY_BASELINE)\n", "spec/native_macos/latency/baseline.m4-mini-02.json" => "{}")
    assert_equal [nil, "spec/native_macos/latency/baseline.json at this commit"], resolve(poster, checkout, ["src/ui/view.cr"])
  end

  def test_m4_mini_02_leaves_commits_to_a_lane_host_named_in_work_lane_host
    File.write(File.join(@work, "lane_host"), "m4-mini-01\n")
    checkout = checkout_with("Makefile" => "\t--baseline $(LATENCY_BASELINE)\n", "spec/native_macos/latency/baseline.m4-mini-02.json" => "{}")
    host_poster = poster("--host", "m4-mini-02")
    assert_nil resolve(host_poster, checkout, ["src/ui/view.cr"])
    assert_equal "m4-mini-01", host_poster.instance_variable_get(:@left_to)
  end

  # Under the default lane host, exactly one of the two hosts measures each commit.
  def test_exactly_one_host_measures_each_commit_by_default
    baseline_json = "spec/native_macos/latency/baseline.json"
    mini_02_json = "spec/native_macos/latency/baseline.m4-mini-02.json"
    new_makefile = "\t--baseline $(LATENCY_BASELINE)\n"
    [new_makefile, "test-latency-macos:\n"].product([true, false], [true, false], [[], ["src/ui/view.cr"], [baseline_json], [baseline_json, mini_02_json], nil]) do |makefile, own_file, on_main, paths|
      files = { "Makefile" => makefile }
      files[mini_02_json] = "{}" if own_file
      FileUtils.rm_rf(File.join(@work, "checkout"))
      checkout = checkout_with(files)
      main = on_main ? ["d" * 40, "{}"] : [("c" * 40), nil]
      taken = [poster, poster("--host", "m4-mini-02")].count do |host_poster|
        resolve(host_poster, checkout, paths, main: main, lane_host_on_main: on_main)
      end
      assert_equal 1, taken, "makefile=#{makefile.inspect} own_file=#{own_file} on_main=#{on_main} paths=#{paths.inspect}"
    end
  end

  def test_another_host_uses_its_own_file_at_the_commit
    checkout = checkout_with("Makefile" => "\t--baseline $(LATENCY_BASELINE)\n", "spec/native_macos/latency/baseline.m4-mini-02.json" => "{}")
    path, source = resolve(poster("--host", "m4-mini-02"), checkout, [])
    assert_equal File.join(checkout, "spec/native_macos/latency/baseline.m4-mini-02.json"), path
    assert_equal "spec/native_macos/latency/baseline.m4-mini-02.json at this commit", source
  end

  def test_another_host_falls_back_to_mains_copy
    checkout = checkout_with("Makefile" => "\t--baseline $(LATENCY_BASELINE)\n")
    path, source = resolve(poster("--host", "m4-mini-02"), checkout, ["src/ui/view.cr"], main: ["d" * 40, "{\"rows\":{}}\n"])
    assert_equal "{\"rows\":{}}\n", File.read(path)
    assert_equal "spec/native_macos/latency/baseline.m4-mini-02.json from main at dddddddddddd", source
  end

  def test_a_commit_that_rebaselines_m4_mini_01_is_left_to_it
    checkout = checkout_with("Makefile" => "\t--baseline $(LATENCY_BASELINE)\n")
    assert_nil resolve(poster("--host", "m4-mini-02"), checkout, ["spec/native_macos/latency/baseline.json"], main: ["d" * 40, "{}"])
  end

  def test_a_host_with_no_baseline_anywhere_leaves_the_commit
    checkout = checkout_with("Makefile" => "\t--baseline $(LATENCY_BASELINE)\n")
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

  def test_a_commit_that_rebaselines_both_hosts_can_run_anywhere
    checkout = checkout_with("Makefile" => "\t--baseline $(LATENCY_BASELINE)\n", "spec/native_macos/latency/baseline.m4-mini-02.json" => "{}")
    list_of_paths = ["spec/native_macos/latency/baseline.json", "spec/native_macos/latency/baseline.m4-mini-02.json"]
    path, _source = resolve(poster("--host", "m4-mini-02"), checkout, list_of_paths)
    assert_equal File.join(checkout, "spec/native_macos/latency/baseline.m4-mini-02.json"), path
  end

  def test_a_commit_that_rebaselines_only_m4_mini_01_is_left_to_it_once_main_has_both
    checkout = checkout_with("Makefile" => "\t--baseline $(LATENCY_BASELINE)\n", "spec/native_macos/latency/baseline.m4-mini-02.json" => "{}")
    assert_nil resolve(poster("--host", "m4-mini-02"), checkout, ["spec/native_macos/latency/baseline.json"])
  end

  def test_a_fresh_single_host_run_in_progress_counts_as_taken
    host_poster = poster("--host", "m4-mini-02")
    host_poster.define_singleton_method(:github_post) { |*_arguments| flunk "nothing may be posted" }
    running = status(9, Time.now.utc.iso8601, "Running make test-latency-macos", context: CheckTapLatencyForOpenBranches::LEGACY_CONTEXT)
    assert host_poster.send(:carry_legacy_status, "a" * 40, [running])
  end

  def test_a_stale_pending_single_host_status_is_not_carried
    host_poster = poster
    host_poster.define_singleton_method(:github_post) { |*_arguments| flunk "nothing may be posted" }
    legacy = status(8, "2026-11-29T12:00:00Z", "Running make test-latency-macos", context: CheckTapLatencyForOpenBranches::LEGACY_CONTEXT)
    refute host_poster.send(:carry_legacy_status, "a" * 40, [legacy])
    refute host_poster.send(:carry_legacy_status, "a" * 40, [])
  end

  def test_a_long_description_keeps_its_host_and_its_note
    host_poster = poster("--host", "m4-mini-02")
    posted = []
    host_poster.define_singleton_method(:github_post) { |_path, body| posted << body }
    host_poster.send(:post_status, "a" * 40, "failure", "tap-latency lane: FAIL (" + "x" * 200 + ")", CheckTapLatencyForOpenBranches::GATE_FILES_NOTE)
    description = posted.first["description"]
    assert_equal 140, description.size
    assert description.start_with?("m4-mini-02: tap-latency lane: FAIL")
    assert description.end_with?(CheckTapLatencyForOpenBranches::GATE_FILES_NOTE)
  end

  def test_a_pending_status_outlasts_a_pooled_lane
    assert_operator CheckTapLatencyForOpenBranches::STALE_PENDING_SECONDS, :>, CheckTapLatencyForOpenBranches::POOLED_LANE_DEADLINE_SECONDS
  end
end
