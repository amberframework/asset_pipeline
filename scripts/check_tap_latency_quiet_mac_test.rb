# Unit tests for the CI poster's quiet Mac (runner jobs and the wallpaper
# paused while a lane runs, resumed afterwards). Standard library only:
#
#   /usr/bin/ruby scripts/check_tap_latency_quiet_mac_test.rb
require "minitest/autorun"
require "tmpdir"
require_relative "check_tap_latency_for_open_branches"

class CheckTapLatencyQuietMacTest < Minitest::Test
  Row = TapLatencyQuietMac::ProcessRow

  def setup
    @work = Dir.mktmpdir
    @state = File.join(@work, "quiet_pause.json")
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
    assert_equal 3, @quiet.pause(rows)
    assert_equal [["STOP", "ci", [102, 103]], ["STOP", "agentc", [200]]], @signals
    assert @quiet.paused?
  end

  def test_the_record_is_written_before_any_signal
    quiet = TapLatencyQuietMac.new(@state, log: ->(_line) {}, current_user: "agentc",
                                           send_signal: lambda { |_signal, _user, _pids|
                                             assert File.exist?(@state), "signal sent before the record"
                                             true
                                           })
    quiet.pause(rows)
  end

  def test_a_second_pause_stops_only_what_started_since
    @quiet.pause(rows)
    @signals.clear
    assert_equal 0, @quiet.pause(rows)
    assert_empty @signals
    late = rows + [Row.new(105, 101, 105, "ci", "S", "/usr/bin/node step2.js")]
    assert_equal 1, @quiet.pause(late)
    assert_equal [["STOP", "ci", [105]]], @signals
  end

  def test_resume_continues_children_first_and_clears_the_record
    @quiet.pause(rows)
    @signals.clear
    assert_equal 3, @quiet.resume(rows(stat: "T"))
    assert_equal [["CONT", "agentc", [200]], ["CONT", "ci", [103, 102]]], @signals
    refute @quiet.paused?
  end

  def test_resume_also_continues_a_stopped_target_missing_from_the_record
    @quiet.pause(rows)
    File.write(@state, "{ not json")
    @signals.clear
    @quiet.resume(rows(stat: "T"))
    assert_includes @signals, ["CONT", "ci", [103, 102]]
    refute @quiet.paused?
  end

  def test_a_failed_resume_keeps_the_record_for_the_next_pass
    @quiet.pause(rows)
    @delivered = false
    @quiet.resume(rows(stat: "T"))
    assert @quiet.paused?
    assert(@log.any? { |line| line.include?("kept for the next pass") })
  end

  def test_nothing_to_resume_without_a_pause
    assert_equal 0, @quiet.resume(rows)
    assert_empty @signals
  end

  def test_a_pause_of_a_dead_pass_is_resumed
    File.write(@state, JSON.generate("owner_pid" => dead_pid, "list_of_stopped" => [{ "pid" => 102, "user" => "ci" }]))
    @quiet.resume_after_its_pass
    refute @quiet.paused?
    assert_includes @signals, ["CONT", "ci", [102]]
  end

  def test_a_pause_of_a_running_pass_is_left_alone
    sleeper = Process.spawn("/bin/sleep", "30")
    File.write(@state, JSON.generate("owner_pid" => sleeper, "list_of_stopped" => [{ "pid" => 102, "user" => "ci" }]))
    assert_equal 0, @quiet.resume_after_its_pass
    assert @quiet.paused?
  ensure
    Process.kill("KILL", sleeper)
    Process.wait(sleeper)
  end

  def test_the_guardian_resumes_after_the_pass_exits
    work = File.join(@work, "work")
    FileUtils.mkdir_p(File.join(work, "state"))
    script = File.expand_path("check_tap_latency_for_open_branches.rb", __dir__)
    # A pass that exits at once; its pause names a process of this user.
    sleeper = Process.spawn("/bin/sleep", "60")
    Process.kill("STOP", sleeper)
    me = Etc.getpwuid(Process.uid).name
    pass = Process.spawn("/usr/bin/ruby", "-e", "sleep 1")
    File.write(File.join(work, "state", "quiet_pause.json"),
               JSON.generate("owner_pid" => pass, "list_of_stopped" => [{ "pid" => sleeper, "user" => me }]))
    @quiet.start_guardian(script, work, pass)
    Process.wait(pass)
    deadline = Time.now + 15
    sleep 0.2 while File.exist?(File.join(work, "state", "quiet_pause.json")) && Time.now < deadline
    refute File.exist?(File.join(work, "state", "quiet_pause.json"))
    state = `/bin/ps -o stat= -p #{sleeper}`.strip
    refute_includes state, "T"
  ensure
    Process.kill("KILL", sleeper) rescue nil
  end

  def dead_pid
    pid = Process.spawn("/usr/bin/true")
    Process.wait(pid)
    pid
  end
end
