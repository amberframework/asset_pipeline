# Unit tests for the lane owner's rules of 2026-12-06: which rows a commit
# runs (TapLatencyRowSelection), the shared-code guard, stopping a lane
# whose pull request got a newer head, the build outside the whole-Mac
# hold, and the keys of cached verdicts. Standard library only:
#
#   /usr/bin/ruby scripts/check_tap_latency_row_selection_test.rb
require "minitest/autorun"
require "tmpdir"
require_relative "check_tap_latency_for_open_branches"

class CheckTapLatencyRowSelectionTest < Minitest::Test
  REPO_ROOT = File.expand_path("..", __dir__)
  SHA = "a" * 40
  NEWER = "b" * 40

  THRESHOLDS = <<~YAML
    gates:
      pressed_p95_ms: { at_most: 16 }
    rows:
      press:
        sources: [src/ui/views/button.cr]
      rerender: {}
      press_120:
        reference_only: true
    effect_rows:
      effect_17_connected_buttons:
        sources: [src/ui/views/segmented_control.cr]
    probe_screen_sources: [src/ui/views/vstack.cr]
  YAML

  EFFECT_ROWS = <<~CRYSTAL
    # The marquee.
    TapLatencyProbe::EffectRows.add_view 5, "marquee", motion: :loop { UI::Marquee.new(["a"], width: 1.0) }
    TapLatencyProbe::EffectRows.add_view 17, "connected_buttons", motion: :state, taps: true do
      UI::SegmentedControl.new(["Day"], 0) { |_| }.as(UI::View)
    end

    module TapLatencyProbe
      module ThemeRowViews
        def self.tile : UI::View
          UI::ZStack.new
        end
      end
    end

    TapLatencyProbe::EffectRows.add_view 40, "color_mix_tints", motion: :static, lists: true { TapLatencyProbe::ThemeRowViews.tile }
  CRYSTAL

  # A tree of files from a hash, answering read and list as the selector asks.
  class HashTree
    def initialize(files)
      @files = files
    end

    def read(path)
      @files[path]
    end

    def list(prefix)
      @files.keys.select { |path| path.start_with?(prefix) }
    end
  end

  def head_files(overrides = {})
    {
      "spec/native_macos/latency/thresholds.yml" => THRESHOLDS,
      "spec/native_macos/latency/effect_rows.cr" => EFFECT_ROWS,
      "spec/native_macos/latency/baseline.json" => JSON.generate("rows" => { "press" => { "p95" => 1 }, "rerender" => { "p95" => 2 } }),
      "src/ui/view.cr" => "module UI\n  abstract class View\n  end\nend\n",
      "src/ui/views/button.cr" => "require \"../view\"\nclass UI::Button < UI::View\nend\n",
      "src/ui/views/segmented_control.cr" => "require \"../view\"\nclass UI::SegmentedControl < UI::View\nend\n",
      "src/ui/views/marquee.cr" => "require \"../view\"\nmodule UI\n  class Marquee < View\n  end\nend\n",
      "src/ui/views/vstack.cr" => "require \"../view\"\nclass UI::VStack < UI::View\nend\n",
      "src/ui/views/accordion.cr" => "require \"../view\"\nclass UI::Accordion < UI::View\nend\n",
    }.merge(overrides)
  end

  def select(paths, head: {}, base: {}, every_row: false)
    TapLatencyRowSelection.new(paths, head: HashTree.new(head_files(head)), base: HashTree.new(head_files(base)), every_row: every_row).perform
  end

  def listing
    [{ "row_name" => "effect_05_marquee", "used_in_lists" => false },
     { "row_name" => "effect_17_connected_buttons", "used_in_lists" => false },
     { "row_name" => "effect_40_color_mix_tints", "used_in_lists" => true }]
  end

  # --- row selection per path class ---------------------------------------

  def test_main_runs_every_row
    selection = select(["src/ui/views/accordion.cr"], every_row: true)
    assert selection.every_row?
    assert_nil selection.rows_for(listing)
  end

  def test_an_unknown_diff_runs_every_row
    assert select(nil).every_row?
  end

  def test_readme_and_test_files_change_no_row_and_need_no_lane
    paths = ["spec/native_macos/latency/README.md", "spec/native_macos/latency/tap_latency_analysis_test.rb",
             "spec/native_macos/latency/effect_rows_test.rb"]
    selection = select(paths)
    refute selection.every_row?
    assert_equal [], selection.list_of_selected_rows
    poster = CheckTapLatencyForOpenBranches.new(["--work", Dir.mktmpdir, "--host", "m4-mini-02"])
    refute poster.send(:touches_native_ui?, paths)
    assert poster.send(:touches_native_ui?, paths + ["src/ui/views/accordion.cr"])
  end

  def test_the_probe_helper_runner_and_analysis_run_every_row
    %w[tap_latency_probe_app.cr tap_latency_probe_helper.m tap_latency_probe.cr effect_row_registry.cr run_tap_latency_lane.rb
       tap_latency_analysis.rb frame_gate.rb effect_frame_cost.rb fixtures/hero_image.png].each do |file|
      selection = select(["spec/native_macos/latency/#{file}"])
      assert selection.every_row?, file
      assert_match(/the probe or the lane/, selection.reason)
    end
    assert select(["Makefile"]).every_row?
    assert select(["scripts/build_native_bridge.rb"]).every_row?
  end

  def test_each_listed_shared_rendering_path_runs_every_row
    ["src/ui/renderers/appkit/visible_rows.cr", "src/ui/native/objc_bridge.m", "src/ui/native/swiftkit_bridge.cr", "src/ui/view.cr",
     "src/ui/effects/surface_support.cr", "src/ui/effects/control_shapes_bridge.cr", "swift/AssetPipelineSwiftKit/Package.swift",
     "swift/AssetPipelineSwiftKit/Package.resolved", "swift/AssetPipelineSwiftKit/Sources/AssetPipelineSwiftKit/AppKitLeaves/AppKitToast.swift",
     "shard.yml", "shard.lock"].each do |path|
      selection = select([path])
      assert selection.every_row?, path
      assert_match(/shared rendering code|every row imports/, selection.reason, path)
    end
  end

  def test_a_file_every_rows_sources_import_runs_every_row
    # button.cr and segmented_control.cr both require ../view, so view.cr is
    # shared even without the list; the probe screen's views are too.
    selection = select([])
    assert_includes selection.list_of_derived_shared_paths, "src/ui/view.cr"
    assert_includes selection.list_of_derived_shared_paths, "src/ui/views/vstack.cr"
    assert select(["src/ui/views/vstack.cr"]).every_row?
  end

  def test_a_rows_own_sources_add_that_row_to_the_core_rows
    selection = select(["src/ui/views/segmented_control.cr"])
    refute selection.every_row?
    assert_equal %w[press rerender effect_17_connected_buttons], selection.rows_for(listing)
  end

  def test_an_effect_row_without_sources_uses_the_views_its_entry_names
    selection = select(["src/ui/views/marquee.cr"])
    assert_equal %w[press rerender effect_05_marquee], selection.rows_for(listing)
  end

  def test_an_unknown_merge_base_runs_every_row
    thresholds = THRESHOLDS.sub("rerender: {}", "rerender: { taps: 40 }")
    selection = TapLatencyRowSelection.new(["spec/native_macos/latency/thresholds.yml"],
                                           head: HashTree.new(head_files("spec/native_macos/latency/thresholds.yml" => thresholds)), base: nil).perform
    assert selection.every_row?
    assert_nil selection.rows_for(listing)
  end

  def test_a_file_a_rows_sources_import_selects_that_row
    # marquee.cr now requires a helper no other row imports; changing the
    # helper selects the marquee row, as changing marquee.cr itself does.
    head = { "src/ui/views/marquee.cr" => "require \"../view\"\nrequire \"../ticker\"\nmodule UI\n  class Marquee < View\n  end\nend\n",
             "src/ui/ticker.cr" => "require \"./clock\"\nmodule UI::Ticker\nend\n",
             "src/ui/clock.cr" => "module UI::Clock\nend\n" }
    %w[src/ui/ticker.cr src/ui/clock.cr].each do |path|
      selection = select([path], head: head, base: head)
      refute selection.every_row?, path
      assert_equal %w[press rerender effect_05_marquee], selection.rows_for(listing), path
    end
  end

  def test_a_core_rows_sources_select_no_effect_row
    assert_equal %w[press rerender], select(["src/ui/views/button.cr"]).rows_for(listing)
  end

  def test_an_unrelated_native_path_runs_the_core_rows_only
    selection = select(["src/ui/views/accordion.cr", "scripts/check_tap_latency_for_open_branches.rb"])
    refute selection.every_row?
    assert_equal %w[press rerender], selection.rows_for(listing)
  end

  def test_an_entry_in_effect_rows_cr_adds_that_row_and_its_120_twin
    changed = EFFECT_ROWS.sub('add_view 40, "color_mix_tints", motion: :static', 'add_view 40, "color_mix_tints", motion: :loop')
    selection = select(["spec/native_macos/latency/effect_rows.cr"], head: { "spec/native_macos/latency/effect_rows.cr" => changed })
    assert_equal %w[press rerender effect_40_color_mix_tints effect_40_color_mix_tints_120], selection.rows_for(listing)
  end

  def test_a_new_entry_in_effect_rows_cr_is_selected
    added = EFFECT_ROWS + "TapLatencyProbe::EffectRows.add_view 66, \"thinking_bar\", motion: :loop { UI::ThinkingBar.new }\n"
    selection = select(["spec/native_macos/latency/effect_rows.cr"], head: { "spec/native_macos/latency/effect_rows.cr" => added })
    rows = selection.rows_for(listing + [{ "row_name" => "effect_66_thinking_bar", "used_in_lists" => false }])
    assert_equal %w[press rerender effect_66_thinking_bar], rows
  end

  def test_support_code_in_effect_rows_cr_selects_the_entries_that_name_it
    changed = EFFECT_ROWS.sub("UI::ZStack.new\n", "UI::ZStack.new(spacing: 2.0)\n")
    selection = select(["spec/native_macos/latency/effect_rows.cr"], head: { "spec/native_macos/latency/effect_rows.cr" => changed })
    assert_equal %w[press rerender effect_40_color_mix_tints effect_40_color_mix_tints_120], selection.rows_for(listing)
  end

  def test_a_closing_brace_in_column_0_stays_in_its_entry
    added = EFFECT_ROWS + "TapLatencyProbe::EffectRows.add_view 66, \"thinking_bar\", motion: :loop {\n  UI::ThinkingBar.new\n}\n"
    selection = select(["spec/native_macos/latency/effect_rows.cr"], head: { "spec/native_macos/latency/effect_rows.cr" => added })
    refute selection.every_row?, "a lone `}` closing an entry is not support code"
    rows = selection.rows_for(listing + [{ "row_name" => "effect_66_thinking_bar", "used_in_lists" => false }])
    assert_equal %w[press rerender effect_66_thinking_bar], rows
  end

  def test_support_code_no_entry_names_runs_every_row
    changed = EFFECT_ROWS + "\nmodule TapLatencyProbe\n  UNUSED_STEP = 4.0\nend\n"
    selection = select(["spec/native_macos/latency/effect_rows.cr"], head: { "spec/native_macos/latency/effect_rows.cr" => changed })
    assert selection.every_row?
    assert_match(/outside a row's entry/, selection.reason)
  end

  def test_a_thresholds_entry_adds_that_row
    changed = THRESHOLDS.sub("effect_17_connected_buttons:\n", "effect_05_marquee:\n    known_failures: [stall_count]\n  effect_17_connected_buttons:\n")
    selection = select(["spec/native_macos/latency/thresholds.yml"], head: { "spec/native_macos/latency/thresholds.yml" => changed })
    assert_equal %w[press rerender effect_05_marquee], selection.rows_for(listing)
  end

  def test_thresholds_gates_run_every_row
    changed = THRESHOLDS.sub("at_most: 16", "at_most: 17")
    selection = select(["spec/native_macos/latency/thresholds.yml"], head: { "spec/native_macos/latency/thresholds.yml" => changed })
    assert selection.every_row?
    assert_match(/thresholds.yml gates/, selection.reason)
  end

  def test_a_baseline_entry_adds_that_row
    changed = JSON.generate("rows" => { "press" => { "p95" => 1 }, "rerender" => { "p95" => 3 } })
    selection = select(["spec/native_macos/latency/baseline.json"], head: { "spec/native_macos/latency/baseline.json" => changed })
    refute selection.every_row?
    assert_equal ["rerender"], selection.list_of_selected_rows
  end

  def test_an_effect_row_the_selector_cannot_place_runs
    rows = select(["src/ui/views/accordion.cr"]).rows_for(listing + [{ "row_name" => "effect_99_from_another_shard", "used_in_lists" => false }])
    assert_includes rows, "effect_99_from_another_shard"
  end

  def test_a_probe_listing_that_cannot_be_read_runs_every_row
    assert_nil select(["src/ui/views/accordion.cr"]).rows_for(nil)
  end

  # --- the shared-code guard, against this repository's own tree ----------

  def test_the_shared_list_covers_what_every_rows_sources_import_in_this_tree
    tree = TapLatencyRowSelection::FolderTree.new(REPO_ROOT)
    selection = TapLatencyRowSelection.new([], head: tree, base: tree).perform
    derived = selection.list_of_derived_shared_paths
    # Every file every row's Crystal sources import, and the probe screen's
    # views, run every row; view.cr is among them.
    assert_includes derived, "src/ui/view.cr"
    thresholds = YAML.safe_load(File.read(File.join(REPO_ROOT, TapLatencyRowSelection::THRESHOLDS_PATH)))
    (thresholds["probe_screen_sources"] || []).each { |path| assert_includes derived, path }
    derived.each do |path|
      assert TapLatencyRowSelection.new([path], head: tree, base: tree).perform.every_row?, path
    end
    # Each listed shared path names code that exists.
    TapLatencyRowSelection::SHARED_RENDERING_PATHS.each do |path|
      assert File.exist?(File.join(REPO_ROOT, path)), "#{path} is in the shared list but not in the tree"
    end
  end

  def test_every_effect_entry_in_this_tree_is_placed_by_its_row_name
    tree = TapLatencyRowSelection::FolderTree.new(REPO_ROOT)
    selection = TapLatencyRowSelection.new([], head: tree, base: tree).perform
    entries = selection.send(:head_entries).keys
    registered = File.read(File.join(REPO_ROOT, TapLatencyRowSelection::EFFECT_ROWS_PATH)).scan(/^TapLatencyProbe::EffectRows\.add_\w+ (\d+), "(\w+)"/)
    assert_equal registered.map { |number, slug| "effect_%02d_%s" % [number.to_i, slug] }.sort, entries.sort
  end

  def test_a_folder_tree_reads_no_symlink_and_nothing_outside_its_root
    Dir.mktmpdir do |dir|
      root = File.join(dir, "checkout")
      outside = File.join(dir, "secrets")
      FileUtils.mkdir_p([File.join(root, "src/ui/views"), outside])
      File.write(File.join(outside, "token"), "secret")
      File.write(File.join(root, "src/ui/views/button.cr"), "class UI::Button\nend\n")
      File.symlink(File.join(outside, "token"), File.join(root, "src/ui/views/link.cr"))
      File.symlink(outside, File.join(root, "src/linked"))
      tree = TapLatencyRowSelection::FolderTree.new(root)
      assert_equal "class UI::Button\nend\n", tree.read("src/ui/views/button.cr")
      assert_nil tree.read("src/ui/views/link.cr")
      assert_nil tree.read("src/linked/token")
      assert_nil tree.read("../secrets/token")
      assert_equal ["src/ui/views/button.cr"], tree.list("src")
    end
  end

  def test_the_poster_reads_the_head_from_the_commit_not_the_checkout
    poster = new_poster
    repo = File.join(@work, "repo")
    checkout = File.join(@work, "checkout")
    git = CheckTapLatencyForOpenBranches::GIT_COMMAND + ["-C", repo]
    write = lambda do |root, files|
      files.each do |path, text|
        FileUtils.mkdir_p(File.dirname(File.join(root, path)))
        File.write(File.join(root, path), text)
      end
    end
    FileUtils.mkdir_p(repo)
    commit = lambda do |message|
      system(*git, "add", "-A", out: File::NULL, exception: true)
      system(*git, "-c", "user.name=t", "-c", "user.email=t@example.invalid", "commit", "-q", "-m", message, out: File::NULL, exception: true)
      Open3.capture2(*git, "rev-parse", "HEAD").first.strip
    end
    system(*git, "init", "-q", out: File::NULL, exception: true)
    write.call(repo, head_files)
    base = commit.call("base")
    write.call(repo, "src/ui/views/marquee.cr" => "require \"../view\"\nmodule UI\n  class Marquee < View\n    WIDTH = 2\n  end\nend\n")
    head = commit.call("head")
    # The checkout says something else: its marquee entry names another view.
    write.call(checkout, head_files("spec/native_macos/latency/effect_rows.cr" => EFFECT_ROWS.sub("UI::Marquee.new([\"a\"], width: 1.0)", "UI::Accordion.new")))
    poster.instance_variable_set(:@repo_dir, repo)
    poster.instance_variable_set(:@checkout_dir, checkout)
    poster.define_singleton_method(:merge_base_with_main) { |_sha| base }
    selection = poster.send(:select_rows, head, { sha: head, pull_number: 7 }, ["src/ui/views/marquee.cr"])
    refute selection.every_row?
    assert_equal %w[press rerender effect_05_marquee], selection.rows_for(listing)
  end

  # --- the poster: superseded heads, the build outside the hold, cache keys

  def new_poster
    @work = Dir.mktmpdir
    poster = CheckTapLatencyForOpenBranches.new(["--work", @work, "--host", "m4-mini-02"])
    FileUtils.mkdir_p(%w[logs state probes.noindex].map { |name| File.join(@work, name) })
    poster.instance_variable_set(:@log_dir, File.join(@work, "logs"))
    poster.instance_variable_set(:@state_dir, File.join(@work, "state"))
    poster
  end

  def teardown
    FileUtils.rm_rf(@work) if @work
  end

  def test_a_newer_head_stops_a_pooled_job_with_term_so_the_pool_drops_its_lease
    poster = new_poster
    dir = Dir.mktmpdir
    marker = File.join(dir, "lease_released")
    # A stand-in for `cluster-pool run`: on TERM it drops its lease and exits.
    pool = File.join(dir, "cluster-pool")
    File.write(pool, "#!/usr/bin/ruby\nSignal.trap('TERM') { File.write(#{marker.inspect}, 'released'); exit 143 }\nsleep 60\n")
    File.chmod(0o755, pool)
    poster.instance_variable_set(:@checkout_dir, dir)
    poster.define_singleton_method(:sweep_lane_processes) { [] }
    poster.define_singleton_method(:newer_head) { |_candidate| NEWER }
    stub_const(:HEAD_POLL_SECONDS, 1) do
      started = Time.now
      _output, status = poster.send(:capture_lane, {}, [pool, "run"], 50, candidate: { sha: SHA, pull_number: 7 })
      assert Time.now - started < 20, "the job was not stopped"
      refute status.success?
    end
    assert_equal NEWER, poster.instance_variable_get(:@superseded_by)
    assert_equal "released", File.read(marker)
  ensure
    FileUtils.rm_rf(dir) if dir
  end

  def test_a_pool_runner_still_releasing_its_lease_gets_a_longer_wait
    poster = new_poster
    dir = Dir.mktmpdir
    marker = File.join(dir, "lease_released")
    logged = []
    poster.define_singleton_method(:log) { |line| logged << line }
    # A runner whose TERM trap outlasts the first grace, then drops its lease.
    runner = Process.spawn("/usr/bin/ruby", "-e", "Signal.trap('TERM') { sleep 2; File.write(#{marker.inspect}, 'released'); exit 143 }; sleep 60",
                           pgroup: true)
    other = Process.spawn("/bin/sleep", "60", pgroup: true)
    wait_thread = Process.detach(runner)
    other_thread = Process.detach(other)
    sleep 0.5 # the trap is set
    stub_const(:CANCEL_GRACE_SECONDS, 1) do
      stub_const(:CANCEL_RUNNER_GRACE_SECONDS, 10) do
        poster.send(:stop_superseded_job, wait_thread, [runner, other], pooled: true)
      end
    end
    assert_equal "released", File.read(marker), "the runner was not KILLed while it released its lease"
    other_thread.join(5)
    refute other_thread.alive?, "the job's other groups are killed"
    assert_empty logged.grep(/warning/)
  ensure
    [runner, other].compact.each { |pid| Process.kill("KILL", -pid) rescue nil }
    FileUtils.rm_rf(dir) if dir
  end

  def test_a_pool_runner_that_never_exits_is_killed_with_a_warning
    poster = new_poster
    logged = []
    poster.define_singleton_method(:log) { |line| logged << line }
    runner = Process.spawn("/usr/bin/ruby", "-e", "Signal.trap('TERM') {}; sleep 60", pgroup: true)
    wait_thread = Process.detach(runner)
    sleep 0.5
    stub_const(:CANCEL_GRACE_SECONDS, 1) do
      stub_const(:CANCEL_RUNNER_GRACE_SECONDS, 1) do
        poster.send(:stop_superseded_job, wait_thread, [runner], pooled: true)
      end
    end
    wait_thread.join(5)
    refute wait_thread.alive?
    assert_equal 1, logged.grep(/warning: cluster-pool run \(pid #{runner}\) did not exit .* lease may be left behind/).size, logged.inspect
  ensure
    Process.kill("KILL", -runner) rescue nil if runner
  end

  def test_main_is_never_stopped_for_a_newer_head
    poster = new_poster
    poster.define_singleton_method(:github_get) { |_path| raise "main has no pull request to read" }
    assert_nil poster.send(:newer_head, { sha: SHA, pull_number: nil })
  end

  def test_a_superseded_lane_posts_a_final_neutral_status_and_no_verdict
    poster = new_poster
    statuses = []
    checkout = File.join(@work, "checkout")
    poster.define_singleton_method(:already_reported?) { |_sha| false }
    poster.define_singleton_method(:list_of_changed_paths) { |_candidate| ["src/ui/views/accordion.cr"] }
    poster.define_singleton_method(:lane_waits_for_unpausable_job) { false }
    poster.define_singleton_method(:toolchain_id) { "f" * 64 }
    poster.define_singleton_method(:start_run) { |label| @run_id = label; @checkout_dir = checkout }
    poster.define_singleton_method(:finish_run) { @run_id = nil }
    poster.define_singleton_method(:prepare_checkout) do |_sha, fetch: true|
      FileUtils.mkdir_p(File.join(checkout, "spec/native_macos/latency"))
      File.write(File.join(checkout, "spec/native_macos/latency/thresholds.yml"), "rows: {}\n")
    end
    poster.define_singleton_method(:resolve_baseline) { |_paths| [nil, "baseline.json"] }
    poster.define_singleton_method(:claim) { |_sha| true }
    poster.define_singleton_method(:select_rows) { |_sha, _candidate, _paths| TapLatencyRowSelection.new(nil, head: nil, base: nil).perform }
    poster.define_singleton_method(:prepare_probe) { |_sha| nil }
    poster.define_singleton_method(:post_status) { |sha, state, description, note = ""| statuses << [sha, state, description, note] }
    poster.define_singleton_method(:run_lane) do |_sha|
      @superseded_by = NEWER
      ["superseded", "Superseded", "", ""]
    end
    poster.define_singleton_method(:apply_pardon_history) { |*_arguments, **_options| raise "a superseded run has no verdict to record" }
    poster.send(:check_and_report, { sha: SHA, pull_number: 7, base_ref: "main" })
    final = statuses.last
    assert_equal "success", final[1]
    assert_includes final[2], "Superseded by a newer head (#{NEWER[0, 12]}); the lane was stopped, no verdict for this commit"
    record = JSON.parse(File.readlines(File.join(@work, "state", "lane_runs.jsonl")).last)
    assert_equal "superseded", record["state"]
  end

  def test_a_superseded_status_does_not_count_as_reported
    poster = new_poster
    status = { "context" => CheckTapLatencyForOpenBranches::CONTEXT, "state" => "success",
               "description" => "m4-mini-02: Superseded by a newer head (bbbbbbbbbbbb); the lane was stopped, no verdict for this commit" }
    poster.define_singleton_method(:github_get) { |_path| { "statuses" => [status] } }
    refute poster.send(:already_reported?, SHA)
  end

  def test_a_superseded_commit_that_is_a_head_again_goes_pending_before_waiting
    poster = new_poster
    superseded = { "context" => CheckTapLatencyForOpenBranches::CONTEXT, "state" => "success",
                   "description" => "m4-mini-02: Superseded by a newer head (bbbbbbbbbbbb); the lane was stopped, no verdict for this commit" }
    latest = [superseded]
    statuses = []
    poster.define_singleton_method(:github_get) { |_path| { "statuses" => latest } }
    poster.define_singleton_method(:list_of_changed_paths) { |_candidate| ["src/ui/views/accordion.cr"] }
    # The pass returns early: the lane waits for an unpausable job.
    poster.define_singleton_method(:lane_waits_for_unpausable_job) { true }
    poster.define_singleton_method(:post_status) do |sha, state, description, note = ""|
      statuses << [sha, state, description, note]
      latest.replace([{ "context" => CheckTapLatencyForOpenBranches::CONTEXT, "state" => state, "description" => "m4-mini-02: #{description}",
                        "created_at" => Time.now.utc.iso8601 }])
    end
    poster.send(:check_and_report, { sha: SHA, pull_number: 7, base_ref: "main" })
    assert_equal [[SHA, "pending", CheckTapLatencyForOpenBranches::HEAD_AGAIN_TEXT, ""]], statuses
    # The pending status leaves the commit open for the next pass, which posts it once only.
    refute poster.send(:already_reported?, SHA)
    poster.send(:check_and_report, { sha: SHA, pull_number: 7, base_ref: "main" })
    assert_equal 1, statuses.size
    own = { "id" => 2, "context" => CheckTapLatencyForOpenBranches::CONTEXT, "state" => "pending", "created_at" => Time.now.utc.iso8601,
            "description" => "m4-mini-02: #{CheckTapLatencyForOpenBranches::CLAIM_TEXT}" }
    waiting = latest.first.merge("id" => 1)
    assert poster.send(:claim_won?, [waiting, own], own), "a claim after the head-again status wins"
  end

  def test_main_does_not_take_a_pull_requests_verdict_on_fewer_rows
    poster = new_poster
    narrowed = { "context" => CheckTapLatencyForOpenBranches::CONTEXT, "state" => "success",
                 "description" => "m4-mini-02: tap-latency lane: PASS (90 gates) (core rows + 2 effect rows)" }
    poster.define_singleton_method(:github_get) { |_path| { "statuses" => [narrowed] } }
    assert poster.send(:already_reported?, SHA), "a pull request head keeps its own narrowed verdict"
    poster.instance_variable_set(:@every_row_needed, true)
    refute poster.send(:already_reported?, SHA), "main needs its own verdict on every row"
  end

  def test_main_does_not_take_a_pull_requests_narrowed_error
    poster = new_poster
    narrowed = { "context" => CheckTapLatencyForOpenBranches::CONTEXT, "state" => "error",
                 "description" => "m4-mini-02: tap-latency lane: the probe did not start (core rows + 1 effect row)" }
    poster.define_singleton_method(:github_get) { |_path| { "statuses" => [narrowed] } }
    assert poster.send(:already_reported?, SHA), "a pull request head keeps its own narrowed error"
    poster.instance_variable_set(:@every_row_needed, true)
    refute poster.send(:already_reported?, SHA), "main needs its own verdict on every row"
  end

  def test_main_diffs_against_the_last_commit_it_measured_on_every_row
    poster = new_poster
    status = lambda do |state, description|
      { "context" => CheckTapLatencyForOpenBranches::CONTEXT, "state" => state, "description" => "m4-mini-02: #{description}" }
    end
    statuses_by_sha = {
      "1" * 40 => [status.call("success", "tap-latency lane: PASS (core rows + 2 effect rows)")],
      "2" * 40 => [status.call("success", "Superseded by a newer head (bbbbbbbbbbbb); the lane was stopped, no verdict for this commit")],
      "3" * 40 => [status.call("error", "tap-latency lane: the probe did not start (core rows + 1 effect row)")],
      "4" * 40 => [status.call("pending", "running")],
      "5" * 40 => [status.call("failure", "tap-latency lane: FAIL 2")],
    }
    commits = [{ "sha" => "0" * 40 }] + statuses_by_sha.keys.map { |sha| { "sha" => sha } }
    poster.define_singleton_method(:github_get) do |path|
      next commits if path.include?("/commits?sha=main")
      { "statuses" => statuses_by_sha.fetch(path[%r{/commits/(\h{40})/status}, 1], []) }
    end
    assert_equal "5" * 40, poster.send(:last_reported_main_sha)
  end

  # An error is no verdict: a main commit whose check or lane errored was
  # never measured, so the next main commit diffs past it.
  def test_main_diffs_past_a_commit_whose_lane_errored
    poster = new_poster
    status = lambda do |state, description|
      { "context" => CheckTapLatencyForOpenBranches::CONTEXT, "state" => state, "description" => "m4-mini-02: #{description}" }
    end
    statuses_by_sha = {
      "1" * 40 => [status.call("error", "The check itself failed (RuntimeError)")],
      "2" * 40 => [status.call("error", "tap-latency lane: no verdict line")],
      "3" * 40 => [status.call("success", "tap-latency lane: PASS")],
    }
    commits = [{ "sha" => "0" * 40 }] + statuses_by_sha.keys.map { |sha| { "sha" => sha } }
    poster.define_singleton_method(:github_get) do |path|
      next commits if path.include?("/commits?sha=main")
      { "statuses" => statuses_by_sha.fetch(path[%r{/commits/(\h{40})/status}, 1], []) }
    end
    assert_equal "3" * 40, poster.send(:last_reported_main_sha)
  end

  def test_a_claim_after_a_narrowed_verdict_wins_only_for_main
    poster = new_poster
    narrowed = { "id" => 1, "context" => CheckTapLatencyForOpenBranches::CONTEXT, "state" => "success", "created_at" => "2026-12-06T10:00:00Z",
                 "description" => "m4-mini-02: tap-latency lane: PASS (core rows + 1 effect row)" }
    own = { "id" => 2, "context" => CheckTapLatencyForOpenBranches::CONTEXT, "state" => "pending", "created_at" => "2026-12-06T10:05:00Z",
            "description" => "m4-mini-02: #{CheckTapLatencyForOpenBranches::CLAIM_TEXT}" }
    refute poster.send(:claim_won?, [narrowed, own], own)
    poster.instance_variable_set(:@every_row_needed, true)
    assert poster.send(:claim_won?, [narrowed, own], own)
  end

  def test_cache_keys_name_commit_probe_rows_toolchain_machine_class_run_kind_and_baseline
    poster = new_poster
    poster.define_singleton_method(:toolchain_id) { @fake_toolchain || "t" * 64 }
    poster.define_singleton_method(:machine_class) { @fake_machine || "Mac16,10 / Apple M4 / 10 / 17179869184" }
    poster.instance_variable_set(:@probe_sha256, "p" * 64)
    poster.instance_variable_set(:@baseline_sha256, "b" * 64)
    full = poster.send(:verdict_cache_key, SHA)
    assert_equal [SHA, "p" * 64, "every-row", "t" * 64, "Mac16,10 / Apple M4 / 10 / 17179869184", "pull", "b" * 64].join("|"), full
    poster.instance_variable_set(:@every_row_needed, true)
    refute_equal full, poster.send(:verdict_cache_key, SHA), "main and a pull request never share a key"
    poster.instance_variable_set(:@every_row_needed, nil)
    poster.instance_variable_set(:@row_selection, select(["src/ui/views/marquee.cr"]))
    poster.instance_variable_set(:@lane_rows, %w[press rerender effect_05_marquee])
    narrowed = poster.send(:verdict_cache_key, SHA)
    refute_equal full, narrowed
    poster.send(:cache_verdict, SHA, "success", "tap-latency lane: PASS")
    # The same commit on every row finds no cached verdict.
    poster.instance_variable_set(:@lane_rows, nil)
    refute poster.send(:post_cached_verdict, SHA, "")
    poster.instance_variable_set(:@lane_rows, %w[press rerender effect_05_marquee])
    statuses = []
    poster.define_singleton_method(:post_status) { |sha, state, description, note = ""| statuses << [sha, state, description, note] }
    assert poster.send(:post_cached_verdict, SHA, " (core rows + 1 effect row)")
    assert_equal ["success", "tap-latency lane: PASS (cached)", " (core rows + 1 effect row)"], statuses.last[1..3]
    # Another probe, toolchain, kind of Mac or baseline finds nothing.
    poster.instance_variable_set(:@probe_sha256, "q" * 64)
    refute poster.send(:post_cached_verdict, SHA, "")
    poster.instance_variable_set(:@probe_sha256, "p" * 64)
    poster.instance_variable_set(:@fake_toolchain, "u" * 64)
    refute poster.send(:post_cached_verdict, SHA, "")
    poster.instance_variable_set(:@fake_toolchain, nil)
    poster.instance_variable_set(:@fake_machine, "Mac14,3 / Apple M2 / 8 / 8589934592")
    refute poster.send(:post_cached_verdict, SHA, "")
    poster.instance_variable_set(:@fake_machine, nil)
    poster.instance_variable_set(:@baseline_sha256, "c" * 64)
    refute poster.send(:post_cached_verdict, SHA, "")
  end

  def test_main_neither_caches_nor_takes_a_cached_verdict
    poster = new_poster
    poster.define_singleton_method(:toolchain_id) { "t" * 64 }
    poster.define_singleton_method(:machine_class) { "Mac16,10 / Apple M4 / 10 / 17179869184" }
    poster.instance_variable_set(:@probe_sha256, "p" * 64)
    poster.instance_variable_set(:@every_row_needed, true)
    poster.send(:cache_verdict, SHA, "failure", "tap-latency lane: FAIL 1")
    refute File.exist?(poster.send(:verdict_cache_path)), "main writes no cached verdict"
    poster.instance_variable_set(:@every_row_needed, nil)
    poster.send(:cache_verdict, SHA, "failure", "tap-latency lane: FAIL 1")
    poster.instance_variable_set(:@every_row_needed, true)
    poster.define_singleton_method(:post_status) { |*_arguments| raise "main posted a cached verdict" }
    refute poster.send(:post_cached_verdict, SHA, "")
  end

  def test_a_baseline_hash_names_the_resolved_copy_or_the_hosts_file
    poster = new_poster
    checkout = File.join(@work, "checkout")
    poster.instance_variable_set(:@checkout_dir, checkout)
    assert_nil poster.send(:baseline_sha256)
    own = File.join(checkout, poster.send(:host_baseline_path))
    FileUtils.mkdir_p(File.dirname(own))
    File.write(own, "own baseline")
    assert_equal Digest::SHA256.hexdigest("own baseline"), poster.send(:baseline_sha256)
    copy = File.join(@work, "copy.json")
    File.write(copy, "main baseline")
    poster.instance_variable_set(:@baseline_override, copy)
    assert_equal Digest::SHA256.hexdigest("main baseline"), poster.send(:baseline_sha256)
  end

  def test_a_cached_verdict_keeps_the_gate_files_note
    poster = new_poster
    checkout = File.join(@work, "checkout")
    statuses = []
    poster.define_singleton_method(:already_reported?) { |_sha| false }
    poster.define_singleton_method(:list_of_changed_paths) { |_candidate| ["spec/native_macos/latency/thresholds.yml"] }
    poster.define_singleton_method(:lane_waits_for_unpausable_job) { false }
    poster.define_singleton_method(:toolchain_id) { "f" * 64 }
    poster.define_singleton_method(:start_run) { |label| @run_id = label; @checkout_dir = checkout }
    poster.define_singleton_method(:finish_run) { @run_id = nil }
    poster.define_singleton_method(:prepare_checkout) do |_sha, fetch: true|
      FileUtils.mkdir_p(File.join(checkout, "spec/native_macos/latency"))
      File.write(File.join(checkout, "spec/native_macos/latency/thresholds.yml"), "rows: {}\n")
    end
    poster.define_singleton_method(:resolve_baseline) { |_paths| [nil, "baseline.json"] }
    poster.define_singleton_method(:claim) { |_sha| true }
    poster.define_singleton_method(:select_rows) { |_sha, _candidate, _paths| TapLatencyRowSelection.new(nil, head: nil, base: nil).perform }
    poster.define_singleton_method(:prepare_probe) { |_sha| nil }
    poster.define_singleton_method(:post_cached_verdict) { |_sha, note| statuses << note; true }
    poster.define_singleton_method(:post_status) { |*_arguments| nil }
    poster.send(:check_and_report, { sha: SHA, pull_number: 7, base_ref: "main" })
    assert_equal [CheckTapLatencyForOpenBranches::GATE_FILES_NOTE], statuses
  end

  def test_only_the_measured_section_holds_the_whole_mac
    poster = new_poster
    dir = Dir.mktmpdir
    poster.instance_variable_set(:@checkout_dir, dir)
    poster.instance_variable_set(:@lane_tmp, dir)
    poster.instance_variable_set(:@lane_output, dir)
    poster.instance_variable_set(:@cache_dir, dir)
    poster.instance_variable_set(:@sandbox_profile, File.join(dir, "lane.sb"))
    poster.instance_variable_set(:@run_id, "aaaaaaaaaaaa-1")
    poster.instance_variable_set(:@lane_rows, %w[press rerender effect_05_marquee])
    # The lane's target comes from the commit's Makefile (this tree's).
    repo = File.join(dir, "repo")
    FileUtils.mkdir_p(repo)
    File.write(File.join(repo, "Makefile"), File.read(File.join(REPO_ROOT, "Makefile")))
    system("git", "-C", repo, "init", "-q", out: File::NULL, exception: true)
    system("git", "-C", repo, "add", "Makefile", out: File::NULL, exception: true)
    system("git", "-C", repo, "-c", "user.name=t", "-c", "user.email=t@example.invalid", "commit", "-q", "-m", "m", out: File::NULL, exception: true)
    poster.instance_variable_set(:@repo_dir, repo)
    commit = Open3.capture2("git", "-C", repo, "rev-parse", "HEAD").first.strip
    poster.define_singleton_method(:measure_target) { |sha| super(sha == SHA ? commit : sha) }
    build = poster.send(:build_command, SHA)
    measure = poster.send(:lane_command, SHA)
    assert_includes measure, CheckTapLatencyForOpenBranches::MEASURE_TARGET
    refute_includes measure, "test-latency-macos", "the measured section runs no unit tests"
    if build.first.end_with?("cluster-pool")
      refute_includes build, "--whole-mac"
      assert_includes measure, "--whole-mac"
    end
    assert_includes build.last, "make -C #{dir} #{CheckTapLatencyForOpenBranches::PROBE_TARGET}"
    assert_includes build.last, "PROBE_LIST_EFFECT_ROWS=1"
    # A failed build or unit test fails the job: only the listing step may fail.
    sh = build.last
    _out, status = Open3.capture2e("/bin/sh", "-c", sh.sub(/\Amake .*? && /, "false && "))
    refute status.success?, "a failed build must fail the build job"
    assert_includes measure, "-o"
    assert_equal CheckTapLatencyForOpenBranches::PROBE_TARGET, measure[measure.index("-o") + 1]
    assert_includes measure, "LATENCY_FLAGS=--only press,rerender,effect_05_marquee"
  ensure
    FileUtils.rm_rf(dir) if dir
  end

  # The target comes from the commit's Makefile, never from the checkout: a
  # committed symlink is not followed, and the checkout cannot disagree.
  def test_a_makefile_older_than_the_measure_target_runs_test_latency_macos
    poster = new_poster
    dir = Dir.mktmpdir
    repo = File.join(dir, "repo")
    checkout = File.join(dir, "checkout")
    FileUtils.mkdir_p([repo, checkout])
    git = ["git", "-C", repo]
    system(*git, "init", "-q", out: File::NULL, exception: true)
    commit = lambda do |makefile|
      File.delete(File.join(repo, "Makefile")) if File.symlink?(File.join(repo, "Makefile")) || File.file?(File.join(repo, "Makefile"))
      makefile.call(File.join(repo, "Makefile"))
      system(*git, "add", "-A", out: File::NULL, exception: true)
      system(*git, "-c", "user.name=t", "-c", "user.email=t@example.invalid", "commit", "-q", "-m", "m", out: File::NULL, exception: true)
      Open3.capture2(*git, "rev-parse", "HEAD").first.strip
    end
    older = commit.call(->(file) { File.write(file, "test-latency-macos: $(LATENCY_PROBE)\n\techo lane\n") })
    commented = commit.call(->(file) { File.write(file, "# measure-latency-macos: in a comment only\ntest-latency-macos:\n") })
    newer = commit.call(->(file) { File.write(file, "measure-latency-macos: $(LATENCY_PROBE)\n\techo lane\n") })
    File.write(File.join(dir, "outside"), "measure-latency-macos: $(LATENCY_PROBE)\n")
    linked = commit.call(->(file) { File.symlink(File.join(dir, "outside"), file) })
    poster.instance_variable_set(:@repo_dir, repo)
    # The checkout says the newer target; only the commit counts.
    File.write(File.join(checkout, "Makefile"), "measure-latency-macos: $(LATENCY_PROBE)\n")
    poster.instance_variable_set(:@checkout_dir, checkout)
    assert_equal "test-latency-macos", poster.send(:measure_target, older)
    assert_equal "test-latency-macos", poster.send(:measure_target, commented)
    assert_equal CheckTapLatencyForOpenBranches::MEASURE_TARGET, poster.send(:measure_target, newer)
    assert_equal "test-latency-macos", poster.send(:measure_target, linked), "a symlinked Makefile is not followed"
  ensure
    FileUtils.rm_rf(dir) if dir
  end

  # A dry run (make -n) only prints the recipe: the measure target runs the
  # lane and neither unit-test file, with the variables the poster passes.
  def test_the_measure_target_runs_only_the_lane
    output, status = Open3.capture2e("make", "-n", "-C", REPO_ROOT, "-o", CheckTapLatencyForOpenBranches::PROBE_TARGET,
                                     CheckTapLatencyForOpenBranches::MEASURE_TARGET, "LATENCY_OUT=/nonexistent/out",
                                     "LATENCY_BASELINE=/nonexistent/baseline.json", "LATENCY_FLAGS=--only press")
    assert status.success?, output
    commands = output.lines.map(&:strip).reject { |line| line.empty? || line.start_with?("make") }
    assert_equal 1, commands.size, output
    assert_includes commands.first, "run_tap_latency_lane.rb --probe build/latency-macos/tap_latency_probe --out /nonexistent/out " \
                                    "--baseline /nonexistent/baseline.json --only press"
    refute_match(/_test\.rb/, output)
  end

  def test_a_kept_probe_is_keyed_by_commit_and_toolchain_and_checked_by_hash
    poster = new_poster
    poster.define_singleton_method(:toolchain_id) { "t" * 64 }
    kept = poster.send(:kept_probe_dir, SHA)
    assert_equal File.join(@work, "probes.noindex", "#{SHA}-#{"t" * 16}"), kept
    FileUtils.mkdir_p(kept)
    File.write(File.join(kept, "tap_latency_probe"), "probe bytes")
    File.write(File.join(kept, "probe.sha256"), Digest::SHA256.hexdigest("probe bytes") + "\n")
    File.write(File.join(kept, "effect_rows.json"), JSON.generate(listing))
    target = File.join(@work, "checkout", CheckTapLatencyForOpenBranches::PROBE_TARGET)
    assert poster.send(:restore_kept_probe, kept, target)
    assert_equal "probe bytes", File.read(target)
    assert_equal listing, poster.instance_variable_get(:@effect_row_listing)
    File.write(File.join(kept, "tap_latency_probe"), "changed bytes")
    refute poster.send(:restore_kept_probe, kept, target)
    refute File.exist?(kept), "a kept probe that no longer matches its hash is removed"
  end

  def test_a_probe_changed_in_the_shared_checkout_fails_the_run_before_the_measured_job
    poster = new_poster
    checkout = File.join(@work, "checkout")
    target = File.join(checkout, CheckTapLatencyForOpenBranches::PROBE_TARGET)
    FileUtils.mkdir_p(File.dirname(target))
    File.write(target, "probe bytes")
    poster.instance_variable_set(:@checkout_dir, checkout)
    poster.instance_variable_set(:@probe_sha256, Digest::SHA256.hexdigest("probe bytes"))
    poster.instance_variable_set(:@lane_deadline_seconds, 60)
    measured = []
    poster.define_singleton_method(:sweep_lane_processes) { [] }
    poster.define_singleton_method(:lane_command) { |_sha| ["/usr/bin/true"] }
    poster.define_singleton_method(:lane_environment) { |_sha| {} }
    poster.define_singleton_method(:capture_lane) do |*_arguments, **_options|
      measured << true
      ["tap-latency lane: PASS\n", Struct.new(:success?).new(true)]
    end
    assert_equal "success", poster.send(:run_lane, SHA).first
    assert_equal 1, measured.size
    # A process left from an earlier run of this commit rewrote the probe.
    File.write(target, "rewritten bytes")
    state, verdict, = poster.send(:run_lane, SHA)
    assert_equal "error", state
    assert_includes verdict, "the probe in the checkout changed before the measured job"
    assert_equal 1, measured.size, "the measured job did not run"
    File.delete(target)
    state, verdict, = poster.send(:run_lane, SHA)
    assert_equal "error", state
    assert_includes verdict, "the probe is missing from the checkout"
    assert_equal 1, measured.size
  end

  def test_the_sandbox_proof_covers_the_kept_probes_and_another_commits_checkout
    poster = new_poster
    poster.define_singleton_method(:darwin_user_dir) { |_name| File.join(@work_dir, "user-cache") }
    lanes = poster.instance_variable_get(:@lanes_dir)
    other_checkout = File.join(lanes, "checkout-other-abcd")
    list = poster.send(:list_of_unwritable_canaries, File.join(lanes, "other-1"), other_checkout)
    assert_includes list, File.join(@work, "probes.noindex", "canary")
    assert_includes list, File.join(other_checkout, "checkout", "canary")
    assert_includes list, File.join(lanes, "other-1", "checkout", "canary")
  end

  def test_the_week_report_splits_failure_rates_by_row_set_and_names_main_regressions
    poster = new_poster
    poster.instance_variable_set(:@week_report, true)
    now = Time.now.utc.iso8601
    state = File.join(@work, "state")
    # An older record still says held_seconds; a newer one measured_seconds.
    File.write(File.join(state, "lane_runs.jsonl"), [{ "at" => now, "sha" => "1" * 40, "held_seconds" => 1800, "state" => "success" },
                                                    { "at" => now, "sha" => "2" * 40, "measured_seconds" => 900, "state" => "failure" }].map { |record| JSON.generate(record) }.join("\n") + "\n")
    # Main's single-run verdict (no pull) is not a 2-of-3 verdict.
    File.write(File.join(state, "lane_verdicts.jsonl"), [{ "at" => now, "pull" => 7, "row_set" => "every", "state" => "failure" },
                                                        { "at" => now, "pull" => nil, "row_set" => "every", "state" => "success" },
                                                        { "at" => now, "pull" => 8, "row_set" => "core+2", "state" => "success" },
                                                        { "at" => now, "pull" => 9, "row_set" => "core+0", "state" => "failure" }].map { |record| JSON.generate(record) }.join("\n") + "\n")
    File.write(File.join(state, "effect_regressions_on_main.jsonl"), JSON.generate("at" => now, "sha" => SHA, "row" => "effect_05_marquee",
                                                                                     "gate" => "effect_05_marquee / stall_count") + "\n")
    output, _error = capture_io { poster.send(:print_week_report) }
    assert_includes output, "#{now[0, 10]}: 0.8 h, 2 runs"
    assert_includes output, "every row: 100.0% (1 of 1)"
    assert_includes output, "core rows + changed effect rows: 50.0% (1 of 2)"
    assert_includes output, "effect_05_marquee / stall_count"
  end

  def test_the_week_report_counts_each_superseded_lane_once_and_names_measured_hours
    poster = new_poster
    now = Time.now.utc.iso8601
    state = File.join(@work, "state")
    File.write(File.join(state, "lane_runs.jsonl"), [{ "at" => now, "sha" => "1" * 40, "measured_seconds" => 600, "state" => "superseded" },
                                                    { "at" => now, "sha" => "2" * 40, "measured_seconds" => 600, "state" => "success" }].map { |record| JSON.generate(record) }.join("\n") + "\n")
    File.write(File.join(state, "lane_verdicts.jsonl"), [{ "at" => now, "sha" => "1" * 40, "pull" => 7, "row_set" => "every", "state" => "superseded" },
                                                        { "at" => now, "sha" => "3" * 40, "pull" => 8, "row_set" => "every", "state" => "superseded" }].map { |record| JSON.generate(record) }.join("\n") + "\n")
    output, _error = capture_io { poster.send(:print_week_report) }
    assert_includes output, "superseded and stopped: 2"
    assert_includes output, "measured hours per day"
    assert_includes output, "2-of-3 failure rate of pull requests"
  end

  def test_an_effect_regression_that_recurs_on_main_is_noted_again
    poster = new_poster
    gate = "effect_05_marquee / stall_count"
    main = { pull_number: nil }
    record = lambda do |sha, failing|
      runs = [{ failing: failing }]
      poster.send(:record_lane_verdict, sha, main, failing.empty? ? "success" : "failure", runs)
      poster.send(:note_effect_regressions_on_main, sha, runs)
    end
    record.call("1" * 40, [gate])
    record.call("2" * 40, [gate])          # still failing: not new
    record.call("3" * 40, [])              # fixed
    # A pull request's verdict between main's two does not count as main's.
    poster.send(:record_lane_verdict, "4" * 40, { pull_number: 7 }, "success", [{ failing: [] }])
    record.call("5" * 40, [gate])          # regressed again
    lines = File.readlines(File.join(@work, "state", "effect_regressions_on_main.jsonl")).map { |line| JSON.parse(line) }
    assert_equal ["1" * 40, "5" * 40], lines.map { |entry| entry["sha"] }
    assert_equal [gate, gate], lines.map { |entry| entry["gate"] }
  end

  def test_an_effect_gate_failing_on_main_is_noted_once
    poster = new_poster
    runs = [{ failing: ["effect_05_marquee / stall_count", "press / pressed_p95_ms"] }]
    poster.send(:note_effect_regressions_on_main, SHA, runs)
    poster.send(:note_effect_regressions_on_main, "c" * 40, runs)
    lines = File.readlines(File.join(@work, "state", "effect_regressions_on_main.jsonl"))
    assert_equal 1, lines.size
    assert_equal "effect_05_marquee / stall_count", JSON.parse(lines.first)["gate"]
  end

  private

  def stub_const(name, value)
    old = CheckTapLatencyForOpenBranches.const_get(name)
    CheckTapLatencyForOpenBranches.send(:remove_const, name)
    CheckTapLatencyForOpenBranches.const_set(name, value)
    yield
  ensure
    CheckTapLatencyForOpenBranches.send(:remove_const, name)
    CheckTapLatencyForOpenBranches.const_set(name, old)
  end
end
