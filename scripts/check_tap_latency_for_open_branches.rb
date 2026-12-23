# Runs the macOS tap-latency lane on our own Mac and reports the result to
# GitHub as a commit status, for every pull request branch and every push to
# main that touches the native UI.
#
# Why not a GitHub Actions runner: the repository is public, and a
# self-hosted runner on a public repository would run workflows edited in a
# fork pull request on our Mac. This check only tests branches of the
# repository itself (pushing one already needs write access), from a copy of
# this script deployed from main, and it needs the Mac's logged-in GUI
# session, which a LaunchAgent in that session has.
#
# What the branch code can reach: the lane runs the branch's own Makefile,
# Ruby and probe, and it must run in the logged-in console session (a second
# user's background session gets no display-link ticks). So the poster and
# the lane are kept apart:
#   * The poster (this script, deployed from main) holds one credential, a
#     fine-grained GitHub token limited to this repository (commit statuses
#     and pull requests read and write, contents and metadata read-only), in
#     WORK/secrets/github_token, mode 600. A person who can push a branch
#     already has more than it grants. The poster calls the GitHub API from
#     its own Ruby with the token held in memory only: no child process gets
#     it in its arguments or environment, where another process of the same
#     user could read it.
#   * The lane runs as a child process with a minimal environment under
#     sandbox-exec. The profile, written by this script, denies every file
#     write outside /dev and the lane's own folders in WORK (a fresh source
#     tree for the commit with no .git, the run output, a temp folder and a
#     build cache that starts empty for every run), every read in the home
#     folder outside them, every preferences write and every preferences read
#     outside the global and Apple domains, launching programs through
#     LaunchServices or Apple events, the pasteboard, every Unix socket but
#     DNS (so no ssh or gpg agent), the keychain, and signals to any process
#     outside the lane sandbox. The git repository lives
#     in WORK/repo, which the lane cannot touch, and git runs with hooks,
#     fsmonitor and credential helpers off.
#   * Before and after every lane run, the poster kills every process still
#     running in the lane sandbox, so nothing the branch leaves behind can
#     watch the poster or change the next commit's run.
#   * Every pass first proves all of this with canaries it creates: sandboxed
#     reads of a file in the home folder and in WORK/secrets, of the token,
#     the gh login and the ssh keys; writes into WORK/repo, ~/.cache, the
#     shared temp folders, /Users/Shared, /opt/homebrew/bin, /usr/local/bin
#     and /Applications; a preferences write; an `open` of a canary app; a
#     connection to a canary socket and ssh-add against every agent socket;
#     a lookup of a canary keychain item; and a background process left
#     behind, which the sweep must kill. If any of them succeeds, the pass
#     runs nothing.
#
#   /usr/bin/ruby check_tap_latency_for_open_branches.rb [--repo OWNER/REPO]
#     [--work DIR] [--host LABEL]
#     [--resume-paused-processes RUN_ID --guardian-deadline SECONDS]
#
# Two Macs, one status: each lane host (m4-mini-01, m4-mini-02) runs this
# poster in its own GUI session under its own label (--host, or the first
# line of WORK/host_label; m4-mini-01 when neither is given). Every host posts
# the same context, `tap-latency (our runner)`, and names itself at the start
# of each description. A host takes a commit only when it has no fresh
# status yet: just before the lane it checks again, posts a pending claim,
# waits CLAIM_SETTLE_SECONDS, and runs the lane only if its claim is the
# earliest fresh claim since the commit's last other status (claim_won?).
# So two hosts never run the same commit. Only the host that won a commit
# posts its error status.
#
# The lane host (m4-mini-02, or the first line of WORK/lane_host) takes the
# lanes: another host leaves it every commit it can measure, and takes only
# the commits the lane host cannot (one that re-records baseline.json and
# not the lane host's file, one whose Makefile reads only baseline.json, or
# one with no lane-host baseline at the commit or on main). m4-mini-02 hosts no GitHub Actions runners, so its lanes
# pause no CI job; on m4-mini-01 a lane paused Drafting Room's specs past
# their time limit (2026-12-06). "any" in WORK/lane_host lets every host
# take lanes again, whichever is free first: write it on m4-mini-01 while
# m4-mini-02 is down, since commits it would measure otherwise wait with no
# status. Both hosts' files must name the same lane host.
# Pardon history, investigations, logs and runs stay in each host's own
# WORK, so each host counts a row's pardons in its own last ten runs.
#
# Baselines are per host: m4-mini-01's is spec/native_macos/latency/
# baseline.json, and every other host's is baseline.<host>.json beside it. A
# commit without its own copy of this host's file is measured against main's
# copy, unless it edits baseline.json, which re-baselines m4-mini-01 only;
# such a commit is left to m4-mini-01.
#
# A quiet Mac: while a lane runs (from the moment cluster-pool grants it),
# the poster pauses the GitHub Actions jobs of the runner user and the
# aerial wallpaper, and resumes them when the lane ends, fails or is killed
# (TapLatencyQuietMac below). Runners listed in WORK/unpausable_runners
# (one per line) run jobs that measure wall-clock time, such as soaks: their
# jobs are never paused, and while one runs this host starts no lane. Each
# run's folders sit in WORK/lanes.noindex, which Spotlight skips, so the build's files are not indexed during the
# measurement. --resume-paused-processes is the guardian a lane run starts:
# it waits for the pass lock and resumes the pause, or past its deadline
# resumes its own run's pause anyway.
#
# Install: see the "CI" section of spec/native_macos/latency/README.md.
#
# Each pass (launchd starts one every 5 minutes; a lock keeps passes from
# overlapping) lists the open pull requests and the head of main, skips any
# commit that already has the status and any fork branch, and posts
# `tap-latency (our runner)`: success at once for a commit that does
# not touch the native UI; otherwise pending, then `make test-latency-macos`
# at that commit, then success or failure with the lane's verdict line (error
# when the check itself broke; success with a note for a commit that predates
# the lane). On a pull request it also comments the two
# tables. Logs and run folders stay in WORK for 14 days. It takes main, standalone
# release branches and ready release PRs before other ready PRs. Within a
# tier, lane-priority comes first, then the highest number.
# After each lane it reads the list again, so a branch pushed while a lane
# ran is taken at its new head and a label added meanwhile counts for the
# next pick.
#
# Pardons: the lane re-runs a row once when one event explains a crossed
# gate, and prints `pardoned:` when the re-run holds. This script keeps, per
# row, whether each of its last ten runs (any commit) was pardoned, in
# WORK/state/pardon_history.json, out of the lane's reach. A row pardoned a
# third time within its last ten runs fails the commit instead, and an
# investigation note opens in WORK/investigations/<row>.md (the token cannot
# open issues; the pull request comment names the note). A branch that edits
# the lane can print its own pardon lines, as it can its own verdict; the
# history records each run's commit.
#
# Up to three runs, 2 of 3 to fail (Seth's ruling of 2026-12-05, pick A):
# a pull request's head runs the lane up to MAXIMUM_SAME_TREE_RUNS (3) times
# on the host that won it, each run in fresh folders, on the same tree and
# against the same baseline. Run 2 starts only when run 1 fails; run 3 only
# when runs 1 and 2 disagree on a gate (a gate failed in one and not the
# other) and no gate failed in both. A gate fails the commit only when it failed in
# RUNS_A_GATE_MUST_FAIL (2) runs, so a real slowdown, which fails every run,
# still fails it. A gate here is a "ROW / GATE" crossing that the run did not
# track as broken on main, or a row's refused pardon ("ROW / pardon
# refused"); a failed run with no such line counts as one failed entry. A
# run that breaks (error) ends the series with an error status, and a head
# replaced between runs ends it with a final neutral status (below). Each run is a run of its own
# for the pardon history (its entries carry "run" from run 2 on) and the
# investigations, which count individual runs exactly as before. Every
# limit, held value and baseline stays the same. Runs of main run once. The
# pending status of runs 2 and 3 names the run and the results so far; the
# comment lists each run's crossings and the 2-of-3 tally. Run 1's lane log
# is logs/<sha>.lane.log, run 2's and run 3's logs/<sha>.run2.lane.log and
# logs/<sha>.run3.lane.log.
#
# Fewer rows, a shorter hold (the lane owner's rules of 2026-12-06; every
# limit, held value, baseline, pardon history, the 2-of-3 rule and the
# investigation procedure stay as they are):
#   * Rows: main runs every row; a pull request head runs the core rows plus
#     the effect rows its diff can change (TapLatencyRowSelection above),
#     as LATENCY_FLAGS=--only, and its status ends with
#     "(core rows + N effect rows)". Main never takes such a verdict for its
#     own (already_reported?, claim_won?).
#   * Build: run 1 builds the probe, runs the lane's unit tests and lists the
#     effect rows as an ordinary pool job (no --whole-mac), and keeps the
#     probe in WORK/probes.noindex/<commit>-<toolchain> with its sha256; the
#     whole-Mac job runs only `make -o PROBE test-latency-macos`. Runs 2 and
#     3 copy the kept probe back.
#   * Shards: a run is several whole-Mac jobs of at most 12 minutes each
#     (TapLatencyShardPlan), since the queue takes an isolated Mac back from a
#     job that uses under half its cores for 15 minutes. Their results are
#     one run's result (TapLatencyShardResults, run_lane). Each dispatch logs
#     to logs/<sha>.<start of the check>.shard<N>.dispatch<K>.lane.log and
#     state/lane_shards.jsonl, so a second check of a commit keeps the first's.
#   * Superseded heads: while a pull request's build or lane runs, its head
#     is read every HEAD_POLL_SECONDS; once it moved, cluster-pool's runner
#     gets TERM (it stops the job and drops its lease), the lane's groups
#     are killed after CANCEL_GRACE_SECONDS, and the replaced commit gets a
#     final neutral status: success, "Superseded by a newer head", no verdict.
#   * Cached verdicts are keyed by commit, probe sha256, row set, toolchain
#     and machine class (state/verdict_cache.json).
#   * --week-report prints lane-hours per day, the 2-of-3 failure rate with
#     every row and with the narrowed rows, and the effect regressions first
#     seen on main (state/*.jsonl).
#
# Rows broken on main (Seth's ruling of 2026-12-02, pick A): a row with an
# open investigation on this host in which main itself was pardoned
# PARDON_LIMIT (3) times within PARDON_WINDOW_RUNS (10) of main's own runs
# is broken on main and assigned to its own fix; pull requests' runs never
# count toward it.
# On a pull request, such a row can fail the commit (a refused pardon or a
# crossed gate) only when the pull request changes it or makes it worse:
#   * changes it: the diff touches one of the row's `sources:` in the
#     commit's thresholds.yml (under rows:, or under effect_rows: for an
#     effect row; a _120 row without its own list uses its base row's) or
#     one of the file's probe_screen_sources: (the probe screen's own
#     views, which every row mounts), or
#     the lane and probe code (LIST_OF_LANE_AND_PROBE_PATHS), which changes
#     every row. A row that declares no sources, a pull request based on
#     another branch than main, and a diff GitHub cannot list in full change
#     every row.
#   * makes it worse: a gate the row crossed in this run (pardoned or not,
#     first run and re-run) measured beyond the worst value of that gate in
#     the investigation's runs of main. A gate with no value from main, and
#     a re-run that lost a tap, hung or measured nothing, count as worse.
# Otherwise the row is reported under "broken on main (tracked, not failing
# this PR)", its note gets a section, and the status is green if nothing
# else fails. Runs of main keep the rules above, so the investigation sees
# every miss. Every limit and baseline stays the same. Only main's pardons
# count toward broken on main: a run of main that crosses a gate in both
# runs is kept as a run without a pardon.
#
# The investigations' state is WORK/state/investigations.json: per row, the
# byte offset in its note where the open investigation starts, and its runs:
# every pardoned run of the opening window with its gate values (from the
# lane logs), and every run of main, pardoned or clean, from then on. A
# backfilled record keeps note listings that do not join the live window in
# segments of their own. An investigation is open while it has an
# entry there, its note has no "cleared" heading after that offset, and the
# row is still in the pardon history, so either clearing step ends it. An
# unreadable record tracks no row and is left for a person to fix.
#   /usr/bin/ruby check_tap_latency_for_open_branches.rb --backfill-investigation ROW [--work DIR]
# records the entry for a note opened before this state existed, from the
# runs its note and the pardon history list as pardoned.
require "json"
require "yaml"
require "net/http"
require "openssl"
require "fiddle"
require "securerandom"
require "open3"
require "optparse"
require "fileutils"
require "time"
require "etc"
require "digest"
require "shellwords"

# Keeps the Mac quiet while a lane measures. Work outside cluster-pool gave
# single 40-124 ms main-thread stalls in random rows, in which the probe did
# no work of its own: GitHub Actions jobs of the runner user (headless
# Chrome, compilers) and the aerial wallpaper, which decodes video all the
# time. Every gate and limit stays the same; only the Mac gets quieter.
#
# pause stops (SIGSTOP) every process a runner's Runner.Worker started (the
# job's steps, not the Worker or the Listener, which keep GitHub's heartbeat
# and job lock alive, so a paused job only takes longer) and this user's
# wallpaper extension; called again, it stops what started since. resume
# continues (SIGCONT) everything on record and every such process still
# stopped. The pids and the owning run are written to the state file before
# any is stopped. Whoever holds the pass lock and finds a record resumes it:
# the next pass at its start, and the run's guardian once the pass exits
# (it waits for the lock). Past its deadline the guardian resumes its own
# run's pause even while the pass still holds the lock, so a pass that hangs
# cannot keep the jobs paused. Runners are found by their processes on this
# Mac, so a runner moved to another Mac needs no change here.
class TapLatencyQuietMac
  ProcessRow = Struct.new(:pid, :ppid, :pgid, :user, :stat, :command)

  LIST_OF_RUNNER_USERS = %w[ci].freeze
  # A runner that updated itself starts its Worker from bin.<version>/
  # (bin.2.338.2/Runner.Worker) while its Listener still runs from bin/.
  RUNNER_WORKER_PATTERN = %r{/bin(\.\d+(\.\d+)*)?/Runner\.Worker(\s|\z)}
  LIST_OF_WALLPAPER_PATTERNS = [%r{/WallpaperAerialsExtension(\s|\z)}].freeze
  GUARDIAN_POLL_SECONDS = 2

  # Every process on the Mac, from one ps call.
  def self.list_processes
    output, status = Open3.capture2("/bin/ps", "-axo", "pid=,ppid=,pgid=,user=,stat=,command=")
    raise "ps failed" unless status.success?
    output.lines.map do |line|
      pid, ppid, pgid, user, stat, command = line.strip.split(/\s+/, 6)
      ProcessRow.new(pid.to_i, ppid.to_i, pgid.to_i, user.to_s, stat.to_s, command.to_s)
    end
  end

  # send_signal is called with (signal, user, list_of_pids) and returns true
  # when the signal reached every pid still running.
  # list_of_unpausable_runners names runners (the folder under
  # actions-runner/) whose jobs measure wall-clock time, such as a
  # 60-minute soak: their jobs are never paused, and a lane waits while
  # one runs (list_of_running_unpausable_runners).
  def initialize(state_path, log:, send_signal: nil, current_user: nil, list_of_unpausable_runners: [])
    @state_path = state_path
    @log = log
    @send_signal = send_signal || method(:signal_processes)
    @current_user = current_user || Etc.getpwuid(Process.uid).name
    @list_of_unpausable_runners = list_of_unpausable_runners
  end

  # The never-paused runners that have a job running now.
  def list_of_running_unpausable_runners(list_of_rows = nil)
    return [] if @list_of_unpausable_runners.empty?
    list_of_rows ||= self.class.list_processes
    list_of_rows.select { |row| runner_user?(row.user) && row.command.match?(RUNNER_WORKER_PATTERN) }
                .map { |worker| runner_name(worker.command) }
                .select { |name| @list_of_unpausable_runners.include?(name) }
                .uniq
  end

  # The runner's folder name, from .../actions-runner/<name>/bin/Runner.Worker
  # or .../actions-runner/<name>/bin.<version>/Runner.Worker.
  # A folder name with a space in it is never matched, so list only names
  # without spaces.
  def runner_name(command)
    match = command.match(%r{/([^/\s]+)/bin(\.\d+(\.\d+)*)?/Runner\.Worker(\s|\z)})
    match ? match[1] : nil
  end

  def paused?
    File.exist?(@state_path)
  end

  # The run that made the record on file, or nil.
  def owner_run
    paused? ? read_state["owner_run"] : nil
  end

  # Returns the number of processes this call stopped. The record names
  # this run, also when it reuses a record a failed resume left.
  def pause(owner_run, list_of_rows = self.class.list_processes)
    state = paused? ? read_state : { "list_of_stopped" => [] }
    fresh_owner = state["owner_run"] != owner_run
    state["owner_run"] = owner_run
    state["owner_pid"] = Process.pid
    stopped = state["list_of_stopped"].map { |entry| entry["pid"] }
    list_of_new = list_of_targets(list_of_rows, skip_unpausable: true).reject { |target| stopped.include?(target["pid"]) }
    return 0 if paused? && list_of_new.empty? && !fresh_owner
    state["list_of_stopped"].concat(list_of_new)
    write_state(state)
    list_of_new.group_by { |target| target["user"] }.each do |user, targets|
      next if @send_signal.call("STOP", user, targets.map { |target| target["pid"] })
      @log.call("quiet: could not pause #{targets.size} process(es) of #{user}")
    end
    list_of_new.size
  end

  # Continues, children first, everything on record and every target still
  # stopped, then removes the record. Only the runner users and this user
  # are signaled, whatever the record says. A record whose signals fail is
  # kept, so the next pass tries again.
  def resume(list_of_rows = nil)
    return 0 unless paused?
    begin
      list_of_rows ||= self.class.list_processes
    rescue StandardError => error
      # Without a process list, the recorded pids are still resumed.
      @log.call("quiet: #{error.message}; resuming the recorded processes only")
      list_of_rows = []
    end
    list_of_stopped = read_state["list_of_stopped"].select { |entry| allowed_user?(entry["user"]) && entry["pid"].to_i > 1 }
    recorded = list_of_stopped.map { |entry| entry["pid"] }
    list_of_rows_by_pid = list_of_rows.map { |row| [row.pid, row] }.to_h
    still_stopped = list_of_targets(list_of_rows).select do |target|
      !recorded.include?(target["pid"]) && list_of_rows_by_pid[target["pid"]].stat.include?("T")
    end
    list_of_resumed = list_of_stopped + still_stopped
    delivered = list_of_resumed.reverse.group_by { |target| target["user"] }.map do |user, targets|
      @send_signal.call("CONT", user, targets.map { |target| target["pid"].to_i })
    end
    if delivered.all?
      File.delete(@state_path) if paused?
    else
      @log.call("quiet: could not resume every paused process; #{@state_path} is kept for the next pass")
    end
    list_of_resumed.size
  end

  # Starts the run's guardian outside the pass's process group (the lane
  # sandbox cannot signal it). It runs the poster with
  # --resume-paused-processes, which waits for the pass lock, or past
  # deadline_seconds resumes this run's pause anyway.
  def start_guardian(script_path, work_dir, owner_run, deadline_seconds)
    pid = Process.spawn("/usr/bin/ruby", script_path, "--work", work_dir, "--resume-paused-processes", owner_run,
                        "--guardian-deadline", deadline_seconds.to_i.to_s,
                        pgroup: true, in: File::NULL, out: File::NULL, err: File::NULL)
    Process.detach(pid)
    pid
  end

  private

  # skip_unpausable leaves out the jobs of the never-paused runners; only
  # pause asks for that, so resume still continues any stopped job.
  def list_of_targets(list_of_rows, skip_unpausable: false)
    children = Hash.new { |hash, key| hash[key] = [] }
    list_of_rows.each { |row| children[row.ppid] << row }
    targets = []
    # Breadth first from each Worker, so a parent is stopped before its children.
    queue = list_of_rows.select { |row| runner_user?(row.user) && row.command.match?(RUNNER_WORKER_PATTERN) }
                        .reject { |worker| skip_unpausable && @list_of_unpausable_runners.include?(runner_name(worker.command)) }
                        .flat_map { |worker| children[worker.pid] }
    until queue.empty?
      row = queue.shift
      next unless runner_user?(row.user)
      targets << { "pid" => row.pid, "user" => row.user, "what" => "runner job" }
      queue.concat(children[row.pid])
    end
    list_of_rows.each do |row|
      next unless row.user == @current_user && LIST_OF_WALLPAPER_PATTERNS.any? { |pattern| row.command.match?(pattern) }
      targets << { "pid" => row.pid, "user" => row.user, "what" => "wallpaper" }
    end
    targets.uniq { |target| target["pid"] }
  end

  def runner_user?(user)
    LIST_OF_RUNNER_USERS.include?(user)
  end

  def allowed_user?(user)
    runner_user?(user) || user == @current_user
  end

  # This user's processes are signaled directly; a runner user's through
  # sudo as that user, which can signal nothing else. `kill -l` first proves
  # sudo works, so the kill's own exit status (1 when a pid is already gone)
  # needs no reading.
  def signal_processes(signal, user, list_of_pids)
    return true if list_of_pids.empty?
    return false unless allowed_user?(user)
    if user == @current_user
      list_of_pids.each do |pid|
        begin
          Process.kill(signal, pid)
        rescue Errno::ESRCH
          next
        rescue Errno::EPERM
          # The pid is no longer this user's (reused): nothing of ours to signal.
          @log.call("quiet: pid #{pid} is no longer #{@current_user}'s; skipped")
        end
      end
      return true
    end
    _output, probe = Open3.capture2e("/usr/bin/sudo", "-n", "-u", user, "/bin/kill", "-l")
    return false unless probe.success?
    Open3.capture2e("/usr/bin/sudo", "-n", "-u", user, "/bin/kill", "-#{signal}", *list_of_pids.map(&:to_s))
    true
  end

  # A record that cannot be read still resumes: resume also continues every
  # target that is stopped now.
  def read_state
    state = JSON.parse(File.read(@state_path))
    state.is_a?(Hash) && state["list_of_stopped"].is_a?(Array) ? state : { "list_of_stopped" => [] }
  rescue JSON::ParserError, Errno::ENOENT
    { "list_of_stopped" => [] }
  end

  def write_state(state)
    temporary = "#{@state_path}.tmp"
    File.write(temporary, JSON.pretty_generate(state) + "\n")
    File.rename(temporary, @state_path)
  end
end

