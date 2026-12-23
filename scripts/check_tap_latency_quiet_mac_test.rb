# Unit tests for the CI poster's quiet Mac (runner jobs and the wallpaper
# paused while a lane runs, resumed afterwards). Standard library only:
#
#   /usr/bin/ruby scripts/check_tap_latency_quiet_mac_test.rb
require "minitest/autorun"
require "tmpdir"
require_relative "check_tap_latency_for_open_branches"

class CheckTapLatencyQuietMacTest < Minitest::Test
  Row = TapLatencyQuietMac::ProcessRow
  SCRIPT = File.expand_path("check_tap_latency_for_open_branches.rb", __dir__)

  # The lane holds the whole Mac in cluster-pool, so no pool job runs beside it.
  def test_the_pooled_lane_holds_the_whole_mac
    home = Dir.mktmpdir
    pool = File.join(home, ".local", "bin", "cluster-pool")
    FileUtils.mkdir_p(File.dirname(pool))
    File.write(pool, "#!/bin/sh\n")
    File.chmod(0o755, pool)
    saved_home = ENV["HOME"]
    ENV["HOME"] = home
    poster = CheckTapLatencyForOpenBranches.new(["--work", @work])
    poster.instance_variable_set(:@candidate, { pull_number: nil, release_gate: true }) # main
    poster.instance_variable_set(:@cache_dir, File.join(@work, "cache"))
    give_a_shard(poster)
    command = poster.send(:lane_command, "0123456789abcdef")
    pool_words = command.take_while { |word| word != "--" }
    assert_equal [pool, "run"], pool_words.first(2)
    assert_includes pool_words, "--whole-mac"
    assert_equal %w[--isolate timing], pool_words[pool_words.index("--isolate"), 2]
    assert_equal %w[--time 720s], pool_words[pool_words.index("--time"), 2]
    assert_includes pool_words, "--exact"
    assert_equal %w[--priority merge-gate], pool_words[pool_words.index("--priority"), 2]
    assert_equal %w[--cores 8], pool_words[pool_words.index("--cores"), 2]
    assert_equal %w[--ram 4], pool_words[pool_words.index("--ram"), 2]
    refute_includes pool_words, "--card"
  ensure
    ENV["HOME"] = saved_home
    FileUtils.rm_rf(home) if home
  end

  # A Mac with the lane's resource card sizes the lane's RAM from it, and still
  # keeps the eight cores and the whole Mac.
  def test_the_pooled_lane_uses_its_resource_card_when_installed
    home = Dir.mktmpdir
    pool = File.join(home, ".local", "bin", "cluster-pool")
    FileUtils.mkdir_p(File.dirname(pool))
    File.write(pool, "#!/bin/sh\n")
    File.chmod(0o755, pool)
    card_file = File.join(home, ".config", "cluster-pool", "resource_cards.json")
    FileUtils.mkdir_p(File.dirname(card_file))
    File.write(card_file, JSON.generate("list_of_cards" => [{ "card_name" => "job-tap-latency", "ram_gib" => 1.0 }]))
    saved_home = ENV["HOME"]
    ENV["HOME"] = home
    poster = CheckTapLatencyForOpenBranches.new(["--work", @work])
    poster.instance_variable_set(:@candidate, { pull_number: nil, release_gate: true }) # main
    poster.instance_variable_set(:@cache_dir, File.join(@work, "cache"))
    give_a_shard(poster)
    pool_words = poster.send(:lane_command, "0123456789abcdef").take_while { |word| word != "--" }
    assert_equal %w[--card job-tap-latency], pool_words[pool_words.index("--card"), 2]
    refute_includes pool_words, "--ram"
    assert_includes pool_words, "--whole-mac"
    assert_equal %w[--isolate timing], pool_words[pool_words.index("--isolate"), 2]
    assert_equal %w[--time 720s], pool_words[pool_words.index("--time"), 2]
    assert_includes pool_words, "--exact"
    assert_equal %w[--priority merge-gate], pool_words[pool_words.index("--priority"), 2]
    assert_equal %w[--cores 8], pool_words[pool_words.index("--cores"), 2]
  ensure
    ENV["HOME"] = saved_home
    FileUtils.rm_rf(home) if home
  end

  # lane_command runs one shard of a run.
  def give_a_shard(poster)
    poster.instance_variable_set(:@lane_tmp, File.join(@work, "tmp"))
    poster.instance_variable_set(:@shard, TapLatencyShardPlan::Shard.new(1, %w[press], 33.4))
    poster.instance_variable_set(:@shard_count, 1)
  end

  def setup
    @work = Dir.mktmpdir
    FileUtils.mkdir_p(%w[logs state].map { |name| File.join(@work, name) })
    @state = File.join(@work, "state", "quiet_pause.json")
    @signals = []
    @log = []
    @delivered = true
    @quiet = TapLatencyQuietMac.new(@state, log: ->(line) { @log << line }, current_user: "agentc",
                                            send_signal: lambda { |signal, user, pids|
                                              @signals << [signal, user, pids]
                                              @delivered
                                            })
  end

  def teardown
    FileUtils.rm_rf(@work)
  end

  # A runner's Listener and Worker, a job step with a child (headless
  # Chrome), the wallpaper, and processes that are not targets.
  def rows(stat: "S")
    [
      Row.new(100, 1, 100, "ci", "S", "/Users/ci/actions-runner/premium-1/bin/Runner.Listener run"),
      Row.new(101, 100, 100, "ci", "S", "/Users/ci/actions-runner/premium-1/bin/Runner.Worker spawnclient 162 165"),
      Row.new(102, 101, 102, "ci", stat, "/bin/bash -e /Users/ci/actions-runner/premium-1/_work/_temp/step.sh"),
      Row.new(103, 102, 102, "ci", stat, "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome --headless"),
      Row.new(104, 101, 104, "root", "S", "/usr/bin/sudo something"),
      Row.new(200, 1, 200, "agentc", stat, "/System/Library/ExtensionKit/Extensions/WallpaperAerialsExtension.appex/Contents/MacOS/WallpaperAerialsExtension -LaunchArguments x"),
      Row.new(201, 1, 201, "someone", "S", "/System/Library/ExtensionKit/Extensions/WallpaperAerialsExtension.appex/Contents/MacOS/WallpaperAerialsExtension"),
      Row.new(300, 1, 300, "ci", "S", "/opt/homebrew/bin/colima daemon"),
    ]
  end

  def test_pause_stops_the_job_steps_and_the_wallpaper_but_not_the_runner
    assert_equal 3, @quiet.pause("run-a", rows)
    assert_equal [["STOP", "ci", [102, 103]], ["STOP", "agentc", [200]]], @signals
    assert_equal "run-a", @quiet.owner_run
  end

  def unpausable_quiet
    TapLatencyQuietMac.new(@state, log: ->(_line) {}, current_user: "agentc",
                                   list_of_unpausable_runners: %w[premium-1],
                                   send_signal: lambda { |signal, user, pids|
                                     @signals << [signal, user, pids]
                                     true
                                   })
  end

  def test_an_unpausable_runners_job_is_never_paused
    assert_equal 1, unpausable_quiet.pause("run-a", rows)
    assert_equal [["STOP", "agentc", [200]]], @signals
  end

  def test_other_runners_jobs_are_still_paused_beside_an_unpausable_one
    other = [
      Row.new(400, 1, 400, "ci", "S", "/Users/ci/actions-runner/drafting-room/bin/Runner.Listener run"),
      Row.new(401, 400, 400, "ci", "S", "/Users/ci/actions-runner/drafting-room/bin/Runner.Worker spawnclient 1 2"),
      Row.new(402, 401, 402, "ci", "S", "/bin/bash -e step.sh"),
    ]
    unpausable_quiet.pause("run-a", rows + other)
    assert_equal [["STOP", "ci", [402]], ["STOP", "agentc", [200]]], @signals
  end

  def test_a_running_unpausable_job_is_named_and_an_idle_runner_is_not
    assert_equal %w[premium-1], unpausable_quiet.list_of_running_unpausable_runners(rows)
    idle = rows.reject { |row| row.command.include?("Runner.Worker") }
    assert_equal [], unpausable_quiet.list_of_running_unpausable_runners(idle)
    assert_equal [], @quiet.list_of_running_unpausable_runners(rows)
  end

  def test_the_poster_reads_unpausable_runners_from_work
    File.write(File.join(@work, "unpausable_runners"), "# soaks\nAgentC-Consulting-amber_game_kit_premium-1\n\n premium-1 # also\n")
    poster = CheckTapLatencyForOpenBranches.new(["--work", @work])
    assert_equal %w[AgentC-Consulting-amber_game_kit_premium-1 premium-1], poster.send(:read_unpausable_runners)
  end

  def test_resume_continues_a_stopped_unpausable_job_when_the_record_is_unreadable
    File.write(@state, "{not json")
    unpausable_quiet.resume(rows(stat: "T"))
    assert_equal [["CONT", "agentc", [200]], ["CONT", "ci", [103, 102]]], @signals
    refute File.exist?(@state)
  end

  # A runner that updated itself (drafting-room on m4-mini-01) starts its
  # Worker from bin.<version>/; its jobs are paused like any other.
  def test_a_self_updated_runners_job_is_paused
    updated = [
      Row.new(500, 1, 500, "ci", "S", "/Users/ci/actions-runner/drafting-room/bin/Runner.Listener run"),
      Row.new(501, 500, 500, "ci", "S", "/Users/ci/actions-runner/drafting-room/bin.2.338.2/Runner.Worker spawnclient 160 163"),
      Row.new(502, 501, 502, "ci", "S", "/bin/bash -e /Users/ci/actions-runner/drafting-room/_work/_temp/step.sh"),
      Row.new(503, 502, 502, "ci", "S", "/usr/bin/python3 check.py"),
    ]
    assert_equal 3, @quiet.pause("run-a", updated + rows.last(3))
    assert_equal [["STOP", "ci", [502, 503]], ["STOP", "agentc", [200]]], @signals
  end

  def test_a_self_updated_unpausable_runner_is_still_named
    command = "/Users/ci/actions-runner/premium-1/bin.2.338.2/Runner.Worker spawnclient 1 2"
    assert_equal "premium-1", @quiet.runner_name(command)
    assert_nil @quiet.runner_name("/Users/ci/actions-runner/premium-1/binx/Runner.Worker spawnclient 1 2")
  end

  def test_the_runner_name_comes_from_the_real_folder_name
    command = "/Users/ci/actions-runner/AgentC-Consulting-amber_game_kit_premium-1/bin/Runner.Worker spawnclient 162 165"
    assert_equal "AgentC-Consulting-amber_game_kit_premium-1", @quiet.runner_name(command)
  end

  def test_a_non_ascii_or_unreadable_list_never_stops_the_poster
    list_path = File.join(@work, "unpausable_runners")
    File.binwrite(list_path, "# soaks \xE2\x80\x94 never paused\npremium-1\n\xFF\n".b)
    previous = Encoding.default_external
    Encoding.default_external = Encoding::US_ASCII
    poster = CheckTapLatencyForOpenBranches.new(["--work", @work])
    assert_equal %w[premium-1], poster.send(:read_unpausable_runners)
    File.chmod(0o000, list_path)
    assert_equal [], CheckTapLatencyForOpenBranches.new(["--work", @work]).send(:read_unpausable_runners)
  ensure
    File.chmod(0o600, list_path) if list_path && File.exist?(list_path)
    Encoding.default_external = previous if previous
  end

  def test_a_running_unpausable_job_keeps_check_and_report_from_claiming
    File.write(File.join(@work, "unpausable_runners"), "premium-1\n")
    poster = CheckTapLatencyForOpenBranches.new(["--work", @work])
    quiet = poster.instance_variable_get(:@quiet)
    list_of_rows = rows
    quiet.define_singleton_method(:list_of_running_unpausable_runners) { |_rows = nil| TapLatencyQuietMac.instance_method(:list_of_running_unpausable_runners).bind(self).call(list_of_rows) }
    poster.define_singleton_method(:already_reported?) { |_sha| false }
    poster.define_singleton_method(:list_of_changed_paths) { |_candidate| ["src/ui/views/button.cr"] }
    poster.define_singleton_method(:touches_native_ui?) { |_paths| true }
    poster.define_singleton_method(:start_run) { |_label| raise "a lane was started" }
    poster.define_singleton_method(:claim) { |_sha| raise "a claim was posted" }
    poster.define_singleton_method(:post_status) { |*_args| raise "a status was posted" }
    poster.send(:check_and_report, sha: "a" * 40, pull_number: 1)
    log_text = File.read(File.join(@work, "logs", "status_check.log"))
    assert_includes log_text, "waiting: a job of premium-1"
    refute_includes log_text, "check failed"
  end

  def test_the_record_is_written_before_any_signal
    quiet = TapLatencyQuietMac.new(@state, log: ->(_line) {}, current_user: "agentc",
                                           send_signal: lambda { |_signal, _user, _pids|
                                             assert File.exist?(@state), "signal sent before the record"
                                             true
                                           })
    quiet.pause("run-a", rows)
  end

  def test_a_second_pause_stops_only_what_started_since
    @quiet.pause("run-a", rows)
    @signals.clear
    assert_equal 0, @quiet.pause("run-a", rows)
    assert_empty @signals
    late = rows + [Row.new(105, 101, 105, "ci", "S", "/usr/bin/node step2.js")]
    assert_equal 1, @quiet.pause("run-a", late)
    assert_equal [["STOP", "ci", [105]]], @signals
  end

  def test_a_kept_record_is_taken_over_by_the_next_run
    @quiet.pause("run-a", rows)
    @quiet.pause("run-b", rows)
    assert_equal "run-b", @quiet.owner_run
    assert_equal Process.pid, JSON.parse(File.read(@state))["owner_pid"]
  end

  def test_resume_continues_children_first_and_clears_the_record
    @quiet.pause("run-a", rows)
    @signals.clear
    assert_equal 3, @quiet.resume(rows(stat: "T"))
    assert_equal [["CONT", "agentc", [200]], ["CONT", "ci", [103, 102]]], @signals
    refute @quiet.paused?
  end

  def test_resume_also_continues_a_stopped_target_missing_from_the_record
    @quiet.pause("run-a", rows)
    File.write(@state, "{ not json")
    @signals.clear
    @quiet.resume(rows(stat: "T"))
    assert_includes @signals, ["CONT", "ci", [103, 102]]
    refute @quiet.paused?
  end

  def test_resume_signals_only_the_runner_users_and_this_user
    File.write(@state, JSON.generate("owner_run" => "run-a",
                                     "list_of_stopped" => [{ "pid" => 102, "user" => "ci" }, { "pid" => 1, "user" => "ci" },
                                                           { "pid" => 900, "user" => "root" }]))
    @quiet.resume(rows)
    assert_equal [["CONT", "ci", [102]]], @signals
  end

  def test_a_failed_resume_keeps_the_record_for_the_next_pass
    @quiet.pause("run-a", rows)
    @delivered = false
    @quiet.resume(rows(stat: "T"))
    assert @quiet.paused?
    assert(@log.any? { |line| line.include?("kept for the next pass") })
  end

  def test_nothing_to_resume_without_a_pause
    assert_equal 0, @quiet.resume(rows)
    assert_empty @signals
  end

  # The guardians below run the real poster against a stopped process of
  # this user, recorded as the pause.
  def stopped_sleeper
    pid = Process.spawn("/bin/sleep", "60")
    Process.kill("STOP", pid)
    pid
  end

  def record(pid, run)
    me = Etc.getpwuid(Process.uid).name
    File.write(@state, JSON.generate("owner_run" => run, "owner_pid" => 0, "list_of_stopped" => [{ "pid" => pid, "user" => me }]))
  end

  def wait_for_record_gone(seconds)
    deadline = Time.now + seconds
    sleep 0.2 while File.exist?(@state) && Time.now < deadline
  end

  def stat_of(pid)
    `/bin/ps -o stat= -p #{pid}`.strip
  end

  def test_the_guardian_resumes_once_the_pass_lock_is_free
    sleeper = stopped_sleeper
    record(sleeper, "run-a")
    File.open(File.join(@work, "pass.lock"), File::RDWR | File::CREAT) do |lock|
      lock.flock(File::LOCK_EX)
      TapLatencyQuietMac.new(@state, log: ->(_line) {}).start_guardian(SCRIPT, @work, "run-a", 600)
      sleep 3
      assert File.exist?(@state), "the guardian resumed while the pass still held the lock"
    end
    wait_for_record_gone(10)
    refute File.exist?(@state)
    refute_includes stat_of(sleeper), "T"
  ensure
    Process.kill("KILL", sleeper) rescue nil
  end

  def test_past_its_deadline_the_guardian_resumes_its_own_run_while_the_lock_is_held
    sleeper = stopped_sleeper
    record(sleeper, "run-a")
    File.open(File.join(@work, "pass.lock"), File::RDWR | File::CREAT) do |lock|
      lock.flock(File::LOCK_EX)
      TapLatencyQuietMac.new(@state, log: ->(_line) {}).start_guardian(SCRIPT, @work, "run-a", 1)
      wait_for_record_gone(10)
      refute File.exist?(@state)
      refute_includes stat_of(sleeper), "T"
    end
  ensure
    Process.kill("KILL", sleeper) rescue nil
  end

  def test_past_its_deadline_the_guardian_leaves_another_runs_pause
    sleeper = stopped_sleeper
    record(sleeper, "run-b")
    File.open(File.join(@work, "pass.lock"), File::RDWR | File::CREAT) do |lock|
      lock.flock(File::LOCK_EX)
      pid = TapLatencyQuietMac.new(@state, log: ->(_line) {}).start_guardian(SCRIPT, @work, "run-a", 1)
      deadline = Time.now + 10
      sleep 0.2 while (Process.kill(0, pid) rescue false) && Time.now < deadline
      assert File.exist?(@state)
      assert_includes stat_of(sleeper), "T"
    end
  ensure
    Process.kill("KILL", sleeper) rescue nil
  end

  def test_a_pass_resumes_a_record_it_finds_under_the_lock
    sleeper = stopped_sleeper
    record(sleeper, "run-a")
    poster = CheckTapLatencyForOpenBranches.new(["--work", @work])
    File.open(File.join(@work, "pass.lock"), File::RDWR | File::CREAT) do |lock|
      lock.flock(File::LOCK_EX)
      # perform's first step under the lock, without the rest of the pass.
      quiet = poster.instance_variable_get(:@quiet)
      quiet.resume if quiet.paused?
    end
    refute File.exist?(@state)
    refute_includes stat_of(sleeper), "T"
  ensure
    Process.kill("KILL", sleeper) rescue nil
  end
  def test_resume_falls_back_to_the_recorded_pids_when_ps_fails
    @quiet.pause("run-a", rows)
    @signals.clear
    original = TapLatencyQuietMac.method(:list_processes)
    TapLatencyQuietMac.define_singleton_method(:list_processes) { raise "ps failed" }
    @quiet.resume
    assert_equal [["CONT", "agentc", [200]], ["CONT", "ci", [103, 102]]], @signals
    refute @quiet.paused?
  ensure
    TapLatencyQuietMac.define_singleton_method(:list_processes, original) if original
  end

  # run_shard resumes when capture_lane raises, and a watcher that tries to
  # pause after that point pauses nothing.
  def test_run_lane_resumes_when_the_lane_raises_and_no_pause_lands_after
    poster = CheckTapLatencyForOpenBranches.new(["--work", @work])
    poster.instance_variable_set(:@quiet, @quiet)
    poster.instance_variable_set(:@pass_lock_held, true)
    poster.instance_variable_set(:@run_id, "run-a")
    poster.instance_variable_set(:@lane_deadline_seconds, 60)
    poster.instance_variable_set(:@checkout_dir, "/nonexistent/checkout")
    lane_rows = rows + [Row.new(400, 1, 400, "agentc", "S", "make -C /nonexistent/checkout test-latency-macos")]
    test = self
    poster.define_singleton_method(:sweep_lane_processes) { [] }
    poster.define_singleton_method(:lane_command) { |_sha| ["/usr/bin/true"] }
    poster.define_singleton_method(:lane_environment) { |_sha| {} }
    @quiet.define_singleton_method(:start_guardian) { |*_args| 0 }
    poster.define_singleton_method(:capture_lane) do |_env, _command, _deadline, quiet: false, candidate: nil|
      test.assert quiet
      keep_the_mac_quiet(lane_rows)
      test.assert @quiet.paused?
      raise Interrupt
    end
    assert_raises(Interrupt) { poster.send(:run_shard, "a" * 40, "shard.lane.log") }
    refute @quiet.paused?
    assert_includes @signals, ["CONT", "ci", [103, 102]]
    @signals.clear
    poster.send(:keep_the_mac_quiet, lane_rows)
    assert_empty @signals
    refute @quiet.paused?
  end

  # The busiest programs beside a shard: at its start, once a minute, and at
  # its end.
  def test_the_busiest_programs_are_noted_at_the_start_each_minute_and_the_end
    poster = CheckTapLatencyForOpenBranches.new(["--work", @work])
    poster.instance_variable_set(:@list_of_busiest_programs, notes = [])
    now = 1000.0
    # As macOS prints it; ps takes other flags on the Linux CI host.
    Open3.stub(:capture2, ["100.0 fseventsd\n  1.4 WindowServer\n", nil]) do
      Process.stub(:clock_gettime, ->(_clock) { now }) do
        poster.send(:note_the_busiest_programs)
        assert_equal 1, notes.size
        now += 59.9
        poster.send(:note_the_busiest_programs)
        assert_equal 1, notes.size
        now += 0.1
        poster.send(:note_the_busiest_programs)
        assert_equal 2, notes.size
        poster.send(:note_the_busiest_programs, last: true)
        assert_equal 3, notes.size
      end
    end
    assert_match(/\Aposter: busiest programs at \d{4}-\S+Z \(% of a core\): 100\.0 fseventsd, 1\.4 WindowServer\n\z/, notes.first)
  end

  def test_no_pause_outside_the_pass_lock
    poster = CheckTapLatencyForOpenBranches.new(["--work", @work])
    poster.instance_variable_set(:@quiet, @quiet)
    poster.instance_variable_set(:@checkout_dir, "/nonexistent/checkout")
    poster.send(:keep_the_mac_quiet, rows + [Row.new(400, 1, 400, "agentc", "S", "make -C /nonexistent/checkout")])
    assert_empty @signals
  end
end
