# Unit tests for the ready-head queue, pool priority and yielding after a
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
    @saved_home = ENV["HOME"]
    ENV["HOME"] = @work
    FileUtils.mkdir_p(%w[logs state investigations].map { |name| File.join(@work, name) })
    install_pool(capacity_for("m4-mini-01", []))
  end

  def teardown
    ENV["HOME"] = @saved_home
    FileUtils.rm_rf(@work)
  end

  def pull(number, labels: [], repo: REPO, ref: "branch-#{number}", draft: false)
    { "number" => number, "draft" => draft, "head" => { "ref" => ref, "sha" => "sha#{number}", "repo" => { "full_name" => repo } },
      "labels" => labels.map { |name| { "name" => name } } }
  end

  def candidates_for(list_of_pulls, releases: {}, tips: {})
    poster = CheckTapLatencyForOpenBranches.new(["--work", @work, "--repo", REPO])
    poster.define_singleton_method(:github_get_all) do |path|
      if path.end_with?("/git/matching-refs/heads/")
        heads = list_of_pulls.select { |pull| pull.dig("head", "repo", "full_name") == REPO }
                             .to_h { |pull| [pull.dig("head", "ref"), pull.dig("head", "sha")] }
        heads.delete_if { |ref, sha| ref.nil? || sha.nil? }
        heads.merge(releases).merge(tips).merge("main" => "main-sha").map { |ref, sha| { "ref" => "refs/heads/#{ref}", "object" => { "sha" => sha } } }
      else
        list_of_pulls
      end
    end
    poster.define_singleton_method(:github_get) do |path|
      { "sha" => tips.merge("main" => "main-sha").fetch(path.split("/commits/").last) }
    end
    poster.send(:list_of_candidates)
  end

  # Exercise both pool commands with the candidates the GitHub response produces.
  def priorities_for(list_of_pulls)
    pool = File.join(@work, ".local", "bin", "cluster-pool")
    FileUtils.mkdir_p(File.dirname(pool))
    File.write(pool, "#!/bin/sh\n")
    File.chmod(0o755, pool)
    poster = CheckTapLatencyForOpenBranches.new(["--work", @work])
    %i[@cache_dir @lane_tmp @checkout_dir].each { |name| poster.instance_variable_set(name, @work) }
    poster.instance_variable_set(:@shard, TapLatencyShardPlan::Shard.new(1, %w[press], 33.4))
    # Drafts are filtered from the queue. Check their command directly too.
    candidates = candidates_for(list_of_pulls)
    list_of_pulls.reject { |pull| pull["draft"] == false }.each do |draft|
      candidates << poster.send(:pull_candidate, draft) unless candidates.any? { |head| head[:pull_number] == draft["number"] }
    end
    candidates.map do |candidate|
      poster.instance_variable_set(:@candidate, candidate)
      priorities = [:build_command, :lane_command].map do |method|
        words = poster.send(method, candidate[:sha]).take_while { |word| word != "--" }
        assert_equal [pool, "run"], words.first(2)
        words.include?("--priority") ? words[words.index("--priority") + 1] : "normal"
      end
      [candidate[:pull_number], priorities]
    end.to_h
  end

  # A merge waits for this status on main's releases and on every ready pull
  # request, with or without a release label.
  def test_pool_priority_is_merge_gate_for_every_head_a_merge_waits_for
    numbers = [215, 216, 217, 223, 224, 225, 226, 227]
    priorities = priorities_for(numbers.map { |number| pull(number) })
    [nil, *numbers].each { |number| assert_equal %w[merge-gate merge-gate], priorities[number] }
  end

  def test_pool_priority_does_not_depend_on_release_refs_or_labels
    priorities = priorities_for([pull(1, ref: "release/1"), pull(2, labels: %w[release]),
                                 pull(3, ref: "releases/1"), pull(4, labels: %w[lane-priority pre-release])])
    (1..4).each { |number| assert_equal %w[merge-gate merge-gate], priorities[number] }
  end

  def test_pool_priority_never_elevates_a_draft_even_on_a_release_branch
    priorities = priorities_for([pull(224, ref: "release/1", draft: true, labels: %w[release]), pull(238, draft: true), pull(239, draft: nil)])
    [224, 238, 239].each { |number| assert_equal %w[normal normal], priorities[number] }
  end

  def test_release_heads_precede_lane_priority_then_other_ready_pulls
    pulls = [pull(240, labels: %w[lane-priority]), pull(241), pull(216), pull(225),
             pull(90, labels: %w[release]), pull(95, ref: "release/2"), pull(226, draft: true)]
    candidates = candidates_for(pulls, releases: { "release/2" => "sha95", "release/1" => "stable" })
    assert_equal %w[main-sha stable sha225 sha216 sha95 sha90 sha240 sha241], candidates.map { |c| c[:sha] }
    assert_equal [true] * 6 + [false] * 2, candidates.map { |c| c[:release_gate] }, "a ready pull request that is no release keeps its place"
    assert_equal "release/1", candidates[1][:release_branch]
  end

  def test_release_heads_without_pulls_are_sorted_and_main_still_runs_with_only_drafts
    assert_equal %w[main-sha], candidates_for([]).map { |c| c[:sha] }
    refs = { "release/z" => "last", "release/a" => "first" }
    assert_equal %w[main-sha first last], candidates_for([], releases: refs).map { |c| c[:sha] }
    assert_equal %w[main-sha], candidates_for([pull(228, draft: true), pull(233, draft: true)]).map { |c| c[:sha] }
  end

  def test_release_heads_cannot_bypass_a_draft_and_join_when_ready
    pr = pull(224, ref: "release/next", draft: true)
    refs = { "release/next" => "sha224" }
    assert_equal %w[main-sha sha89], candidates_for([pr, pull(89)], releases: refs).map { |c| c[:sha] }
    pr["draft"] = false
    assert_equal %w[main-sha sha224 sha89], candidates_for([pr, pull(89)], releases: refs).map { |c| c[:sha] }
  end

  def test_release_heads_skip_missing_readiness_ref_and_sha
    missing = pull(216)
    missing.delete("draft")
    no_sha = pull(225)
    no_sha["head"].delete("sha")
    assert_equal %w[main-sha], candidates_for([missing, no_sha, pull(89, ref: nil)]).map { |c| c[:sha] }
  end

  def test_release_heads_consult_only_the_current_branch_tip_even_with_old_priority_and_statuses
    old = pull(226, ref: "topic")
    tip = pull(89, ref: "topic")
    [[old, tip], [tip, old]].each do |pulls|
      candidates = candidates_for(pulls, tips: { "topic" => "sha89" })
      assert_equal %w[main-sha sha89], candidates.map { |c| c[:sha] }
      refute candidates.last[:release_gate]
    end
    duplicated = candidates_for([pull(89), pull(89)])
    assert_equal %w[main-sha sha89], duplicated.map { |c| c[:sha] }
    refs = { "release/1" => "latest" }
    assert_equal %w[main-sha], candidates_for([pull(95, ref: "release/1")], releases: refs).map { |c| c[:sha] }
  end

  def test_release_heads_a_stale_list_cannot_claim_a_replaced_closed_or_draft_pull
    poster = CheckTapLatencyForOpenBranches.new(["--work", @work])
    candidate = candidates_for([pull(89)]).last
    seen = []
    poster.define_singleton_method(:already_reported?) { |_sha| false }
    poster.define_singleton_method(:list_of_changed_paths) { |head| seen << head[:sha]; [] }
    poster.define_singleton_method(:post_status) { |*_args| nil }
    current = pull(89).merge("state" => "open")
    poster.define_singleton_method(:github_get) { |_path| current }
    current["draft"] = true
    poster.send(:check_and_report, candidate)
    current["draft"] = false
    current["state"] = "closed"
    poster.send(:check_and_report, candidate)
    current["state"] = "open"
    current["head"]["sha"] = "new"
    poster.send(:check_and_report, candidate)
    assert_empty seen
    current["head"]["sha"] = "sha89"
    poster.send(:check_and_report, candidate)
    assert_equal ["sha89"], seen
  end

  def test_release_heads_do_not_count_a_standalone_branch_as_main
    poster = CheckTapLatencyForOpenBranches.new(["--work", @work])
    candidate = candidates_for([], releases: { "release/1" => "stable" }).find { |c| c[:sha] == "stable" }
    refute_nil candidate
    poster.define_singleton_method(:github_get) do |path|
      raise "wrong base" unless path.end_with?("/compare/main...stable")
      { "files" => [{ "filename" => "src/ui.cr" }] }
    end
    assert_equal ["src/ui.cr"], poster.send(:list_of_changed_paths, candidate)
    poster.define_singleton_method(:github_get) { |_path| { "sha" => "replacement" } }
    assert_equal "replacement", poster.send(:newer_head, candidate)
  end

  def test_main_then_highest_number_first_without_the_label
    list_of_candidates = candidates_for([pull(82), pull(89), pull(84)])
    assert_equal [nil, 89, 84, 82], list_of_candidates.map { |candidate| candidate[:pull_number] }
    assert_equal "main-sha", list_of_candidates.first[:sha]
  end

  def test_labeled_pull_requests_come_first_highest_number_first
    list_of_pulls = [pull(89), pull(87, labels: %w[lane-priority]), pull(84, labels: %w[bug lane-priority]),
                     pull(85), pull(82, labels: %w[lane-priority])]
    assert_equal [nil, 87, 84, 82, 89, 85], candidates_for(list_of_pulls).map { |candidate| candidate[:pull_number] }
  end

  def test_other_labels_do_not_change_the_order
    list_of_pulls = [pull(80, labels: %w[priority]), pull(81, labels: %w[lane-priority-later])]
    assert_equal [nil, 81, 80], candidates_for(list_of_pulls).map { |candidate| candidate[:pull_number] }
  end

  def test_a_labeled_fork_branch_is_still_never_run
    list_of_pulls = [pull(90, labels: %w[lane-priority], repo: "someone/asset_pipeline"), pull(84)]
    assert_equal [nil, 84], candidates_for(list_of_pulls).map { |candidate| candidate[:pull_number] }
  end

  def test_release_heads_log_the_branch_or_pull_when_a_read_fails
    poster = CheckTapLatencyForOpenBranches.new(["--work", @work])
    messages = []
    poster.define_singleton_method(:log) { |message| messages << message }
    poster.define_singleton_method(:github_get) { |_path| raise IOError, "unavailable" }
    _, branch, pr = candidates_for([pull(89)], releases: { "release/1" => "stable" })
    assert_nil poster.send(:newer_head, branch)
    assert_nil poster.send(:newer_head, pr)
    assert_equal ["stable: reading branch release/1 failed (IOError); running on",
                  "sha89: reading pull 89 failed (IOError); running on"], messages
  end

  def capacity_for(mac_name, tickets)
    JSON.generate("mac_name" => mac_name, "host" => { "total_cores" => 10, "total_ram_gib" => 24.0 },
                  "list_of_live_leases" => [], "list_of_waiting_tickets" => tickets)
  end

  def install_pool(capacity)
    pool = File.join(@work, ".local", "bin", "cluster-pool")
    FileUtils.mkdir_p(File.dirname(pool))
    File.write(pool, <<~SH)
      #!/bin/sh
      [ "$*" = "capacity --json" ] || exit 64
      echo read >> "$HOME/reads"
      echo '#{capacity}'
    SH
    File.chmod(0o755, pool)
  end

  def check_pool_after_lane(capacity)
    install_pool(capacity)
    checked, = checked_shas_for([[candidate("a", 89), candidate("b", 88)]], %w[a b])
    [checked, File.exist?(File.join(@work, "reads")) ? File.readlines(File.join(@work, "reads")).size : 0]
  end

  def test_pool_queue_empty_checks_after_each_run_and_continues
    assert_equal [%w[a b], 2], check_pool_after_lane(capacity_for("m4-mini-01", []))
  end

  def test_pool_queue_one_local_ticket_ends_the_pass_before_the_next_commit
    assert_equal [%w[a], 1], check_pool_after_lane(capacity_for("m4-mini-01", [{"id" => "job"}]))
  end

  def test_pool_queue_on_the_other_mac_does_not_hold_this_mac
    assert_equal [%w[a b], 2], check_pool_after_lane(capacity_for("m4-mini-02", [{"id" => "job"}]))
  end

  def test_pool_queue_is_checked_before_lane_command
    poster = CheckTapLatencyForOpenBranches.new(["--work", @work, "--host", "m4-mini-01"])
    install_pool(capacity_for("m4-mini-01", [{"id" => "job"}]))
    assert poster.send(:pool_jobs_waiting?)
    assert_equal ["read\n"], File.readlines(File.join(@work, "reads"))
  end

  def test_pool_queue_unreadable_or_missing_does_not_look_empty
    assert_equal [%w[a], 1], check_pool_after_lane('{}')
    assert_equal [%w[a], 2], check_pool_after_lane('bad json')
  end

  # No program, or a file that cannot run: nothing says that no job waits.
  def test_pool_queue_with_no_cluster_pool_does_not_look_empty
    poster = CheckTapLatencyForOpenBranches.new(["--work", @work, "--host", "m4-mini-01"])
    refute poster.send(:pool_jobs_waiting?)
    File.chmod(0o644, File.join(@work, ".local", "bin", "cluster-pool"))
    assert poster.send(:pool_jobs_waiting?)
    FileUtils.rm_rf(File.join(@work, ".local"))
    assert poster.send(:pool_jobs_waiting?)
    checked, = checked_shas_for([[candidate("a", 89), candidate("b", 88)]], %w[a b])
    assert_equal %w[a], checked
  end

  def test_pool_queue_without_a_mac_name_cannot_rule_out_local_work
    assert_equal [%w[a], 1], check_pool_after_lane('{"list_of_waiting_tickets":[{"id":"job"}]}')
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
    poster.define_singleton_method(:run_lane) { |_sha| ["success", "PASS", "", "", true] }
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
