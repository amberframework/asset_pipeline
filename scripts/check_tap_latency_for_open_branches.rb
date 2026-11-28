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
#     and pull requests, read and write), in WORK/secrets/github_token, mode
#     600. A person who can push a branch already has more than it grants.
#     `gh` runs with that token and an empty config directory, so it never
#     uses the account the Mac is logged in to.
#   * The lane runs as a child process with a minimal environment (no token)
#     under sandbox-exec. The profile, written by this script, denies every
#     read and write in the user's home except the checkout, the run
#     output and the build caches, and denies keychain lookups.
#   * Every pass first proves the sandbox: a sandboxed read of the token
#     file, the gh login and the ssh keys must fail, or the pass refuses to
#     run anything.
#
#   /usr/bin/ruby check_tap_latency_for_open_branches.rb [--repo OWNER/REPO]
#     [--work DIR] [--host LABEL]
#
# Install: see the "CI" section of spec/native_macos/latency/README.md.
#
# Each pass (launchd starts one every 5 minutes; a lock keeps passes from
# overlapping) lists the open pull requests and the head of main, skips any
# commit that already has the status and any fork branch, and posts
# `tap-latency (<host>, our runner)`: success at once for a commit that does
# not touch the native UI; otherwise pending, then `make test-latency-macos`
# at that commit, then success or failure with the lane's verdict line (error
# when the check itself broke; success with a note for a commit that predates
# the lane). On a pull request it also comments the two
# tables. Logs and run folders stay in WORK for 14 days.
require "json"
require "open3"
require "optparse"
require "fileutils"
require "time"

class CheckTapLatencyForOpenBranches
  NATIVE_UI_PATHS = %w[src/ui/ src/ui.cr swift/ spec/native_macos/latency/ Makefile shard.yml shard.lock
                       .github/workflows/tap-latency-macos.yml].freeze
  RETENTION_SECONDS = 14 * 24 * 3600
  STALE_PENDING_SECONDS = 2 * 3600
  FINE_GRAINED_TOKEN_PREFIX = "github_pat_"
