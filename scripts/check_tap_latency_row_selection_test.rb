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

  def test_readme_test_files_and_row_seconds_change_no_row_and_need_no_lane
    paths = ["spec/native_macos/latency/README.md", "spec/native_macos/latency/tap_latency_analysis_test.rb",
             "spec/native_macos/latency/effect_rows_test.rb", "spec/native_macos/latency/row_seconds.json"]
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

  def test_main_does_not_take_a_pull_requests_verdict_on_fewer_rows
    poster = new_poster
    narrowed = { "context" => CheckTapLatencyForOpenBranches::CONTEXT, "state" => "success",
                 "description" => "m4-mini-02: tap-latency lane: PASS (90 gates) (core rows + 2 effect rows)" }
    poster.define_singleton_method(:github_get) { |_path| { "statuses" => [narrowed] } }
    assert poster.send(:already_reported?, SHA), "a pull request head keeps its own narrowed verdict"
    poster.instance_variable_set(:@every_row_needed, true)
    refute poster.send(:already_reported?, SHA), "main needs its own verdict on every row"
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

  def test_cache_keys_name_commit_probe_rows_toolchain_and_machine_class
    poster = new_poster
    poster.define_singleton_method(:toolchain_id) { @fake_toolchain || "t" * 64 }
    poster.define_singleton_method(:machine_class) { @fake_machine || "Mac16,10 / Apple M4 / 10 / 17179869184" }
    poster.instance_variable_set(:@probe_sha256, "p" * 64)
    full = poster.send(:verdict_cache_key, SHA)
    assert_equal ["sharded", SHA, "p" * 64, "every-row", "t" * 64, "Mac16,10 / Apple M4 / 10 / 17179869184"].join("|"), full
    # The app's hash has its own place, after the probe's.
    poster.instance_variable_set(:@pet_sha256, "a" * 64)
    assert_equal ["sharded", SHA, "p" * 64, "a" * 64, "every-row", "t" * 64, "Mac16,10 / Apple M4 / 10 / 17179869184"].join("|"), poster.send(:verdict_cache_key, SHA)
    poster.instance_variable_set(:@pet_sha256, nil)
    poster.instance_variable_set(:@row_selection, select(["src/ui/views/marquee.cr"]))
    poster.instance_variable_set(:@lane_rows, %w[press rerender effect_05_marquee])
    narrowed = poster.send(:verdict_cache_key, SHA)
    refute_equal full, narrowed
    poster.send(:cache_verdict, SHA, "success", "tap-latency lane: PASS")
    # The same commit on every row (main) finds no cached verdict.
    poster.instance_variable_set(:@lane_rows, nil)
    refute poster.send(:post_cached_verdict, SHA, "")
    poster.instance_variable_set(:@lane_rows, %w[press rerender effect_05_marquee])
    statuses = []
    poster.define_singleton_method(:post_status) { |sha, state, description, note = ""| statuses << [sha, state, description, note] }
    assert poster.send(:post_cached_verdict, SHA, " (core rows + 1 effect row)")
    assert_equal ["success", "tap-latency lane: PASS (cached)", " (core rows + 1 effect row)"], statuses.last[1..3]
    # Another probe, toolchain or kind of Mac finds nothing.
    poster.instance_variable_set(:@probe_sha256, "q" * 64)
    refute poster.send(:post_cached_verdict, SHA, "")
    poster.instance_variable_set(:@probe_sha256, "p" * 64)
    poster.instance_variable_set(:@fake_toolchain, "u" * 64)
    refute poster.send(:post_cached_verdict, SHA, "")
    poster.instance_variable_set(:@fake_toolchain, nil)
    poster.instance_variable_set(:@fake_machine, "Mac14,3 / Apple M2 / 8 / 8589934592")
    refute poster.send(:post_cached_verdict, SHA, "")
  end

  # A poster from before the shards kept the verdict of a lane that may have
  # lost the Mac, under a key without "sharded".
  def test_a_verdict_cached_before_the_shards_is_not_found
    poster = new_poster
    poster.define_singleton_method(:toolchain_id) { "t" * 64 }
    poster.define_singleton_method(:machine_class) { "mini" }
    poster.instance_variable_set(:@probe_sha256, "p" * 64)
    old_key = [SHA, "p" * 64, "every-row", "t" * 64, "mini"].join("|")
    verdict = { "state" => "success", "verdict" => "tap-latency lane: PASS", "at" => Time.now.utc.iso8601 }
    File.write(poster.send(:verdict_cache_path), JSON.generate(old_key => verdict))
    poster.define_singleton_method(:post_status) { |*_arguments| nil }
    refute poster.send(:post_cached_verdict, SHA, "")
    File.write(poster.send(:verdict_cache_path), JSON.generate("sharded|#{old_key}" => verdict))
    assert poster.send(:post_cached_verdict, SHA, "")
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
    poster.instance_variable_set(:@shard, TapLatencyShardPlan::Shard.new(1, %w[press rerender effect_05_marquee], 87.7))
    poster.instance_variable_set(:@shard_count, 2)
    poster.define_singleton_method(:lane_pool_path) { "/stand-in/cluster-pool" }
    build = poster.send(:build_command, SHA)
    measure = poster.send(:lane_command, SHA)
    assert_equal ["/stand-in/cluster-pool", "run"], build.first(2)
    assert_equal ["/stand-in/cluster-pool", "run"], measure.first(2)
    refute_includes build, "--whole-mac"
    assert_includes measure, "--whole-mac"
    assert_includes build.last, "make -C #{dir} #{CheckTapLatencyForOpenBranches::PROBE_TARGET}"
    assert_includes build.last, "PROBE_LIST_EFFECT_ROWS=1"
    # A failed build or unit test fails the job: only the listing step may fail.
    sh = build.last
    _out, status = Open3.capture2e("/bin/sh", "-c", sh.sub(/\Amake .*? && /, "false && "))
    refute status.success?, "a failed build must fail the build job"
    assert_includes measure, "-o"
    assert_equal CheckTapLatencyForOpenBranches::PROBE_TARGET, measure[measure.index("-o") + 1]
    assert_includes measure, "LATENCY_FLAGS=--only press,rerender,effect_05_marquee --shard 1/2"
  ensure
    FileUtils.rm_rf(dir) if dir
  end

  APP_FILES = { "Contents/Info.plist" => "plist", "Contents/MacOS/PetTracker" => "app", "Contents/Resources/pip.svg" => "<svg/>" }.freeze

  def fresh_checkout(poster, name, pet_lane: true)
    checkout = File.join(@work, name)
    lane = File.join(checkout, "spec/native_macos/latency")
    FileUtils.mkdir_p(lane)
    File.write(File.join(lane, "pet_tracker_latency.rb"), "") if pet_lane
    poster.instance_variable_set(:@checkout_dir, checkout)
    poster.instance_variable_set(:@lane_tmp, checkout)
    checkout
  end

  def files_of(app)
    Dir.glob(File.join(app, "**", "*")).select { |path| File.file?(path) }.map { |path| [path.delete_prefix("#{app}/"), File.read(path)] }.to_h
  end

  # A poster whose build job writes the probe, the lane's rows and, for a
  # tree with the Pet Tracker lane, the app.
  def poster_that_builds
    poster = new_poster
    poster.define_singleton_method(:toolchain_id) { "t" * 64 }
    poster.define_singleton_method(:machine_class) { "mini" }
    poster.define_singleton_method(:post_status) { |*_arguments| nil }
    poster.define_singleton_method(:lane_environment) { |_sha| {} }
    poster.define_singleton_method(:build_command) { |_sha| [] }
    builds = []
    poster.define_singleton_method(:capture_lane) do |*_arguments, **_options|
      builds << @checkout_dir
      target = File.join(@checkout_dir, CheckTapLatencyForOpenBranches::PROBE_TARGET)
      FileUtils.mkdir_p(File.dirname(target))
      File.write(target, "probe")
      File.write(lane_rows_path, JSON.generate([{ "name" => "pet_tracker" }, { "name" => "press" }]))
      if File.file?(File.join(@checkout_dir, "spec/native_macos/latency/pet_tracker_latency.rb"))
        APP_FILES.each do |name, text|
          file = File.join(File.dirname(target), "pet/PetTracker.app", name)
          FileUtils.mkdir_p(File.dirname(file))
          File.write(file, text)
        end
      end
      ["", Struct.new(:success?).new(true)]
    end
    [poster, builds]
  end

  # Every shard has a fresh checkout. One build serves them all: the app that
  # reaches the second shard is the built one, byte for byte.
  def test_a_later_shard_gets_the_kept_app_and_the_cache_key_names_it
    poster, builds = poster_that_builds
    first = fresh_checkout(poster, "shard1")
    assert_nil poster.send(:prepare_probe, SHA)
    digest = Digest::SHA256.hexdigest(APP_FILES.sort.map { |name, text| "/#{name}\0#{Digest::SHA256.hexdigest(text)}" }.join("\n"))
    kept = poster.send(:kept_probe_dir, SHA)
    assert_equal digest, File.read(File.join(kept, "pet.sha256"))
    key = ["sharded", SHA, Digest::SHA256.hexdigest("probe"), digest, "every-row", "t" * 64, "mini"].join("|")
    assert_equal key, poster.send(:verdict_cache_key, SHA)
    second = fresh_checkout(poster, "shard2")
    poster.instance_variable_set(:@pet_sha256, nil)
    assert_nil poster.send(:prepare_probe, SHA)
    assert_equal [first], builds, "the second shard builds nothing"
    app = File.join(second, "build/latency-macos/pet/PetTracker.app")
    assert_equal APP_FILES, files_of(app)
    assert File.executable?(File.join(app, "Contents/MacOS/PetTracker"))
    assert_equal key, poster.send(:verdict_cache_key, SHA)
    assert_equal %w[pet_tracker press], poster.instance_variable_get(:@lane_row_listing).map { |row| row["name"] }
  end

  def test_a_tree_without_the_pet_tracker_lane_needs_no_app
    poster, builds = poster_that_builds
    fresh_checkout(poster, "shard1", pet_lane: false)
    assert_nil poster.send(:prepare_probe, SHA)
    second = fresh_checkout(poster, "shard2", pet_lane: false)
    assert_nil poster.send(:prepare_probe, SHA)
    assert_equal 1, builds.size
    refute File.exist?(File.join(second, "build/latency-macos/pet"))
    assert_equal ["sharded", SHA, Digest::SHA256.hexdigest("probe"), "every-row", "t" * 64, "mini"].join("|"), poster.send(:verdict_cache_key, SHA)
  end

  # A kept app that is gone, incomplete or changed is never measured: the
  # shard's checkout stays without it, and the probe and app are built again.
  def test_a_missing_or_changed_kept_app_is_built_again
    changes = {
      "no hash" => ->(kept) { FileUtils.rm(File.join(kept, "pet.sha256")) },
      "no app" => ->(kept) { FileUtils.rm_rf(File.join(kept, "PetTracker.app")) },
      "no executable" => ->(kept) { FileUtils.rm(File.join(kept, "PetTracker.app/Contents/MacOS/PetTracker")) },
      "a changed resource" => ->(kept) { File.write(File.join(kept, "PetTracker.app/Contents/Resources/pip.svg"), "<svg />") },
      "a file more" => ->(kept) { File.write(File.join(kept, "PetTracker.app/Contents/Resources/new.svg"), "") },
      "another hash" => ->(kept) { File.write(File.join(kept, "pet.sha256"), "0" * 64) },
    }
    changes.each do |name, change|
      poster, builds = poster_that_builds
      fresh_checkout(poster, "shard1")
      assert_nil poster.send(:prepare_probe, SHA)
      kept = poster.send(:kept_probe_dir, SHA)
      change.call(kept)
      second = fresh_checkout(poster, "shard2")
      target = File.join(second, CheckTapLatencyForOpenBranches::PROBE_TARGET)
      assert_equal false, poster.send(:restore_kept_probe, kept, target), name
      refute File.exist?(File.join(second, "build")), "#{name}: nothing is copied"
      assert_equal name == "no hash", File.exist?(kept), name
      logged = File.readlines(File.join(@work, "logs", "status_check.log")).last
      assert_equal name != "no hash", logged.end_with?(" #{kept}: the kept Pet Tracker no longer matches its hash; building again\n"), name
      assert_nil poster.send(:prepare_probe, SHA)
      assert_equal 2, builds.size, name
      assert_equal true, poster.send(:restore_kept_probe, kept, target), name
      FileUtils.rm_rf(@work)
    end
  end

  def test_kept_pet_tracker_requires_the_executable_and_unchanged_resources
    poster = new_poster
    kept = File.join(@work, "kept")
    checkout = File.join(@work, "checkout")
    target = File.join(checkout, CheckTapLatencyForOpenBranches::PROBE_TARGET)
    row = File.join(checkout, "spec/native_macos/latency/pet_tracker_latency.rb")
    FileUtils.mkdir_p(File.dirname(row))
    File.write(row, "enabled")
    directory = File.join(kept, "PetTracker.app")
    executable = File.join(directory, "Contents/MacOS/PetTracker")
    FileUtils.mkdir_p(File.dirname(executable))
    File.write(File.join(kept, "tap_latency_probe"), "probe")
    File.write(File.join(kept, "probe.sha256"), Digest::SHA256.hexdigest("probe"))
    File.write(File.join(kept, "lane_rows.json"), JSON.generate([{ "name" => "pet_tracker" }]))
    refute poster.send(:restore_kept_probe, kept, target)
    File.write(executable, "app")
    FileUtils.chmod(0o644, executable)
    resource = File.join(directory, "Contents/Info.plist")
    File.write(resource, "v1")
    File.write(File.join(kept, "pet.sha256"), poster.send(:pet_bundle_digest, directory))
    assert poster.send(:restore_kept_probe, kept, target)
    assert File.executable?(File.join(File.dirname(target), "pet/PetTracker.app/Contents/MacOS/PetTracker"))
    poster.define_singleton_method(:toolchain_id) { "t" * 64 }
    poster.define_singleton_method(:machine_class) { "mini" }
    key = poster.send(:verdict_cache_key, SHA)
    File.write(resource, "v2")
    refute poster.send(:restore_kept_probe, kept, target)
    refute File.exist?(kept)
    FileUtils.mkdir_p(File.dirname(executable))
    File.write(executable, "app")
    File.write(resource, "v2")
    File.write(File.join(kept, "tap_latency_probe"), "probe")
    File.write(File.join(kept, "probe.sha256"), Digest::SHA256.hexdigest("probe"))
    File.write(File.join(kept, "lane_rows.json"), JSON.generate([{ "name" => "pet_tracker" }]))
    File.write(File.join(kept, "pet.sha256"), poster.send(:pet_bundle_digest, directory))
    assert poster.send(:restore_kept_probe, kept, target)
    refute_equal key, poster.send(:verdict_cache_key, SHA)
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
    refute poster.send(:restore_kept_probe, kept, File.join(@work, "checkout", CheckTapLatencyForOpenBranches::PROBE_TARGET)), "a probe kept without the row list is built again"
    File.write(File.join(kept, "lane_rows.json"), JSON.generate([{ "name" => "press" }]))
    target = File.join(@work, "checkout", CheckTapLatencyForOpenBranches::PROBE_TARGET)
    assert poster.send(:restore_kept_probe, kept, target)
    assert_equal "probe bytes", File.read(target)
    assert_equal listing, poster.instance_variable_get(:@effect_row_listing)
    File.write(File.join(kept, "tap_latency_probe"), "changed bytes")
    refute poster.send(:restore_kept_probe, kept, target)
    refute File.exist?(kept), "a kept probe that no longer matches its hash is removed"
  end

  def test_the_week_report_splits_failure_rates_by_row_set_and_names_main_regressions
    poster = new_poster
    poster.instance_variable_set(:@week_report, true)
    now = Time.now.utc.iso8601
    state = File.join(@work, "state")
    File.write(File.join(state, "lane_runs.jsonl"), [{ "at" => now, "held_seconds" => 1800, "state" => "success" },
                                                    { "at" => now, "held_seconds" => 900, "state" => "failure" }].map { |record| JSON.generate(record) }.join("\n") + "\n")
    File.write(File.join(state, "lane_verdicts.jsonl"), [{ "at" => now, "row_set" => "every", "state" => "failure" },
                                                        { "at" => now, "row_set" => "core+2", "state" => "success" },
                                                        { "at" => now, "row_set" => "core+0", "state" => "failure" }].map { |record| JSON.generate(record) }.join("\n") + "\n")
    File.write(File.join(state, "effect_regressions_on_main.jsonl"), JSON.generate("at" => now, "sha" => SHA, "row" => "effect_05_marquee",
                                                                                     "gate" => "effect_05_marquee / stall_count") + "\n")
    output, _error = capture_io { poster.send(:print_week_report) }
    assert_includes output, "#{now[0, 10]}: 0.8 h, 2 runs"
    assert_includes output, "every row: 100.0% (1 of 1)"
    assert_includes output, "core rows + changed effect rows: 50.0% (1 of 2)"
    assert_includes output, "effect_05_marquee / stall_count"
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