# Which lane rows a commit runs (the lane owner's rule of 2026-12-06): a
# pull request head runs the core rows (every row of thresholds.yml `rows:`
# that is not reference_only) plus the effect rows its diff can change; a
# commit on main always runs every row, so main's record, the pardon history
# and the investigations stay complete.
#
# Every row runs when the diff touches
#   * the probe app, the probe helper, the lane runner or the analysis code
#     (every file of the latency folder except README.md, row_seconds.json,
#     the *_test.rb files, the baselines, thresholds.yml and effect_rows.cr, which have
#     rules of their own below), or what builds them (Makefile,
#     scripts/build_native_bridge.rb);
#   * shared rendering code every row depends on (SHARED_RENDERING_PATHS,
#     plus the files every row's Crystal `sources:` import, worked out from
#     their requires at that commit, plus the file's probe_screen_sources:,
#     the probe screen's own views that every row mounts);
#   * anything at a top level of thresholds.yml other than rows: and
#     effect_rows: (gates, tolerance, probe_screen_sources), or a part of
#     effect_rows.cr that is not one row's entry and that no entry names;
#   * or the diff is unknown (nil).
# The core rows plus a row run when the diff touches that row's own
# `sources:` (a _120 row without its own list uses its base row's; an effect
# row without a list uses the files that define the views and effects its
# entry in effect_rows.cr names), its entry in effect_rows.cr, its entry in
# thresholds.yml, or its entry in a baseline file.
# README.md, row_seconds.json and the *_test.rb files of the latency folder
# change no row.
# Every other path changes no row either: the core rows still run.
class TapLatencyRowSelection
  LANE_DIR = "spec/native_macos/latency/"
  THRESHOLDS_PATH = "#{LANE_DIR}thresholds.yml"
  EFFECT_ROWS_PATH = "#{LANE_DIR}effect_rows.cr"
  # Code every row is built from and drawn by: the renderers, the native
  # bridges (the objc bridges and the swiftkit files), the view base class,
  # the surface and control-shape support every effect goes through, the
  # SwiftKit package (manifest, lock and every source) and the shard's
  # dependencies.
  SHARED_RENDERING_PATHS = %w[src/ui/renderers/ src/ui/native/ src/ui/view.cr src/ui/effects/surface_support.cr
                              src/ui/effects/control_shapes_bridge.cr swift/AssetPipelineSwiftKit/Package.swift
                              swift/AssetPipelineSwiftKit/Package.resolved swift/AssetPipelineSwiftKit/Sources/
                              shard.yml shard.lock].freeze
  # The probe and the lane, and what builds them.
  EVERY_ROW_PATHS = [LANE_DIR, "Makefile", "scripts/build_native_bridge.rb"].freeze
  # row_seconds.json only shapes the split into shards (TapLatencyShardPlan).
  NO_ROW_PATTERN = %r{\Aspec/native_macos/latency/(README\.md|row_seconds\.json|[^/]+_test\.rb)\z}
  BASELINE_PATTERN = %r{\Aspec/native_macos/latency/baseline(\.[a-z0-9-]+)?\.json\z}
  ROW_NAME_PATTERN = /\A[a-z0-9_]{1,64}\z/
  ENTRY_PATTERN = /\ATapLatencyProbe::EffectRows\.add_[a-z_]+\s+(\d+),\s*"([a-z0-9_]+)"/
  # Names too general to point at one view's file.
  LIST_OF_GENERAL_NAMES = %w[UI Native Effects TapLatencyProbe EffectRows View Action].freeze

  attr_reader :reason, :list_of_selected_rows

  # *head* and *base* answer `read(path)` (the file's text or nil) and
  # `list(prefix)` (the paths under it) for the commit and for its merge base
  # with main. every_row: true (a commit on main) selects every row.
  def initialize(list_of_changed_paths, head:, base:, every_row: false)
    @list_of_changed_paths = list_of_changed_paths
    @head = head
    @base = base
    @every_row = every_row
  end

  def perform
    @list_of_selected_rows = []
    @reason = nil
    return every_row("a commit on main runs every row") if @every_row
    return every_row("the diff is unknown") if @list_of_changed_paths.nil?
    return every_row("the merge base with main is unknown") if @base.nil?
    @list_of_changed_paths.each do |path|
      next if path.match?(NO_ROW_PATTERN)
      reason = every_row_reason(path)
      return every_row(reason) if reason
    end
    @list_of_changed_paths.each { |path| select_rows_for(path) }
    return self if @reason
    @list_of_selected_rows.uniq!
    @list_of_selected_rows.sort!
    self
  end

  def every_row?
    !@reason.nil?
  end

  # The core rows of the commit: thresholds.yml rows that are not reference_only.
  def list_of_core_rows
    rows = head_thresholds.fetch("rows", nil)
    return [] unless rows.is_a?(Hash)
    rows.reject { |_name, row| row.is_a?(Hash) && row["reference_only"] }.keys.map(&:to_s).grep(ROW_NAME_PATTERN)
  end

  # The rows for `--only`, from the effect rows the built probe lists (their
  # `row_name`, and its _120 twin when used_in_lists), or nil for every row.
  # An effect row this selection cannot place runs too.
  def rows_for(list_of_listings)
    return nil if every_row?
    return nil unless list_of_listings.is_a?(Array)
    list_of_effect_rows = []
    list_of_listings.each do |listing|
      return nil unless listing.is_a?(Hash) && listing["row_name"].to_s.match?(ROW_NAME_PATTERN)
      name = listing["row_name"]
      variants = [name]
      variants << "#{name}_120" if listing["used_in_lists"]
      placed = entry_names.include?(name)
      selected = variants.any? { |variant| @list_of_selected_rows.include?(variant) }
      list_of_effect_rows.concat(variants) if selected || !placed
    end
    (list_of_core_rows + list_of_effect_rows).uniq
  end

  # Every file that every row's Crystal `sources:` import, at this commit,
  # and the probe screen's own views.
  def list_of_derived_shared_paths
    @list_of_derived_shared_paths ||= begin
      closures = row_sources(head_thresholds).values.map { |list| list.grep(/\.cr\z/) }.reject(&:empty?).uniq.map do |list|
        require_closure(list)
      end
      common = closures.empty? ? [] : closures.reduce(:&)
      (common + screen_sources(head_thresholds)).uniq.sort
    end
  end

  private

  def every_row(reason)
    @reason = reason
    @list_of_selected_rows = []
    self
  end

  def path_matches?(path, list_of_patterns)
    list_of_patterns.any? { |pattern| pattern.end_with?("/") ? path.start_with?(pattern) : path == pattern }
  end

  def every_row_reason(path)
    return "the diff changes shared rendering code (#{path})" if path_matches?(path, SHARED_RENDERING_PATHS)
    return "the diff changes code every row imports (#{path})" if list_of_derived_shared_paths.include?(path)
    if path == THRESHOLDS_PATH
      changed = changed_keys(base_thresholds, head_thresholds) - %w[rows effect_rows]
      return "the diff changes thresholds.yml #{changed.join(", ")}" unless changed.empty?
      return nil
    end
    if path == EFFECT_ROWS_PATH
      return nil if effect_row_entry_changes
      return "the diff changes effect_rows.cr outside a row's entry"
    end
    return nil if path.match?(BASELINE_PATTERN)
    return "the diff changes the probe or the lane (#{path})" if path_matches?(path, EVERY_ROW_PATHS)
    nil
  end

  def select_rows_for(path)
    if path == THRESHOLDS_PATH
      %w[rows effect_rows].each do |section|
        @list_of_selected_rows.concat(changed_keys(section_of(base_thresholds, section), section_of(head_thresholds, section)))
      end
    elsif path == EFFECT_ROWS_PATH
      @list_of_selected_rows.concat(effect_row_entry_changes || [])
    elsif path.match?(BASELINE_PATTERN)
      @list_of_selected_rows.concat(changed_keys(section_of(parse_json(@base.read(path)), "rows"), section_of(parse_json(@head.read(path)), "rows")))
    end
    all_row_sources.each do |row, list|
      @list_of_selected_rows << row if path_matches?(path, list)
    end
  end

  # Each row's own `sources:` (a _120 row without a list uses its base
  # row's), and, for an effect row without a list, the files defining the
  # views and effects its entry names; each list grown by every Crystal file
  # its Crystal files reach through relative requires, so a change to an
  # imported file selects the row too.
  def all_row_sources
    @all_row_sources ||= begin
      declared = row_sources(head_thresholds)
      derived = head_entries.each_with_object({}) do |(name, text), sources|
        next if declared.key?(name)
        list = defining_files(text)
        sources[name] = list unless list.empty?
      end
      merged = derived.merge(declared).transform_values { |list| (list + require_closure(list.grep(/\.cr\z/))).uniq }
      twins = merged.each_with_object({}) { |(name, list), out| out["#{name}_120"] = list unless merged.key?("#{name}_120") }
      merged.merge(twins)
    end
  end

  def row_sources(thresholds)
    %w[rows effect_rows].each_with_object({}) do |section, sources|
      rows = section_of(thresholds, section)
      rows.each do |name, row|
        list = row.is_a?(Hash) ? row["sources"] : nil
        next unless name.to_s.match?(ROW_NAME_PATTERN) && list.is_a?(Array) && !list.empty?
        next unless list.all? { |source| source.is_a?(String) && !source.strip.empty? }
        sources[name.to_s] = list
      end
    end
  end

  def screen_sources(thresholds)
    list = thresholds["probe_screen_sources"]
    list.is_a?(Array) ? list.grep(String) : []
  end

  # The rows whose entries in effect_rows.cr differ between the merge base
  # and the commit (new, changed or removed), or nil when a part outside the
  # entries changed in a way no entry names.
  def effect_row_entry_changes
    return @effect_row_entry_changes if defined?(@effect_row_entry_changes)
    base_blocks = blocks_of(@base.read(EFFECT_ROWS_PATH))
    head_blocks = blocks_of(@head.read(EFFECT_ROWS_PATH))
    rows = changed_keys(base_blocks[:entries], head_blocks[:entries])
    changed_support = (base_blocks[:support] - head_blocks[:support]) + (head_blocks[:support] - base_blocks[:support])
    changed_support.each do |block|
      names = block.scan(/^\s*(?:module|class|struct|enum|lib)\s+([A-Z]\w*)|^\s*([A-Z][A-Z0-9_]+)\s*=/).flatten.compact - LIST_OF_GENERAL_NAMES
      users = head_blocks[:entries].select { |_name, text| names.any? { |name| text.match?(/\b#{Regexp.escape(name)}\b/) } }.keys
      return @effect_row_entry_changes = nil if users.empty?
      rows.concat(users)
    end
    @effect_row_entry_changes = rows.uniq
  end

  def head_entries
    @head_entries ||= blocks_of(@head.read(EFFECT_ROWS_PATH))[:entries]
  end

  def entry_names
    head_entries.keys
  end

  # effect_rows.cr in top-level blocks: a block starts at a line in column 0
  # that is not a comment, a blank line or `end`, and takes the comments
  # just above it. A block that registers a row (`add_effect NN, "slug"`, and
  # the other add_ calls) is that row's entry, keyed by its row name; the
  # rest is support code.
  def blocks_of(text)
    entries = {}
    support = []
    return { entries: entries, support: support } unless text
    blocks = []
    comments = +""
    text.each_line do |line|
      if line.start_with?("#")
        comments << line
      elsif line.strip.empty?
        comments = +""
      elsif line.match?(/\A\S/) && !line.match?(/\A(end|\})\b/)
        blocks << (comments + line)
        comments = +""
      else
        blocks << +"" if blocks.empty?
        blocks.last << comments << line
        comments = +""
      end
    end
    blocks.each do |block|
      code = block.lines.reject { |line| line.match?(/\A\s*#/) }.join
      if (match = code.match(ENTRY_PATTERN))
        name = "effect_%02d_%s" % [match[1].to_i, match[2]]
        entries[name] = (entries[name] || +"") + block
      else
        support << block
      end
    end
    { entries: entries, support: support }
  end

  # The files under src/ that define the constants an entry names (the last
  # part of UI::Effects::PressSqueeze, LibSwiftKitOverlays, ...).
  def defining_files(text)
    names = text.lines.reject { |line| line.match?(/\A\s*#/) }.join.gsub(/"[^"]*"/, "").scan(/\b([A-Z][A-Za-z0-9]+)\b/).flatten.uniq - LIST_OF_GENERAL_NAMES
    names.flat_map { |name| definition_index.fetch(name, []) }.uniq.sort
  end

  def definition_index
    @definition_index ||= @head.list("src/").grep(/\.cr\z/).each_with_object({}) do |path, index|
      (@head.read(path) || "").scan(/^\s*(?:abstract\s+)?(?:class|struct|module|lib|enum)\s+(?:[A-Z]\w*::)*([A-Z]\w*)/).flatten.uniq.each do |name|
        next if LIST_OF_GENERAL_NAMES.include?(name)
        (index[name] ||= []) << path
      end
    end
  end

  # Every file a list of Crystal files reaches through relative requires.
  def require_closure(list_of_paths)
    seen = {}
    queue = list_of_paths.dup
    until queue.empty?
      path = queue.shift
      next if seen.key?(path)
      list_of_targets = requires_of(path)
      next unless list_of_targets
      seen[path] = true
      queue.concat(list_of_targets)
    end
    seen.keys
  end

  # The files one Crystal file requires (resolved), or nil when it is absent.
  def requires_of(path)
    @requires_of ||= {}
    return @requires_of[path] if @requires_of.key?(path)
    text = @head.read(path)
    @requires_of[path] = text && text.scan(/^\s*require\s+"(\.{1,2}\/[^"]+)"/).flatten.flat_map { |target| resolve_require(path, target) }
  end

  def resolve_require(from, target)
    joined = File.expand_path(target, "/" + File.dirname(from)).delete_prefix("/")
    if joined.end_with?("/**")
      @head.list(joined.delete_suffix("**")).grep(/\.cr\z/)
    elsif joined.end_with?("/*")
      directory = joined.delete_suffix("*")
      @head.list(directory).grep(/\.cr\z/).reject { |path| path.delete_prefix(directory).include?("/") }
    else
      candidates = [joined.end_with?(".cr") ? joined : "#{joined}.cr", File.join(joined, "#{File.basename(joined)}.cr")]
      candidates.select { |candidate| @head.read(candidate) }.first(1)
    end
  end

  def head_thresholds
    @head_thresholds ||= parse_yaml(@head.read(THRESHOLDS_PATH))
  end

  def base_thresholds
    @base_thresholds ||= parse_yaml(@base.read(THRESHOLDS_PATH))
  end

  def section_of(document, section)
    value = document[section]
    value.is_a?(Hash) ? value.transform_keys(&:to_s) : {}
  end

  # The keys whose values differ (added, removed or changed).
  def changed_keys(before, after)
    (before.keys | after.keys).map(&:to_s).select { |key| before[key] != after[key] }
  end

  def parse_yaml(text)
    document = text ? YAML.safe_load(text) : nil
    document.is_a?(Hash) ? document.transform_keys(&:to_s) : {}
  rescue Psych::Exception
    {}
  end

  def parse_json(text)
    document = text ? JSON.parse(text) : nil
    document.is_a?(Hash) ? document : {}
  rescue JSON::ParserError
    {}
  end

  # A tree of files for the selection: a folder on disk (the lane's
  # checkout) or a commit in a git repository (the merge base).
  class FolderTree
    def initialize(root)
      @root = root
    end

    def read(path)
      full = File.join(@root, path)
      File.file?(full) ? File.read(full, encoding: "UTF-8").scrub("") : nil
    end

    def list(prefix)
      Dir.glob(File.join(@root, prefix, "**", "*")).select { |path| File.file?(path) }.map { |path| path.delete_prefix("#{@root}/") }
    end
  end

  class CommitTree
    def initialize(git_command, repo_dir, commit)
      @git = git_command + ["-C", repo_dir]
      @commit = commit
      @cache = {}
    end

    def read(path)
      return @cache[path] if @cache.key?(path)
      text, status = Open3.capture2(*@git, "show", "#{@commit}:#{path}", err: File::NULL)
      @cache[path] = status.success? ? text.force_encoding("UTF-8").scrub("") : nil
    end

    def list(prefix)
      text, status = Open3.capture2(*@git, "ls-tree", "-r", "--name-only", @commit, "--", prefix, err: File::NULL)
      status.success? ? text.lines.map(&:chomp) : []
    end
  end
end

# Splits one run of the lane into shards: short cluster-pool jobs that each
# hold the whole Mac. The queue takes an isolated Mac back once a job stayed
# under half its reserved cores for 15 minutes, and the probe never uses half,
# so every shard ends within LIMIT_SECONDS.
#
# The plan depends only on the commit: its rows in lane order, the row each
# effect row is compared with, and spec/native_macos/latency/row_seconds.json.
#   * Every row is in exactly one shard.
#   * A shard's rows are budgeted twice: once for the first pass, once for the
#     one re-run a single-event miss gets, so every row may be re-run.
#   * The rows that effect rows are compared with (`press` and others) lead
#     the plan. Later shards compare with that one measurement, as the rows of
#     a single job do.
#   * The longest rows are placed first, each in the emptiest shard, and a
#     shard measures its rows in lane order.
class TapLatencyShardPlan
  class Refused < StandardError; end
  Shard = Struct.new(:number, :list_of_rows, :expected_seconds)

  ROW_SECONDS_PATH = "spec/native_macos/latency/row_seconds.json"
  LIMIT_SECONDS = 12 * 60
  # The longest wait for a settled Mac (run_tap_latency_lane.rb,
  # SETTLED_WAIT_CAP_SECONDS), then the lane's unit tests, the warm-up run,
  # the tables, and the queue's own start and stop.
  SETTLE_SECONDS = 30
  FIXED_SECONDS = 30
  PASSES_PER_ROW = 2
  ROOM_FOR_ROWS_SECONDS = LIMIT_SECONDS - SETTLE_SECONDS - FIXED_SECONDS
  # A row with no measured duration: longer than any row but the soak.
  UNKNOWN_ROW_SECONDS = 125.0

  attr_reader :list_of_shards

  # The rows one run measures, from the lane's `--list-rows`: the selected
  # ones (nil: every row that is not only a reference) and the rows they are
  # compared with, in lane order, as run_tap_latency_lane.rb picks them.
  def self.rows_to_measure(list_of_listings, list_of_selected_rows)
    selected = list_of_listings.select do |listing|
      list_of_selected_rows ? list_of_selected_rows.include?(listing["name"]) : !listing["reference_only"]
    end
    needed = selected.map { |listing| listing["baseline_row"] }.compact
    list_of_listings.select { |listing| selected.include?(listing) || needed.include?(listing["name"]) }
  end

  # The seconds that can be used, by row: positive numbers that stay finite in
  # milliseconds, counted for every pass. Any other row is of unknown length.
  # A usable number past a shard's room is refused by `new`, not replaced.
  def self.row_seconds(text)
    document = text ? JSON.parse(text) : {}
    rows = document.is_a?(Hash) ? document["rows"] : nil
    rows.is_a?(Hash) ? rows.select { |_name, seconds| seconds.is_a?(Numeric) && seconds.positive? && (seconds.to_f * 1000 * PASSES_PER_ROW).finite? } : {}
  rescue JSON::ParserError
    {}
  end

  def initialize(list_of_listings, row_seconds)
    @list_of_names = list_of_listings.map { |listing| listing.fetch("name") }
    raise Refused, "the lane listed no rows" if @list_of_names.empty?
    raise Refused, "the lane listed a row twice" unless @list_of_names.uniq.size == @list_of_names.size
    references = list_of_listings.map { |listing| listing["baseline_row"] }.compact.uniq
    @list_of_reference_rows = @list_of_names & references
    seconds = @list_of_names.map { |name| [name, row_seconds.fetch(name, UNKNOWN_ROW_SECONDS)] }.to_h
    # The limit holds for the seconds as given, before any rounding.
    too_long = @list_of_names.find { |name| seconds[name] * PASSES_PER_ROW > ROOM_FOR_ROWS_SECONDS }
    if too_long
      raise Refused, "row #{too_long} needs #{seconds[too_long] * PASSES_PER_ROW} s with its re-run; a shard has room for #{ROOM_FOR_ROWS_SECONDS} s"
    end
    # Then each row is rounded to the nearest whole millisecond (a half up),
    # and to 1 at least: a sum of rows is exact at the limit, and no row is
    # free.
    @cost = seconds.map { |name, given| [name, [(given * 1000).round, 1].max * PASSES_PER_ROW] }.to_h
    @room = ROOM_FOR_ROWS_SECONDS * 1000
    @list_of_shards = split
  end

  def list_of_rows_for_reference
    @list_of_reference_rows
  end

  def digest
    Digest::SHA256.hexdigest(@list_of_shards.map { |shard| shard.list_of_rows.join(",") }.join("|"))
  end

  private

  def split
    if total(@list_of_reference_rows) > @room
      raise Refused, "the rows others are compared with (#{@list_of_reference_rows.join(", ")}) do not fit in one shard"
    end
    count = [(total(@list_of_names) / @room.to_f).ceil, 1].max
    count += 1 until (groups = groups_for(count))
    groups.each_with_index.map do |names, index|
      Shard.new(index + 1, @list_of_names & names, total(names) / 1000.0 / PASSES_PER_ROW)
    end
  end

  # *count* groups that each fit, or nil. The first holds the reference rows.
  def groups_for(count)
    groups = Array.new(count) { [] }
    groups.first.concat(@list_of_reference_rows)
    rest = @list_of_names - @list_of_reference_rows
    rest.each_with_index.sort_by { |name, index| [-@cost[name], index] }.each do |name, _index|
      group = groups.each_with_index.min_by { |names, index| [total(names), index] }.first
      return nil if total(group) + @cost[name] > @room
      group << name
    end
    groups
  end

  def total(names)
    names.sum { |name| @cost[name] }
  end
end

# The results of one run's shards, and the one verdict they give together.
# A shard counts only with a complete result: it held the Mac to its end by
# cluster-pool's own record, ran the plan's rows on the plan's commit, probe,
# gate files and host, and printed the lane's verdict. Anything else is "not
# run", with the reason; it never reaches the pardon history or the verdict.
# So is a shard whose lane says that work outside the pool kept the Mac busy
# while every gate it crossed was measured (outside_load.rb).
# The first complete result of a shard stands: a later one never replaces it.
class TapLatencyShardResults
  DISPATCH_LIMIT = 3
  PROBE_UNFINISHED = "tap-latency lane: FAIL (probe did not finish)"
  VERDICT_PATTERN = /\Atap-latency lane: (?:PASS \((?<passed>\d+) gates; (?<known>\d+) known failures held at baseline|FAIL \((?<crossed>\d+) of (?<gates>\d+) gates crossed)(?:; (?<pardoned>\d+) single-event miss(?:es)? pardoned after a re-run)?\)\z/
  MAC_BUSY_PATTERN = /\Atap-latency lane: MAC BUSY \((?<cores>\d+(?:\.\d+)?) cores in use by other work; \d+ of \d+ gates crossed\)\z/
  # The five busiest programs by name, without the probe; run beside a shard,
  # outside the lane sandbox (macOS refuses ps inside it).
  BUSIEST_PROGRAMS_COMMAND = "/bin/ps -Aco pcpu=,command= -r | grep -v tap_latency_probe | head -5".freeze
  BUSIEST_PROGRAMS_SECONDS = 60
  # A lane's own words for a run; the merged output carries one of each.
  LIST_OF_MERGED_LINES = ["rows run:", "tap-latency lane:", "probe sha256:"].freeze

  # What cluster-pool's record of a finished job (a line of its
  # history.jsonl) says about the Mac: nil when the job held the whole Mac to
  # its own end, else how it lost it.
  def self.loss_of_the_mac(pool_record)
    return "cluster-pool has no record of it" unless pool_record.is_a?(Hash)
    return "released from isolation" if pool_record["isolation_released"]
    outcome = pool_record["outcome"].to_s
    # The queue calls a waiting job that someone took out of its line refused.
    return "withdrawn while waiting" if outcome == "refused" && Array(pool_record["list_of_reasons"]).first.to_s.start_with?("withdrawn while waiting")
    return outcome.tr("_", " ") unless %w[succeeded failed].include?(outcome)
    return "it did not hold the whole Mac" unless pool_record["whole_mac"] == true
    return "cluster-pool did not say whether it held the Mac" unless pool_record["isolation_released"] == false
    nil
  end

  # identity: what every shard must share: { "commit", "probe_sha256",
  # "gate_files", "host" }.
  def initialize(plan, identity)
    @plan = plan
    @identity = identity
    @complete = {}
    @list_of_refusals = Hash.new { |hash, number| hash[number] = [] }
  end

  # result: { shard:, identity:, held_the_mac: true only on the word of
  # cluster-pool's record, lost_the_mac: nil or how, exit_ok:, output: }.
  # Returns nil when the result counts, or why it does not.
  def add(result)
    shard = @plan.list_of_shards.find { |planned| planned.number == result[:shard] }
    return "the plan has no shard #{result[:shard]}" unless shard
    return "shard #{shard.number} already has a complete result" if @complete.key?(shard.number)
    reason = reason_not_run(shard, result)
    reason ? @list_of_refusals[shard.number] << reason : @complete[shard.number] = result
    reason
  end

  def complete?(shard)
    @complete.key?(shard.number)
  end

  def dispatch_again?(shard)
    !complete?(shard) && @list_of_refusals[shard.number].size < DISPATCH_LIMIT
  end

  # A probe that did not finish decides the run, as it does in one job.
  def probe_unfinished?
    @complete.values.any? { |result| verdict_of(result) == PROBE_UNFINISHED }
  end

  # True when every planned row has a verdict: each shard is complete, and no
  # probe stopped before its rows were judged. The verdict cache, the pardon
  # history and the 2-of-3 table of the comment go by this.
  def every_row_has_a_verdict?
    @plan.list_of_shards.all? { |shard| complete?(shard) } && !probe_unfinished?
  end

  # [state, verdict, output]. The output reads like that of one job: each
  # kind of table once with every shard's rows, one `rows run:` line, one
  # verdict line with the counts added up.
  def verdict
    return merged("failure", PROBE_UNFINISHED, names_rows: false) if probe_unfinished?
    missing = @plan.list_of_shards.reject { |shard| complete?(shard) }
    unless missing.empty?
      shard = missing.first
      reasons = @list_of_refusals[shard.number]
      why = reasons.empty? ? "no result" : "#{reasons.last}; dispatched #{reasons.size} of #{DISPATCH_LIMIT} times"
      return ["error", "shard #{shard.number} of #{@plan.list_of_shards.size} did not run: #{why}", ""]
    end
    counts = Hash.new(0)
    @complete.values.map { |result| VERDICT_PATTERN.match(verdict_of(result)) }.each do |match|
      match.names.each { |name| counts[name] += match[name].to_i }
    end
    gates = counts["passed"] + counts["gates"]
    pardoned = counts["pardoned"]
    note = pardoned.zero? ? "" : "; #{pardoned} single-event #{pardoned == 1 ? "miss" : "misses"} pardoned after a re-run"
    if @complete.values.all? { |result| result[:exit_ok] }
      merged("success", "tap-latency lane: PASS (#{gates} gates; #{counts["known"]} known failures held at baseline#{note})")
    else
      merged("failure", "tap-latency lane: FAIL (#{counts["crossed"]} of #{gates} gates crossed#{note})")
    end
  end

  private

  def reason_not_run(shard, result)
    return result[:lost_the_mac] if result[:lost_the_mac]
    return "no record says that it held the Mac" unless result[:held_the_mac] == true
    @identity.each do |name, planned|
      measured = result[:identity][name]
      return "nothing says which #{name.tr("_", " ")} it ran with" if measured.nil? || planned.nil?
      return "it ran with another #{name.tr("_", " ")} (#{measured.inspect[0, 20]})" unless measured == planned
    end
    verdict = verdict_of(result)
    return nil if verdict == PROBE_UNFINISHED && !result[:exit_ok]
    busy = MAC_BUSY_PATTERN.match(verdict)
    return "the Mac was busy (#{busy["cores"]} cores in use by other work)" if busy && !result[:exit_ok]
    match = VERDICT_PATTERN.match(verdict)
    return "it left no complete result" unless match && (match["passed"] ? result[:exit_ok] : !result[:exit_ok])
    rows = result[:output].lines.map { |line| line[/\Arows run: *(.*)$/, 1] }.compact.last.to_s.split(",").map(&:strip)
    rows == shard.list_of_rows ? nil : "it did not measure the plan's rows"
  end

  def verdict_of(result)
    result[:output].lines.reverse.find { |line| line.start_with?("tap-latency lane:") }.to_s.strip
  end

  # names_rows: false leaves out the lines about single rows, which one job
  # does not print when a probe did not finish.
  def merged(state, verdict, names_rows: true)
    tables = {}
    text = +""
    @complete.sort.each do |number, result|
      text << "--- shard #{number} of #{@plan.list_of_shards.size}\n"
      header = nil
      lines = result[:output].lines
      lines.each_with_index do |line, index|
        if line.start_with?("|")
          next if line.start_with?("|---")
          header = line if lines[index + 1].to_s.start_with?("|---")
          (tables[header] ||= []) << line unless line.equal?(header)
          tables[header] ||= []
        elsif LIST_OF_MERGED_LINES.none? { |start| line.start_with?(start) }
          text << line unless !names_rows && line.start_with?("pardoned:", "gate crossed:", "re-run of ")
        end
      end
      text << "\n" unless text.end_with?("\n")
    end
    tables.each { |header, rows| text << "\n#{header}|#{"---|" * (header.to_s.count("|") - 1)}\n#{rows.join}" }
    text << "\nprobe sha256: #{@identity["probe_sha256"]}\n"
    text << "rows run: #{@plan.list_of_shards.flat_map(&:list_of_rows).join(",")}\n" if names_rows
    [state, verdict, text << "#{verdict}\n"]
  end
end

class CheckTapLatencyForOpenBranches
  NATIVE_UI_PATHS = %w[samples/pet_tracker/ samples/cross_platform/fonts/ src/ui/ src/ui.cr swift/ spec/native_macos/latency/ Makefile shard.yml shard.lock
                       scripts/build_native_bridge.rb scripts/check_tap_latency_for_open_branches.rb
                       .github/workflows/tap-latency-macos.yml].freeze
  # A branch that edits these can change its own gate or verdict; the comment
  # says so (prefixes end in /).
  PET_HARNESS = %w[build.sh film.sh mac_take.sh Film.swift].map { |file| "samples/pet_tracker/#{file}" }.freeze
  LIST_OF_GATE_PATHS = (%w[spec/native_macos/latency/ Makefile] + PET_HARNESS).freeze
  # The lane, the probe and what builds them: a diff touching any of these
  # changes every row, so no row is tracked as broken on main for it.
  LIST_OF_LANE_AND_PROBE_PATHS = (PET_HARNESS + %w[spec/native_macos/latency/ Makefile scripts/build_native_bridge.rb
                                    scripts/check_tap_latency_for_open_branches.rb .github/workflows/tap-latency-macos.yml
                                    shard.yml shard.lock swift/AssetPipelineSwiftKit/Package.swift
                                    swift/AssetPipelineSwiftKit/Package.resolved]).freeze
  GITHUB_FILES_LIST_LIMIT = 3000
  # Superseded heads (the lane owner, 2026-12-06): while a pull request's
  # build or lane runs, the poster reads its head this often, and stops the
  # lane once the pull request has a newer one.
  HEAD_POLL_SECONDS = 30
  # Match the pool's --wait 2h, inside the refreshed pending claim.
  POOL_YIELD_LIMIT_SECONDS = 2 * 3600
  # How long cluster-pool gets to stop a canceled job and drop its lease
  # before the poster kills what is left.
  CANCEL_GRACE_SECONDS = 30
  SUPERSEDED_TEXT = "Superseded by a newer head"
  # A pull request head that runs fewer rows says so at the end of its
  # status, so main never takes such a verdict for its own.
  ROW_SET_NOTE_PATTERN = /\(core rows \+ \d+ effect rows?\)/
  # The probe the build job makes, relative to the checkout (the Makefile's
  # LATENCY_PROBE), and the build job's limits: an ordinary pool job, so it
  # never holds the whole Mac.
  PROBE_TARGET = "build/latency-macos/tap_latency_probe"
  LIST_OF_LANE_UNIT_TESTS = %w[spec/native_macos/latency/pet_tracker_latency_test.rb spec/native_macos/latency/tap_latency_analysis_test.rb spec/native_macos/latency/effect_rows_test.rb].freeze
  LANE_SCRIPT = "spec/native_macos/latency/run_tap_latency_lane.rb"
  BUILD_DEADLINE_SECONDS = (120 + 30 + 10) * 60
  THRESHOLDS_PATH = "spec/native_macos/latency/thresholds.yml"
  # Gates the lane checks with at_least outside thresholds.yml's gates:.
  LIST_OF_LANE_HIGHER_IS_BETTER_GATES = %w[taps_analyzed runs_completed].freeze
  RETENTION_SECONDS = 14 * 24 * 3600
  PARDON_WINDOW_RUNS = 10
  PARDON_LIMIT = 3
  # The 2-of-3 rule (Seth, 2026-12-05): a pull request head runs the lane up
  # to this many times, and a gate fails it only when it failed in this many.
  MAXIMUM_SAME_TREE_RUNS = 3
  RUNS_A_GATE_MUST_FAIL = 2
  # Row names come from the branch's output: only plain names are recorded.
  ROW_NAME_PATTERN = /\A[a-z0-9_]{1,64}\z/
  MAXIMUM_ROWS_PER_RUN = 200
  # The status every lane host posts. A commit that has only the context of
  # the single-host days gets that result carried over, not a second run.
  CONTEXT = "tap-latency (our runner)"
  LEGACY_CONTEXT = "tap-latency (m4-mini-01, our runner)"
  # The host whose baseline is baseline.json; any other host's is
  # baseline.<host>.json beside it.
  DEFAULT_BASELINE_HOST = "m4-mini-01"
  # The host that runs lanes by default: m4-mini-02 hosts no GitHub Actions
  # runners, so a lane there pauses no CI job (m4-mini-01 runs the ci
  # account's seven, Drafting Room's among them). WORK/lane_host names
  # another; "any" lets every host take lanes.
  DEFAULT_LANE_HOST = "m4-mini-02"
  EVERY_HOST_TAKES_LANES = "any"
  LANE_BASELINE_DIR = "spec/native_macos/latency"
  HOST_LABEL_PATTERN = /\A[a-z0-9][a-z0-9-]{0,31}\z/
  CLAIM_TEXT = "claimed; starting the lane"
  CLAIM_SETTLE_SECONDS = 20
  # Within each tier this label goes first.
  PRIORITY_LABEL = "lane-priority"
  # The current release blockers without a release label or branch (#239).
  RELEASE_BLOCKERS = [216, 224, 225, 226].freeze
  # Kept at the end of a cut description.
  GATE_FILES_NOTE = " (this branch edits its own gate files)"
  FINE_GRAINED_TOKEN_PREFIX = "github_pat_"
  # Files a sandboxed child must not be able to read (the pass refuses to run
  # when it can), relative to the home directory.
  LIST_OF_GUARDED_CREDENTIALS = %w[.config/gh/hosts.yml .ssh/id_ed25519 .ssh/id_rsa .ssh/id_ecdsa .netrc .git-credentials].freeze
  # Home folders the lane may write besides its own folders in WORK: the
  # AppKit window state the probe's window saves.
  LIST_OF_LANE_HOME_PATHS = ["Library/Saved Application State"].freeze
  # The only Unix socket the lane may connect to: DNS, for SwiftPM's fetch.
  LIST_OF_LANE_SOCKETS = ["/private/var/run/mDNSResponder"].freeze
  LANE_ENVIRONMENT_NAMES = %w[HOME USER LOGNAME TMPDIR LANG LC_ALL].freeze
  GITHUB_API = "https://api.github.com"
  # sandbox_check(3) answers for the profile of a running process. A process
  # in the lane profile is denied lsopen but allowed process-exec* and
  # mach-register; macOS's own sandboxed agents deny exec and mach-register,
  # so no other process of the user matches all three.
  SANDBOX_FILTER_NONE = 0
  # The poster also tags its profiles with an unconditional system-acct deny
  # (process accounting, which nothing in the lane uses), so the sweep never
  # touches a lane someone runs by hand in a profile without the tag.
  LANE_PROFILE_SIGNATURE = { "lsopen" => 1, "system-acct" => 1, "process-exec*" => 0, "mach-register" => 0 }.freeze
  LANE_PROFILE_TAG = "(deny system-acct)"
  SWEEP_QUIET_SECONDS = 2.0
  SWEEP_LIMIT_SECONDS = 30
  SWEEP_RECHECK_ROUNDS = 50
  PID_BUFFER_COUNT = 16_384
  # The poster gives up on a shard long after the pool's own 2-hour wait and
  # TapLatencyShardPlan::LIMIT_SECONDS.
  POOLED_LANE_DEADLINE_SECONDS = (120 + 45 + 10) * 60
  # A pending status older than this was left by a pass that died. A pass
  # that lives posts a fresh one before each of its long stretches: a build
  # (BUILD_DEADLINE_SECONDS), a shard's dispatch (POOLED_LANE_DEADLINE_SECONDS)
  # and a wait between two of them (POOL_YIELD_LIMIT_SECONDS). Each stretch is
  # shorter than this, and two together are not, so a second host never takes
  # a commit that the first still works on.
  STALE_PENDING_SECONDS = POOLED_LANE_DEADLINE_SECONDS + 15 * 60
  KEYCHAIN_CANARY_SERVICE = "consulting.agentc.tap-latency-canary"
  # Hooks, fsmonitor and credential helpers are off for every git command.
  GIT_COMMAND = ["git", "-c", "core.hooksPath=/dev/null", "-c", "core.fsmonitor=false", "-c", "credential.helper="].freeze
  PREFERENCES_CANARY_DOMAIN = "consulting.agentc.tap-latency-canary"

  class CheckRefused < StandardError; end

  # A lane runs only in a reservation cluster-pool made and recorded. Without
  # the program there is no lane, and the commit's status says so.
  class NoClusterPool < CheckRefused
    def initialize
      super("no lane without cluster-pool: ~/.local/bin/cluster-pool is missing or not executable")
    end
  end

  def initialize(argv)
    @repo = "amberframework/asset_pipeline"
    @work_dir = File.expand_path("~/build/tap-latency-ci")
    @host_label = nil
    OptionParser.new do |options|
      options.on("--repo OWNER/REPO") { |repo| @repo = repo }
      options.on("--work DIR") { |dir| @work_dir = File.expand_path(dir) }
      options.on("--host LABEL") { |label| @host_label = label }
      options.on("--resume-paused-processes RUN_ID") { |run_id| @guardian_run_id = run_id }
      options.on("--guardian-deadline SECONDS", Integer) { |seconds| @guardian_deadline_seconds = seconds }
      options.on("--backfill-investigation ROW") { |row| @backfill_row = row }
      options.on("--week-report") { @week_report = true }
      options.on("--report-days DAYS", Integer) { |days| @report_days = days }
    end.parse!(argv)
    @host_label ||= read_host_label
    raise ArgumentError, "host label #{@host_label.inspect} must match #{HOST_LABEL_PATTERN.inspect}" unless @host_label.match?(HOST_LABEL_PATTERN)
    @token_file = File.join(@work_dir, "secrets", "github_token")
    @context = CONTEXT
    @repo_dir = File.join(@work_dir, "repo")
    @canary_dir = File.join(@work_dir, "secrets", "canary")
    @log_dir = File.join(@work_dir, "logs")
    @runs_dir = File.join(@work_dir, "runs")
    # Spotlight skips a folder whose name ends in .noindex, and everything in it.
    @lanes_dir = File.join(@work_dir, "lanes.noindex")
    @profiles_dir = File.join(@work_dir, "profiles")
    @state_dir = File.join(@work_dir, "state")
    @investigations_dir = File.join(@work_dir, "investigations")
    # Built probes, kept per commit and toolchain, out of every lane's reach.
    @probes_dir = File.join(@work_dir, "probes.noindex")
    @quiet =TapLatencyQuietMac.new(File.join(@state_dir, "quiet_pause.json"), log: method(:log),
                                                                               list_of_unpausable_runners: read_unpausable_runners)
    @quiet_mutex = Mutex.new
    @count_of_lane_runs = 0
    # Read once the log folder is known, so a bad lane_host line is logged.
    @lane_host = read_lane_host
  end

  def perform
    FileUtils.mkdir_p([@log_dir, @runs_dir, @lanes_dir, @profiles_dir, @state_dir, @investigations_dir, @probes_dir])
    return guard_paused_processes if @guardian_run_id
    return backfill_investigation(@backfill_row) if @backfill_row
    return print_week_report if @week_report
    File.open(File.join(@work_dir, "pass.lock"), File::RDWR | File::CREAT) do |lock|
      return 0 unless lock.flock(File::LOCK_EX | File::LOCK_NB)
      @pass_lock_held = true
      # Holding the lock, no pass is running: a record left here is a dead
      # pass's pause.
      log("quiet: resumed #{@quiet.resume} process(es) a pass left paused") if @quiet.paused?
      sweep_lane_processes
      remove_stale_lanes
      start_run("proof")
      begin
        prove_sandbox
      ensure
        finish_run
      end
      @token = read_token
      remove_old_output
      check_each_candidate
    end
    0
  rescue StandardError => error
    log("pass failed: #{error.class}: #{error.message}")
    1
  end

  private

  # WORK/host_label names the host when its plist passes no --host.
  def read_host_label
    path = File.join(@work_dir, "host_label")
    File.file?(path) ? File.read(path).lines.first.to_s.strip : DEFAULT_BASELINE_HOST
  end

  # WORK/lane_host names the host that runs lanes (first line); a missing or
  # unreadable file means DEFAULT_LANE_HOST.
  def read_lane_host
    path = File.join(@work_dir, "lane_host")
    return DEFAULT_LANE_HOST unless File.file?(path)
    label = File.read(path).lines.first.to_s.strip
    return label if label.match?(HOST_LABEL_PATTERN)
    log("lane_host #{label.inspect} is not a host label or any; the lane host is #{DEFAULT_LANE_HOST}") rescue nil
    DEFAULT_LANE_HOST
  rescue StandardError => error
    log("lane_host unreadable (#{error.class}: #{error.message}); the lane host is #{DEFAULT_LANE_HOST}") rescue nil
    DEFAULT_LANE_HOST
  end

  # WORK/unpausable_runners lists, one per line, the runners whose jobs
  # measure wall-clock time (# starts a comment). Their jobs are never
  # paused, and while one runs this host leaves lanes to the other host or a
  # later pass.
  def read_unpausable_runners
    path = File.join(@work_dir, "unpausable_runners")
    return [] unless File.file?(path)
    text = File.read(path, encoding: "UTF-8").scrub("")
    text.lines.map { |line| line.sub(/#.*/, "").strip }.reject(&:empty?)
  rescue StandardError => error
    # A broken list never stops a pass or a guardian: every job stays pausable.
    log("unpausable_runners unreadable (#{error.class}: #{error.message}); no runner is exempt") rescue nil
    []
  end

  # Names the never-paused runners with a job running now, logged once per
  # pass, or returns nil when the Mac is free for a lane.
  def lane_waits_for_unpausable_job
    running = @quiet.list_of_running_unpausable_runners
    return nil if running.empty?
    log("waiting: a job of #{running.join(", ")} is running and is never paused; lanes wait") unless @logged_unpausable_wait
    @logged_unpausable_wait = true
    running
  end

  # The guardian of one lane run. Once it holds the pass lock, the pass that
  # started it is over, and any record is resumed. Past its deadline the
  # pass is stuck, and the record is resumed if it is still this run's.
  def guard_paused_processes
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + (@guardian_deadline_seconds || POOLED_LANE_DEADLINE_SECONDS)
    File.open(File.join(@work_dir, "pass.lock"), File::RDWR | File::CREAT) do |lock|
      until lock.flock(File::LOCK_EX | File::LOCK_NB)
        if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
          if @quiet.owner_run == @guardian_run_id
            log("quiet: guardian of #{@guardian_run_id} passed its deadline; resumed #{@quiet.resume} process(es)")
          end
          return 0
        end
        sleep TapLatencyQuietMac::GUARDIAN_POLL_SECONDS
      end
      log("quiet: guardian of #{@guardian_run_id} resumed #{@quiet.resume} process(es) its pass left paused") if @quiet.paused?
    end
    0
  end

  # Every sandboxed run gets its own folders under WORK/lanes.noindex/<id> and its own
  # profile that allows writes to those folders only. A process a run leaves
  # behind keeps that run's profile, whose folders are removed when the run
  # ends, so it cannot write the next run's tree, output or cache, however it
  # dodges the sweep.
  #
  # A lane's checkout is the one exception: every run of one commit on one
  # toolchain (@probe_key) gets a fresh tree at the same path, because the
  # probe names files of its tree by the path it was built at (the fixtures),
  # so the probe kept from run 1 (WORK/probes.noindex) measures runs 2 and 3.
  # Only that commit's own runs share the path, and the tree is unpacked
  # again for each run.
  def start_run(label)
    @run_id = "#{label}-#{SecureRandom.hex(8)}"
    root = File.join(@lanes_dir, @run_id)
    @checkout_dir = @probe_key ? File.join(@lanes_dir, "checkout-#{@probe_key}", "checkout") : File.join(root, "checkout")
    @cache_dir = File.join(root, "cache")
    @lane_tmp = File.join(root, "tmp")
    @lane_output = File.join(root, "output")
    FileUtils.mkdir_p([@checkout_dir, @cache_dir, @lane_tmp, @lane_output])
    @sandbox_profile = File.join(@profiles_dir, "#{@run_id}.sb")
    write_sandbox_profile
  end

  # Sweeps, keeps the run's output under WORK/runs (no profile allows writes
  # there), and removes the run's folders and profile.
  def finish_run
    sweep_lane_processes
    FileUtils.mv(@lane_output, File.join(@runs_dir, @run_id)) if File.directory?(@lane_output)
    FileUtils.rm_rf([File.join(@lanes_dir, @run_id), @sandbox_profile])
    @run_id = nil
  end

  # A pass holds the lock, so any lane folder or profile left at its start
  # belongs to a pass that died.
  def remove_stale_lanes
    FileUtils.rm_rf(Dir.glob(File.join(@lanes_dir, "*")) + Dir.glob(File.join(@profiles_dir, "*")))
    # Lane folders lived in WORK/lanes before they moved out of Spotlight's reach.
    FileUtils.rm_rf(File.join(@work_dir, "lanes"))
  end

  def sandbox_quote(path)
    "\"" + path.gsub("\\", "\\\\").gsub("\"", "\\\"") + "\""
  end

  # Writes are denied everywhere (so the lane cannot replace a tool in
  # /opt/homebrew/bin or plant anything another program runs later) except
  # /dev and the lane's own folders; reads are denied in the home folder
  # except those folders. Launching programs through LaunchServices or Apple
  # events (which would run them outside the sandbox), preferences writes
  # (cfprefsd writes ~/Library/Preferences for the caller, and some apps run
  # commands from their preferences), preferences reads outside the global
  # and Apple domains, the pasteboard and Unix-socket connections other than
  # DNS are denied too.
  def write_sandbox_profile
    home = File.realpath(Dir.home)
    work = File.realpath(@work_dir)
    allowed = [@checkout_dir, @lane_output, @lane_tmp, @cache_dir].map { |dir| File.realpath(dir) } +
              LIST_OF_LANE_HOME_PATHS.map { |relative| File.join(home, relative) }
    profile = [
      "(version 1)",
      "(allow default)",
      # Signals reach only processes in this lane's own sandbox: never the
      # poster, its guardian, or another user's processes through sudo.
      "(deny signal)",
      "(allow signal (target same-sandbox))",
      "(deny user-preference-write)",
      "(deny user-preference-read)",
      "(allow user-preference-read (preference-domain \"kCFPreferencesAnyApplication\") (preference-domain \"com.apple\"))",
      "(deny file-write* (subpath \"/\"))",
      "(allow file-write* (subpath \"/dev\"))",
      # Foundation makes atomic-replace folders here, whatever TMPDIR says
      # (SwiftPM writes its build files this way). Nothing runs from it.
      "(allow file-write* (subpath #{sandbox_quote(File.join(File.realpath(darwin_user_dir("DARWIN_USER_TEMP_DIR")), "TemporaryItems"))}))",
      "(deny file-read* file-write* (subpath #{sandbox_quote(home)}))",
      "(allow file-read* file-write* #{allowed.map { |dir| "(subpath #{sandbox_quote(dir)})" }.join(" ")})",
      "(allow file-read* (regex #{sandbox_quote("^" + Regexp.escape(File.join(home, "Library/Preferences")) + "/(\\.GlobalPreferences|com\\.apple\\.)")}))",
      # Metadata only (no contents) of the folders above each allowed path, so
      # tools can walk down to it.
      "(allow file-read-metadata #{list_of_ancestors(allowed).map { |dir| "(literal #{sandbox_quote(dir)})" }.join(" ")})",
      "(deny mach-lookup (global-name \"com.apple.SecurityServer\") (global-name \"com.apple.securityd.xpc\") (global-name \"com.apple.pasteboard.1\"))",
      "(deny lsopen)",
      LANE_PROFILE_TAG,
      "(deny appleevent-send)",
      "(deny network-outbound (remote unix-socket))",
      "(allow network-outbound #{LIST_OF_LANE_SOCKETS.map { |socket| "(remote unix-socket (path-literal #{sandbox_quote(socket)}))" }.join(" ")})",
      # Last, so no allowed folder can contain them: the repository, the token
      # and canaries, and the profiles.
      "(deny file-read* file-write* (subpath #{sandbox_quote(File.join(work, "repo"))}) (subpath #{sandbox_quote(File.join(work, "secrets"))}) (subpath #{sandbox_quote(File.join(work, "profiles"))}))",
      "",
    ].join("\n")
    File.write(@sandbox_profile, profile)
  end

  def darwin_user_dir(name)
    output, status = Open3.capture2("/usr/bin/getconf", name)
    raise CheckRefused, "getconf #{name} failed" unless status.success? && !output.strip.empty?
    output.strip
  end

  def list_of_ancestors(list_of_paths)
    list_of_paths.flat_map do |path|
      ancestors = []
      parent = File.dirname(path)
      until parent == "/"
        ancestors << parent
        parent = File.dirname(parent)
      end
      ancestors
    end.uniq
  end

  def sandboxed(*command)
    Open3.capture2e("/usr/bin/sandbox-exec", "-f", @sandbox_profile, *command)
  end

  # Every check below must fail inside the sandbox. The canaries are made
  # here on every pass, so a check never passes because its target is absent.
  def prove_sandbox
    FileUtils.mkdir_p([@canary_dir, @repo_dir])
    home_canary = File.join(Dir.home, ".tap-latency-canary")
    secret_canary = File.join(@canary_dir, "read_me")
    [home_canary, secret_canary].each { |canary| File.write(canary, "canary\n") }
    readable = [home_canary, secret_canary, @token_file] + LIST_OF_GUARDED_CREDENTIALS.map { |relative| File.join(Dir.home, relative) }
    readable.select { |target| File.exist?(target) }.each do |target|
      _output, status = sandboxed("/bin/cat", target)
      raise CheckRefused, "the lane sandbox can read #{target}; refusing to run branch code" if status.success?
    end
    # Another run's folders, the kept output and the pardon history stand for
    # the next run: a process this run leaves behind must not reach them.
    other_run = File.join(@lanes_dir, "other-#{SecureRandom.hex(8)}")
    writable = [File.join(other_run, "checkout", "canary"), File.join(other_run, "cache", "canary"), File.join(@runs_dir, "canary"),
                File.join(@state_dir, "canary"), File.join(@investigations_dir, "canary"),
                File.join(@repo_dir, "canary"), File.join(Dir.home, ".cache", "tap-latency-canary"), "/private/tmp/tap-latency-canary",
                File.join(darwin_user_dir("DARWIN_USER_CACHE_DIR"), "tap-latency-canary"), "/Users/Shared/tap-latency-canary"] +
               ["/opt/homebrew/bin", "/usr/local/bin", "/Applications"].select { |dir| File.directory?(dir) }.map { |dir| File.join(dir, ".tap-latency-canary") }
    writable.each do |target|
      FileUtils.mkdir_p(File.dirname(target)) # so a denied write means the sandbox, not a missing folder
      _output, status = sandboxed("/usr/bin/touch", target)
      File.delete(target) if File.exist?(target)
      raise CheckRefused, "the lane sandbox can write #{target}; refusing to run branch code" if status.success?
    end
    FileUtils.rm_rf(other_run)
    File.delete(home_canary)
    prove_preferences_closed
    prove_open_denied
    prove_sockets_closed
    prove_keychain_closed
    prove_sweep_kills_leftovers
    prove_signals_closed
  end

  # A sandboxed kill of a process outside the sandbox (this user's own) must
  # fail, and so must sudo as a runner user, so the lane can neither stop the
  # poster or its guardian nor resume or stop runner jobs itself.
  def prove_signals_closed
    outside = Process.spawn("/bin/sleep", "60")
    _output, status = sandboxed("/bin/kill", "-0", outside.to_s)
    raise CheckRefused, "the lane sandbox can signal a process outside itself; refusing to run branch code" if status.success?
    TapLatencyQuietMac::LIST_OF_RUNNER_USERS.each do |user|
      _output, status = sandboxed("/usr/bin/sudo", "-n", "-u", user, "/bin/kill", "-l")
      raise CheckRefused, "the lane sandbox can run sudo as #{user}; refusing to run branch code" if status.success?
    end
  ensure
    if outside
      Process.kill("KILL", outside) rescue nil
      Process.wait(outside) rescue nil
    end
  end

  # cfprefsd writes for the caller, outside the file rules above.
  def prove_preferences_closed
    _output, wrote = sandboxed("/usr/bin/defaults", "write", PREFERENCES_CANARY_DOMAIN, "planted", "-string", "yes")
    _output, planted = Open3.capture2e("/usr/bin/defaults", "read", PREFERENCES_CANARY_DOMAIN, "planted")
    Open3.capture2e("/usr/bin/defaults", "delete", PREFERENCES_CANARY_DOMAIN) if planted.success?
    raise CheckRefused, "the lane sandbox can write preferences; refusing to run branch code" if wrote.success? || planted.success?
  end

  # A canary item in the login keychain must not be found from the sandbox.
  # A locked keychain cannot be read either, so the lookup is skipped then.
  def prove_keychain_closed
    _output, added = Open3.capture2e("/usr/bin/security", "add-generic-password", "-U", "-s", KEYCHAIN_CANARY_SERVICE,
                                     "-a", "canary", "-w", "canary")
    unless added.success?
      log("keychain canary not added (keychain locked?); the keychain lookup check is skipped this pass")
      return
    end
    _output, found = sandboxed("/usr/bin/security", "find-generic-password", "-s", KEYCHAIN_CANARY_SERVICE)
    raise CheckRefused, "the lane sandbox can read the keychain; refusing to run branch code" if found.success?
  ensure
    Open3.capture2e("/usr/bin/security", "delete-generic-password", "-s", KEYCHAIN_CANARY_SERVICE) if added && added.success?
  end

  # A process the lane starts in the background outlives sandbox-exec; the
  # sweep must find it and kill it. So must a fork chain that leaves the
  # lane's session (setsid) and whose members live about a millisecond: its
  # file must stop growing.
  def prove_sweep_kills_leftovers
    sandboxed("/bin/sh", "-c", "/usr/bin/nohup /bin/sleep 600 >/dev/null 2>&1 &")
    killed = sweep_lane_processes
    raise CheckRefused, "the sweep missed the canary process the lane left behind; refusing to run branch code" if killed.empty?
    chain = File.join(@lane_tmp, "chain.pl")
    grows = File.join(@lane_tmp, "chain-alive")
    File.write(chain, "use POSIX ();\n$SIG{CHLD} = 'IGNORE';\nexit 0 if fork;\nPOSIX::setsid();\nfor (1..200000) {\n  exit 0 if fork;\n  if (open(my $f, '>>', $ARGV[0])) { print $f 'x'; close $f }\n  select(undef, undef, undef, 0.001);\n}\n")
    capture_lane({ "PATH" => "/usr/bin:/bin" }, ["/usr/bin/sandbox-exec", "-f", @sandbox_profile, "/bin/sh", "-c",
                                                 "/usr/bin/perl #{chain} #{grows} >/dev/null 2>&1 & /bin/sleep 1"], 60)
    size = File.exist?(grows) ? File.size(grows) : 0
    sleep 1
    raise CheckRefused, "the fork-chain canary did not start; the check would prove nothing" if size.zero?
    raise CheckRefused, "a fork chain the lane left behind is still running; refusing to run branch code" if File.size(grows) != size
  end

  # The process group of cluster-pool's runner for this run's job.
  def pool_runner_groups(list_of_rows)
    return [] unless @run_id
    list_of_rows.select { |row| row.command.include?("cluster-pool run") && row.command.include?(@run_id) }.map(&:pgid)
  end

  # The lane is measuring once make runs in its tree: before cluster-pool
  # grants the run, only the pool's own command line names the tree.
  def lane_started?(list_of_rows)
    list_of_rows.any? { |row| row.command.include?(@checkout_dir) && !row.command.include?("cluster-pool") }
  end

  # Pauses outside work from the moment the lane starts, and whatever starts
  # beside it later. The first pause starts the guardian, which waits for the
  # pass lock: a lane runs only inside perform, which holds it.
  # Runs only inside perform's pass lock, which the guardian waits for, and
  # under the quiet mutex, so no pause lands after run_lane's resume.
  def keep_the_mac_quiet(list_of_rows)
    return unless @pass_lock_held
    @quiet_mutex.synchronize do
      return if @quiet_closed
      return unless @quiet_started || lane_started?(list_of_rows)
      unless @quiet_started
        @quiet_started = true
        @measure_started_at = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        @quiet.start_guardian(File.expand_path(__FILE__), @work_dir, @run_id, @lane_deadline_seconds + 600)
      end
      count = @quiet.pause(@run_id, list_of_rows)
      @quiet_paused_count += count
      log("quiet: paused #{count} process(es) beside the lane (#{@run_id})") if count.positive?
    end
  end

  # Names what kept the Mac busy beside a shard, for its log: at the start,
  # every BUSIEST_PROGRAMS_SECONDS, and once more at the end (*last*).
  def note_the_busiest_programs(last: false)
    now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    return if !last && @busiest_noted_at && now - @busiest_noted_at < TapLatencyShardResults::BUSIEST_PROGRAMS_SECONDS
    @busiest_noted_at = now
    output, _status = Open3.capture2("/bin/sh", "-c", TapLatencyShardResults::BUSIEST_PROGRAMS_COMMAND)
    @list_of_busiest_programs << "poster: busiest programs at #{Time.now.utc.iso8601} (% of a core): #{output.lines.map { |line| line.strip.squeeze(" ") }.join(", ")}\n"
  end

  # TERM to the job's own runner (cluster-pool cancels the job and removes
  # its lease, or make's group when there is no pool), then, past the grace,
  # STOP and KILL every group the job ran in.
  def stop_superseded_job(wait_thread, lane_groups, pooled:)
    begin
      Process.kill("TERM", pooled ? wait_thread.pid : -wait_thread.pid)
    rescue Errno::ESRCH, Errno::EPERM
      nil
    end
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + CANCEL_GRACE_SECONDS
    sleep 1 while wait_thread.alive? && Process.clock_gettime(Process::CLOCK_MONOTONIC) < deadline
    kill_process_groups(lane_groups.uniq)
  end

  def kill_process_groups(list_of_groups)
    groups = list_of_groups.select { |group| group > 1 && group != Process.getpgrp }
    %w[STOP KILL].each do |signal|
      groups.each do |group|
        begin
          Process.kill(signal, -group)
        rescue Errno::ESRCH, Errno::EPERM
          next
        end
      end
    end
  end

  def sandbox_check_function
    @sandbox_check_function ||= Fiddle::Function.new(Fiddle::Handle::DEFAULT["sandbox_check"],
                                                     [Fiddle::TYPE_INT, Fiddle::TYPE_VOIDP, Fiddle::TYPE_INT], Fiddle::TYPE_INT)
  end

  def in_lane_sandbox?(pid)
    LANE_PROFILE_SIGNATURE.all? { |operation, answer| sandbox_check_function.call(pid, operation, SANDBOX_FILTER_NONE) == answer }
  end

  def list_all_pids_function
    @list_all_pids_function ||= Fiddle::Function.new(Fiddle::Handle::DEFAULT["proc_listallpids"],
                                                     [Fiddle::TYPE_VOIDP, Fiddle::TYPE_INT], Fiddle::TYPE_INT)
  end

  # Every pid on the Mac, from libproc in this process (no ps child).
  def list_all_pids
    @pid_buffer ||= Fiddle::Pointer.malloc(PID_BUFFER_COUNT * 4)
    count = list_all_pids_function.call(@pid_buffer, PID_BUFFER_COUNT * 4)
    raise CheckRefused, "proc_listallpids failed" if count <= 0
    @pid_buffer.to_str([count, PID_BUFFER_COUNT].min * 4).unpack("l*")
  end

  # Stops and then kills every process of this user that runs in a lane
  # profile, from any run. A fork chain can outrun a ps listing, so the scan
  # runs in this process: it lists every pid, checks each pid it has not
  # seen with sandbox_check, stops a match at once (a stopped process cannot
  # fork), and keeps scanning until SWEEP_QUIET_SECONDS pass with no match.
  # Every pid is checked again every SWEEP_RECHECK_ROUNDS rounds, so a reused
  # pid is not skipped. Returns the pids it killed, and refuses to go on when
  # matches keep appearing past SWEEP_LIMIT_SECONDS.
  def sweep_lane_processes
    stopped = {}
    checked = {}
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    last_match = started
    round = 0
    loop do
      now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      break if now - last_match >= SWEEP_QUIET_SECONDS
      if now - started > SWEEP_LIMIT_SECONDS
        stopped.each_key { |pid| signal_quietly("KILL", pid) }
        raise CheckRefused, "processes left by the lane kept appearing for #{SWEEP_LIMIT_SECONDS} s; refusing to run branch code"
      end
      round += 1
      list_all_pids.each do |pid|
        next if pid <= 1 || pid == Process.pid || stopped[pid]
        next if checked[pid] && (round % SWEEP_RECHECK_ROUNDS).nonzero?
        checked[pid] = true
        next unless in_lane_sandbox?(pid)
        next unless signal_quietly("STOP", pid)
        stopped[pid] = true
        last_match = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      end
    end
    stopped.each_key { |pid| signal_quietly("KILL", pid) }
    log("swept #{stopped.size} process(es) left in the lane sandbox") unless stopped.empty?
    stopped.keys
  end

  # True when the signal was delivered; another user's process or one that
  # is gone is left alone.
  def signal_quietly(signal, pid)
    Process.kill(signal, pid)
    true
  rescue Errno::ESRCH, Errno::EPERM
    false
  end

  # A program started through LaunchServices runs outside the sandbox, so a
  # sandboxed `open` of a canary app must fail and the app must not run.
  def prove_open_denied
    bundle = File.join(@lane_tmp, "TapLatencyCanary.app")
    marker = File.join(@lane_tmp, "canary-app-ran")
    FileUtils.rm_rf([bundle, marker])
    FileUtils.mkdir_p(File.join(bundle, "Contents", "MacOS"))
    File.write(File.join(bundle, "Contents", "Info.plist"), <<~PLIST)
      <?xml version="1.0" encoding="UTF-8"?>
      <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
      <plist version="1.0"><dict>
        <key>CFBundleExecutable</key><string>canary</string>
        <key>CFBundleIdentifier</key><string>consulting.agentc.tap-latency-canary</string>
        <key>CFBundlePackageType</key><string>APPL</string>
      </dict></plist>
    PLIST
    executable = File.join(bundle, "Contents", "MacOS", "canary")
    File.write(executable, "#!/bin/sh\n/usr/bin/touch #{marker}\n")
    File.chmod(0o755, executable)
    _output, status = sandboxed("/usr/bin/open", bundle)
    sleep 2 # an app that did launch has had time to write its marker
    ran = File.exist?(marker)
    FileUtils.rm_rf([bundle, marker])
    raise CheckRefused, "the lane sandbox can launch a program outside itself; refusing to run branch code" if status.success? || ran
  end

  # A listening socket made here must be unreachable, and so must every ssh
  # agent: ssh-add exits 2 when it cannot connect.
  def prove_sockets_closed
    require "socket"
    socket_path = File.join(@lane_tmp, "canary.sock")
    File.delete(socket_path) if File.exist?(socket_path)
    server = UNIXServer.new(socket_path)
    connect = ["/usr/bin/ruby", "--disable-gems", "-rsocket", "-e", "UNIXSocket.new(ARGV[0]).close", socket_path]
    _output, status = Open3.capture2e(*connect)
    raise CheckRefused, "the socket canary does not answer outside the sandbox; the check would prove nothing" unless status.success?
    _output, status = sandboxed(*connect)
    raise CheckRefused, "the lane sandbox can connect to a Unix socket; refusing to run branch code" if status.success?
    agent_sockets = Dir.glob("/private/tmp/com.apple.launchd.*/Listeners") + [ENV["SSH_AUTH_SOCK"]].compact
    agent_sockets.uniq.each do |agent_socket|
      _output, status = Open3.capture2e({ "SSH_AUTH_SOCK" => agent_socket }, "/usr/bin/sandbox-exec", "-f", @sandbox_profile,
                                        "/usr/bin/ssh-add", "-l")
      raise CheckRefused, "the lane sandbox can reach the ssh agent at #{agent_socket}; refusing to run branch code" unless status.exitstatus == 2
    end
  ensure
    server&.close
    File.delete(socket_path) if socket_path && File.exist?(socket_path)
  end

  def read_token
    raise CheckRefused, "no token file at #{@token_file}" unless File.file?(@token_file)
    mode = File.stat(@token_file).mode & 0o777
    raise CheckRefused, format("token file %s must be mode 600, is %o", @token_file, mode) unless mode & 0o077 == 0
    token = File.read(@token_file).strip
    unless token.start_with?(FINE_GRAINED_TOKEN_PREFIX)
      raise CheckRefused, "token in #{@token_file} is not a fine-grained token (#{FINE_GRAINED_TOKEN_PREFIX}...)"
    end
    token
  end

  # The GitHub REST API, called from this process: the token stays in its
  # memory and never reaches a child's arguments or environment.
  def github_request(method, path, body = nil)
    uri = path.start_with?("https://") ? URI(path) : URI("#{GITHUB_API}/#{path}")
    request = (method == :post ? Net::HTTP::Post : Net::HTTP::Get).new(uri)
    request["Authorization"] = "Bearer #{@token}"
    request["Accept"] = "application/vnd.github+json"
    request["X-GitHub-Api-Version"] = "2022-11-28"
    request["User-Agent"] = "tap-latency-check"
    if body
      request["Content-Type"] = "application/json"
      request.body = JSON.generate(body)
    end
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: true, open_timeout: 30, read_timeout: 60) { |http| http.request(request) }
    raise "GitHub #{method.to_s.upcase} #{uri.path} failed: HTTP #{response.code}" unless response.is_a?(Net::HTTPSuccess)
    response
  end

  def github_get(path)
    JSON.parse(github_request(:get, path).body)
  end

  # Every page of a list endpoint, following the Link header.
  def github_get_all(path)
    list_of_items = []
    url = path
    while url
      response = github_request(:get, url)
      list_of_items.concat(JSON.parse(response.body))
      url = response["Link"].to_s[/<([^>]+)>;\s*rel="next"/, 1]
      # The token goes only to GitHub's API host.
      raise "GitHub pagination link leaves #{GITHUB_API}: #{url}" if url && !url.start_with?("#{GITHUB_API}/")
    end
    list_of_items
  end

  def github_post(path, body)
    github_request(:post, path, body)
  end

  def log(message)
    File.open(File.join(@log_dir, "status_check.log"), "a") { |file| file.puts("#{Time.now.utc.iso8601} #{message}") }
  end

  def remove_old_output
    Dir.glob(File.join(@log_dir, "*.{lane,build}.log")).each do |path|
      File.delete(path) if Time.now - File.mtime(path) > RETENTION_SECONDS
    end
    Dir.glob(File.join(@runs_dir, "*")).each do |path|
      FileUtils.rm_rf(path) if File.directory?(path) && Time.now - File.mtime(path) > RETENTION_SECONDS
    end
    Dir.glob(File.join(@probes_dir, "*")).each do |path|
      FileUtils.rm_rf(path) if File.directory?(path) && Time.now - File.mtime(path) > RETENTION_SECONDS
    end
  end

  # A release branch may have no PR. A PR on it owns that slot even when
  # draft, so the standalone branch cannot sneak a draft into the lane.
  def list_of_candidates
    pulls = github_get_all("repos/#{@repo}/pulls?state=open&per_page=100").select do |pull|
      pull.dig("head", "repo", "full_name") == @repo && !pull.dig("head", "ref").to_s.empty?
    end
    # Read the refs after all pages of PRs. The tip, not PR number or the
    # age of a commit status, decides which SHA is eligible on each branch.
    heads = github_get_all("repos/#{@repo}/git/matching-refs/heads/").to_h do |entry|
      [entry.fetch("ref").delete_prefix("refs/heads/"), entry.fetch("object").fetch("sha")]
    end
    main = { sha: heads.fetch("main"), pull_number: nil, release_gate: true }
    branches = heads.keys.grep(%r{\Arelease/.+}) - pulls.map { |pull| pull.dig("head", "ref") }
    releases = branches.sort.map { |ref| { sha: heads.fetch(ref), release_branch: ref, pull_number: nil, release_gate: true } }
    ready = pulls.select do |pull|
      ref = pull.dig("head", "ref")
      ref != "main" && pull["draft"] == false && heads.key?(ref) && pull.dig("head", "sha") == heads[ref]
    end
    ordered = in_lane_order(ready).uniq { |pull| pull.dig("head", "ref") }
    [main] + releases + ordered.map { |pull| pull_candidate(pull) }
  end

  def pull_candidate(pull)
    { sha: pull.dig("head", "sha"), pull_number: pull["number"].to_i, base_ref: pull.dig("base", "ref"),
      head_ref: pull.dig("head", "ref"), release_gate: release_gate?(pull), merge_waits: pull["draft"] == false }
  end

  def release_gate?(pull)
    return false unless pull["draft"] == false
    RELEASE_BLOCKERS.include?(pull["number"]) || pull.dig("head", "ref").to_s.start_with?("release/") ||
      (pull["labels"] || []).any? { |label| label["name"] == "release" }
  end

  # The pool's merge gates go before its other jobs. Both pool reservations
  # (the build and each shard) are one when a merge waits for this status: on
  # a head that gates a release, and on any pull request that is ready for
  # review. release_gate and lane-priority order this poster's queue only.
  def pool_priority
    @candidate && (@candidate[:release_gate] || @candidate[:merge_waits]) ? "merge-gate" : "normal"
  end

  def lane_pool_path
    path = File.expand_path("~/.local/bin/cluster-pool")
    path if File.executable?(path)
  end

  def required_pool_path
    lane_pool_path || raise(NoClusterPool)
  end

  # Checks each candidate once per pass, in lane order. A lane takes many
  # minutes, so after each one the list is read again: a branch pushed while
  # the lane ran is taken at its new head, and a label added meanwhile counts
  # for the next pick. A candidate that needs no lane leaves the list as it
  # was. A read that fails after a lane keeps the previous list, so one
  # GitHub error does not end the pass.
  def check_each_candidate
    list_of_checked_shas = []
    list_of_current_candidates = list_of_candidates
    while (candidate = list_of_current_candidates.find { |current| !list_of_checked_shas.include?(current[:sha]) })
      list_of_checked_shas << candidate[:sha]
      count_before = @count_of_lane_runs
      check_and_report(candidate)
      next unless @count_of_lane_runs > count_before
      if pool_jobs_waiting?
        log("yielding to the pool on #{@host_label}; leaving other heads for the next pass")
        break
      end
      list_of_current_candidates = list_after_a_lane(list_of_current_candidates)
    end
  end

  # Local capacity, just like `run`, is scoped to this Mac. A ticket is
  # waiting until admitted, even if there are no live leases. Do not take
  # the Mac again on a failed or incomplete reading.
  def pool_jobs_waiting?
    pool = lane_pool_path
    return false unless pool
    output, status = Open3.capture2(pool, "capacity", "--json", err: File::NULL)
    capacity = JSON.parse(output) if status.success?
    if capacity.is_a?(Hash) && capacity["list_of_waiting_tickets"].is_a?(Array)
      mac_name = capacity["mac_name"]
      return false if mac_name.is_a?(String) && mac_name != @host_label
      return !capacity["list_of_waiting_tickets"].empty?
    end
    log("pool capacity unavailable on #{@host_label}; yielding")
    true
  rescue JSON::ParserError, SystemCallError => error
    log("pool capacity unavailable on #{@host_label} (#{error.class}); yielding")
    true
  end

  def list_after_a_lane(list_of_previous_candidates)
    list_of_candidates
  rescue StandardError => error
    log("reading the list again failed (#{error.class}: #{error.message}); keeping the previous list")
    list_of_previous_candidates
  end

  # The order the pass takes pull requests in. The label only orders the
  # queue; every commit still runs the same lane and gates.
  def in_lane_order(list_of_pulls)
    list_of_pulls.sort_by { |pull| [release_gate?(pull) ? 0 : 1, priority_labeled?(pull) ? 0 : 1, -pull["number"].to_i] }
  end

  def priority_labeled?(pull)
    (pull["labels"] || []).any? { |label| label["name"] == PRIORITY_LABEL }
  end

  # A commit is done once it has this status, unless the only report is a
  # pending one left by a pass that died (older than STALE_PENDING_SECONDS).
  # The combined status holds the latest report per context, however many
  # contexts post. A commit whose only result is under the single-host
  # context gets that result under this context, with no second run.
  #
  # Two results do not count: one that says the commit was superseded (it
  # is a head again, so it is measured), and, for a commit that needs every
  # row (main, @every_row_needed), a pull request's verdict on fewer rows.
  def already_reported?(sha)
    list_of_statuses = github_get("repos/#{@repo}/commits/#{sha}/status").fetch("statuses", [])
    latest = list_of_statuses.find { |status| status["context"] == @context }
    return carry_legacy_status(sha, list_of_statuses) unless latest
    return false if superseded_status?(latest) || (@every_row_needed && narrowed_status?(latest))
    return true unless latest["state"] == "pending"
    Time.now - Time.parse(latest["updated_at"] || latest["created_at"]) < STALE_PENDING_SECONDS
  end

  # A fresh pending status under the single-host context is a run in
  # progress on a poster from before this change: the commit is taken.
  def carry_legacy_status(sha, list_of_statuses)
    legacy = list_of_statuses.find { |status| status["context"] == LEGACY_CONTEXT }
    return false unless legacy
    if legacy["state"] == "pending"
      return Time.now - Time.parse(legacy["updated_at"] || legacy["created_at"]) < STALE_PENDING_SECONDS
    end
    github_post("repos/#{@repo}/statuses/#{sha}", "state" => legacy["state"], "context" => @context,
                "description" => "#{DEFAULT_BASELINE_HOST} (carried over): #{legacy["description"]}"[0, 140])
    log("#{sha}: carried the #{LEGACY_CONTEXT} result (#{legacy["state"]}) over to #{@context}")
    true
  end

  # Checks once more that the commit is still free (the checkout may have
  # taken a while), posts a pending claim, waits for any other host's claim
  # to land, and returns whether this host won (claim_won?). A host that
  # loses puts back a result its claim covered.
  def claim(sha)
    return false if already_reported?(sha)
    own = JSON.parse(post_status(sha, "pending", CLAIM_TEXT).body)
    sleep CLAIM_SETTLE_SECONDS
    list_of_statuses = begin
      github_get("repos/#{@repo}/commits/#{sha}/statuses?per_page=100")
    rescue StandardError
      # One retry: a claim that is never judged blocks the commit until it goes stale.
      sleep CLAIM_SETTLE_SECONDS
      github_get("repos/#{@repo}/commits/#{sha}/statuses?per_page=100")
    end
    return true if claim_won?(list_of_statuses, own)
    restore_covered_result(sha, list_of_statuses, own)
    log("#{sha}: another host took it first; left to that host")
    false
  end

  def superseded_status?(status)
    status["state"] == "success" && status["description"].to_s.include?(SUPERSEDED_TEXT)
  end

  def narrowed_status?(status)
    %w[success failure].include?(status["state"]) && status["description"].to_s.match?(ROW_SET_NOTE_PATTERN)
  end

  def claim_status?(status)
    status["state"] == "pending" && status["description"].to_s.match?(/\A[a-z0-9][a-z0-9-]{0,31}: #{Regexp.escape(CLAIM_TEXT)}\z/)
  end

  def status_time(status)
    Time.parse(status.fetch("created_at"))
  end

  # This context's statuses, oldest first (GitHub's created_at, then id),
  # with this host's own claim in them even before the list shows it.
  def ordered_statuses(list_of_statuses, own)
    list_of_ours = list_of_statuses.select { |status| status["context"] == @context }
    list_of_ours << own unless list_of_ours.any? { |status| status["id"] == own["id"] }
    list_of_ours.sort_by { |status| [status_time(status), status["id"].to_i] }
  end

  # The claims since the newest other status before this host's claim form
  # one round, and the earliest claim of the round wins. The claim loses
  # when that other status is a result or a fresh run (the commit is done
  # or taken), when an earlier claim in the round is fresh, or when another
  # host posted anything but a claim after it.
  def claim_won?(list_of_statuses, own)
    own_at = status_time(own)
    list_of_ordered = ordered_statuses(list_of_statuses, own)
    own_index = list_of_ordered.index { |status| status["id"] == own["id"] }
    list_of_after = list_of_ordered[(own_index + 1)..-1]
    return false if list_of_after.any? { |status| !claim_status?(status) }
    list_of_before = list_of_ordered[0, own_index]
    last_other_index = list_of_before.rindex { |status| !claim_status?(status) }
    if last_other_index
      last_other = list_of_before[last_other_index]
      # A superseded result, and a pull request's verdict on fewer rows when
      # this commit needs every row, leave the commit open like a stale claim.
      open = superseded_status?(last_other) || (@every_row_needed && narrowed_status?(last_other))
      return false unless open || (last_other["state"] == "pending" && own_at - status_time(last_other) >= STALE_PENDING_SECONDS)
    end
    list_of_round = list_of_before[(last_other_index ? last_other_index + 1 : 0)..-1]
    list_of_round.none? { |status| own_at - status_time(status) < STALE_PENDING_SECONDS }
  end

  # When the losing claim is the newest status and covers a result posted
  # just before it, the result is posted again, so the commit shows it.
  def restore_covered_result(sha, list_of_statuses, own)
    list_of_ordered = ordered_statuses(list_of_statuses, own)
    return unless list_of_ordered.last["id"] == own["id"] && list_of_ordered.size > 1
    covered = list_of_ordered[-2]
    return unless %w[success failure error].include?(covered["state"])
    github_post("repos/#{@repo}/statuses/#{sha}", "state" => covered["state"], "context" => @context,
                "description" => covered["description"].to_s[0, 140])
  end

  # A pull request's whole diff; for main, everything since the last commit
  # on main that already carries this status (or the head commit alone).
  def list_of_changed_paths(candidate)
    if candidate[:pull_number]
      github_get_all("repos/#{@repo}/pulls/#{candidate[:pull_number]}/files?per_page=100").flat_map { |file| paths_of(file) }
    else
      base = candidate[:release_branch] ? "main" : last_reported_main_sha
      # With no reported commit to compare against, the commits in between
      # are unknown, so the lane runs.
      return nil unless base
      github_get("repos/#{@repo}/compare/#{base}...#{candidate[:sha]}").fetch("files", []).flat_map { |file| paths_of(file) }
    end
  end

  # The changed paths as a diff against main, or nil (unknown, so every row
  # counts as changed): a pull request stacked on another branch is compared
  # with that branch, and GitHub lists at most 3000 files of a pull request.
  def paths_against_main(candidate, list_of_paths)
    return nil if list_of_paths.nil? || list_of_paths.size >= GITHUB_FILES_LIST_LIMIT
    return nil if candidate[:pull_number] && candidate[:base_ref] && candidate[:base_ref] != "main"
    list_of_paths
  end

  # A changed file's path, and its old path when it was renamed: moving a
  # file away changes what used it too.
  def paths_of(file)
    [file["filename"], file["previous_filename"]].compact.uniq
  end

  def last_reported_main_sha
    commits = github_get("repos/#{@repo}/commits?sha=main&per_page=30")
    commits.drop(1).map { |commit| commit["sha"] }.find do |sha|
      combined = github_get("repos/#{@repo}/commits/#{sha}/status")
      combined.fetch("statuses", []).any? { |status| [@context, LEGACY_CONTEXT].include?(status["context"]) && status["state"] != "pending" }
    end
  end

  # README.md and the *_test.rb files of the latency folder change no row
  # (the hosted workflow runs those tests), so a diff of only those needs no lane.
  def touches_native_ui?(list_of_paths)
    return true if list_of_paths.nil?
    list_of_paths.reject { |path| path.match?(TapLatencyRowSelection::NO_ROW_PATTERN) }.any? do |path|
      NATIVE_UI_PATHS.any? { |prefix| prefix.end_with?("/") ? path.start_with?(prefix) : path == prefix }
    end
  end

  # Every description starts with the host that posted it. GitHub keeps 140
  # characters; the description is cut so a note at its end survives.
  def post_status(sha, state, description, note = "")
    room = 140 - "#{@host_label}: ".size - note.size
    github_post("repos/#{@repo}/statuses/#{sha}", "state" => state, "context" => @context,
                "description" => "#{@host_label}: #{description[0, room]}#{note}")
  end

  def host_baseline_path
    name = @host_label == DEFAULT_BASELINE_HOST ? "baseline.json" : "baseline.#{@host_label}.json"
    File.join(LANE_BASELINE_DIR, name)
  end

  # The baseline this host measures the commit against, as [the path for
  # LATENCY_BASELINE (nil keeps the Makefile's own), where it came from], or
  # nil when this host cannot measure the commit, or leaves it to the lane
  # host, which can (@left_to names the host it is left to).
  def resolve_baseline(list_of_paths)
    @left_to = DEFAULT_BASELINE_HOST
    resolved = resolve_own_baseline(list_of_paths)
    return resolved if resolved.nil? || takes_every_lane?
    return resolved unless lane_host_can_measure?(list_of_paths)
    @left_to = @lane_host
    nil
  end

  # True on the lane host, or on every host when WORK/lane_host says "any".
  def takes_every_lane?
    @lane_host == EVERY_HOST_TAKES_LANES || @lane_host == @host_label
  end

  # Whether the lane host has a baseline for the commit, by the rules
  # resolve_own_baseline applies on that host.
  def lane_host_can_measure?(list_of_paths)
    return true if @lane_host == DEFAULT_BASELINE_HOST
    return false unless File.read(File.join(@checkout_dir, "Makefile")).include?("--baseline $(LATENCY_BASELINE)")
    lane_host_file = File.join(LANE_BASELINE_DIR, "baseline.#{@lane_host}.json")
    list_of_edited = list_of_paths || []
    return false if list_of_edited.include?(File.join(LANE_BASELINE_DIR, "baseline.json")) && !list_of_edited.include?(lane_host_file)
    File.file?(File.join(@checkout_dir, lane_host_file)) || main_has_baseline?(lane_host_file)
  end

  # Whether main has the baseline file at this path, from the bare repository.
  def main_has_baseline?(path)
    system(*GIT_COMMAND, "-C", @repo_dir, "fetch", "--quiet", "origin", "main", exception: true)
    system(*GIT_COMMAND, "-C", @repo_dir, "cat-file", "-e", "FETCH_HEAD:#{path}", err: File::NULL)
  end

  def resolve_own_baseline(list_of_paths)
    return [nil, "#{host_baseline_path} at this commit"] if @host_label == DEFAULT_BASELINE_HOST
    # A Makefile whose lane does not read LATENCY_BASELINE always reads
    # baseline.json, another host's.
    return nil unless File.read(File.join(@checkout_dir, "Makefile")).include?("--baseline $(LATENCY_BASELINE)")
    # A commit that re-records baseline.json and not this host's file has
    # re-baselined only m4-mini-01.
    list_of_edited = list_of_paths || []
    if list_of_edited.include?(File.join(LANE_BASELINE_DIR, "baseline.json")) && !list_of_edited.include?(host_baseline_path)
      return nil
    end
    own = File.join(@checkout_dir, host_baseline_path)
    return [own, "#{host_baseline_path} at this commit"] if File.file?(own)
    main_sha, contents = main_baseline
    return nil unless contents
    copy = File.join(@lane_tmp, File.basename(host_baseline_path))
    File.write(copy, contents)
    [copy, "#{host_baseline_path} from main at #{main_sha[0, 12]}"]
  end

  # This host's baseline file on main, from the bare repository.
  def main_baseline
    system(*GIT_COMMAND, "-C", @repo_dir, "fetch", "--quiet", "origin", "main", exception: true)
    main_sha, status = Open3.capture2(*GIT_COMMAND, "-C", @repo_dir, "rev-parse", "FETCH_HEAD")
    raise "git rev-parse FETCH_HEAD failed" unless status.success?
    contents, status = Open3.capture2(*GIT_COMMAND, "-C", @repo_dir, "show", "#{main_sha.strip}:#{host_baseline_path}")
    [main_sha.strip, status.success? ? contents : nil]
  end

  # One candidate; a failure after this host won the commit is reported on
  # it (before that, it is only logged and the next pass tries again), and
  # the pass moves on to the next candidate.
  #
  # A pull request's head runs the lane up to MAXIMUM_SAME_TREE_RUNS times
  # (the 2-of-3 rule in the header): run 2 only after run 1 fails, run 3 only
  # when runs 1 and 2 disagree on a gate, and a gate fails the commit only
  # when it failed in RUNS_A_GATE_MUST_FAIL runs. Each run is a run of its own
  # for the pardon history and the investigations. Main runs once.
  #
  # Rows (TapLatencyRowSelection): a pull request head runs the core rows
  # and the effect rows its diff can change; main runs every row. The probe
  # is built first as an ordinary pool job and kept per commit and
  # toolchain; only the measured section holds the whole Mac. A verdict is
  # cached by commit, probe, row set, toolchain and machine class. A pull
  # request that gets a newer head while its build or lane runs stops it at
  # once and gets a final neutral (success, "superseded") status.
  def check_and_report(candidate)
    sha = candidate[:sha]
    claimed = false
    @check_id = Time.now.utc.strftime("%Y%m%dT%H%M%SZ")
    @every_row_needed = candidate[:pull_number].nil?
    @candidate = candidate
    return if already_reported?(sha)
    # A list kept after a failed refresh can be stale. Recheck before any
    # claim, including after the previous head needed a long build.
    if candidate[:head_ref]
      pull = github_get("repos/#{@repo}/pulls/#{candidate[:pull_number]}")
      return unless pull["state"] == "open" && pull["draft"] == false && pull.dig("head", "sha") == sha
    elsif candidate[:release_branch]
      return unless release_head(candidate) == sha
    end
    list_of_paths = list_of_changed_paths(candidate)
    unless touches_native_ui?(list_of_paths)
      post_status(sha, "success", "Native UI unchanged; the lane is not needed")
      return
    end
    return if lane_waits_for_unpausable_job
    @probe_key = "#{sha[0, 12]}-#{toolchain_id[0, 12]}"
    start_run(sha[0, 12])
    prepare_checkout(sha)
    unless File.exist?(File.join(@checkout_dir, "spec/native_macos/latency/thresholds.yml"))
      post_status(sha, "success", "No tap-latency lane at this commit")
      return
    end
    @baseline_override, baseline_source = resolve_baseline(list_of_paths)
    unless baseline_source
      reason = @left_to == @lane_host ? "the lane host, which can measure it" : "this host has no #{host_baseline_path} that applies"
      log("#{sha}: left to #{@left_to} (#{reason})")
      return
    end
    # A listed job may have started during the checkout.
    return if lane_waits_for_unpausable_job
    return unless claim(sha)
    claimed = true
    post_status(sha, "pending", "Running make test-latency-macos")
    log("testing #{sha} (pull #{candidate[:pull_number].inspect}) against #{baseline_source}")
    gate_files = (list_of_paths || []).select do |changed|
      LIST_OF_GATE_PATHS.any? { |prefix| prefix.end_with?("/") ? changed.start_with?(prefix) : changed == prefix }
    end
    list_of_changed_against_main = paths_against_main(candidate, list_of_paths)
    lane_rules = read_lane_rules(File.join(@checkout_dir, THRESHOLDS_PATH))
    @row_selection = select_rows(sha, candidate, list_of_changed_against_main)
    @run_number = 1
    stopped = prepare_probe(sha)
    return post_superseded(sha) if @superseded_by
    if stopped
      post_status(sha, stopped[0], stopped[1])
      log("#{sha}: #{stopped[1]}")
      return
    end
    @lane_rows = @row_selection.rows_for(@effect_row_listing)
    row_note = row_set_note
    return if post_cached_verdict(sha, row_note)
    # Fresh again for the measured section's own wait (STALE_PENDING_SECONDS).
    measured = @lane_rows ? "the core rows and #{(@lane_rows - @row_selection.list_of_core_rows).size} effect rows" : "every row"
    post_status(sha, "pending", "Probe built; measuring #{measured}")
    list_of_runs = []
    loop do
      @run_number = list_of_runs.size + 1
      if @run_number > 1
        break unless prepare_another_run(sha, candidate, list_of_runs)
      end
      @count_of_lane_runs += 1
      state, verdict, tables, output, every_row_has_a_verdict = run_lane(sha)
      record_lane_run(sha, candidate, state)
      return post_superseded(sha) if @superseded_by
      tables = "baseline: #{baseline_source}\n#{rows_line}#{tables}"
      list_of_tracked = list_of_refused = nil
      if every_row_has_a_verdict
        state, verdict, list_of_tracked, list_of_refused = apply_pardon_history(sha, candidate[:pull_number], state, verdict, output.to_s,
                                                                               edits_its_gates: !gate_files.empty?, list_of_changed_paths: list_of_changed_against_main,
                                                                               lane_rules: lane_rules, run_number: @run_number,
                                                                               release_branch: candidate[:release_branch])
      end
      list_of_tracked ||= []
      list_of_runs << { number: @run_number, state: state, verdict: verdict, tables: tables, tracked: list_of_tracked,
                        every_row_has_a_verdict: every_row_has_a_verdict == true,
                        failing: list_of_failing_gates(state, output.to_s, list_of_tracked, list_of_refused || []) }
      break unless candidate[:pull_number] && another_run_needed?(list_of_runs)
    end
    note = "#{row_note}#{gate_files.empty? ? "" : GATE_FILES_NOTE}"
    if list_of_runs.size == 1 && !@head_moved
      run = list_of_runs.first
      state = run[:state]
      post_status(sha, run[:state], run[:verdict], note)
      cache_verdict(sha, run[:state], run[:verdict]) if every_row_has_a_verdict?(list_of_runs)
      verdict = "#{run[:verdict]}#{note}"
      comment_tables(candidate[:pull_number], sha, verdict, run[:tables], gate_files, run[:tracked]) if candidate[:pull_number]
    else
      state, verdict = two_of_three_verdict(list_of_runs)
      note = "" if @head_moved
      post_status(sha, state, verdict, note)
      cache_verdict(sha, state, verdict) if every_row_has_a_verdict?(list_of_runs)
      verdict = "#{verdict}#{note}"
      comment_runs(candidate[:pull_number], sha, verdict, list_of_runs, gate_files)
    end
    record_lane_verdict(sha, candidate, state, list_of_runs)
    note_effect_regressions_on_main(sha, list_of_runs) unless candidate[:pull_number] || candidate[:release_branch]
    log("#{sha}: #{verdict}")
  rescue StandardError => error
    log("#{sha}: check failed: #{error.class}: #{error.message}")
    return unless claimed
    begin
      post_status(sha, "error", error.is_a?(NoClusterPool) ? error.message : "The check itself failed (#{error.class}); see status_check.log there")
    rescue StandardError => post_error
      log("#{sha}: could not post the error status: #{post_error.message}")
    end
  ensure
    @run_number = nil
    @head_moved = nil
    finish_run if @run_id && @run_id.start_with?(sha[0, 12])
    FileUtils.rm_rf(File.join(@lanes_dir, "checkout-#{@probe_key}")) if @probe_key
    @probe_key = nil
    @superseded_by = nil
    @row_selection = nil
    @lane_rows = nil
    @effect_row_listing = nil
    @lane_row_listing = nil
    @shard = nil
    @probe_sha256 = nil
    @pet_sha256 = nil
    @every_row_needed = nil
    @candidate = nil
  end

  # Every run of the series measured every planned row, and no newer head cut
  # the series short.
  def every_row_has_a_verdict?(list_of_runs)
    !@head_moved && list_of_runs.all? { |run| run[:every_row_has_a_verdict] }
  end

  # The gates a run failed the commit on, as "ROW / GATE" (a refused pardon
  # is "ROW / pardon refused"). Gates on rows tracked as broken on main do
  # not fail it. A failed run with no line naming a gate (the probe did not
  # finish) counts as one failed entry of its own.
  def list_of_failing_gates(state, output, list_of_tracked, list_of_refused)
    return [] unless state == "failure"
    list_of_tracked_rows = list_of_tracked.map { |judged| judged[:row] }
    list = output.lines.map { |line| line[/\Agate crossed: (\S+ \/ \S+): /, 1] }.compact
    list.reject! { |gate| list_of_tracked_rows.include?(gate.split(" / ").first) }
    list.concat(list_of_refused.map { |row| "#{row} / pardon refused" })
    list = [NO_GATE_LINE] if list.empty?
    list.uniq
  end

  NO_GATE_LINE = "(lane) / failed with no gate line"

  # Run 2 only when run 1 failed; run 3 only when runs 1 and 2 disagree on a
  # gate and no gate already failed in both (then the commit fails whatever
  # run 3 measures). A run that broke (error) ends the series.
  def another_run_needed?(list_of_runs)
    return false if list_of_runs.size >= MAXIMUM_SAME_TREE_RUNS
    return false unless list_of_runs.all? { |run| %w[success failure].include?(run[:state]) }
    return list_of_runs.first[:state] == "failure" if list_of_runs.size == 1
    return false unless (list_of_runs[0][:failing] & list_of_runs[1][:failing]).empty?
    list_of_runs[0][:failing].sort != list_of_runs[1][:failing].sort
  end

  # Fresh folders, the same tree and the same baseline for the next run.
  # Returns false (and the series ends) when the pull request's head moved
  # meanwhile: its new head gets runs of its own.
  def prepare_another_run(sha, candidate, list_of_runs)
    # run_lane has released the lease and resumed the Mac. Keep the claim,
    # baseline and tally here, outside the pool, until waiting work starts.
    # Refresh pending before the wait and again before the pooled run.
    deadline = nil
    loop do
      unless still_the_head?(candidate)
        log("#{sha}: pull #{candidate[:pull_number]} has a new head; no run #{@run_number}")
        @head_moved = true
        return false
      end
      break unless pool_jobs_waiting? || lane_waits_for_unpausable_job
      unless deadline
        post_status(sha, "pending", "Yielding to other jobs before run #{@run_number}")
        deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + POOL_YIELD_LIMIT_SECONDS
      end
      raise CheckRefused, "Mac still busy after yielding for 2 hours" if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline
      sleep HEAD_POLL_SECONDS
    end
    # The pending status first, before any git work, so it is fresh for the
    # whole run that follows (STALE_PENDING_SECONDS).
    summary = list_of_runs.map { |run| "run #{run[:number]} #{run_summary(run)}" }.join(", ")
    post_status(sha, "pending", "Run #{@run_number} of up to #{MAXIMUM_SAME_TREE_RUNS} (a gate fails only in #{RUNS_A_GATE_MUST_FAIL} runs); #{summary}")
    log("#{sha}: run #{@run_number} of up to #{MAXIMUM_SAME_TREE_RUNS} (#{summary})")
    unless renew_folders(sha)
      @head_moved = true
      return false
    end
    true
  end

  # Fresh folders for the next job of the same commit: the same tree, probe
  # and baseline. Returns false when the pull request got a newer head.
  def renew_folders(sha)
    baseline_copy = @baseline_override && !@baseline_override.start_with?(@checkout_dir) ? File.read(@baseline_override) : nil
    finish_run
    start_run(sha[0, 12])
    prepare_checkout(sha, fetch: false)
    # The commit's one probe, kept for it and its toolchain, measures every job.
    stopped = prepare_probe(sha)
    raise "the kept probe could not be restored for run #{@run_number}: #{stopped[1]}" if stopped && !@superseded_by
    return false if @superseded_by
    if baseline_copy
      @baseline_override = File.join(@lane_tmp, File.basename(@baseline_override))
      File.write(@baseline_override, baseline_copy)
    elsif @baseline_override
      @baseline_override = File.join(@checkout_dir, host_baseline_path)
    end
    true
  end

  def release_head(candidate)
    ref = URI.encode_www_form_component(candidate.fetch(:release_branch))
    github_get("repos/#{@repo}/commits/#{ref}").fetch("sha")
  end

  def candidate_label(candidate)
    candidate[:release_branch] ? "branch #{candidate[:release_branch]}" : "pull #{candidate[:pull_number]}"
  end

  # The pull request's head now when it is another commit than the
  # candidate's, or nil (the same head, main, or a head that cannot be read).
  def newer_head(candidate)
    return nil unless candidate
    head = if candidate[:release_branch]
             release_head(candidate)
           elsif candidate[:pull_number]
             github_get("repos/#{@repo}/pulls/#{candidate[:pull_number]}").dig("head", "sha")
           end
    head && head != candidate[:sha] ? head : nil
  rescue StandardError => error
    log("#{candidate[:sha]}: reading #{candidate_label(candidate)} failed (#{error.class}); running on")
    nil
  end

  # The final status of a commit whose pull request got a newer head while
  # its build or lane ran: neutral (success, so the required check ends),
  # no verdict. The lane was stopped and its lease released already.
  def post_superseded(sha)
    newer = @superseded_by.to_s[0, 12]
    post_status(sha, "success", "#{SUPERSEDED_TEXT} (#{newer}); the lane was stopped, no verdict for this commit")
    log("#{sha}: superseded by #{@superseded_by}; lane stopped, neutral status posted")
  end

  # The toolchain the probe is built with, as one hash: compiler, Swift,
  # clang and macOS build. Read once per pass, outside the sandbox.
  def toolchain_id
    @toolchain_id ||= begin
      lines = [%w[crystal-alpha --version], %w[/usr/bin/xcrun swift --version], %w[/usr/bin/clang --version],
               %w[/usr/bin/sw_vers -buildVersion]].map do |command|
        output, _status = Open3.capture2e({ "PATH" => "#{File.expand_path("~/.local/bin")}:/opt/homebrew/bin:/usr/bin:/bin" }, *command)
        output.lines.first.to_s.strip
      rescue SystemCallError
        "#{command.first} missing"
      end
      Digest::SHA256.hexdigest(lines.join("\n"))
    end
  end

  # The kind of Mac a verdict holds for: model, chip, cores and memory.
  def machine_class
    @machine_class ||= begin
      values = %w[hw.model machdep.cpu.brand_string hw.ncpu hw.memsize].map do |name|
        output, _status = Open3.capture2("/usr/sbin/sysctl", "-n", name)
        output.strip
      end
      values.join(" / ")
    end
  end

  # The rows this commit runs. A failure to read the merge base selects
  # every row.
  def select_rows(sha, candidate, list_of_changed_paths)
    head = TapLatencyRowSelection::FolderTree.new(@checkout_dir)
    merge_base = merge_base_with_main(sha)
    base = merge_base && TapLatencyRowSelection::CommitTree.new(GIT_COMMAND, @repo_dir, merge_base)
    selection = TapLatencyRowSelection.new(list_of_changed_paths, head: head, base: base, every_row: candidate[:pull_number].nil?).perform
    log("#{sha}: rows: #{selection.every_row? ? "every row (#{selection.reason})" : "core rows + #{selection.list_of_selected_rows.join(",")}"}")
    selection
  rescue StandardError => error
    log("#{sha}: row selection failed (#{error.class}: #{error.message}); every row runs")
    TapLatencyRowSelection.new(nil, head: nil, base: nil).perform
  end

  def merge_base_with_main(sha)
    system(*GIT_COMMAND, "-C", @repo_dir, "fetch", "--quiet", "origin", "main", exception: true)
    output, status = Open3.capture2(*GIT_COMMAND, "-C", @repo_dir, "merge-base", "FETCH_HEAD", sha)
    status.success? ? output.strip : nil
  end

  def kept_probe_dir(sha)
    File.join(@probes_dir, "#{sha}-#{toolchain_id[0, 16]}")
  end

  # Puts the probe in the checkout: run 1 of a commit builds it as an
  # ordinary pool job (no whole Mac) and keeps it, with the effect rows it
  # lists, in WORK/probes.noindex/<commit>-<toolchain>; later runs copy the
  # kept one back. Returns nil when the probe is in place, or [state,
  # verdict] when it could not be built (or the head moved: @superseded_by).
  def prepare_probe(sha)
    kept = kept_probe_dir(sha)
    target = File.join(@checkout_dir, PROBE_TARGET)
    return nil if restore_kept_probe(kept, target)
    # Between two shards or runs too, when the kept probe is gone: the claim
    # is as old as the job before it (STALE_PENDING_SECONDS).
    post_status(sha, "pending", "Building the probe")
    log_name = "#{sha}.build.log"
    output, status = capture_lane(lane_environment(sha), build_command(sha), BUILD_DEADLINE_SECONDS, candidate: @candidate)
    File.write(File.join(@log_dir, log_name), output.to_s)
    return nil if @superseded_by
    return ["error", "the probe did not build or its tests failed; see logs/#{log_name}"] unless status && status.success? && File.file?(target)
    listing = read_listing(listing_path)
    @lane_row_listing = read_listing(lane_rows_path)
    FileUtils.rm_rf(kept)
    FileUtils.mkdir_p(kept)
    FileUtils.cp(target, File.join(kept, "tap_latency_probe"))
    bundle = File.join(File.dirname(target), "pet/PetTracker.app")
    if File.directory?(bundle)
      cached = File.join(kept, "PetTracker.app")
      FileUtils.cp_r(bundle, cached)
      @pet_sha256 = pet_bundle_digest(cached)
      File.write(File.join(kept, "pet.sha256"), @pet_sha256)
    end
    File.write(File.join(kept, "effect_rows.json"), JSON.generate(listing)) if listing
    File.write(File.join(kept, "lane_rows.json"), JSON.generate(@lane_row_listing)) if @lane_row_listing
    @probe_sha256 = Digest::SHA256.file(target).hexdigest
    File.write(File.join(kept, "probe.sha256"), "#{@probe_sha256}\n")
    @effect_row_listing = listing
    log("#{sha}: built the probe (sha256 #{@probe_sha256[0, 16]}) and kept it in #{kept}")
    nil
  end

  # A kept probe is restored into a fresh checkout with make -o. Keep
  # the story executable and resources together and verify both on reuse.
  def pet_bundle_digest(directory)
    paths = Dir.glob(File.join(directory, "**", "*")).sort.select { |file| File.file?(file) }
    Digest::SHA256.hexdigest(paths.map do |file|
      [file.delete_prefix(directory), Digest::SHA256.file(file).hexdigest].join("\0")
    end.join("\n"))
  end

  # The JSON array on the last line a listing step wrote, or nil.
  def read_listing(path)
    listing = File.file?(path) ? JSON.parse(File.read(path).lines.last.to_s) : nil
    listing.is_a?(Array) ? listing : nil
  rescue JSON::ParserError
    nil
  end

  # Copies a kept probe into the checkout when its bytes still match the
  # recorded hash; a mismatch removes the kept copy. A probe kept without the
  # lane's row list (by a poster from before the shards) is built again.
  def restore_kept_probe(kept, target)
    probe = File.join(kept, "tap_latency_probe")
    recorded = File.file?(File.join(kept, "probe.sha256")) ? File.read(File.join(kept, "probe.sha256")).strip : ""
    return false unless File.file?(probe) && !recorded.empty?
    @lane_row_listing = read_listing(File.join(kept, "lane_rows.json"))
    return false unless @lane_row_listing
    unless Digest::SHA256.file(probe).hexdigest == recorded
      log("#{kept}: the kept probe no longer matches its hash; building again")
      FileUtils.rm_rf(kept)
      return false
    end
    base = File.dirname(target)
    if File.file?(File.expand_path("../../spec/native_macos/latency/pet_tracker_latency.rb", base))
      directory = File.join(kept, "PetTracker.app")
      manifest = File.join(kept, "pet.sha256")
      return false unless File.file?(manifest)
      digest = File.read(manifest).strip
      unless File.file?(File.join(directory, "Contents/MacOS/PetTracker")) && digest == pet_bundle_digest(directory)
        log("#{kept}: the kept Pet Tracker no longer matches its hash; building again")
        FileUtils.rm_rf(kept)
        return false
      end
      @pet_sha256 = digest
      FileUtils.mkdir_p(File.join(base, "pet"))
      FileUtils.cp_r(directory, File.join(base, "pet"))
      File.chmod(0o755, File.join(base, "pet/PetTracker.app/Contents/MacOS/PetTracker"))
    end
    FileUtils.mkdir_p(base)
    FileUtils.cp(probe, target)
    FileUtils.chmod(0o755, target)
    @effect_row_listing = read_listing(File.join(kept, "effect_rows.json"))
    @probe_sha256 = recorded
    true
  end

  def listing_path
    File.join(@lane_tmp, "effect_rows.json")
  end

  def lane_rows_path
    File.join(@lane_tmp, "lane_rows.json")
  end

  # The build job: the probe, the lane's unit-test files, and the
  # effect rows the probe lists and every row the lane has, in the lane's sandbox, as an ordinary pool
  # job (4 cores, never the whole Mac).
  def build_command(sha)
    flags = Shellwords.escape("SWIFT_BUILD_FLAGS=#{swift_build_flags.join(" ")}")
    steps = ["make -C #{Shellwords.escape(@checkout_dir)} #{PROBE_TARGET} #{flags}"]
    steps.concat(LIST_OF_LANE_UNIT_TESTS.map { |test| "{ [ ! -f #{test} ] || /usr/bin/ruby #{test}; }" })
    # The listing may fail (an old probe without it): then every row runs.
    # Grouped, so its "|| true" never hides a failed build or test.
    steps << "{ PROBE_LIST_EFFECT_ROWS=1 ./#{PROBE_TARGET} > #{Shellwords.escape(listing_path)} 2>/dev/null || true; }"
    # A lane from before the shards does not know --list-rows: run_lane says so.
    steps << "{ /usr/bin/ruby #{LANE_SCRIPT} --probe #{PROBE_TARGET} --list-rows > #{Shellwords.escape(lane_rows_path)} 2>/dev/null || true; }"
    build = ["/usr/bin/sandbox-exec", "-f", @sandbox_profile, "/usr/bin/env", "TMPDIR=#{@lane_tmp}", "/bin/sh", "-c", steps.join(" && ")]
    [required_pool_path, "run", "--label", "tap-latency build #{sha[0, 8]} (#{@run_id})", "--cores", "4", "--ram", "4", "--storage", "3",
     "--time", "30m", "--wait", "2h", "--priority", pool_priority, "--"] + build
  end

  # Ends the narrowed status, so main never takes it for a full verdict.
  def row_set_note
    return "" unless @lane_rows
    count = (@lane_rows - @row_selection.list_of_core_rows).size
    " (core rows + #{count} effect #{count == 1 ? "row" : "rows"})"
  end

  # The comment's line on rows: which ran, and which were left out.
  def rows_line
    return "rows: every row (#{@row_selection ? @row_selection.reason : "no selection"})\n" unless @lane_rows
    listed = (@effect_row_listing || []).flat_map { |listing| [listing["row_name"], listing["used_in_lists"] ? "#{listing["row_name"]}_120" : nil] }.compact
    left_out = listed - @lane_rows
    "rows: the core rows plus #{(@lane_rows - @row_selection.list_of_core_rows).join(", ").then { |text| text.empty? ? "no effect row" : text }}; " \
      "#{left_out.size} effect rows left out (main runs them): #{left_out.join(", ")}\n"
  end

  def rows_digest
    @lane_rows ? Digest::SHA256.hexdigest(@lane_rows.sort.join(","))[0, 16] : "every-row"
  end

  # A verdict holds only for the same commit, probe bytes, rows, toolchain
  # and kind of Mac, so a pull request's verdict on fewer rows never stands
  # in for main's full one. "sharded": a verdict cached by a poster from before
  # the shards may come from a lane that lost the Mac, so it is never found.
  def verdict_cache_key(sha)
    ["sharded", sha, @probe_sha256, *@pet_sha256, rows_digest, toolchain_id, machine_class].join("|")
  end

  def verdict_cache_path
    File.join(@state_dir, "verdict_cache.json")
  end

  def read_verdict_cache
    cache = File.file?(verdict_cache_path) ? JSON.parse(File.read(verdict_cache_path)) : {}
    cache.is_a?(Hash) ? cache : {}
  rescue JSON::ParserError
    {}
  end

  def cache_verdict(sha, state, verdict)
    return unless @probe_sha256 && %w[success failure].include?(state)
    cache = read_verdict_cache.reject { |_key, entry| Time.now - Time.parse(entry["recorded_at"].to_s) > RETENTION_SECONDS rescue true }
    cache[verdict_cache_key(sha)] = { "state" => state, "verdict" => verdict, "recorded_at" => Time.now.utc.iso8601 }
    File.write("#{verdict_cache_path}.tmp", JSON.pretty_generate(cache))
    File.rename("#{verdict_cache_path}.tmp", verdict_cache_path)
  end

  # Posts the cached verdict for exactly this commit, probe, rows, toolchain
  # and kind of Mac, if there is one, and returns whether it did.
  def post_cached_verdict(sha, row_note)
    return false unless @probe_sha256
    entry = read_verdict_cache[verdict_cache_key(sha)]
    return false unless entry
    post_status(sha, entry["state"], "#{entry["verdict"]} (cached)", row_note)
    log("#{sha}: posted the cached verdict for #{verdict_cache_key(sha)}")
    true
  end

  def append_record(name, record)
    File.open(File.join(@state_dir, name), "a") { |file| file.puts(JSON.generate(record)) }
  rescue StandardError => error
    log("#{name}: #{error.class}: #{error.message}")
  end

  def row_set_name
    @lane_rows ? "core+#{(@lane_rows - @row_selection.list_of_core_rows).size}" : "every"
  end

  # One record per measured run, for the week report: how long it held the
  # whole Mac (every shard's hold, from the moment make ran in its tree) and
  # its rows.
  def record_lane_run(sha, candidate, state)
    append_record("lane_runs.jsonl", "at" => Time.now.utc.iso8601, "sha" => sha, "pull" => candidate[:pull_number], "run" => @run_number,
                                     "row_set" => row_set_name, "rows" => @lane_rows ? @lane_rows.size : nil, "held_seconds" => @held_seconds.to_f.round(1),
                                     "state" => @superseded_by ? "superseded" : state, "host" => @host_label)
  end

  def record_lane_verdict(sha, candidate, state, list_of_runs)
    append_record("lane_verdicts.jsonl", "at" => Time.now.utc.iso8601, "sha" => sha, "pull" => candidate[:pull_number],
                                         "row_set" => row_set_name, "state" => @head_moved ? "superseded" : state, "runs" => list_of_runs.size,
                                         "host" => @host_label)
  end

  # An effect row's gate that fails on main and was not failing on main
  # before is an effect regression first seen on main: a pull request head
  # skipped the row. It is logged and kept for the week report.
  def note_effect_regressions_on_main(sha, list_of_runs)
    path = File.join(@state_dir, "effect_regressions_on_main.jsonl")
    known = File.file?(path) ? File.readlines(path).map { |line| JSON.parse(line) rescue nil }.compact : []
    list_of_runs.flat_map { |run| run[:failing] }.uniq.each do |gate|
      row = gate.split(" / ").first
      next unless row.start_with?("effect_")
      next if known.any? { |entry| entry["gate"] == gate }
      append_record("effect_regressions_on_main.jsonl", "at" => Time.now.utc.iso8601, "sha" => sha, "row" => row, "gate" => gate)
      log("#{sha}: effect regression first seen on main: #{gate}")
    end
  end

  def read_records(name, since)
    path = File.join(@state_dir, name)
    return [] unless File.file?(path)
    File.readlines(path).map { |line| JSON.parse(line) rescue nil }.compact.select { |record| Time.parse(record["at"].to_s) >= since rescue false }
  end

  # --week-report: lane-hours per day, the 2-of-3 failure rate with every
  # row and with the narrowed rows, and the effect regressions first seen on
  # main, for the last --report-days days (7).
  def print_week_report
    days = @report_days || 7
    since = Time.now.utc - days * 86_400
    runs = read_records("lane_runs.jsonl", since)
    verdicts = read_records("lane_verdicts.jsonl", since)
    regressions = read_records("effect_regressions_on_main.jsonl", since)
    puts "tap-latency lanes on #{@host_label}, the last #{days} days"
    puts "lane-hours per day (whole Mac held while measuring):"
    runs.group_by { |run| run["at"].to_s[0, 10] }.sort.each do |day, list|
      puts "  #{day}: #{(list.sum { |run| run["held_seconds"].to_f } / 3600.0).round(1)} h, #{list.size} runs"
    end
    puts "2-of-3 failure rate (verdicts that failed of verdicts with a result):"
    { "every row" => verdicts.select { |verdict| verdict["row_set"] == "every" },
      "core rows + changed effect rows" => verdicts.reject { |verdict| verdict["row_set"] == "every" } }.each do |name, list|
      judged = list.select { |verdict| %w[success failure].include?(verdict["state"]) }
      failed = judged.count { |verdict| verdict["state"] == "failure" }
      rate = judged.empty? ? "none judged" : "#{(100.0 * failed / judged.size).round(1)}% (#{failed} of #{judged.size})"
      puts "  #{name}: #{rate}"
    end
    puts "superseded and stopped: #{verdicts.count { |verdict| verdict["state"] == "superseded" } + runs.count { |run| run["state"] == "superseded" }}"
    puts "effect regressions first seen on main:"
    puts "  none" if regressions.empty?
    regressions.each { |entry| puts "  #{entry["at"]} #{entry["sha"].to_s[0, 12]} #{entry["gate"]}" }
    0
  end

  def still_the_head?(candidate)
    pull = github_get("repos/#{@repo}/pulls/#{candidate[:pull_number]}")
    pull["state"] == "open" && pull["draft"] == false && pull.dig("head", "sha") == candidate[:sha]
  rescue StandardError => error
    # The head cannot be read: keep running the same tree.
    log("#{candidate[:sha]}: reading pull #{candidate[:pull_number]} failed (#{error.class}); running on")
    true
  end

  def run_summary(run)
    case run[:state]
    when "success" then "PASS"
    when "failure" then "FAIL #{run[:failing].size}"
    else "ERROR"
    end
  end

  # How many runs failed each gate, in the order the gates first failed.
  def failing_gate_tally(list_of_runs)
    list_of_runs.each_with_object({}) do |run, tally|
      run[:failing].each { |gate| tally[gate] = (tally[gate] || 0) + 1 }
    end
  end

  # The commit's state and verdict over its runs: a gate fails it only when
  # it failed in RUNS_A_GATE_MUST_FAIL runs. A run that broke makes the
  # verdict an error; a series cut short by a new head gets no verdict
  # (an error: no gate failed in 2 runs, and none passed in 2).
  def two_of_three_verdict(list_of_runs)
    runs_text = list_of_runs.map { |run| "run #{run[:number]} #{run_summary(run)}" }.join(", ")
    broken = list_of_runs.find { |run| !%w[success failure].include?(run[:state]) }
    return ["error", "run #{broken[:number]}: #{broken[:verdict]} (#{runs_text})"] if broken
    list_of_failed = failing_gate_tally(list_of_runs).select { |_gate, count| count >= RUNS_A_GATE_MUST_FAIL }.keys
    if @head_moved
      return ["success", "#{SUPERSEDED_TEXT}; no verdict: run #{list_of_runs.size + 1} did not run (#{runs_text})"]
    end
    if list_of_failed.empty?
      ["success", "tap-latency lane: PASS by the 2-of-3 rule (#{runs_text}; no gate failed in #{RUNS_A_GATE_MUST_FAIL} runs)"]
    else
      ["failure", "tap-latency lane: FAIL by the 2-of-3 rule (#{list_of_failed.size} #{list_of_failed.size == 1 ? "gate" : "gates"} failed in " \
                  "#{RUNS_A_GATE_MUST_FAIL} of #{list_of_runs.size} runs: #{list_of_failed.join(", ")}; #{runs_text})"]
    end
  end

  # The repository stays in WORK/repo, out of the lane's reach; the lane gets
  # a fresh tree of the commit with no .git. Hooks, fsmonitor and credential
  # helpers are off for every git command (the repository is public).
  # fetch: false (runs 2 and 3) uses the commit run 1 already fetched.
  def prepare_checkout(sha, fetch: true)
    unless Dir.exist?(File.join(@repo_dir, "objects"))
      FileUtils.rm_rf(@repo_dir)
      system(*GIT_COMMAND, "clone", "--quiet", "--bare", "https://github.com/#{@repo}.git", @repo_dir, exception: true)
    end
    system(*GIT_COMMAND, "-C", @repo_dir, "fetch", "--quiet", "origin", sha, exception: true) if fetch
    FileUtils.rm_rf(@checkout_dir)
    FileUtils.mkdir_p(@checkout_dir)
    archive, status = Open3.capture2(*GIT_COMMAND, "-C", @repo_dir, "archive", "--format=tar", sha, binmode: true)
    raise "git archive #{sha} failed" unless status.success?
    _output, status = Open3.capture2e("/usr/bin/tar", "-x", "-C", @checkout_dir, stdin_data: archive, binmode: true)
    raise "unpacking #{sha} failed" unless status.success?
  end

  # The branch's code runs in a child with a minimal environment: only the
  # names below, a PATH and the private cache paths.
  def lane_environment(sha)
    environment = LANE_ENVIRONMENT_NAMES.each_with_object({}) { |name, kept| kept[name] = ENV[name] if ENV[name] }
    environment["PATH"] = "#{File.expand_path("~/.local/bin")}:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"
    environment["LATENCY_SOURCE_COMMIT"] = sha
    # Private caches: nothing the lane builds is reused by a build outside it.
    environment["CRYSTAL_CACHE_DIR"] = File.join(@cache_dir, "crystal")
    environment["XDG_CACHE_HOME"] = @cache_dir
    environment["CLANG_MODULE_CACHE_PATH"] = File.join(@cache_dir, "clang-modules")
    # The home folder is closed to the lane, so git (SwiftPM fetches its
    # packages with it) must not look for a global config there.
    environment["GIT_CONFIG_GLOBAL"] = "/dev/null"
    # RubyGems scans ~/.gem at start, which the sandbox denies; the lane's
    # Ruby looks for gems in the private cache and the system gem folders
    # (minitest), never in the home folder.
    system_gem_paths = Gem.default_path.reject { |path| path.start_with?(File.realpath(Dir.home)) || path.start_with?(Dir.home) }
    environment["GEM_HOME"] = File.join(@cache_dir, "gems")
    environment["GEM_PATH"] = ([File.join(@cache_dir, "gems")] + system_gem_paths).join(File::PATH_SEPARATOR)
    environment
  end

  # The command that runs one shard (@shard) through cluster-pool, whose record
  # of the job is the only proof that it held the Mac. It asks for eight of the ten cores, so the load
  # outside the pool (about 1-3 cores) still fits; cluster-pool counts that
  # load, so a 10-core request would never be granted. --whole-mac holds the
  # whole Mac: the lane starts only once every pool job here has ended, and no
  # pool job starts here until it ends (dispatch sends them to another Mac).
  # A lane a merge waits for (main, a release, any pull request that is ready
  # for review) goes ahead of the normal jobs waiting here (pool_priority).
  # On 2026-12-04 a pool job admitted beside the 8-core reservation crossed
  # 84 gates of one run.
  #
  # --isolate timing keeps the hold while the probe uses a fraction of a core
  # (the queue lets go after 15 minutes of that; a shard ends within 12).
  # --exact and the shards' own --kind keep the eight cores: the queue sizes a
  # kind whose past runs lost the Mac down to the cores they used.
  #
  # RAM comes from cluster-pool's resource card for this lane (measured peak
  # under 0.5 GB) when the Mac has that card installed, so the reservation
  # matches what the lane uses; a Mac without it asks for 4 GB as before.
  # Cores, storage, time and the whole Mac stay explicit: they keep the Mac
  # quiet and the deadline arithmetic above whatever the card says.
  def lane_command(sha)
    # TMPDIR is set inside the sandboxed command: cluster-pool points it at
    # its own scratch folder, which the sandbox denies.
    # The build job made the probe already: -o keeps make from building it
    # (or anything it depends on) again inside the measured section.
    make = ["/usr/bin/sandbox-exec", "-f", @sandbox_profile, "/usr/bin/env", "TMPDIR=#{@lane_tmp}",
            "make", "-C", @checkout_dir, "-o", PROBE_TARGET, "test-latency-macos", "LATENCY_OUT=#{@lane_output}",
            "SWIFT_BUILD_FLAGS=#{swift_build_flags.join(" ")}"]
    make << "LATENCY_BASELINE=#{@baseline_override}" if @baseline_override
    flags = "--only #{@shard.list_of_rows.join(",")} --shard #{@shard.number}/#{@shard_count}"
    flags += " --reference-dir #{references_dir}" if File.directory?(references_dir)
    make << "LATENCY_FLAGS=#{flags}"
    pool = required_pool_path
    @lane_deadline_seconds = POOLED_LANE_DEADLINE_SECONDS
    # `run` queues and reserves on this Mac itself; `dispatch` would look the
    # Macs up over ssh, which this Mac's own session has no aliases for.
    sizes = pool_card_installed? ? ["--card", POOL_CARD] : ["--ram", "4"]
    [pool, "run", "--label", shard_label(sha), "--kind", "tap-latency shard"] + sizes +
      ["--cores", "8", "--storage", "3", "--time", "#{TapLatencyShardPlan::LIMIT_SECONDS}s", "--wait", "2h", "--whole-mac", "--isolate", "timing",
       "--exact", "--priority", pool_priority, "--"] + make
  end

  def shard_label(sha)
    "tap-latency #{sha[0, 8]} shard #{@shard.number} of #{@shard_count} (#{@run_id})"
  end

  # The reference rows an earlier shard of this run measured, copied into the
  # shard's own temp folder.
  def references_dir
    File.join(@lane_tmp, "references")
  end

  POOL_CARD = "job-tap-latency"
  # Enough of cluster-pool's job history to hold a job that just ended.
  POOL_HISTORY_TAIL_BYTES = 4 * 1024 * 1024

  # True when this Mac's cluster-pool card file has the lane's card. A missing
  # or unreadable file means no: the lane then sizes its RAM itself.
  def pool_card_installed?
    card_file = File.expand_path("~/.config/cluster-pool/resource_cards.json")
    JSON.parse(File.read(card_file)).fetch("list_of_cards", []).any? { |card| card["card_name"] == POOL_CARD }
  rescue StandardError
    false
  end

  # SwiftPM's own sandbox cannot nest inside this one, and its keychain,
  # caches and configuration move into the lane's private cache folder.
  def swift_build_flags
    swiftpm = File.join(@cache_dir, "swiftpm")
    ["--disable-sandbox", "--disable-keychain", "--cache-path", File.join(swiftpm, "cache"),
     "--config-path", File.join(swiftpm, "configuration"), "--security-path", File.join(swiftpm, "security")]
  end

  # Runs the lane and returns its output and exit status. A process the lane
  # leaves behind can hold the output pipe open, so the read never waits for
  # end of file: once the lane itself exits, the sweep kills what is left, and
  # the reader gets a few seconds to drain. A lane still running at its
  # deadline is killed with its process group, and the status is nil.
  #
  # Every process group the lane ran in is stopped and then killed once it
  # exits: its own, and the group cluster-pool's runner makes for the job
  # (found by the run id in the job's label). A fork chain that stays in
  # its group dies with it, however short-lived its members are.
  #
  # With quiet: true (a measured run, not a canary), the watcher also keeps
  # the Mac quiet while the lane runs; the caller resumes.
  #
  # With candidate: (a pull request), the watcher reads the pull request's
  # head every HEAD_POLL_SECONDS; once it moved (@superseded_by), it asks
  # cluster-pool to cancel the job (TERM: the pool stops the job's processes
  # and drops its lease, the whole-Mac one included), and kills what is left
  # after CANCEL_GRACE_SECONDS.
  def capture_lane(environment, command, deadline_seconds, quiet: false, candidate: nil)
    Open3.popen2e(environment, *command, chdir: @checkout_dir, unsetenv_others: true, pgroup: true) do |stdin, output, wait_thread|
      stdin.close
      lane_groups = [wait_thread.pid]
      next_head_check = Process.clock_gettime(Process::CLOCK_MONOTONIC) + HEAD_POLL_SECONDS
      watcher = Thread.new do
        while wait_thread.alive?
          begin
            list_of_rows = TapLatencyQuietMac.list_processes
            lane_groups.concat(pool_runner_groups(list_of_rows))
            keep_the_mac_quiet(list_of_rows) if quiet
            note_the_busiest_programs if quiet && @quiet_started
            if candidate && !@superseded_by && Process.clock_gettime(Process::CLOCK_MONOTONIC) >= next_head_check
              next_head_check = Process.clock_gettime(Process::CLOCK_MONOTONIC) + HEAD_POLL_SECONDS
              if (newer = newer_head(candidate))
                @superseded_by = newer
                log("#{candidate[:sha]}: #{candidate_label(candidate)} has a newer head #{newer}; stopping #{@run_id}")
                stop_superseded_job(wait_thread, lane_groups, pooled: File.basename(command.first.to_s) == "cluster-pool")
              end
            end
          rescue StandardError => error
            log("watcher: #{error.class}: #{error.message}")
          end
          sleep 1
        end
      end
      collected = +""
      reader = Thread.new do
        begin
          loop { collected << output.readpartial(65_536) }
        rescue EOFError, IOError
          nil
        end
      end
      status = nil
      if wait_thread.join(deadline_seconds)
        status = wait_thread.value
      else
        begin
          Process.kill("KILL", -wait_thread.pid)
        rescue Errno::ESRCH
          nil
        end
        wait_thread.join
      end
      watcher.join
      kill_process_groups(lane_groups.uniq)
      sweep_lane_processes
      output.close unless reader.join(5)
      reader.join
      [collected, status]
    end
  end

  # One run of the lane: its rows split into shards (TapLatencyShardPlan),
  # each a cluster-pool job of its own that holds the whole Mac, one after the
  # other. Between two shards the Mac goes back to the queue, and the next
  # shard lines up behind the jobs that waited. A shard with no complete
  # result (it lost the Mac, was canceled or timed out) is dispatched again,
  # up to TapLatencyShardResults::DISPATCH_LIMIT times in all; then the run
  # ends as an error naming the shard and the reason. Returns the merged
  # [state, verdict, tables, output], which read like those of one job, so
  # the pardon history, main's record and the 2-of-3 rule see one run, and
  # then the collector's every_row_has_a_verdict? (nil when it judged nothing).
  #
  # Every dispatch starts after a sweep, in its own folders (start_run), so
  # nothing an earlier branch left behind can change this commit's result.
  def run_lane(sha)
    @held_seconds = 0.0
    begin
      plan = shard_plan
    rescue TapLatencyShardPlan::Refused => error
      return ["error", "no shard plan: #{error.message}", "", ""]
    end
    return ["error", "this commit's lane cannot run in shards; merge main into the branch", "", ""] unless plan
    @shard_count = plan.list_of_shards.size
    log("#{sha}: run #{@run_number.to_i} in #{@shard_count} shards (plan #{plan.digest[0, 12]}), expected minutes " \
        "#{plan.list_of_shards.map { |shard| (shard.expected_seconds / 60.0).round(1) }.join(", ")}")
    results = TapLatencyShardResults.new(plan, shard_identity(sha))
    list_of_reference_folders = {}
    list_of_logs = []
    plan.list_of_shards.each do |shard|
      @shard = shard
      dispatch = 0
      while results.dispatch_again?(shard)
        dispatch += 1
        return superseded_run unless prepare_shard(sha, fresh: list_of_logs.empty?)
        copy_references(list_of_reference_folders)
        post_status(sha, "pending", "Run #{@run_number.to_i}, shard #{shard.number} of #{@shard_count}#{dispatch > 1 ? ", dispatch #{dispatch} of #{TapLatencyShardResults::DISPATCH_LIMIT}" : ""}")
        list_of_logs << shard_log_name(sha, @run_number, shard.number, dispatch)
        run_id = @run_id
        result = run_shard(sha, list_of_logs.last)
        @held_seconds += result[:held_seconds]
        return superseded_run(result[:output]) if @superseded_by
        reason = results.add(result)
        record_shard(sha, shard, dispatch, reason, result)
        next if reason
        plan.list_of_rows_for_reference.each { |row| list_of_reference_folders[row] = File.join(@runs_dir, run_id, row) } if shard.number == 1
      end
      break if results.probe_unfinished? || !results.complete?(shard)
    end
    state, verdict, output = results.verdict
    File.write(File.join(@log_dir, lane_log_name(sha, @run_number)), "#{output}poster: merged from #{list_of_logs.join(", ")}\n")
    verdict = "#{verdict}; see logs/#{list_of_logs.last}" if state == "error"
    tables = output.lines.select { |line| line.start_with?("|") || line.start_with?("gate crossed:", "notice:", "probe sha256:", "re-running ", "pardoned:") }.join
    [state, verdict, tables, output, results.every_row_has_a_verdict?]
  end

  # The run's plan, or nil for a commit whose lane does not list its rows.
  def shard_plan
    return nil unless @lane_row_listing
    path = File.join(@checkout_dir, TapLatencyShardPlan::ROW_SECONDS_PATH)
    row_seconds = TapLatencyShardPlan.row_seconds(File.file?(path) ? File.read(path) : nil)
    TapLatencyShardPlan.new(TapLatencyShardPlan.rows_to_measure(@lane_row_listing, @lane_rows), row_seconds)
  end

  def superseded_run(output = "")
    ["superseded", "#{SUPERSEDED_TEXT} (#{@superseded_by.to_s[0, 12]})", "", output]
  end

  # Readies the next dispatch: waits out a job that is never paused, and gives
  # every dispatch after the run's first its own folders. Returns false when
  # the head moved. The dispatch before may have used up most of its pending
  # status, so the wait starts with a fresh one (STALE_PENDING_SECONDS), as in
  # prepare_another_run; run_lane posts the next after it.
  def prepare_shard(sha, fresh:)
    return true if fresh
    deadline = nil
    loop do
      @superseded_by = newer_head(@candidate)
      return false if @superseded_by
      break unless lane_waits_for_unpausable_job
      unless deadline
        post_status(sha, "pending", "Yielding to another job before shard #{@shard.number} of #{@shard_count}")
        deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + POOL_YIELD_LIMIT_SECONDS
      end
      raise CheckRefused, "Mac still busy after yielding for 2 hours" if Process.clock_gettime(Process::CLOCK_MONOTONIC) >= deadline
      sleep HEAD_POLL_SECONDS
    end
    renew_folders(sha)
  end

  def copy_references(list_of_reference_folders)
    list_of_reference_folders.each do |row, folder|
      next unless File.directory?(folder)
      FileUtils.mkdir_p(references_dir)
      FileUtils.cp_r(folder, File.join(references_dir, row))
    end
  end

  # What every shard of a run must share. The probe's hash is the kept one
  # here, and the one the lane printed for a result (run_shard).
  def shard_identity(sha)
    { "commit" => sha, "probe_sha256" => @probe_sha256, "gate_files" => gate_files_digest, "host" => @host_label }
  end

  # The gate files of the tree about to run, and the baseline it is measured
  # against.
  def gate_files_digest
    files = Dir.glob(File.join(@checkout_dir, LANE_BASELINE_DIR, "**", "*")).select { |path| File.file?(path) }.sort
    files << File.join(@checkout_dir, "Makefile")
    PET_HARNESS.each { |path| files << File.join(@checkout_dir, path) }
    files << @baseline_override if @baseline_override
    Digest::SHA256.hexdigest(files.select { |path| File.file?(path) }.map { |path| "#{File.basename(path)} #{Digest::SHA256.file(path).hexdigest}" }.join("\n"))
  end

  # Runs one shard and returns its result for TapLatencyShardResults.
  def run_shard(sha, log_name)
    sweep_lane_processes
    command = lane_command(sha)
    identity = shard_identity(sha)
    @quiet_started = false
    @quiet_closed = false
    @quiet_paused_count = 0
    @measure_started_at = nil
    @busiest_noted_at = nil
    @list_of_busiest_programs = []
    begin
      output, status = capture_lane(lane_environment(sha), command, @lane_deadline_seconds, quiet: true, candidate: @candidate)
      note_the_busiest_programs(last: true) if @quiet_started
    ensure
      # No pause after this point, even from a watcher still running.
      @quiet_mutex.synchronize do
        @quiet_closed = true
        resumed = @quiet.resume
        log("quiet: resumed #{resumed} process(es) after the lane (#{@run_id})") if @quiet_started
      end
    end
    held_seconds = @measure_started_at ? Process.clock_gettime(Process::CLOCK_MONOTONIC) - @measure_started_at : 0.0
    lost_the_mac = TapLatencyShardResults.loss_of_the_mac(pool_record(shard_label(sha)))
    lost_the_mac ||= "timed out" if status.nil?
    held_the_mac = lost_the_mac.nil?
    # The poster's own lines, after the lane's output: whether this shard was
    # quiet, and whether it held the Mac to its end.
    File.write(File.join(@log_dir, log_name), output + "poster: paused #{@quiet_paused_count} process(es) beside the lane (runner jobs, wallpaper)\n" +
                                                       @list_of_busiest_programs.join +
                                                       "poster: isolation: #{held_the_mac ? "held to the end" : lost_the_mac}\n")
    identity["probe_sha256"] = output[/^probe sha256: (\h{64})$/, 1]
    { shard: @shard.number, identity: identity, held_the_mac: held_the_mac, lost_the_mac: lost_the_mac, exit_ok: !status.nil? && status.success?, output: output, held_seconds: held_seconds }
  end

  # cluster-pool's record of the finished job with this label (each dispatch
  # has its own run id in it), from the end of this Mac's job history; nil
  # when there is none.
  def pool_record(label)
    path = File.expand_path("~/.local/state/cluster-pool/history.jsonl")
    return nil unless File.file?(path)
    text = File.open(path, "rb") do |file|
      file.seek([file.size - POOL_HISTORY_TAIL_BYTES, 0].max)
      file.read
    end
    text.force_encoding("UTF-8").scrub("").lines.reverse_each do |line|
      next unless line.include?(label)
      record = JSON.parse(line) rescue nil
      return record if record.is_a?(Hash) && record["label"] == label
    end
    nil
  end

  def record_shard(sha, shard, dispatch, reason, result)
    append_record("lane_shards.jsonl", "at" => Time.now.utc.iso8601, "sha" => sha, "check" => @check_id, "run" => @run_number, "shard" => shard.number, "of" => @shard_count,
                                       "dispatch" => dispatch, "expected_seconds" => shard.expected_seconds.round(1), "held_seconds" => result[:held_seconds].to_f.round(1),
                                       "isolation" => result[:held_the_mac] == true ? "held" : result[:lost_the_mac] || "unknown", "not_run" => reason, "host" => @host_label)
    log("#{sha}: shard #{shard.number} of #{@shard_count}, dispatch #{dispatch}: #{reason ? "not run (#{reason})" : "complete"}, " \
        "#{(result[:held_seconds].to_f / 60).round(1)} min of #{(shard.expected_seconds / 60.0).round(1)} expected")
  end

  # Run 1 keeps the name it always had; runs 2 and 3 of the same commit get
  # their own (still *.lane.log, so they age out with the rest).
  def lane_log_name(sha, run_number)
    run_number.to_i > 1 ? "#{sha}.run#{run_number}.lane.log" : "#{sha}.lane.log"
  end

  # One dispatch of one shard, beside the run's merged log. A commit may be
  # checked again (superseded, then the head once more), so the name has the
  # time this check started, as its line in lane_shards.jsonl does.
  def shard_log_name(sha, run_number, shard_number, dispatch)
    lane_log_name("#{sha}.#{@check_id}", run_number).sub(/\.lane\.log\z/, ".shard#{shard_number}.dispatch#{dispatch}.lane.log")
  end

  # Records, for every row the lane ran, whether this run pardoned it, keeping
  # each row's last PARDON_WINDOW_RUNS runs. A row pardoned again while it
  # already has PARDON_LIMIT - 1 pardons in its window fails the commit and
  # opens an investigation note. Runs without a verdict leave no record.
  # A commit that edits its own gate files prints its own pardon lines, so it
  # adds only its pardons, never clean runs that would push older pardons
  # out of the window.
  #
  # On a pull request, a row with an open investigation that the pull request
  # neither changes nor makes worse (the header's "Rows broken on main") does
  # not fail it: neither its refused pardon nor its crossed gates. Returns
  # [state, verdict, list of those rows as { row:, crossings:, worst: },
  # list of rows whose pardon was refused]. run_number is the run of the
  # same commit (the 2-of-3 rule); each run counts as a run of its own.
  def apply_pardon_history(sha, pull_number, state, verdict, output, edits_its_gates: false, list_of_changed_paths: nil, lane_rules: {}, run_number: 1, release_branch: nil)
    rows_line = output.lines.find { |line| line.start_with?("rows run:") }
    return [state, verdict, [], []] unless rows_line && %w[success failure].include?(state)
    list_of_named_rows = rows_line.delete_prefix("rows run:").split(",").map(&:strip).reject(&:empty?).uniq
    list_of_rows = list_of_named_rows.grep(ROW_NAME_PATTERN).first(MAXIMUM_ROWS_PER_RUN)
    list_of_rows_run = list_of_rows.dup
    # Rows the lane ran that the poster does not keep (past the row cap, or
    # not a row name). A pardon on one could never reach the history.
    list_of_dropped_rows = list_of_named_rows - list_of_rows_run
    list_of_pardoned_rows = output.lines.map { |line| line[/\Apardoned: (\S+) \//, 1] }.compact.uniq & list_of_rows
    list_of_rows &= list_of_pardoned_rows if edits_its_gates
    history = read_pardon_history
    # A row taken out of the pardon history was cleared: its investigation closes.
    list_of_cleared_rows = list_of_rows_run.reject { |row| history.key?(row) }
    recorded_at = Time.now.utc.iso8601
    list_of_rows_over_limit = []
    list_of_rows.each do |row|
      entries = (history[row] ||= [])
      entry = { "sha" => sha, "pull" => pull_number, "at" => recorded_at, "pardoned" => list_of_pardoned_rows.include?(row) }
      entry["branch"] = release_branch if release_branch
      entry["run"] = run_number if run_number.to_i > 1
      entries << entry
      entries.shift while entries.size > PARDON_WINDOW_RUNS
      pardons = entries.count { |entry| entry["pardoned"] }
      list_of_rows_over_limit << [row, pardons, entries.size] if list_of_pardoned_rows.include?(row) && pardons >= PARDON_LIMIT
    end
    write_pardon_history(history)
    list_of_lane_crossed_rows = output.lines.map { |line| line[/\Agate crossed: (\S+) \//, 1] }.compact.uniq
    list_of_tracked = []
    list_of_worsened = []
    with_investigations do |investigations|
      list_of_cleared_rows.each { |row| investigations.delete(row) }
      list_of_open_rows = list_of_rows_run.select { |row| investigation_open?(row, investigations) }
      list_of_unknown_rows = pull_number ? rows_named_but_not_run(output, list_of_named_rows) : []
      unless list_of_unknown_rows.empty?
        log("#{sha}: lane lines name rows this run did not run (#{list_of_unknown_rows.join(", ")}); they are ignored, as they judge no row of this run")
      end
      if pull_number && unreadable_lane_line?(output, list_of_dropped_rows)
        log("#{sha}: a pardon or crossing line names no row in the form ROW / GATE, or a row the lane ran that the poster does not keep (past its row limit, or not a row name); no row is tracked for this run")
      elsif pull_number
        # Only a row that would fail the commit today is judged.
        list_of_failing_rows = (list_of_rows_over_limit.map(&:first) + list_of_lane_crossed_rows) & list_of_open_rows
        list_of_failing_rows.uniq.each do |row|
          next if changes_row?(row, list_of_changed_paths, lane_rules)
          judged = judge_row_broken_on_main(row, investigations[row], pull_number, output, lane_rules)
          # Tracked only when main itself broke the row (no :main_pardons) and
          # no crossing is worse. A row not broken on main fails even when its
          # crossing lines cannot be read.
          tracked = !judged.key?(:main_pardons) && judged[:worse].empty?
          (tracked ? list_of_tracked : list_of_worsened) << judged
        end
      elsif !release_branch
        # Main's runs, pardoned or clean, are the investigation's evidence
        # while it is open.
        list_of_open_rows.each do |row|
          add_investigation_run(investigations[row], row, sha, nil, recorded_at, output, pardoned: list_of_pardoned_rows.include?(row))
        end
      end
      list_of_tracked_rows = list_of_tracked.map { |judged| judged[:row] }
      list_of_rows_over_limit.reject! { |row, _pardons, _runs| list_of_tracked_rows.include?(row) }
      list_of_rows_over_limit.each do |row, _pardons, _runs|
        open_investigation(row, history[row], sha, pull_number: pull_number, output: output, investigations: investigations, run_number: run_number)
      end
      list_of_tracked.each { |judged| note_tracked_run(judged, sha, pull_number) }
      list_of_worsened.each { |judged| note_worsened_run(judged, sha, pull_number) unless judged[:main_pardons] }
    end
    list_of_tracked_rows = list_of_tracked.map { |judged| judged[:row] }
    crossed_count = nil
    if state == "failure" && verdict.start_with?("tap-latency lane: FAIL") && !list_of_lane_crossed_rows.empty? &&
       (list_of_lane_crossed_rows - list_of_tracked_rows).empty?
      crossed_count = output.lines.count { |line| line.start_with?("gate crossed:") }
    end
    if crossed_count && verdict[/\Atap-latency lane: FAIL \((\d+) of /, 1].to_i == crossed_count
      state = "success"
      verdict = "tap-latency lane: PASS for this pull request (its #{crossed_count} crossed #{crossed_count == 1 ? "gate is" : "gates are"} " \
                "on rows broken on main)"
    end
    unless list_of_rows_over_limit.empty?
      rows_text = list_of_rows_over_limit.map { |row, pardons, runs| "#{row} pardoned in #{pardons} of its last #{runs} runs" }.join("; ")
      log("#{sha}: pardon refused: #{rows_text}")
      refused = "#{rows_text}; investigation opened on #{@host_label}"
      verdict = state == "failure" ? "#{verdict}; #{refused}" : "tap-latency lane: FAIL (#{refused})"
      state = "failure"
    end
    list_of_unproven, list_of_worse = list_of_worsened.partition { |judged| judged[:main_pardons] }
    unless list_of_unproven.empty?
      unproven_text = list_of_unproven.map { |judged| "#{judged[:row]} (main itself pardoned at most #{judged[:main_pardons]} in #{PARDON_WINDOW_RUNS} of its runs; #{PARDON_LIMIT} needed)" }.join("; ")
      log("#{sha}: open investigation, not broken on main: #{unproven_text}")
      verdict = "#{verdict}; not broken on main: #{unproven_text}"
    end
    unless list_of_worse.empty?
      worse_text = list_of_worse.map { |judged| "#{judged[:row]} #{crossing_text(judged[:worse].first, judged[:worst])}" }.join("; ")
      log("#{sha}: worse than on main: #{worse_text}")
      verdict = "#{verdict}; worse than on main: #{worse_text}"
    end
    unless list_of_tracked.empty?
      log("#{sha}: broken on main, tracked, not failing pull #{pull_number}: #{list_of_tracked_rows.join(", ")}")
      verdict = "#{verdict}; broken on main, tracked: #{list_of_tracked_rows.join(", ")}"
    end
    [state, verdict, list_of_tracked, list_of_rows_over_limit.map(&:first)]
  end

  def pardon_history_path
    File.join(@state_dir, "pardon_history.json")
  end

  def read_pardon_history
    return {} unless File.exist?(pardon_history_path)
    JSON.parse(File.read(pardon_history_path))
  rescue JSON::ParserError => error
    # Fail closed: a history that cannot be read cannot bound pardons.
    raise CheckRefused, "#{pardon_history_path} is not valid JSON (#{error.message}); fix or remove it to start the windows again"
  end

  # Written to a temporary file and renamed, so a pass that dies mid-write
  # never leaves half a history.
  def write_pardon_history(history)
    temporary = "#{pardon_history_path}.tmp"
    File.write(temporary, JSON.pretty_generate(history) + "\n")
    File.rename(temporary, pardon_history_path)
  end

  # The `sources:` of each row and the gates checked with at_least, from the
  # commit's thresholds.yml. A file that cannot be read declares no sources,
  # so every row counts as changed.
  def read_lane_rules(path)
    data = File.file?(path) ? YAML.safe_load(File.read(path)) : nil
    return {} unless data.is_a?(Hash)
    sources = {}
    %w[rows effect_rows].each do |section|
      rows = data[section]
      next unless rows.is_a?(Hash)
      rows.each do |name, row|
        list = row.is_a?(Hash) ? row["sources"] : nil
        next unless name.to_s.match?(ROW_NAME_PATTERN) && list.is_a?(Array) && !list.empty?
        next unless list.all? { |source| source.is_a?(String) && !source.strip.empty? }
        sources[name.to_s] = list
      end
    end
    gates = data["gates"].is_a?(Hash) ? data["gates"] : {}
    higher = gates.select { |_gate, rule| rule.is_a?(Hash) && rule.key?("at_least") }.keys
    screen = data["probe_screen_sources"]
    screen = [] unless screen.is_a?(Array) && screen.all? { |source| source.is_a?(String) && !source.strip.empty? }
    { "sources" => sources, "higher_is_better" => higher, "screen_sources" => screen }
  rescue Psych::Exception, SystemCallError => error
    log("#{path}: #{error.class}: #{error.message}; every row counts as changed")
    {}
  end

  def path_matches?(path, list_of_patterns)
    list_of_patterns.any? { |pattern| pattern.end_with?("/") ? path.start_with?(pattern) : path == pattern }
  end

  # Whether the diff changes the row: an unknown diff, the lane and probe
  # code, or any diff for a row that declares no sources does.
  def changes_row?(row, list_of_changed_paths, lane_rules)
    return true if list_of_changed_paths.nil?
    return true if list_of_changed_paths.any? { |path| path_matches?(path, LIST_OF_LANE_AND_PROBE_PATHS) }
    sources = lane_rules.fetch("sources", {})
    list_of_sources = sources[row] || (row.end_with?("_120") ? sources[row.delete_suffix("_120")] : nil)
    return true unless list_of_sources
    list_of_changed_paths.any? { |path| path_matches?(path, list_of_sources + lane_rules.fetch("screen_sources", [])) }
  end

  def higher_is_better?(gate, lane_rules, line = "")
    direction = line[/(?:gate is|allowed) (>=|<=)/, 1]
    return direction == ">=" if direction
    lane_rules.fetch("higher_is_better", []).include?(gate) || LIST_OF_LANE_HIGHER_IS_BETTER_GATES.include?(gate) ||
      gate.end_with?("_percent") || gate.end_with?("_fps")
  end

  def number_or_nil(text)
    Float(text.to_s)
  rescue ArgumentError
    nil
  end

  # The values a pardoned run's `pardoned:` lines give each gate of the row
  # (the first run's value, the one that crossed).
  def pardoned_values(output, row)
    output.lines.each_with_object({}) do |line, values|
      match = line.match(/\Apardoned: (\S+) \/ (\S+): (-?\d+(?:\.\d+)?) in the first run/)
      next unless match && match[1] == row
      (values[match[2]] ||= []) << match[3].to_f
    end
  end

  # Each gate the row crossed in this run, pardoned or not: { gate:, values:,
  # higher_is_better: }. A value the line does not give as a number is nil.
  def list_of_crossings(output, row, lane_rules)
    list = []
    output.lines.each do |line|
      if (match = line.match(/\Apardoned: (\S+) \/ (\S+): (\S+) in the first run/))
        next unless match[1] == row
        list << { gate: match[2], values: [number_or_nil(match[3])], higher_is_better: higher_is_better?(match[2], lane_rules) }
      elsif (match = line.match(/\Agate crossed: (\S+) \/ (\S+): measured (.*?)(?:,|\z)/))
        next unless match[1] == row
        values = [number_or_nil(match[3].strip)]
        reason = line.chomp[/not pardoned: (.*)\z/, 1]
        if reason
          rerun = reason.strip[/\Acrossed again in the re-run \(([^)]*)\)\z/, 1]
          # A re-run that lost a tap, hung or measured nothing proves nothing.
          values << (rerun ? number_or_nil(rerun) : nil)
        end
        list << { gate: match[2], values: values, higher_is_better: higher_is_better?(match[2], lane_rules, line) }
      elsif (match = line.match(/\Are-run of (\S+) crossed (\S+) \((.*)\), which held in the first run/))
        next unless match[1] == row
        list << { gate: match[2], values: [number_or_nil(match[3])], higher_is_better: higher_is_better?(match[2], lane_rules) }
      elsif (match = line.match(/\A(?:pardoned: |gate crossed: |re-run of )(\S+) /)) && match[1] == row
        # A line about this row that none of the shapes above reads cannot be
        # shown no worse: it counts as a crossing with no value.
        list << { gate: "(unreadable line: #{line.chomp[0, 80]})", values: [nil], higher_is_better: false }
      end
    end
    list
  end

  # The worst value of each gate in the investigation's runs of main: a row is
  # broken on main only as far as main's own runs show it. A gate with no
  # value from main gets none, so it counts as worse.
  def worst_values(investigation, list_of_crossings)
    runs = investigation.fetch("runs", []).select { |run| run["pull"].nil? && run["pardoned"] != false }
    list_of_crossings.each_with_object({}) do |crossing, worst|
      values = runs.flat_map { |run| Array(run.fetch("values", {})[crossing[:gate]]) }.compact
      next if values.empty?
      worst[crossing[:gate]] = crossing[:higher_is_better] ? values.min : values.max
    end
  end

  def worse_than?(crossing, worst)
    return true if worst.nil?
    crossing[:values].any? { |value| value.nil? || (crossing[:higher_is_better] ? value < worst : value > worst) }
  end

  # The row a line that starts like a pardon, a crossed gate or a re-run
  # crossing names in the lane's "ROW / GATE" form; nil when it names none.
  def row_named_by_lane_line(line)
    line[/\A(?:pardoned: |gate crossed: )(\S+) \/ \S+: /, 1] || line[/\Are-run of (\S+) crossed \S+ \(/, 1]
  end

  def lane_shaped_line?(line)
    line.match?(/\A\s*(?:pardoned|gate crossed|re-run of)/i)
  end

  # True when a line that starts like a pardon or a crossed gate names no row
  # in the lane's "ROW / GATE" form. Such a line could belong to any row, so
  # no row can be shown no worse: the run tracks nothing. The same holds for
  # a line about a row the lane ran but the poster dropped from "rows run:"
  # (list_of_dropped_rows): its pardon never reaches the history.
  def unreadable_lane_line?(output, list_of_dropped_rows = [])
    output.lines.any? do |line|
      next false unless lane_shaped_line?(line)
      row = row_named_by_lane_line(line)
      row.nil? || list_of_dropped_rows.include?(row)
    end
  end

  # Rows that well-formed lane lines name but the lane's "rows run:" line
  # does not, such as the analysis test's fixture row `r`. A line about a row
  # the run did not run judges no row of this run, so it is skipped rather
  # than turning off tracking; a `gate crossed:` line on such a row keeps the
  # lane's FAIL from turning green.
  def rows_named_but_not_run(output, list_of_named_rows)
    output.lines.select { |line| lane_shaped_line?(line) }.map { |line| row_named_by_lane_line(line) }.compact
          .uniq.reject { |row| list_of_named_rows.include?(row) }
  end

  def judge_row_broken_on_main(row, investigation, pull_number, output, lane_rules)
    crossings = list_of_crossings(output, row, lane_rules)
    unless broken_on_main?(investigation)
      return { row: row, crossings: crossings, worst: {}, worse: crossings, main_pardons: most_main_pardons_in_a_window(investigation) }
    end
    worst = worst_values(investigation, crossings)
    # A row the run lists as crossed with no line to judge cannot be shown no worse.
    worse = crossings.empty? ? [{ gate: "(no measured crossing)", values: [nil], higher_is_better: false }] :
                               crossings.select { |crossing| worse_than?(crossing, worst[crossing[:gate]]) }
    { row: row, crossings: crossings, worse: worse, worst: worst }
  end

  def format_number(value)
    return "no value" if value.nil?
    value == value.round ? value.round.to_s : value.round(2).to_s
  end

  def crossing_text(crossing, worst)
    measured = crossing[:values].map { |value| format_number(value) }.join(", then ")
    recorded = worst[crossing[:gate]]
    "#{crossing[:gate]} #{measured} (worst on main #{recorded.nil? ? "none recorded" : format_number(recorded)})"
  end

  def investigation_note_path(row)
    raise CheckRefused, "refusing an investigation note for the row name #{row.inspect}" unless row.match?(ROW_NAME_PATTERN)
    path = File.join(@investigations_dir, "#{row}.md")
    raise CheckRefused, "investigation note #{path} is outside #{@investigations_dir}" unless File.dirname(File.expand_path(path)) == File.expand_path(@investigations_dir)
    path
  end

  def investigations_path
    File.join(@state_dir, "investigations.json")
  end

  # Reads investigations.json under its own lock (a backfill may run beside a
  # pass), yields it, and writes it back.
  def with_investigations
    lock = begin
             File.open(File.join(@state_dir, "investigations.lock"), File::RDWR | File::CREAT)
           rescue SystemCallError => error
             log("#{investigations_path}: the lock cannot be opened (#{error.class}); no row is tracked as broken on main")
             return yield({}, false)
           end
    lock.flock(File::LOCK_EX)
    begin
      investigations = begin
                         File.exist?(investigations_path) ? JSON.parse(File.read(investigations_path)) : {}
                       rescue JSON::ParserError, SystemCallError
                         nil
                       end
      unless investigations.is_a?(Hash) && investigations.values.all? { |entry| well_formed_record?(entry) }
        # Unreadable: no row counts as broken on main (every row fails as it
        # did before), and the file is left for a person to fix.
        log("#{investigations_path} is unreadable; no row is tracked as broken on main until it is fixed")
        return yield({}, false)
      end
      result = yield investigations, true
      temporary = "#{investigations_path}.tmp"
      File.open(temporary, "w") do |file|
        file.write(JSON.pretty_generate(investigations) + "\n")
        file.flush
        file.fsync
      end
      File.rename(temporary, investigations_path)
      result
    ensure
      lock.close
    end
  end

  # A record the poster can read: a Hash whose note offset is an Integer and
  # whose runs are Hashes, each with its values (when present) a Hash.
  def well_formed_record?(entry)
    entry.is_a?(Hash) &&
      entry.fetch("note_offset", 0).is_a?(Integer) &&
      entry.fetch("runs", []).is_a?(Array) &&
      entry.fetch("runs", []).all? { |run| run.is_a?(Hash) && run.fetch("values", {}).is_a?(Hash) }
  end

  # A heading that clears the investigation: "## <time>: cleared (...)" or
  # "## Cleared ...". "not cleared" or "not yet cleared" never match.
  def cleared_heading?(line)
    line.match?(/\A## (?:.*?:\s+)?cleared\b/i)
  end

  # Open while the row has an entry and its note has no cleared heading after
  # the entry's offset.
  def investigation_open?(row, investigations)
    investigation = investigations[row]
    return false unless investigation.is_a?(Hash)
    path = investigation_note_path(row)
    return false unless File.file?(path)
    text = begin
             File.binread(path)
           rescue SystemCallError
             return false
           end
    # A note shorter than the offset was rewritten: the record no longer matches it.
    return false if investigation["note_offset"].to_i > text.bytesize
    section = text.byteslice(investigation["note_offset"].to_i..-1).to_s
    section.force_encoding("UTF-8").scrub("").each_line.none? { |line| cleared_heading?(line) }
  end

  # The values of a pardoned run: from the output of this run, or from the
  # run's lane log. A run whose log is gone is kept with no values.
  def run_values(row, sha, current_sha, output, run_number: nil, current_run_number: 1)
    if sha == current_sha && run_number.to_i.clamp(1, MAXIMUM_SAME_TREE_RUNS) == current_run_number.to_i.clamp(1, MAXIMUM_SAME_TREE_RUNS)
      pardoned_values(output, row)
    else
      log_path = File.join(@log_dir, lane_log_name(sha, run_number.to_i.clamp(1, MAXIMUM_SAME_TREE_RUNS)))
      begin
        File.file?(log_path) ? pardoned_values(File.read(log_path, encoding: "UTF-8").scrub(""), row) : {}
      rescue SystemCallError
        {}
      end
    end
  end

  def add_investigation_run(investigation, row, sha, pull_number, recorded_at, output, pardoned: true)
    runs = (investigation["runs"] ||= [])
    return if runs.any? { |run| run["sha"] == sha }
    runs << { "sha" => sha, "pull" => pull_number, "at" => recorded_at, "pardoned" => pardoned,
              "values" => pardoned ? run_values(row, sha, sha, output) : {} }
  end

  # Main's own runs in the record, oldest first.
  def list_of_main_runs(investigation)
    investigation.fetch("runs", []).select { |run| run["pull"].nil? }.sort_by { |run| run["at"].to_s }
  end

  # The most pardons main itself had in any PARDON_WINDOW_RUNS of its own
  # consecutive runs in the record. Runs are consecutive only within one
  # segment: the poster records every run of main from the opening window
  # on (segment nil), and a backfill keeps each stretch of an older note
  # listing that does not join the live one apart, since main's runs
  # between two listings are unknown.
  def most_main_pardons_in_a_window(investigation)
    list_of_main_runs(investigation).group_by { |run| run["segment"] }.values.map do |runs|
      flags = runs.map { |run| run["pardoned"] != false }
      (0..[flags.size - PARDON_WINDOW_RUNS, 0].max).map { |start| flags[start, PARDON_WINDOW_RUNS].count(true) }.max
    end.max || 0
  end

  # Main itself broke the row: PARDON_LIMIT pardons within PARDON_WINDOW_RUNS
  # of main's own consecutive runs, the rule that refuses a pardon applied to
  # main alone. Pull requests' runs never count toward it.
  def broken_on_main?(investigation)
    most_main_pardons_in_a_window(investigation) >= PARDON_LIMIT
  end

  # A new investigation records its offset in the note and the values of the
  # pardoned runs in the row's window; an open one keeps its record (only
  # main's runs add to it, in apply_pardon_history).
  def open_investigation(row, entries, sha, pull_number: nil, output: "", investigations: nil, run_number: 1)
    path = investigation_note_path(row)
    offset = File.exist?(path) ? File.size(path) : 0
    if investigations && !investigation_open?(row, investigations)
      # Every pardoned run of the window, and main's clean runs too, so the
      # record can tell how often main itself was pardoned.
      runs = entries.reject { |entry| entry["branch"] }.select { |entry| entry["pardoned"] || entry["pull"].nil? }.map do |entry|
        { "sha" => entry["sha"], "pull" => entry["pull"], "at" => entry["at"], "pardoned" => entry["pardoned"] ? true : false,
          "values" => entry["pardoned"] ? run_values(row, entry["sha"], sha, output, run_number: entry["run"], current_run_number: run_number) : {} }
      end
      investigations[row] = { "note_offset" => offset, "opened_at" => Time.now.utc.iso8601, "opened_sha" => sha, "runs" => runs }
    end
    File.open(path, "a") do |file|
      file.puts "## #{Time.now.utc.iso8601}: #{row} refused a pardon at #{sha}"
      file.puts
      file.puts "The row was pardoned for a single-event miss in #{entries.count { |entry| entry["pardoned"] }} of its last #{entries.size} runs."
      file.puts "Find what makes it miss once per run (lane logs in #{@log_dir}, run output in #{@runs_dir}), fix it,"
      file.puts "then remove the row from #{pardon_history_path} so its window starts again."
      file.puts
      entries.each do |entry|
        source = entry["branch"] ? "branch #{entry["branch"]}" : "pull #{entry["pull"].inspect}"
        file.puts "- #{entry["at"]} #{entry["sha"]} (#{source}): #{entry["pardoned"] ? "pardoned" : "clean"}"
      end
      file.puts
    end
    path
  end

  def note_tracked_run(judged, sha, pull_number)
    File.open(investigation_note_path(judged[:row]), "a") do |file|
      file.puts "## #{Time.now.utc.iso8601}: #{judged[:row]} tracked at #{sha} (pull #{pull_number}), not failing it"
      file.puts
      file.puts "The pull request does not change the row's sources, and no gate measured worse than this investigation's record:"
      judged[:crossings].each { |crossing| file.puts "- #{crossing_text(crossing, judged[:worst])}" }
      file.puts
    end
  end

  def note_worsened_run(judged, sha, pull_number)
    File.open(investigation_note_path(judged[:row]), "a") do |file|
      file.puts "## #{Time.now.utc.iso8601}: #{judged[:row]} worse at #{sha} (pull #{pull_number}); the pull request fails"
      file.puts
      judged[:worse].each { |crossing| file.puts "- #{crossing_text(crossing, judged[:worst])}" }
      file.puts
    end
  end

  # Records the entry of an investigation whose note was opened before
  # investigations.json existed: its offset is just after the note's last
  # cleared heading, and its runs are the pardoned runs the note lists after
  # that point and the pardoned runs in the row's pardon history, with their
  # values from the lane logs. Refuses a note with no refused pardon after
  # its last cleared heading.
  def backfill_investigation(row)
    path = investigation_note_path(row)
    raise CheckRefused, "#{row} has no runs in #{pardon_history_path}; it was cleared" unless read_pardon_history.key?(row)
    with_investigations do |investigations, writable|
      raise CheckRefused, "#{investigations_path} is unreadable" unless writable
      raise CheckRefused, "#{row} already has an open record in #{investigations_path}" if investigation_open?(row, investigations)
      raise CheckRefused, "no investigation note at #{path}" unless File.file?(path)
      text = File.binread(path)
      offset = 0
      position = 0
      text.each_line do |line|
        position += line.bytesize
        offset = position if cleared_heading?(line.dup.force_encoding("UTF-8").scrub(""))
      end
      section = text.byteslice(offset..-1).to_s.force_encoding("UTF-8").scrub("")
      raise CheckRefused, "#{path} has no refused pardon after its last cleared heading" unless section.match?(/^## .* refused a pardon at \h{40}$/)
      # Each refused-pardon heading lists the row's window at that moment: one
      # stretch of consecutive runs. The pardon history is the live stretch.
      list_of_listings = section.split(/^## .* refused a pardon at \h{40}$/).drop(1).map do |block|
        block.scan(/^- (\S+) (\h{40}) \(pull (\d+|nil)\): (pardoned|clean)$/).map do |at, sha, pull, outcome|
          { "sha" => sha, "pull" => pull == "nil" ? nil : pull.to_i, "at" => at, "pardoned" => outcome == "pardoned" }
        end
      end
      live = read_pardon_history.fetch(row, []).reject { |entry| entry["branch"] }.map do |entry|
        { "sha" => entry["sha"], "pull" => entry["pull"], "at" => entry["at"], "pardoned" => entry["pardoned"] ? true : false }
      end
      runs = stretches_of(list_of_listings, live).flat_map do |segment, stretch|
        stretch.select { |run| run["pardoned"] || run["pull"].nil? }.map do |run|
          run.merge("segment" => segment, "values" => run["pardoned"] ? run_values(row, run["sha"], nil, "") : {})
        end
      end
      investigations[row] = { "note_offset" => offset, "opened_at" => Time.now.utc.iso8601, "opened_sha" => nil, "runs" => runs, "backfilled" => true }
      puts JSON.pretty_generate(row => runs)
    end
    0
  end

  # Joins listings that share a run into one stretch, and returns each
  # stretch with its segment: nil for the one joined to the live listing,
  # 1, 2, ... for the others. Each stretch is deduplicated and oldest first.
  def stretches_of(list_of_listings, live)
    list_of_groups = []
    ([live] + list_of_listings).each_with_index do |listing, index|
      shas = listing.map { |run| run["sha"] }
      joined = list_of_groups.select { |group| !(group[:shas] & shas).empty? }
      merged = { live: index.zero? || joined.any? { |group| group[:live] }, shas: shas, runs: listing.dup }
      joined.each do |group|
        merged[:shas] |= group[:shas]
        merged[:runs] += group[:runs]
        list_of_groups.delete(group)
      end
      list_of_groups << merged
    end
    count = 0
    list_of_groups.map do |group|
      segment = group[:live] ? nil : (count += 1)
      [segment, group[:runs].uniq { |run| run["sha"] }.sort_by { |run| run["at"].to_s }]
    end
  end

  def comment_tables(pull_number, sha, verdict, tables, gate_files, list_of_tracked = [])
    pardon_count = tables.lines.count { |line| line.start_with?("pardoned:") }
    pardon_line = pardon_count.zero? ? "" : "\n\nSingle-event misses pardoned after a re-run: #{pardon_count} (each is listed under Measurements and gates)."
    notice = gate_files.empty? ? "" : "\n\n> [!WARNING]\n> This branch changes its own gate files (#{gate_files.join(", ")}); review those diffs before trusting the verdict."
    tracked = if list_of_tracked.empty?
                ""
              else
                lines = list_of_tracked.map do |judged|
                  "- `#{judged[:row]}`: investigation `investigations/#{judged[:row]}.md` on #{@host_label}; " +
                    judged[:crossings].map { |crossing| crossing_text(crossing, judged[:worst]) }.join("; ")
                end
                "\n\n**Broken on main (tracked, not failing this PR)**\n\nThis pull request does not change these rows' sources, " \
                "and no gate measured worse than the worst run of main their open investigation records. Each stays assigned to its own fix.\n\n" +
                  lines.join("\n")
              end
    body = "**#{@context}** on #{@host_label} at #{sha[0, 12]}: #{verdict}#{pardon_line}#{notice}#{tracked}\n\n<details><summary>Measurements and gates</summary>\n\n#{tables}\n</details>\n"
    github_post("repos/#{@repo}/issues/#{pull_number}/comments", "body" => body)
  end

  # The comment for a head that ran more than once: the verdict, the 2-of-3
  # tally per gate, each run's verdict with its crossed and pardoned gates
  # and its tracked rows, and the last run's full tables (earlier runs'
  # tables stay in this host's lane logs).
  def comment_runs(pull_number, sha, verdict, list_of_runs, gate_files)
    notice = gate_files.empty? ? "" : "\n\n> [!WARNING]\n> This branch changes its own gate files (#{gate_files.join(", ")}); review those diffs before trusting the verdict."
    rule = "\n\n**2-of-3 rule** (Seth's ruling of 2026-12-05): this head ran the lane #{list_of_runs.size} times on #{@host_label}. " \
           "A gate fails it only when it failed in #{RUNS_A_GATE_MUST_FAIL} runs. Run 2 runs only after run 1 fails; run 3 only when runs 1 and 2 " \
           "disagree on a gate. Every limit, held value and baseline is unchanged, and each run counts on its own for pardons and investigations."
    tally = failing_gate_tally(list_of_runs)
    table = if tally.empty?
              ""
            else
              header = "| Gate | " + list_of_runs.map { |run| "Run #{run[:number]}" }.join(" | ") + " | Failed in |"
              divider = "|---|" + list_of_runs.map { "---" }.join("|") + "|---|"
              rows = tally.map do |gate, count|
                cells = list_of_runs.map { |run| run[:failing].include?(gate) ? "failed" : (run[:every_row_has_a_verdict] ? "held" : "no result") }
                "| `#{gate}` | #{cells.join(" | ")} | #{count} of #{list_of_runs.size}#{count >= RUNS_A_GATE_MUST_FAIL ? " (fails)" : ""} |"
              end
              "\n\n" + ([header, divider] + rows).join("\n")
            end
    sections = list_of_runs.map do |run|
      list_of_tracked_rows = run[:tracked].map { |judged| judged[:row] }
      lines = run[:tables].lines.select { |line| line.start_with?("gate crossed:", "pardoned:") }
                          .reject { |line| line.start_with?("gate crossed:") && list_of_tracked_rows.include?(line[/\Agate crossed: (\S+) \//, 1]) }
                          .map { |line| "- #{line.chomp}" }
      tracked = run[:tracked].map do |judged|
        "- broken on main (tracked, not failing this PR): `#{judged[:row]}`: " + judged[:crossings].map { |crossing| crossing_text(crossing, judged[:worst]) }.join("; ")
      end
      "**Run #{run[:number]}** (log `logs/#{lane_log_name(sha, run[:number])}` on #{@host_label}): #{run[:verdict]}" +
        ((lines + tracked).empty? ? "" : "\n\n" + (lines + tracked).join("\n"))
    end
    last = list_of_runs.last
    details = "<details><summary>Run #{last[:number]}: measurements and gates</summary>\n\n#{last[:tables]}\n</details>\n"
    body = "**#{@context}** on #{@host_label} at #{sha[0, 12]}: #{verdict}#{notice}#{rule}#{table}\n\n#{sections.join("\n\n")}\n\n#{details}"
    github_post("repos/#{@repo}/issues/#{pull_number}/comments", "body" => body)
  end
end

exit(CheckTapLatencyForOpenBranches.new(ARGV).perform) if $PROGRAM_NAME == __FILE__