# Files a sandboxed child must not be able to read (the pass refuses to run
# when it can), relative to the home directory.
LIST_OF_GUARDED_CREDENTIALS = %w[.config/gh/hosts.yml .ssh/id_ed25519 .ssh/id_rsa .ssh/id_ecdsa .netrc .git-credentials].freeze
# Home folders the lane may use besides WORK/checkout and WORK/runs: build
# caches (Crystal, SwiftPM, clang) and the AppKit state a window needs.
LIST_OF_LANE_HOME_PATHS = [".cache", ".swiftpm", "Library/Caches", "Library/Developer", "Library/org.swift.swiftpm",
                           "Library/Saved Application State"].freeze
  LANE_ENVIRONMENT_NAMES = %w[HOME USER LOGNAME TMPDIR LANG LC_ALL].freeze

  class CheckRefused < StandardError; end

  def initialize(argv)
    @repo = "amberframework/asset_pipeline"
    @work_dir = File.expand_path("~/build/tap-latency-ci")
    @host_label = "m4-mini-01"
    OptionParser.new do |options|
      options.on("--repo OWNER/REPO") { |repo| @repo = repo }
      options.on("--work DIR") { |dir| @work_dir = File.expand_path(dir) }
      options.on("--host LABEL") { |label| @host_label = label }
    end.parse!(argv)
    @token_file = File.join(@work_dir, "secrets", "github_token")
    @context = "tap-latency (#{@host_label}, our runner)"
    @checkout_dir = File.join(@work_dir, "checkout")
    @log_dir = File.join(@work_dir, "logs")
    @runs_dir = File.join(@work_dir, "runs")
    @gh_config_dir = File.join(@work_dir, "gh-config-empty")
    @sandbox_profile = File.join(@work_dir, "lane.sb")
  end

  def perform
    FileUtils.mkdir_p([@log_dir, @runs_dir, @gh_config_dir])
    File.open(File.join(@work_dir, "pass.lock"), File::RDWR | File::CREAT) do |lock|
      return 0 unless lock.flock(File::LOCK_EX | File::LOCK_NB)
      write_sandbox_profile
      prove_sandbox
      @token = read_token
      remove_old_output
      list_of_candidates.each { |candidate| check_and_report(candidate) }
    end
    0
  rescue StandardError => error
    log("pass failed: #{error.class}: #{error.message}")
    1
  end

  private

  def sandbox_quote(path)
    "\"" + path.gsub("\\", "\\\\").gsub("\"", "\\\"") + "\""
  end

  # Deny the whole home, then allow the lane's own folders and the caches.
  def write_sandbox_profile
    home = File.realpath(Dir.home)
    work = File.realpath(@work_dir)
    allowed = [File.join(work, "checkout"), File.join(work, "runs"), File.join(work, "tmp")] + LIST_OF_LANE_HOME_PATHS.map { |relative| File.join(home, relative) }
    profile = [
      "(version 1)",
      "(allow default)",
      "(deny file-read* file-write* (subpath #{sandbox_quote(home)}))",
      "(allow file-read* file-write* #{allowed.map { |path| "(subpath #{sandbox_quote(path)})" }.join(" ")})",
      "(allow file-read* (regex #{sandbox_quote("^" + Regexp.escape(File.join(home, "Library/Preferences")) + "/(\\.GlobalPreferences|com\\.apple\\.)")}))",
      # Metadata only (no contents) of the folders above each allowed path, so
      # tools can walk down to it.
      "(allow file-read-metadata #{list_of_ancestors(allowed).map { |path| "(literal #{sandbox_quote(path)})" }.join(" ")})",
      "(deny mach-lookup (global-name \"com.apple.SecurityServer\") (global-name \"com.apple.securityd.xpc\"))",
      # Last, so no allowed folder can contain them: the token and this profile.
      "(deny file-read* file-write* (subpath #{sandbox_quote(File.join(work, "secrets"))}) (literal #{sandbox_quote(@sandbox_profile)}))",
      "",
    ].join("\n")
    File.write(@sandbox_profile, profile)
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

  # A sandboxed read of each credential that exists must fail.
  def prove_sandbox
    targets = [@token_file] + LIST_OF_GUARDED_CREDENTIALS.map { |relative| File.join(Dir.home, relative) }
    targets.select { |path| File.exist?(path) }.each do |path|
      _output, status = Open3.capture2e("/usr/bin/sandbox-exec", "-f", @sandbox_profile, "/bin/cat", path)
      raise CheckRefused, "the lane sandbox can read #{path}; refusing to run branch code" if status.success?
    end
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

  # gh with only the fine-grained token: an empty config directory means it
  # never uses a logged-in account.
  def gh(*args)
    environment = { "GH_TOKEN" => @token, "GH_CONFIG_DIR" => @gh_config_dir, "GH_PROMPT_DISABLED" => "1" }
    output, error, status = Open3.capture3(environment, "gh", *args)
    raise "gh #{args.first(3).join(" ")} failed: #{error.strip}" unless status.success?
    output
  end

  def log(message)
    File.open(File.join(@log_dir, "status_check.log"), "a") { |file| file.puts("#{Time.now.utc.iso8601} #{message}") }
  end

  def remove_old_output
    Dir.glob(File.join(@log_dir, "*.lane.log")).each do |path|
      File.delete(path) if Time.now - File.mtime(path) > RETENTION_SECONDS
    end
    Dir.glob([File.join(@runs_dir, "*"), File.join(@work_dir, "tmp", "*")]).each do |path|
      FileUtils.rm_rf(path) if File.directory?(path) && Time.now - File.mtime(path) > RETENTION_SECONDS
    end
  end

  # Open same-repository pull requests, then the head of main.
  def list_of_candidates
    # One line per pull request (every page): number, head commit, head repository.
    lines = gh("api", "--paginate", "repos/#{@repo}/pulls?state=open&per_page=100",
      "--jq", %q(.[] | [.number, .head.sha, (.head.repo.full_name // "")] | @tsv)).split("\n")
    candidates = lines.map { |line| line.split("\t") }
      .select { |_number, _sha, head_repository| head_repository == @repo } # fork branches are never run
      .map { |number, sha, _head_repository| { sha: sha, pull_number: number.to_i } }
    main_sha = gh("api", "repos/#{@repo}/commits/main", "--jq", ".sha").strip
    candidates << { sha: main_sha, pull_number: nil }
  end

  # A commit is done once it has this status, unless the only report is a
  # pending one left by a pass that died (older than two hours). The combined
  # status holds the latest report per context, however many contexts post.
  def already_reported?(sha)
    combined = JSON.parse(gh("api", "repos/#{@repo}/commits/#{sha}/status"))
    latest = combined.fetch("statuses", []).find { |status| status["context"] == @context }
    return false unless latest
    return true unless latest["state"] == "pending"
    Time.now - Time.parse(latest["updated_at"] || latest["created_at"]) < STALE_PENDING_SECONDS
  end

  # A pull request's whole diff; for main, everything since the last commit
  # on main that already carries this status (or the head commit alone).
  def list_of_changed_paths(candidate)
    if candidate[:pull_number]
      gh("api", "--paginate", "repos/#{@repo}/pulls/#{candidate[:pull_number]}/files?per_page=100", "--jq", ".[].filename").split("\n")
    else
      base = last_reported_main_sha
      if base && base != candidate[:sha]
        JSON.parse(gh("api", "repos/#{@repo}/compare/#{base}...#{candidate[:sha]}")).fetch("files", []).map { |file| file["filename"] }
      else
        JSON.parse(gh("api", "repos/#{@repo}/commits/#{candidate[:sha]}")).fetch("files", []).map { |file| file["filename"] }
      end
    end
  end

  def last_reported_main_sha
    commits = JSON.parse(gh("api", "repos/#{@repo}/commits?sha=main&per_page=30"))
    commits.drop(1).map { |commit| commit["sha"] }.find do |sha|
      combined = JSON.parse(gh("api", "repos/#{@repo}/commits/#{sha}/status"))
      combined.fetch("statuses", []).any? { |status| status["context"] == @context && status["state"] != "pending" }
    end
  end

  def touches_native_ui?(candidate)
    list_of_changed_paths(candidate).any? do |path|
      NATIVE_UI_PATHS.any? { |prefix| prefix.end_with?("/") ? path.start_with?(prefix) : path == prefix }
    end
  end

  def post_status(sha, state, description)
    gh("api", "repos/#{@repo}/statuses/#{sha}", "-f", "state=#{state}", "-f", "context=#{@context}",
      "-f", "description=#{description[0, 140]}")
  end

  # One candidate; a failure here is reported on that commit and the pass
  # moves on to the next candidate.
  def check_and_report(candidate)
    sha = candidate[:sha]
    return if already_reported?(sha)
    unless touches_native_ui?(candidate)
      post_status(sha, "success", "Native UI unchanged; the lane is not needed")
      return
    end
    prepare_checkout(sha)
    unless File.exist?(File.join(@checkout_dir, "spec/native_macos/latency/thresholds.yml"))
      post_status(sha, "success", "No tap-latency lane at this commit")
      return
    end
    post_status(sha, "pending", "Running make test-latency-macos")
    log("testing #{sha} (pull #{candidate[:pull_number].inspect})")
    passed, verdict, tables = run_lane(sha)
    post_status(sha, passed ? "success" : "failure", verdict)
    comment_tables(candidate[:pull_number], sha, verdict, tables) if candidate[:pull_number]
    log("#{sha}: #{verdict}")
  rescue StandardError => error
    log("#{sha}: check failed: #{error.class}: #{error.message}")
    begin
      post_status(sha, "error", "The check itself failed (#{error.class}); see status_check.log on #{@host_label}")
    rescue StandardError => post_error
      log("#{sha}: could not post the error status: #{post_error.message}")
    end
  end

  def prepare_checkout(sha)
    unless Dir.exist?(File.join(@checkout_dir, ".git"))
      system("git", "clone", "--quiet", "https://github.com/#{@repo}.git", @checkout_dir, exception: true)
    end
    system("git", "-C", @checkout_dir, "fetch", "--quiet", "origin", sha, exception: true)
    system("git", "-C", @checkout_dir, "checkout", "--quiet", "--force", "--detach", sha, exception: true)
    # Keeps the SwiftPM build folders so each run does not rebuild SwiftKit
    # and its packages from scratch.
    system("git", "-C", @checkout_dir, "clean", "--quiet", "-fdx", "-e", "/swift/AssetPipelineSwiftKit/.build", "-e", "/build/native/macos/swiftkit", exception: true)
  end

  # The branch's code runs in a child with a minimal environment: no token,
  # no gh config, only the names below and a PATH.
  def lane_environment(sha)
    environment = LANE_ENVIRONMENT_NAMES.each_with_object({}) { |name, kept| kept[name] = ENV[name] if ENV[name] }
    environment["PATH"] = "#{File.expand_path("~/.local/bin")}:/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin"
    environment
  end

  # Runs the lane through cluster-pool when this user has it, so the run is
  # accounted on this Mac. It reserves eight of the ten cores, so no 4-core
  # pool job runs beside the measurement while the load outside the pool
  # (about 1-3 cores) still fits; cluster-pool counts that load, so a
  # 10-core request would never be granted. Otherwise it runs make directly.
  def lane_command(sha)
    lane_tmp = File.join(@work_dir, "tmp", sha)
    FileUtils.mkdir_p(lane_tmp)
    # TMPDIR is set inside the sandboxed command: cluster-pool points it at
    # its own scratch folder, which the sandbox denies.
    make = ["/usr/bin/sandbox-exec", "-f", @sandbox_profile, "/usr/bin/env", "TMPDIR=#{lane_tmp}",
            "make", "-C", @checkout_dir, "test-latency-macos", "LATENCY_OUT=#{File.join(@runs_dir, sha)}",
            "SWIFT_BUILD_FLAGS=--disable-sandbox --disable-keychain"]
    pool = File.expand_path("~/.local/bin/cluster-pool")
    return make unless File.executable?(pool)
    [pool, "dispatch", "--on", @host_label, "--no-copy", "--label", "tap-latency #{sha[0, 8]}",
     "--cores", "8", "--ram", "4", "--storage", "3", "--time", "45m", "--wait", "2h", "--"] + make
  end

  def run_lane(sha)
    log_path = File.join(@log_dir, "#{sha}.lane.log")
    output, status = Open3.capture2e(lane_environment(sha), *lane_command(sha), chdir: @checkout_dir, unsetenv_others: true)
    File.write(log_path, output)
    verdict = output.lines.reverse.find { |line| line.start_with?("tap-latency lane:") }.to_s.strip
    verdict = "the lane did not finish; see #{log_path} on #{@host_label}" if verdict.empty?
    tables = output.lines.select { |line| line.start_with?("|") || line.start_with?("gate crossed:", "notice:") }.join
    [status.success?, verdict, tables]
  end

  def comment_tables(pull_number, sha, verdict, tables)
    body = "**#{@context}** at #{sha[0, 12]}: #{verdict}\n\n<details><summary>Measurements and gates</summary>\n\n#{tables}\n</details>\n"
    gh("api", "repos/#{@repo}/issues/#{pull_number}/comments", "-f", "body=#{body}")
  end
end

exit(CheckTapLatencyForOpenBranches.new(ARGV).perform)
