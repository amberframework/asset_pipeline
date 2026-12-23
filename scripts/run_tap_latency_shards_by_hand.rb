# Runs the sharded tap-latency lane once by hand, for the commit checked out
# here, on a lane host through `cluster-pool dispatch`: the same plan, lane
# flags, limits and collecting step as the poster
# (check_tap_latency_for_open_branches.rb), with no GitHub status, no pardon
# history and nothing read from or written to the poster's folder.
#
#   /usr/bin/ruby scripts/run_tap_latency_shards_by_hand.rb --on m4-mini-02 --out DIR [--commit SHA] [--resume]
#
# The probe names its fixtures by the path it was built at, so the build job
# puts the tree in one folder on the host (~/build/tap-latency-by-hand/<commit>)
# and every shard runs there. The folder is removed once the run has its
# verdict. DIR gets each job's log, each shard's lane_summary.json, the plan
# and the merged output.
#
# --resume goes on with an interrupted run: it takes the build and the finished
# shards from DIR, and that folder as it was left. Every log in DIR starts with
# the full commit and the host its job was for, and the build and each shard
# print the commit the host's folder holds. --resume uses DIR only when all of
# them name this commit and this host. A new run needs a DIR that holds no run.
require "tmpdir"
require_relative "check_tap_latency_for_open_branches"

