# Unit tests for the order a pass takes pull requests in: the lane-priority
# label first, then the highest number. Standard library only:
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
end
