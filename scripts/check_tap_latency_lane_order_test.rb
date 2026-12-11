# Unit tests for the order a pass takes pull requests in: the lane-priority
# label first, then the highest number, and the list read again after each
# lane. Standard library only:
#
#   /usr/bin/ruby scripts/check_tap_latency_lane_order_test.rb
require "minitest/autorun"
require "tmpdir"
require_relative "check_tap_latency_for_open_branches"

class CheckTapLatencyLaneOrderTest < Minitest::Test
  REPO = "amberframework/asset_pipeline"

  def setup
    @work = Dir.mktmpdir
    FileUtils.mkdir_p(%w[logs state investigations].map { |name| File.join(@work, name) })
  end

  def teardown
    FileUtils.rm_rf(@work)
  end

  def pull(number, labels: [], repo: REPO)
    { "number" => number, "head" => { "sha" => "sha#{number}", "repo" => { "full_name" => repo } },
      "labels" => labels.map { |name| { "name" => name } } }
  end

  def candidates_for(list_of_pulls)
    poster = CheckTapLatencyForOpenBranches.new(["--work", @work, "--repo", REPO])
    poster.define_singleton_method(:github_get_all) { |_path| list_of_pulls }
    poster.define_singleton_method(:github_get) { |_path| { "sha" => "main-sha" } }
    poster.send(:list_of_candidates)
  end

  def test_without_the_label_the_highest_number_comes_first_then_main
    list_of_candidates = candidates_for([pull(82), pull(89), pull(84)])
    assert_equal [89, 84, 82, nil], list_of_candidates.map { |candidate| candidate[:pull_number] }
    assert_equal "main-sha", list_of_candidates.last[:sha]
  end

  def test_labeled_pull_requests_come_first_highest_number_first
    list_of_pulls = [pull(89), pull(87, labels: %w[lane-priority]), pull(84, labels: %w[bug lane-priority]),
                     pull(85), pull(82, labels: %w[lane-priority])]
    assert_equal [87, 84, 82, 89, 85, nil], candidates_for(list_of_pulls).map { |candidate| candidate[:pull_number] }
  end

  def test_other_labels_do_not_change_the_order
    list_of_pulls = [pull(80, labels: %w[priority]), pull(81, labels: %w[lane-priority-later])]
    assert_equal [81, 80, nil], candidates_for(list_of_pulls).map { |candidate| candidate[:pull_number] }
  end

  def test_a_labeled_fork_branch_is_still_never_run
    list_of_pulls = [pull(90, labels: %w[lane-priority], repo: "someone/asset_pipeline"), pull(84)]
    assert_equal [84, nil], candidates_for(list_of_pulls).map { |candidate| candidate[:pull_number] }
  end

  # Drives check_each_candidate with each read of the list taken from
  # list_of_reads in turn; the shas in list_of_lane_shas run a lane.
  def checked_shas_for(list_of_reads, list_of_lane_shas)
    poster = CheckTapLatencyForOpenBranches.new(["--work", @work, "--repo", REPO])
    reads = list_of_reads.dup
    list_of_checked_shas = []
    poster.define_singleton_method(:list_of_candidates) { reads.length > 1 ? reads.shift : reads.first }
    poster.define_singleton_method(:check_and_report) do |candidate|
      list_of_checked_shas << candidate[:sha]
      @count_of_lane_runs += 1 if list_of_lane_shas.include?(candidate[:sha])
    end
    poster.send(:check_each_candidate)
    [list_of_checked_shas, reads.length]
  end

  def test_a_failed_read_after_a_lane_keeps_the_previous_list
    poster = CheckTapLatencyForOpenBranches.new(["--work", @work, "--repo", REPO])
    count_of_reads = 0
    list_of_checked_shas = []
    poster.define_singleton_method(:list_of_candidates) do
      count_of_reads += 1
      raise "GitHub said 502" if count_of_reads > 1
      [{ sha: "a1", pull_number: 89 }, { sha: "b1", pull_number: 88 }, { sha: "main1", pull_number: nil }]
    end
    poster.define_singleton_method(:check_and_report) do |candidate|
      list_of_checked_shas << candidate[:sha]
      @count_of_lane_runs += 1
    end
    poster.send(:check_each_candidate)
    assert_equal %w[a1 b1 main1], list_of_checked_shas
    assert_equal 4, count_of_reads
  end

  # Runs the real check_and_report with everything around the lane stubbed,
  # and returns how many lanes it counted.
  def count_of_lane_runs_for(claim_won:, already_reported: false)
    poster = CheckTapLatencyForOpenBranches.new(["--work", @work, "--repo", REPO])
    checkout = File.join(@work, "checkout")
    poster.define_singleton_method(:log) { |_message| nil }
    poster.define_singleton_method(:already_reported?) { |_sha| already_reported }
    poster.define_singleton_method(:list_of_changed_paths) { |_candidate| ["src/ui/native/button.cr"] }
    poster.define_singleton_method(:touches_native_ui?) { |_list_of_paths| true }
    poster.define_singleton_method(:start_run) do |label|
      @run_id = label
      @checkout_dir = checkout
    end
    poster.define_singleton_method(:finish_run) { @run_id = nil }
    poster.define_singleton_method(:prepare_probe) { |_sha| nil }
    poster.define_singleton_method(:toolchain_id) { "f" * 64 }
    poster.define_singleton_method(:select_rows) { |_sha, _candidate, _paths| TapLatencyRowSelection.new(nil, head: nil, base: nil).perform }
    poster.define_singleton_method(:prepare_checkout) do |_sha|
      FileUtils.mkdir_p(File.join(checkout, "spec/native_macos/latency"))
      File.write(File.join(checkout, "spec/native_macos/latency/thresholds.yml"), "")
    end
    poster.define_singleton_method(:resolve_baseline) { |_list_of_paths| [nil, "baseline.json"] }
    poster.define_singleton_method(:claim) { |_sha| claim_won }
    poster.define_singleton_method(:post_status) { |*_arguments| nil }
    poster.define_singleton_method(:run_lane) { |_sha| ["success", "PASS", "", ""] }
    poster.define_singleton_method(:apply_pardon_history) { |_sha, _pull, state, verdict, _output, **_options| [state, verdict] }
    poster.define_singleton_method(:comment_tables) { |*_arguments| nil }
    poster.send(:check_and_report, { sha: "a" * 40, pull_number: 89 })
    poster.instance_variable_get(:@count_of_lane_runs)
  end

  def test_a_won_claim_counts_one_lane
    assert_equal 1, count_of_lane_runs_for(claim_won: true)
  end

  def test_a_lost_claim_counts_no_lane
    assert_equal 0, count_of_lane_runs_for(claim_won: false)
  end

  def test_an_already_reported_commit_counts_no_lane
    assert_equal 0, count_of_lane_runs_for(claim_won: true, already_reported: true)
  end

  def candidate(sha, pull_number = nil)
    { sha: sha, pull_number: pull_number }
  end

  def test_after_a_lane_a_pushed_branch_is_taken_at_its_new_head
    first_read = [candidate("a1", 89), candidate("b1", 88), candidate("main1")]
    second_read = [candidate("b2", 88), candidate("main1")]
    list_of_checked_shas, _ = checked_shas_for([first_read, second_read], %w[a1])
    assert_equal %w[a1 b2 main1], list_of_checked_shas
  end

  def test_after_a_lane_a_newly_labeled_pull_request_comes_next
    first_read = [candidate("a1", 89), candidate("b1", 88), candidate("c1", 63), candidate("main1")]
    second_read = [candidate("c1", 63), candidate("b1", 88), candidate("main1")]
    list_of_checked_shas, _ = checked_shas_for([first_read, second_read], %w[a1])
    assert_equal %w[a1 c1 b1 main1], list_of_checked_shas
  end

  def test_a_commit_checked_in_this_pass_is_not_checked_again
    read = [candidate("a1", 89), candidate("b1", 88), candidate("main1")]
    list_of_checked_shas, _ = checked_shas_for([read, read, read, read], %w[a1 b1 main1])
    assert_equal %w[a1 b1 main1], list_of_checked_shas
  end

  def test_without_a_lane_the_list_is_read_once
    read = [candidate("a1", 89), candidate("b1", 88), candidate("main1")]
    list_of_checked_shas, count_of_reads_left = checked_shas_for([read, read, read], [])
    assert_equal %w[a1 b1 main1], list_of_checked_shas
    assert_equal 2, count_of_reads_left
  end
end