class RunTapLatencyShardsByHand
  REPO_ROOT = File.expand_path("..", __dir__)
  PROBE = CheckTapLatencyForOpenBranches::PROBE_TARGET
  LANE_DIR = CheckTapLatencyForOpenBranches::LANE_BASELINE_DIR
  # One line per file, hashed: the gate files as this shard found them.
  GATE_FILES_COMMAND = "find #{LANE_DIR} Makefile -type f | LC_ALL=C sort | xargs shasum -a 256 | shasum -a 256 | cut -c1-64".freeze
  # The first line of every log in DIR, and the line each job prints itself.
  REQUESTED_LINE = /\Aby-hand requested: commit (\h{40}) on (\S+)$/
  COMMIT_LINE = /^by-hand commit: (\h{40})$/

  def initialize(argv)
    OptionParser.new do |options|
      options.on("--on HOST") { |host| @host = host }
      options.on("--out DIR") { |dir| @out_dir = File.expand_path(dir) unless dir.empty? }
      options.on("--commit SHA") { |sha| @commit = sha }
      options.on("--resume") { @resumes = true }
    end.parse!(argv)
    abort "unknown argument: #{argv.join(" ")}" unless argv.empty?
    abort "--on HOST and --out DIR are required" unless @host && @out_dir
    abort "commit first: the run measures the commit, not the working tree" unless git("status", "--porcelain", "--untracked-files=no").empty?
    @commit = full_commit(@commit || "HEAD")
    check_host
    check_out_dir
    @remote = "$HOME/build/tap-latency-by-hand/#{@commit[0, 12]}"
  rescue OptionParser::ParseError => error
    abort error.message
  end

  def perform
    built = @resumes ? read_build(File.read(File.join(@out_dir, "build.log"))) : build
    plan = TapLatencyShardPlan.new(TapLatencyShardPlan.rows_to_measure(built.fetch("rows"), nil),
                                   TapLatencyShardPlan.row_seconds(git("show", "#{@commit}:#{TapLatencyShardPlan::ROW_SECONDS_PATH}")))
    File.write(File.join(@out_dir, "plan.json"), JSON.pretty_generate(plan.list_of_shards.map(&:to_h)))
    results = TapLatencyShardResults.new(plan, "commit" => @commit, "probe_sha256" => built.fetch("probe_sha256"),
                                               "gate_files" => built.fetch("gate_files"), "host" => @host)
    plan.list_of_shards.each do |shard|
      dispatch = 0
      while results.dispatch_again?(shard)
        dispatch += 1
        result = run_shard(plan, shard, dispatch)
        reason = results.add(result)
        @reference_dir = result[:run_dir] if reason.nil? && shard.number == 1
        say "shard #{shard.number} of #{plan.list_of_shards.size}, dispatch #{dispatch}: #{reason ? "not run (#{reason})" : "complete"}; " \
            "expected #{(shard.expected_seconds / 60).round(1)} min, held the Mac #{(result[:held_seconds] / 60).round(1)} min"
      end
      break if results.probe_unfinished? || !results.complete?(shard)
    end
    state, verdict, output = results.verdict
    File.write(File.join(@out_dir, "merged.lane.log"), output)
    say "#{state}: #{verdict}"
    system("ssh", @host, "rm -rf \"#{@remote}\"")
    state == "success" ? 0 : 1
  end

  private

  def say(text)
    puts "#{Time.now.utc.iso8601} #{text}"
    $stdout.flush
  end

  def git(*arguments)
    output, status = Open3.capture2("git", "-C", REPO_ROOT, *arguments)
    raise "git #{arguments.first} failed" unless status.success?
    output.strip
  end

  def full_commit(name)
    sha, _errors, status = Open3.capture3("git", "-C", REPO_ROOT, "rev-parse", "--verify", "--quiet", "--end-of-options", "#{name}^{commit}")
    abort "--commit #{name}: no such commit in this clone" unless status.success?
    sha.strip
  end

  def check_host
    abort "--on #{@host}: not a host name" unless @host.match?(CheckTapLatencyForOpenBranches::HOST_LABEL_PATTERN)
    _output, status = Open3.capture2e("git", "-C", REPO_ROOT, "cat-file", "-e", "#{@commit}:#{baseline}")
    abort "--on #{@host}: commit #{@commit} has no #{baseline}" unless status.success?
  end

  def list_of_saved_logs
    Dir.glob(File.join(@out_dir, "shard*.lane.log")).sort
  end

  def check_out_dir
    abort "--out #{@out_dir}: not a folder" if File.exist?(@out_dir) && !File.directory?(@out_dir)
    build_log = File.join(@out_dir, "build.log")
    if @resumes
      abort "--resume: #{@out_dir} holds no build; start the run without --resume" unless File.file?(build_log)
      [build_log, *list_of_saved_logs].each { |path| check_saved_log(path) }
    else
      abort "--out #{@out_dir} already holds a run; go on with --resume or name another folder" if File.exist?(build_log) || !list_of_saved_logs.empty?
      begin
        FileUtils.mkdir_p(@out_dir)
      rescue SystemCallError => error
        abort "--out #{@out_dir}: cannot be made (#{error.class})"
      end
    end
  end

  # A saved job counts only for the commit and host it names. A folder from
  # before the logs named them is refused too: nothing says what it measured.
  def check_saved_log(path)
    text = File.read(path)
    name = File.basename(path)
    commit, host = text.match(REQUESTED_LINE)&.captures
    abort "--resume: #{name} does not say which commit it measured; start a new run for #{@commit}" unless commit
    [commit, *text.scan(COMMIT_LINE).flatten].each do |saved|
      abort "--resume: #{name} is of commit #{saved}, and this run is for commit #{@commit}" unless saved == @commit
    end
    abort "--resume: #{name} is from #{host}, and this run is for #{@host}" unless host == @host
  end

  # Builds the probe once, in an empty folder on the host, and returns its
  # hash, the gate files' hash and the rows.
  def build
    in_job_folder("rm -rf \"#{@remote}\" && mkdir -p \"#{@remote}\" && cp -R . \"#{@remote}/checkout\" && cd \"#{@remote}/checkout\" && make #{PROBE} && " \
                  "echo #{@commit} > \"#{@remote}/commit\" && #{echo_commit} && " \
                  "echo \"by-hand probe: $(shasum -a 256 #{PROBE} | cut -c1-64)\" && echo \"by-hand gate files: $(#{GATE_FILES_COMMAND})\" && " \
                  "/usr/bin/ruby #{CheckTapLatencyForOpenBranches::LANE_SCRIPT} --probe #{PROBE} --list-rows") do |folder|
      archive, status = Open3.capture2("git", "-C", REPO_ROOT, "archive", "--format=tar", @commit, binmode: true)
      raise "git archive failed" unless status.success?
      _output, status = Open3.capture2e("/usr/bin/tar", "-x", "-C", folder, stdin_data: archive, binmode: true)
      raise "unpacking failed" unless status.success?
      output, status = dispatch(folder, "tap-latency by-hand build #{@commit[0, 8]}", "build.log", %w[--cores 4 --ram 4 --storage 3 --time 30m])
      raise "the build failed; see #{@out_dir}/build.log" unless status.success?
      return read_build(output)
    end
  end

  # Prints the commit whose files the host's folder holds, from the file the
  # build left there.
  def echo_commit
    "echo \"by-hand commit: $(cat \"#{@remote}/commit\")\""
  end

  def read_build(output)
    built = { "commit" => output[COMMIT_LINE, 1], "probe_sha256" => output[/^by-hand probe: (\h{64})$/, 1], "gate_files" => output[/^by-hand gate files: (\h{64})$/, 1],
              "rows" => output.lines.reverse.find { |line| line.start_with?("[{") } }
    missing = built.select { |_name, value| value.nil? }.keys
    abort "build.log is not a complete build (no #{missing.join(", no ").tr("_", " ")}); start a new run" unless missing.empty?
    built.merge("rows" => JSON.parse(built["rows"]))
  rescue JSON::ParserError
    abort "build.log is not a complete build (its rows cannot be read); start a new run"
  end

  def run_shard(plan, shard, dispatch)
    count = plan.list_of_shards.size
    name = "shard#{shard.number}.dispatch#{dispatch}"
    run_dir = "#{@remote}/runs/#{name}"
    flags = "--only #{shard.list_of_rows.join(",")} --shard #{shard.number}/#{count}"
    flags += " --reference-dir #{@reference_dir}" if @reference_dir
    busiest = "echo \"busiest programs at $(date -u +%FT%TZ) (% of a core): $(#{TapLatencyShardResults::BUSIEST_PROGRAMS_COMMAND} | tr -s ' ' | tr '\\n' ',')\""
    script = "rm -rf \"#{run_dir}\"\ncd \"#{@remote}/checkout\" && #{echo_commit} && echo \"by-hand gate files: $(#{GATE_FILES_COMMAND})\"\n" \
             "(while :; do #{busiest}; sleep #{TapLatencyShardResults::BUSIEST_PROGRAMS_SECONDS} > /dev/null 2>&1; done) &\nnotes=$!\n" \
             "LATENCY_SOURCE_COMMIT=#{@commit} make -o #{PROBE} test-latency-macos LATENCY_OUT=\"#{run_dir}\" " \
             "LATENCY_BASELINE=#{baseline} LATENCY_FLAGS=\"#{flags}\"\nstatus=$?\npkill -P $notes; kill $notes; wait $notes 2> /dev/null\n#{busiest}\n" \
             "mkdir -p \"$job/out\" && cp \"#{run_dir}/lane_summary.json\" \"$job/out/#{name}.json\"\nexit $status"
    label = "tap-latency by-hand #{@commit[0, 8]} #{name} (#{SecureRandom.hex(4)})"
    log_path, record_path = %w[lane.log pool.json].map { |suffix| File.join(@out_dir, "#{name}.#{suffix}") }
    if @resumes && File.file?(log_path) && File.file?(record_path)
      return read_shard(shard, run_dir, File.read(log_path), JSON.parse(File.read(record_path)))
    end
    output = in_job_folder(script) do |folder|
      printed, _status = dispatch(folder, label, "#{name}.lane.log",
                        ["--kind", "tap-latency shard by hand", "--cores", "8", "--ram", "1", "--storage", "3", "--time", "#{TapLatencyShardPlan::LIMIT_SECONDS}s",
                         "--whole-mac", "--isolate", "timing", "--exact", "--result", "out"])
      FileUtils.cp(Dir.glob(File.join(folder, "out", "*.json")), @out_dir)
      printed
    end
    record = pool_record(label)
    File.write(record_path, JSON.pretty_generate(record))
    read_shard(shard, run_dir, output, record)
  end

  def read_shard(shard, run_dir, output, record)
    lost_the_mac = TapLatencyShardResults.loss_of_the_mac(record)
    { shard: shard.number, run_dir: run_dir, held_the_mac: lost_the_mac.nil?, lost_the_mac: lost_the_mac, exit_ok: !record.nil? && record["exit_code"] == 0, output: output, held_seconds: record ? record["wall_seconds"].to_f : 0.0,
      identity: { "commit" => output[COMMIT_LINE, 1], "probe_sha256" => output[/^probe sha256: (\h{64})$/, 1],
                  "gate_files" => output[/^by-hand gate files: (\h{64})$/, 1], "host" => record && record["host"] } }
  end

  def baseline
    "#{LANE_DIR}/#{@host == CheckTapLatencyForOpenBranches::DEFAULT_BASELINE_HOST ? "baseline.json" : "baseline.#{@host}.json"}"
  end

  def in_job_folder(script)
    Dir.mktmpdir("tap-latency-by-hand") do |folder|
      File.write(File.join(folder, "job.sh"), "job=$PWD\n#{script}\n")
      yield folder
    end
  end

  def dispatch(folder, label, log_name, sizes)
    say "dispatching #{label} to #{@host}"
    output, status = Open3.capture2e("cluster-pool", "dispatch", "--on", @host, "--label", label, "--wait", "2h", *sizes, "--", "/bin/sh", "job.sh", chdir: folder)
    File.write(File.join(@out_dir, log_name), "by-hand requested: commit #{@commit} on #{@host}\n#{output}")
    [output, status]
  rescue Errno::ENOENT, Errno::EACCES
    abort "no run without cluster-pool: it is not on the PATH or not executable"
  end

  # The host's own record of the finished job.
  def pool_record(label)
    line, _status = Open3.capture2("ssh", @host, "grep -F #{Shellwords.escape(label)} ~/.local/state/cluster-pool/history.jsonl | tail -1")
    JSON.parse(line)
  rescue JSON::ParserError
    nil
  end
end

exit(RunTapLatencyShardsByHand.new(ARGV).perform) if $PROGRAM_NAME == __FILE__
