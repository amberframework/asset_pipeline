# Tests of the split lane through its command lines: every option of
# scripts/run_tap_latency_shards_by_hand.rb, in a small temporary repository
# with stand-ins for cluster-pool and ssh, and --reference-dir of the lane's
# own runner, with a stand-in for the probe. Standard library only:
#
#   /usr/bin/ruby scripts/check_tap_latency_shard_commands_test.rb
require "minitest/autorun"
require "fileutils"
require "json"
require "open3"
require "rbconfig"
require "tmpdir"

class RunTapLatencyShardsByHandCommandTest < Minitest::Test
  LANE = "spec/native_macos/latency"
  ROWS = %w[press slow].freeze

  def setup
    @work = File.realpath(Dir.mktmpdir)
    @repo = File.join(@work, "repo")
    @home = File.join(@work, "home")
    @bin = File.join(@work, "bin")
    @out = File.join(@work, "out")
    @dispatched = File.join(@work, "dispatched")
    FileUtils.mkdir_p([@home, @bin, File.join(@repo, "scripts"), File.join(@repo, LANE)])
    %w[check_tap_latency_for_open_branches.rb run_tap_latency_shards_by_hand.rb].each do |name|
      FileUtils.cp(File.join(__dir__, name), File.join(@repo, "scripts", name))
    end
    write_repository
    write_programs
    git("init", "--quiet")
    @first = commit("first")
    # Another commit with the same rows, so the same plan.
    File.write(File.join(@repo, "notes"), "changed\n")
    @second = commit("second")
  end

  def teardown
    FileUtils.rm_rf(@work)
  end

  # Two rows of 300 s, so two shards.
  def write_repository
    listing = [{ "name" => "press", "baseline_row" => nil, "reference_only" => false }, { "name" => "slow", "baseline_row" => "press", "reference_only" => false }]
    File.write(File.join(@repo, LANE, "row_seconds.json"), JSON.generate("rows" => ROWS.map { |name| [name, 300] }.to_h))
    %w[baseline.json baseline.m4-mini-02.json].each { |name| File.write(File.join(@repo, LANE, name), "{}\n") }
    File.write(File.join(@repo, "notes"), "first\n")
    File.write(File.join(@repo, "Makefile"), <<~MAKE)
      build/latency-macos/tap_latency_probe:
      \tmkdir -p build/latency-macos
      \techo probe > build/latency-macos/tap_latency_probe

      test-latency-macos: build/latency-macos/tap_latency_probe
      \t#{RbConfig.ruby} #{LANE}/run_tap_latency_lane.rb --out $(LATENCY_OUT) --baseline $(LATENCY_BASELINE) $(LATENCY_FLAGS)
    MAKE
    File.write(File.join(@repo, LANE, "run_tap_latency_lane.rb"), <<~LANE)
      require "digest"
      require "fileutils"
      if ARGV.include?("--list-rows")
        puts #{JSON.generate(listing).inspect}
        exit
      end
      rows = ARGV[ARGV.index("--only") + 1].split(",")
      out = ARGV[ARGV.index("--out") + 1]
      FileUtils.mkdir_p(out)
      File.write(File.join(out, "lane_summary.json"), "{}")
      puts "probe sha256: \#{Digest::SHA256.file("build/latency-macos/tap_latency_probe").hexdigest}"
      puts "| Row | Status |", "|---|---|", rows.map { |name| "| \#{name} | ok |" }
      puts "rows run: \#{rows.join(",")}", "tap-latency lane: PASS (10 gates; 0 known failures held at baseline)"
    LANE
  end

  # `dispatch` runs the job here and records it. INTERRUPT_AT names a job at
  # which the hand run itself is killed, as a closed laptop would end it.
  def write_programs
    program("cluster-pool", <<~SCRIPT)
      #!#{RbConfig.ruby}
      require "json"
      label = ARGV[ARGV.index("--label") + 1]
      if ENV["INTERRUPT_AT"] && label.include?(ENV["INTERRUPT_AT"])
        Process.kill("KILL", Process.ppid)
        exit
      end
      File.open(#{@dispatched.inspect}, "a") { |file| file.puts(label[/build|shard\\d/]) }
      # The hosts are Macs, where this is Ruby's place.
      File.write("job.sh", File.read("job.sh").gsub("/usr/bin/ruby", #{RbConfig.ruby.inspect}))
      passed = system("/bin/sh", "job.sh")
      history = File.join(ENV["HOME"], ".local/state/cluster-pool/history.jsonl")
      system("mkdir", "-p", File.dirname(history))
      record = { "label" => label, "outcome" => passed ? "succeeded" : "failed", "exit_code" => $?.exitstatus, "wall_seconds" => 60.0,
                 "host" => ARGV[ARGV.index("--on") + 1], "whole_mac" => ARGV.include?("--whole-mac"), "isolation_released" => false }
      File.open(history, "a") { |file| file.puts(JSON.generate(record)) }
      exit($?.exitstatus)
    SCRIPT
    program("ssh", "#!/bin/sh\nshift\nexec /bin/sh -c \"$*\"\n")
  end

  def program(name, text)
    File.write(File.join(@bin, name), text)
    File.chmod(0o755, File.join(@bin, name))
  end

  def git(*arguments)
    output, status = Open3.capture2e("git", "-C", @repo, "-c", "user.name=Test", "-c", "user.email=test@example.invalid", "-c", "commit.gpgsign=false", *arguments)
    raise output unless status.success?
    output.strip
  end

  def commit(message)
    git("add", "--all")
    git("commit", "--quiet", "--message", message)
    git("rev-parse", "HEAD")
  end

  # Returns [exit code or signal, output]; the timestamps are left out.
  def by_hand(*arguments, environment: {})
    output, status = Open3.capture2e({ "HOME" => @home, "PATH" => "#{@bin}:/usr/bin:/bin" }.merge(environment),
                                     RbConfig.ruby, File.join(@repo, "scripts", "run_tap_latency_shards_by_hand.rb"), *arguments, chdir: @work)
    [status.exitstatus || status.termsig, output.gsub(/^\d{4}-\S+Z /, "").strip]
  end

  def run_on_m4_mini_02(*arguments, **options)
    by_hand("--on", "m4-mini-02", "--out", @out, *arguments, **options)
  end

  def dispatched
    File.file?(@dispatched) ? File.readlines(@dispatched).map(&:strip) : []
  end

  def saved_logs
    Dir.glob(File.join(@out, "*.log")).reject { |path| path.end_with?("merged.lane.log") }.sort
  end

  def assert_refused(message, result)
    assert_equal [1, message], result
  end

  def assert_passed(result)
    assert_equal 0, result.first, result.last
    assert_equal "success: tap-latency lane: PASS (20 gates; 0 known failures held at baseline)", result.last.lines.last
  end

  def interrupted_run(*arguments)
    code, output = run_on_m4_mini_02(*arguments, environment: { "INTERRUPT_AT" => "shard2" })
    assert_equal Signal.list.fetch("KILL"), code, output
    assert_equal %w[build shard1], dispatched
  end

  def test_a_run_names_its_full_commit_and_host_in_every_saved_log
    assert_passed run_on_m4_mini_02
    assert_equal %w[build shard1 shard2], dispatched
    assert_equal %w[build.log shard1.dispatch1.lane.log shard2.dispatch1.lane.log], saved_logs.map { |path| File.basename(path) }
    saved_logs.each do |path|
      assert_equal "by-hand requested: commit #{@second} on m4-mini-02\n", File.readlines(path).first
      assert_equal ["by-hand commit: #{@second}\n"], File.readlines(path).grep(/\Aby-hand commit:/)
    end
    assert_empty Dir.glob(File.join(@home, "build/tap-latency-by-hand/*")), "the host's folder is removed"
  end

  # --on

  def test_on_needs_a_host_with_a_baseline_at_the_commit
    assert_refused "--on HOST and --out DIR are required", by_hand("--out", @out)
    assert_refused "missing argument: --on", by_hand("--out", @out, "--on")
    ["", "M4-mini-02", "-mini", "../m4-mini-02", "m4 mini", "m4-mini-02\n", "a" * 33].each do |host|
      assert_refused "--on #{host}: not a host name", by_hand("--on", host, "--out", @out)
    end
    longest = "a" * 32
    assert_refused "--on #{longest}: commit #{@second} has no #{LANE}/baseline.#{longest}.json", by_hand("--on", longest, "--out", @out)
    refute File.exist?(@out)
    assert_empty dispatched
  end

  def test_on_takes_a_one_letter_host_and_the_longest_name
    names = ["a", "a" * 32]
    names.each { |host| File.write(File.join(@repo, LANE, "baseline.#{host}.json"), "{}\n") }
    commit("more hosts")
    names.each { |host| assert_passed by_hand("--on", host, "--out", File.join(@work, "out-#{host}")) }
  end

  def test_on_the_first_mini_measures_against_its_own_baseline
    assert_passed by_hand("--on", "m4-mini-01", "--out", @out)
    git("rm", "--quiet", "#{LANE}/baseline.json")
    without = commit("no baseline.json")
    assert_refused "--on m4-mini-01: commit #{without} has no #{LANE}/baseline.json", by_hand("--on", "m4-mini-01", "--out", File.join(@work, "other"))
  end

  # --out

  def test_out_is_a_new_or_empty_folder
    assert_refused "--on HOST and --out DIR are required", by_hand("--on", "m4-mini-02")
    assert_refused "--on HOST and --out DIR are required", by_hand("--on", "m4-mini-02", "--out", "")
    assert_refused "missing argument: --out", by_hand("--on", "m4-mini-02", "--out")
    file = File.join(@work, "file")
    File.write(file, "")
    assert_refused "--out #{file}: not a folder", by_hand("--on", "m4-mini-02", "--out", file)
    code, output = by_hand("--on", "m4-mini-02", "--out", File.join(file, "below"))
    assert_equal 1, code
    assert_match(/\A--out #{Regexp.escape(File.join(file, "below"))}: cannot be made \(Errno::\w+\)\z/, output)
    assert_empty dispatched
    FileUtils.mkdir_p(@out)
    assert_passed run_on_m4_mini_02
    assert_passed by_hand("--on", "m4-mini-02", "--out", "new/folder")
    assert File.file?(File.join(@work, "new/folder/merged.lane.log")), "relative to where the command was called"
  end

  # A log of an earlier run would be read as this run's by a later --resume.
  def test_out_with_a_run_in_it_is_refused
    refusal = "--out #{@out} already holds a run; go on with --resume or name another folder"
    %w[build.log shard2.dispatch1.lane.log].each do |name|
      FileUtils.mkdir_p(@out)
      File.write(File.join(@out, name), "earlier")
      assert_refused refusal, run_on_m4_mini_02
      assert_equal "earlier", File.read(File.join(@out, name))
      File.delete(File.join(@out, name))
    end
    assert_empty dispatched
  end

  # --commit

  def test_commit_takes_every_name_of_a_commit_and_measures_that_one
    branch = git("rev-parse", "--abbrev-ref", "HEAD")
    { @first => @first, @first[0, 8] => @first, "HEAD~1" => @first, branch => @second }.each_with_index do |(name, sha), index|
      out = File.join(@work, "out#{index}")
      assert_passed by_hand("--on", "m4-mini-02", "--out", out, "--commit", name)
      assert_includes File.read(File.join(out, "shard2.dispatch1.lane.log")), "by-hand commit: #{sha}\n"
    end
  end

  def test_commit_that_names_no_commit_here_is_refused
    tree = git("rev-parse", "HEAD^{tree}")
    ["", "0" * 40, "no-such-branch", "HEAD~2", "--all", tree].each do |name|
      assert_refused "--commit #{name}: no such commit in this clone", run_on_m4_mini_02("--commit", name)
    end
    assert_refused "missing argument: --commit", run_on_m4_mini_02("--commit")
    refute File.exist?(@out)
  end

  # --resume

  def test_resume_goes_on_after_the_finished_shards
    interrupted_run
    assert_passed run_on_m4_mini_02("--resume")
    assert_equal %w[build shard1 shard2], dispatched, "neither the build nor shard 1 ran again"
  end

  def test_resume_of_another_commit_with_the_same_plan_is_refused
    interrupted_run("--commit", @first)
    plan = File.read(File.join(@out, "plan.json"))
    assert_refused "--resume: build.log is of commit #{@first}, and this run is for commit #{@second}", run_on_m4_mini_02("--resume")
    assert_equal %w[build shard1], dispatched
    refute File.exist?(File.join(@out, "merged.lane.log"))
    assert_equal plan, File.read(File.join(@out, "plan.json"))
    assert_passed run_on_m4_mini_02("--resume", "--commit", @first)
    refused = File.join(@work, "same plan")
    assert_passed by_hand("--on", "m4-mini-02", "--out", refused)
    assert_equal plan, File.read(File.join(refused, "plan.json"))
  end

  # The build is this commit's, and one shard's log came from elsewhere: named
  # so by its first line, or by what the host's folder held.
  def test_resume_with_one_shard_of_another_commit_is_refused
    interrupted_run
    log = File.join(@out, "shard1.dispatch1.lane.log")
    text = File.read(log)
    refusal = "--resume: shard1.dispatch1.lane.log is of commit #{@first}, and this run is for commit #{@second}"
    ["requested: commit", "by-hand commit:"].each do |line|
      File.write(log, text.sub("#{line} #{@second}", "#{line} #{@first}"))
      assert_refused refusal, run_on_m4_mini_02("--resume")
    end
    File.write(log, text)
    assert_passed run_on_m4_mini_02("--resume")
  end

  # The folders of the night to 2026-12-23 are of this kind.
  def test_resume_of_a_folder_that_does_not_name_its_commit_is_refused
    interrupted_run
    saved_logs.each do |path|
      text = File.read(path)
      File.write(path, text.lines.reject { |line| line.start_with?("by-hand requested:", "by-hand commit:") }.join)
      assert_refused "--resume: #{File.basename(path)} does not say which commit it measured; start a new run for #{@second}", run_on_m4_mini_02("--resume")
      File.write(path, text)
    end
    assert_equal %w[build shard1], dispatched
  end

  def test_resume_on_another_host_is_refused
    interrupted_run
    assert_refused "--resume: build.log is from m4-mini-02, and this run is for m4-mini-01", by_hand("--on", "m4-mini-01", "--out", @out, "--resume")
  end

  def test_resume_needs_a_finished_build
    assert_refused "--resume: #{@out} holds no build; start the run without --resume", run_on_m4_mini_02("--resume")
    interrupted_run
    build_log = File.join(@out, "build.log")
    lines = File.readlines(build_log)
    { "by-hand commit:" => "no commit", "by-hand probe:" => "no probe sha256", "by-hand gate files:" => "no gate files", "[{" => "no rows" }.each do |start, missing|
      File.write(build_log, lines.reject { |line| line.start_with?(start) }.join)
      assert_refused "build.log is not a complete build (#{missing}); start a new run", run_on_m4_mini_02("--resume")
    end
    File.write(build_log, lines.map { |line| line.start_with?("[{") ? "[{torn\n" : line }.join)
    assert_refused "build.log is not a complete build (its rows cannot be read); start a new run", run_on_m4_mini_02("--resume")
  end

  # The folder on the host is what a shard measures, whatever DIR says.
  def test_a_shard_measured_in_a_folder_of_another_commit_does_not_count
    interrupted_run
    folder = File.join(@home, "build/tap-latency-by-hand", @second[0, 12])
    File.write(File.join(folder, "commit"), "#{@first}\n")
    code, output = run_on_m4_mini_02("--resume")
    assert_equal 1, code
    assert_equal "error: shard 2 of 2 did not run: it ran with another commit (#{@first.inspect[0, 20]}); dispatched 3 of 3 times", output.lines.last
    FileUtils.rm_rf(@out)
    assert_passed run_on_m4_mini_02
  end

  def test_a_run_without_cluster_pool_ends_with_its_name
    File.delete(File.join(@bin, "cluster-pool"))
    code, output = run_on_m4_mini_02
    assert_equal [1, "no run without cluster-pool: it is not on the PATH or not executable"], [code, output.lines.last]
    assert_empty saved_logs
    program("cluster-pool", "")
    File.chmod(0o644, File.join(@bin, "cluster-pool"))
    assert_equal "no run without cluster-pool: it is not on the PATH or not executable", run_on_m4_mini_02.last.lines.last
  end

  def test_a_shard_with_no_record_on_the_host_does_not_count
    program("ssh", "#!/bin/sh\nexit 255\n")
    code, output = run_on_m4_mini_02
    assert_equal [1, "error: shard 1 of 2 did not run: cluster-pool has no record of it; dispatched 3 of 3 times"], [code, output.lines.last]
  end

  def test_an_uncommitted_change_and_an_unknown_argument_are_refused
    assert_refused "unknown argument: extra", run_on_m4_mini_02("extra")
    assert_refused "invalid option: --other", run_on_m4_mini_02("--other")
    File.write(File.join(@repo, "notes"), "not committed\n")
    assert_refused "commit first: the run measures the commit, not the working tree", run_on_m4_mini_02
  end
end

# --reference-dir DIR of the lane's runner: an effect row's reference row is
# left to the earlier shard that measured it only when DIR holds its samples.
class ReferenceDirCommandTest < Minitest::Test
  RUNNER = File.expand_path("../spec/native_macos/latency/run_tap_latency_lane.rb", __dir__)
  EFFECT = { "row_name" => "effect_test", "slug" => "test", "target" => "added_view", "motion" => "loop", "scenario" => "press", "base_row_name" => "press",
             "used_in_lists" => false, "reacts_to_hover" => false, "on_tapped_control" => false }.freeze

  def setup
    @work = Dir.mktmpdir
    @earlier = File.join(@work, "earlier")
    @probe = File.join(@work, "probe")
    # Lists the effect row; as a measurement it ends at once, which the lane
    # reports with the row's name.
    File.write(@probe, "#!/bin/sh\n[ -n \"$PROBE_LIST_EFFECT_ROWS\" ] || exit 9\necho '#{JSON.generate([EFFECT])}'\n")
    File.chmod(0o755, @probe)
  end

  def teardown
    FileUtils.rm_rf(@work)
  end

  def run_lane(*arguments)
    output, status = Open3.capture2e(RbConfig.ruby, RUNNER, "--probe", @probe, "--out", File.join(@work, "out"), "--only", "effect_test", *arguments, chdir: @work)
    [status.exitstatus, output]
  end

  def measured_rows(*arguments)
    code, output = run_lane(*arguments)
    assert_equal 2, code, output
    output.scan(/^(\S+) +exit 9$/).flatten
  end

  def samples(row)
    FileUtils.mkdir_p(File.join(@earlier, row))
    File.write(File.join(@earlier, row, "rows.txt"), "")
  end

  def test_without_the_option_the_reference_row_is_measured_here
    assert_equal %w[press effect_test], measured_rows
  end

  def test_a_folder_with_the_reference_rows_samples_saves_measuring_it
    samples("press")
    assert_equal %w[effect_test], measured_rows("--reference-dir", @earlier)
    assert_equal %w[effect_test], measured_rows("--reference-dir", "earlier"), "relative to the working folder"
  end

  def test_a_folder_without_its_samples_never_stands_for_a_measurement
    assert_equal %w[press effect_test], measured_rows("--reference-dir", @earlier), "no folder"
    FileUtils.mkdir_p(File.join(@earlier, "press"))
    assert_equal %w[press effect_test], measured_rows("--reference-dir", @earlier), "no samples"
    samples("press_120")
    assert_equal %w[press effect_test], measured_rows("--reference-dir", @earlier), "another row's samples"
    file = File.join(@work, "file")
    File.write(file, "")
    assert_equal %w[press effect_test], measured_rows("--reference-dir", file), "a file"
  end

  def test_the_option_needs_a_value
    code, output = run_lane("--reference-dir")
    assert_equal 1, code
    assert_includes output, "missing argument: --reference-dir"
  end
end
