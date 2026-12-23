# Unit tests for rows broken on main (Seth's ruling of 2026-12-02, pick A): a
# row with an open investigation fails a pull request only when the pull
# request changes the row or makes it worse. Standard library only:
#
#   /usr/bin/ruby scripts/check_tap_latency_broken_on_main_test.rb
require "minitest/autorun"
require "tmpdir"
require_relative "check_tap_latency_for_open_branches"

class CheckTapLatencyBrokenOnMainTest < Minitest::Test
  ROW = "effect_80_toast_close"
  GATE = "pressed_within_16ms_percent"
  TOAST_SOURCE = "swift/AssetPipelineSwiftKit/Sources/AssetPipelineSwiftKit/AppKitLeaves/AppKitToast.swift"
  RULES = { "sources" => { ROW => [TOAST_SOURCE, "src/ui/views/snackbar.cr"], "press" => ["src/ui/views/button.cr"] },
            "higher_is_better" => [GATE] }.freeze
  PASS = "tap-latency lane: PASS (10 gates; 0 known failures held at baseline)"

  def setup
    @work = Dir.mktmpdir
    @poster = CheckTapLatencyForOpenBranches.new(["--work", @work])
    @poster.define_singleton_method(:log) { |_message| nil }
    FileUtils.mkdir_p(%w[logs state investigations].map { |name| File.join(@work, name) })
    @count = 0
  end

  def teardown
    FileUtils.rm_rf(@work)
  end

  def next_sha
    @count += 1
    format("%040x", @count)
  end

  def pardon_line(row, value, gate = GATE)
    "pardoned: #{row} / #{gate}: #{value} in the first run, one event over; 100 in the re-run\n"
  end

  def output(lines, verdict = PASS)
    "#{lines.join}rows run: press,#{ROW}\n#{verdict}\n"
  end

  # One lane run; its log is written as run_lane writes it.
  def judge(pull_number, lines, verdict: PASS, state: "success", paths: ["src/ui/views/accordion.cr"], rules: RULES)
    sha = next_sha
    text = output(lines, verdict)
    File.write(File.join(@work, "logs", "#{sha}.lane.log"), text)
    @poster.send(:apply_pardon_history, sha, pull_number, state, verdict, text, list_of_changed_paths: paths, lane_rules: rules)
  end

  def investigations
    JSON.parse(File.read(File.join(@work, "state", "investigations.json")))
  end

  def note
    File.read(File.join(@work, "investigations", "#{ROW}.md"))
  end

  # Three pardoned runs of main (99, 98, 99): the third opens the investigation.
  def open_on_main
    judge(nil, [pardon_line(ROW, 99.0)])
    judge(nil, [pardon_line(ROW, 98.0)])
    state, _verdict = judge(nil, [pardon_line(ROW, 99.0)])
    assert_equal "failure", state
  end

  def test_opening_records_the_values_of_the_window_s_pardoned_runs
    open_on_main
    runs = investigations.fetch(ROW).fetch("runs")
    assert_equal [[99.0], [98.0], [99.0]], runs.map { |run| run["values"][GATE] }
    assert_equal 0, investigations.fetch(ROW).fetch("note_offset")
  end

  def test_a_pull_request_that_neither_changes_nor_worsens_the_row_passes_and_reports_it
    open_on_main
    state, verdict, tracked = judge(84, [pardon_line(ROW, 99.0)])
    assert_equal "success", state
    assert_includes verdict, "broken on main, tracked: #{ROW}"
    assert_equal [ROW], tracked.map { |judged| judged[:row] }
    assert_includes note, "tracked at #{format("%040x", @count)} (pull 84), not failing it"
  end

  def test_a_pull_request_that_touches_the_row_s_sources_still_fails
    open_on_main
    state, verdict, tracked = judge(84, [pardon_line(ROW, 99.0)], paths: [TOAST_SOURCE])
    assert_equal "failure", state
    assert_includes verdict, "#{ROW} pardoned in 4 of its last 4 runs"
    assert_empty tracked
  end

  def test_a_pull_request_that_makes_the_row_worse_still_fails
    open_on_main
    state, verdict, = judge(84, [pardon_line(ROW, 97.0)])
    assert_equal "failure", state
    assert_includes verdict, "worse than on main: #{ROW} #{GATE} 97 (worst on main 98)"
    assert_includes note, "worse at #{format("%040x", @count)} (pull 84); the pull request fails"
  end

  def test_main_still_fails_and_its_pardon_joins_the_record
    open_on_main
    state, verdict, tracked = judge(nil, [pardon_line(ROW, 99.0)])
    assert_equal "failure", state
    assert_includes verdict, "#{ROW} pardoned in 4 of its last 4 runs"
    assert_empty tracked
    assert_equal 4, investigations.fetch(ROW).fetch("runs").size
  end

  def test_a_pull_request_that_touches_the_lane_or_probe_code_changes_every_row
    open_on_main
    %w[spec/native_macos/latency/tap_latency_probe_helper.m Makefile scripts/check_tap_latency_for_open_branches.rb].each do |path|
      assert_equal "failure", judge(84, [pardon_line(ROW, 99.0)], paths: [path]).first, path
    end
  end

  def test_a_row_without_sources_counts_as_changed
    open_on_main
    assert_equal "failure", judge(84, [pardon_line(ROW, 99.0)], rules: { "sources" => {} }).first
  end

  def test_an_unknown_diff_changes_every_row
    open_on_main
    assert_equal "failure", judge(84, [pardon_line(ROW, 99.0)], paths: nil).first
  end

  def test_a_lane_failure_only_on_a_tracked_row_no_worse_posts_green
    open_on_main
    crossed = "gate crossed: #{ROW} / #{GATE}: measured 98.0, gate is >= 100.0; not pardoned: crossed again in the re-run (99.0)\n"
    state, verdict, = judge(84, [crossed], verdict: "tap-latency lane: FAIL (1 of 10 gates crossed)", state: "failure")
    assert_equal "success", state
    assert verdict.start_with?("tap-latency lane: PASS for this pull request (its 1 crossed gate is on rows broken on main)"), verdict
  end

  def test_a_lane_failure_on_another_row_still_fails
    open_on_main
    crossed = "gate crossed: #{ROW} / #{GATE}: measured 98.0, gate is >= 100.0\n" \
              "gate crossed: press / stall_count: measured 1, gate is <= 0\n"
    state, verdict, = judge(84, [crossed], verdict: "tap-latency lane: FAIL (2 of 10 gates crossed)", state: "failure")
    assert_equal "failure", state
    assert verdict.start_with?("tap-latency lane: FAIL (2 of 10 gates crossed)"), verdict
    assert_includes verdict, "broken on main, tracked: #{ROW}"
  end

  def test_a_gate_the_investigation_never_recorded_counts_as_worse
    open_on_main
    crossed = "gate crossed: #{ROW} / stall_count: measured 1, gate is <= 0\n"
    state, = judge(84, [crossed], verdict: "tap-latency lane: FAIL (1 of 10 gates crossed)", state: "failure")
    assert_equal "failure", state
  end

  def test_only_main_s_runs_set_the_worst
    judge(84, [pardon_line(ROW, 90.0)])
    judge(nil, [pardon_line(ROW, 99.0)])
    judge(nil, [pardon_line(ROW, 98.0)]) # opens; the window holds #84's 90
    judge(nil, [pardon_line(ROW, 99.0)]) # main's third pardon on record
    assert_equal "failure", judge(63, [pardon_line(ROW, 95.0)]).first
    assert_equal "success", judge(63, [pardon_line(ROW, 98.0)]).first
  end

  def test_a_row_main_never_broke_is_not_tracked
    judge(81, [pardon_line(ROW, 99.0)])
    judge(84, [pardon_line(ROW, 99.0)])
    assert_equal "failure", judge(86, [pardon_line(ROW, 99.0)]).first # opens on pull requests only
    judge(nil, []) # main runs clean
    state, verdict, = judge(90, [pardon_line(ROW, 99.0)])
    assert_equal "failure", state
    assert_includes verdict, "not broken on main: #{ROW} (main itself pardoned at most 0 in 10 of its runs; 3 needed)"
  end

  def test_a_re_run_that_proves_nothing_counts_as_worse
    open_on_main
    crossed = "gate crossed: #{ROW} / #{GATE}: measured 99.0, gate is >= 100.0; not pardoned: the re-run crossed taps_analyzed\n"
    assert_equal "failure", judge(84, [crossed], verdict: "tap-latency lane: FAIL (1 of 10 gates crossed)", state: "failure").first
    hung = "gate crossed: #{ROW} / #{GATE}: measured 99.0, gate is >= 100.0; not pardoned: the re-run did not measure #{GATE}\n"
    assert_equal "failure", judge(84, [hung], verdict: "tap-latency lane: FAIL (1 of 10 gates crossed)", state: "failure").first
  end

  def test_a_gate_the_re_run_crossed_is_judged
    open_on_main
    lines = [pardon_line(ROW, 99.0), "re-run of #{ROW} crossed stall_count (1), which held in the first run\n"]
    assert_equal "failure", judge(84, lines).first
  end

  def test_pet_tracker_fps_regressions_on_current_and_legacy_lines
    gate = "22_theme_fps"
    row = "pet_tracker"
    investigation = { "runs" => [{ "values" => { gate => [50.0, 54.0] } }] }
    assert @poster.send(:higher_is_better?, gate, RULES)
    refute @poster.send(:higher_is_better?, "22_theme_display", RULES)
    ["fps minimum 58.0", "gate is >= 58.0"].each do |reason|
      lines = [20.0, 50.0, 55.0].map { |fps| "gate crossed: #{row} / #{gate}: measured #{fps}, #{reason}\n" }.join
      lines << "pardoned: #{row} / #{gate}: 20.0 in the first run\n"
      crossings = @poster.send(:list_of_crossings, lines, row, RULES)
      assert_equal 4, crossings.size
      assert crossings.all? { |crossing| crossing[:higher_is_better] }
      worst = @poster.send(:worst_values, investigation, crossings).fetch(gate)
      assert_equal 50.0, worst
      assert_equal [true, false, false, true], crossings.map { |crossing| @poster.send(:worse_than?, crossing, worst) }
    end
  end

  def test_the_direction_comes_from_the_crossed_line
    judge(nil, [pardon_line(ROW, 20.0, "stall_p95_ms")])
    judge(nil, [pardon_line(ROW, 22.0, "stall_p95_ms")])
    judge(nil, [pardon_line(ROW, 21.0, "stall_p95_ms")])
    failing = "tap-latency lane: FAIL (1 of 10 gates crossed)"
    within = "gate crossed: #{ROW} / stall_p95_ms: measured 21.0, gate is <= 16.0; not pardoned: crossed again in the re-run (22.0)\n"
    beyond = "gate crossed: #{ROW} / stall_p95_ms: measured 21.0, gate is <= 16.0; not pardoned: crossed again in the re-run (23.0)\n"
    assert_equal "success", judge(84, [within], verdict: failing, state: "failure").first
    assert_equal "failure", judge(84, [beyond], verdict: failing, state: "failure").first
  end

  def test_taking_the_row_out_of_the_pardon_history_closes_the_investigation
    open_on_main
    path = File.join(@work, "state", "pardon_history.json")
    File.write(path, JSON.generate(JSON.parse(File.read(path)).reject { |row, _| row == ROW }))
    judge(84, [])
    refute investigations.key?(ROW)
    # Tracking starts again only when a third pardon in the new window reopens it.
    assert_equal "success", judge(84, [pardon_line(ROW, 99.0)]).first
    assert_equal "success", judge(84, [pardon_line(ROW, 99.0)]).first
    assert_equal "failure", judge(84, [pardon_line(ROW, 99.0)]).first
  end

  def test_an_unreadable_record_tracks_nothing_and_leaves_main_s_result
    open_on_main
    path = File.join(@work, "state", "investigations.json")
    File.write(path, "{not json")
    assert_equal "failure", judge(84, [pardon_line(ROW, 99.0)]).first
    assert_equal "success", judge(nil, []).first
    assert_equal "{not json", File.read(path)
  end

  def test_a_stacked_or_oversized_pull_request_changes_every_row
    paths = ["src/ui/views/accordion.cr"]
    assert_equal paths, @poster.send(:paths_against_main, { pull_number: 88, base_ref: "main" }, paths)
    assert_nil @poster.send(:paths_against_main, { pull_number: 88, base_ref: "native/autofill-neutral-content-type" }, paths)
    assert_nil @poster.send(:paths_against_main, { pull_number: 88, base_ref: "main" }, Array.new(3000) { |index| "src/ui/f#{index}.cr" })
    assert_nil @poster.send(:paths_against_main, { pull_number: 88, base_ref: "main" }, nil)
  end

  def test_a_cleared_note_ends_the_tracking
    open_on_main
    File.open(File.join(@work, "investigations", "#{ROW}.md"), "a") { |file| file.puts "## 2026-12-02T20:00Z: cleared (fixed by #99)" }
    state, verdict, tracked = judge(84, [pardon_line(ROW, 99.0)])
    assert_equal "failure", state
    assert_includes verdict, "investigation opened"
    assert_empty tracked
    # The refusal opened a new investigation after the cleared heading.
    assert_operator investigations.fetch(ROW).fetch("note_offset"), :>, 0
  end

  def test_a_not_cleared_finding_keeps_the_tracking
    open_on_main
    File.open(File.join(@work, "investigations", "#{ROW}.md"), "a") { |file| file.puts "## Finding 2026-12-02T20:00Z: late delivery, not cleared (no fix)" }
    assert_equal "success", judge(84, [pardon_line(ROW, 99.0)]).first
  end

  def test_a_clean_run_of_a_tracked_row_is_not_reported
    open_on_main
    state, _verdict, tracked = judge(84, [])
    assert_equal "success", state
    assert_empty tracked
  end

  def test_backfill_records_an_investigation_opened_before_the_state
    shas = Array.new(3) { next_sha }
    shas.each_with_index { |sha, index| File.write(File.join(@work, "logs", "#{sha}.lane.log"), output([pardon_line(ROW, [99.0, 98.0, 99.0][index])])) }
    File.write(File.join(@work, "investigations", "#{ROW}.md"), <<~NOTE)
      ## 2026-12-01T19:40:35Z: #{ROW} refused a pardon at #{"f" * 40}

      - 2026-12-01T10:00:00Z #{"f" * 40} (pull 50): pardoned

      ## 2026-12-01T21:51:51Z: cleared (lane-blockers implementer)

      ## 2026-12-02T09:00:05Z: #{ROW} refused a pardon at #{shas[0]}

      ## 2026-12-02T11:32:00Z: #{ROW} refused a pardon at #{shas[2]}

      - 2026-12-02T09:00:00Z #{shas[0]} (pull nil): pardoned
      - 2026-12-02T10:00:00Z #{shas[1]} (pull 86): pardoned
      - 2026-12-02T10:30:00Z #{"e" * 40} (pull 86): clean
      - 2026-12-02T11:32:00Z #{shas[2]} (pull 63): pardoned

      ## Finding 2026-12-02T11:35Z (merge lead): not cleared (no fix)
    NOTE
    File.write(File.join(@work, "state", "pardon_history.json"), JSON.generate(ROW => shas.map { |sha| { "sha" => sha, "pull" => 63, "at" => "2026-12-02T11:32:00Z", "pardoned" => true } }))
    out, = capture_io { assert_equal 0, @poster.send(:backfill_investigation, ROW) }
    assert_raises(CheckTapLatencyForOpenBranches::CheckRefused) { capture_io { @poster.send(:backfill_investigation, ROW) } }
    assert_includes out, shas[1]
    runs = investigations.fetch(ROW).fetch("runs")
    assert_equal shas, runs.map { |run| run["sha"] }
    assert_equal [[99.0], [98.0], [99.0]], runs.map { |run| run["values"][GATE] }
    assert_equal [nil, 86, 63], runs.map { |run| run["pull"] }
    # Open, but main pardoned it once only: not broken on main yet.
    state, verdict, = judge(84, [pardon_line(ROW, 99.0)])
    assert_equal "failure", state
    assert_includes verdict, "main itself pardoned at most 1 in 10 of its runs"
    # Two more pardons of main on record make it broken on main.
    judge(nil, [pardon_line(ROW, 99.0)])
    judge(nil, [pardon_line(ROW, 99.0)])
    assert_equal "success", judge(84, [pardon_line(ROW, 99.0)]).first
  end

  def test_backfill_refuses_a_cleared_note
    File.write(File.join(@work, "state", "pardon_history.json"), JSON.generate(ROW => []))
    File.write(File.join(@work, "investigations", "#{ROW}.md"), "## 2026-12-01T19:40:35Z: #{ROW} refused a pardon at #{"f" * 40}\n\n## 2026-12-01T21:51Z: cleared (fixed)\n")
    assert_raises(CheckTapLatencyForOpenBranches::CheckRefused) { @poster.send(:backfill_investigation, ROW) }
  end

  def test_the_real_thresholds_declare_sources_and_a_120_row_takes_its_base_row_s
    rules = @poster.send(:read_lane_rules, File.expand_path("../spec/native_macos/latency/thresholds.yml", __dir__))
    assert_includes rules.fetch("sources").fetch(ROW), TOAST_SOURCE
    assert_includes rules.fetch("higher_is_better"), GATE
    refute @poster.send(:changes_row?, "press_120", ["src/ui/views/accordion.cr"], rules)
    assert @poster.send(:changes_row?, "press_120", ["src/ui/views/button.cr"], rules)
    rules.fetch("sources").each_value do |list|
      list.each { |path| assert File.exist?(File.expand_path("../#{path}", __dir__)), "#{path} does not exist" }
    end
  end

  def test_a_row_only_pull_requests_broke_is_not_tracked_after_main_pardoned_it_once
    judge(nil, [pardon_line(ROW, 98.0)])
    judge(84, [pardon_line(ROW, 99.0)])
    assert_equal "failure", judge(84, [pardon_line(ROW, 99.0)]).first # #84 opens it
    state, verdict, tracked = judge(84, [pardon_line(ROW, 99.0)])
    assert_equal "failure", state
    assert_empty tracked
    assert_includes verdict, "not broken on main: #{ROW} (main itself pardoned at most 1 in 10 of its runs; 3 needed)"
    refute_includes note, "worse at"
    crossed = "gate crossed: #{ROW} / #{GATE}: measured 98.0, gate is >= 100.0; not pardoned: crossed again in the re-run (98.0)\n"
    assert_equal "failure", judge(84, [crossed], verdict: "tap-latency lane: FAIL (1 of 10 gates crossed)", state: "failure").first
    # Main's second pardon, refused because #84's fill the window, still is not enough.
    judge(nil, [pardon_line(ROW, 98.0)])
    assert_equal "failure", judge(63, [pardon_line(ROW, 99.0)]).first
    # A third pardon of main itself makes it broken on main.
    judge(nil, [pardon_line(ROW, 98.0)])
    assert_equal "success", judge(63, [pardon_line(ROW, 99.0)]).first
  end

  def test_pull_request_pardons_then_one_main_pardon_do_not_make_it_broken_on_main
    judge(84, [pardon_line(ROW, 99.0)])
    judge(84, [pardon_line(ROW, 99.0)])
    assert_equal "failure", judge(nil, [pardon_line(ROW, 98.0)]).first # main's pardon is refused and opens it
    assert_equal "failure", judge(84, [pardon_line(ROW, 99.0)]).first
    crossed = "gate crossed: #{ROW} / #{GATE}: measured 98.0, gate is >= 100.0; not pardoned: crossed again in the re-run (98.0)\n"
    assert_equal "failure", judge(84, [crossed], verdict: "tap-latency lane: FAIL (1 of 10 gates crossed)", state: "failure").first
  end

  def test_the_green_flip_needs_every_gate_the_lane_counted
    open_on_main
    crossed = "gate crossed: #{ROW} / #{GATE}: measured 99.0, gate is >= 100.0; not pardoned: crossed again in the re-run (99.0)\n"
    assert_equal "failure", judge(84, [crossed], verdict: "tap-latency lane: FAIL (2 of 10 gates crossed)", state: "failure").first
  end

  def test_a_note_shorter_than_its_record_ends_the_tracking
    open_on_main
    path = File.join(@work, "investigations", "#{ROW}.md")
    File.write(path, "## 2026-12-02T20:00Z: rewritten\n")
    judge(nil, []) # moves the window on
    record = investigations
    record[ROW]["note_offset"] = 10_000
    File.write(File.join(@work, "state", "investigations.json"), JSON.generate(record))
    refute @poster.send(:investigation_open?, ROW, record)
  end

  def test_only_a_heading_that_says_cleared_clears
    assert @poster.send(:cleared_heading?, "## 2026-12-01T21:51:51Z: cleared (lane-blockers implementer)\n")
    assert @poster.send(:cleared_heading?, "## Cleared 2026-12-02 (tap-latency merge lead, round 6): fixed by #94\n")
    refute @poster.send(:cleared_heading?, "## Finding 2026-12-02T11:00Z (merge lead): 3a0e006b (#63), not cleared (no fix)\n")
    refute @poster.send(:cleared_heading?, "## 2026-12-02T03:25Z: merge lead finding (not yet cleared; no fix)\n")
    refute @poster.send(:cleared_heading?, "- cleared by nobody\n")
  end

  def test_a_record_the_poster_cannot_read_leaves_main_s_result
    open_on_main
    path = File.join(@work, "state", "investigations.json")
    File.chmod(0o000, path)
    assert_equal "success", judge(nil, []).first
    assert_equal "failure", judge(84, [pardon_line(ROW, 99.0)]).first
  ensure
    File.chmod(0o600, path) if path && File.exist?(path)
  end

  def test_malformed_thresholds_declare_no_sources
    path = File.join(@work, "thresholds.yml")
    File.write(path, "rows: [unclosed\n")
    assert_equal({}, @poster.send(:read_lane_rules, path))
    assert @poster.send(:changes_row?, ROW, ["src/ui/views/accordion.cr"], {})
  end

  def test_the_comment_lists_tracked_rows_apart
    open_on_main
    _state, verdict, tracked = judge(84, [pardon_line(ROW, 99.0)])
    posted = nil
    @poster.define_singleton_method(:github_post) { |_path, body| posted = body["body"] }
    @poster.send(:comment_tables, 84, "a" * 40, verdict, "| table |\n", [], tracked)
    assert_includes posted, "**Broken on main (tracked, not failing this PR)**"
    assert_includes posted, "`#{ROW}`: investigation `investigations/#{ROW}.md` on m4-mini-01; #{GATE} 99 (worst on main 98)"
  end

  # check_and_report hands the diff and the commit's sources to the judgment
  # and the tracked rows to the comment.
  def test_check_and_report_wires_the_diff_sources_and_comment
    poster = @poster
    checkout = File.join(@work, "checkout")
    FileUtils.mkdir_p(File.join(checkout, "spec/native_macos/latency"))
    File.write(File.join(checkout, "spec/native_macos/latency/thresholds.yml"), "rows:\n  press:\n    sources: [src/ui/views/button.cr]\n")
    seen = {}
    poster.define_singleton_method(:already_reported?) { |_sha| false }
    poster.define_singleton_method(:list_of_changed_paths) { |_candidate| ["src/ui/views/accordion.cr"] }
    poster.define_singleton_method(:start_run) { |label| @run_id = label; @checkout_dir = checkout }
    poster.define_singleton_method(:finish_run) { @run_id = nil }
    poster.define_singleton_method(:prepare_probe) { |_sha| nil }
    poster.define_singleton_method(:toolchain_id) { "f" * 64 }
    poster.define_singleton_method(:select_rows) { |_sha, _candidate, _paths| TapLatencyRowSelection.new(nil, head: nil, base: nil).perform }
    poster.define_singleton_method(:prepare_checkout) { |_sha| nil }
    poster.define_singleton_method(:resolve_baseline) { |_paths| [nil, "baseline.json"] }
    poster.define_singleton_method(:claim) { |_sha| true }
    poster.define_singleton_method(:post_status) { |_sha, state, description, _note = ""| seen[:status] = [state, description] }
    poster.define_singleton_method(:run_lane) { |_sha| ["success", "tap-latency lane: PASS", "", "rows run: press\n", true] }
    poster.define_singleton_method(:apply_pardon_history) do |_sha, _pull, state, verdict, _output, **options|
      seen[:options] = options
      [state, verdict, [{ row: "press", crossings: [], worst: {} }]]
    end
    poster.define_singleton_method(:comment_tables) { |*arguments| seen[:tracked] = arguments.last }
    poster.send(:check_and_report, { sha: "b" * 40, pull_number: 84, base_ref: "main" })
    assert_equal ["src/ui/views/accordion.cr"], seen[:options][:list_of_changed_paths]
    assert_equal({ "press" => ["src/ui/views/button.cr"] }, seen[:options][:lane_rules]["sources"])
    assert_equal ["press"], seen[:tracked].map { |judged| judged[:row] }
    poster.send(:check_and_report, { sha: "c" * 40, pull_number: 88, base_ref: "native/autofill-neutral-content-type" })
    assert_nil seen[:options][:list_of_changed_paths]
  end

  def test_main_s_pardons_spread_wider_than_its_window_do_not_make_it_broken_on_main
    judge(84, [pardon_line(ROW, 97.0)])
    judge(84, [pardon_line(ROW, 97.0)])
    assert_equal "failure", judge(84, [pardon_line(ROW, 97.0)]).first # #84 opens it
    3.times do
      judge(nil, [pardon_line(ROW, 96.0)])
      10.times { judge(nil, []) }
    end
    crossed = "gate crossed: #{ROW} / #{GATE}: measured 97.0, gate is >= 100.0; not pardoned: crossed again in the re-run (97.0)\n"
    state, verdict, = judge(84, [crossed], verdict: "tap-latency lane: FAIL (1 of 10 gates crossed)", state: "failure")
    assert_equal "failure", state
    assert_includes verdict, "main itself pardoned at most 1 in 10 of its runs"
    # Three of main's pardons within ten of its runs make it broken on main.
    3.times { judge(nil, [pardon_line(ROW, 96.0)]) }
    assert_equal "success", judge(84, [crossed], verdict: "tap-latency lane: FAIL (1 of 10 gates crossed)", state: "failure").first
  end

  def test_the_probe_screen_s_controls_change_every_row
    rules = @poster.send(:read_lane_rules, File.expand_path("../spec/native_macos/latency/thresholds.yml", __dir__))
    assert_includes rules.fetch("screen_sources"), "src/ui/views/toggle.cr"
    assert @poster.send(:changes_row?, ROW, ["src/ui/views/toggle.cr"], rules)
    refute @poster.send(:changes_row?, ROW, ["src/ui/views/accordion.cr"], rules)
    rules.fetch("screen_sources").each { |path| assert File.exist?(File.expand_path("../#{path}", __dir__)), "#{path} does not exist" }
  end

  def test_an_unreadable_note_ends_the_tracking_without_an_error
    open_on_main
    path = File.join(@work, "investigations", "#{ROW}.md")
    File.chmod(0o200, path) # write-only: the poster can append but not read it
    assert_equal "failure", judge(84, [pardon_line(ROW, 99.0)]).first
  ensure
    File.chmod(0o600, path) if path && File.exist?(path)
  end

  def test_an_unreadable_lane_log_gives_no_values
    sha = "d" * 40
    path = File.join(@work, "logs", "#{sha}.lane.log")
    File.write(path, pardon_line(ROW, 99.0))
    File.chmod(0o000, path)
    assert_equal({}, @poster.send(:run_values, ROW, sha, "e" * 40, ""))
  ensure
    File.chmod(0o600, path) if path && File.exist?(path)
  end

  # Three refusal headings a day apart, each listing one pardon of main:
  # main's runs between the listings are unknown, so they are not joined.
  def test_backfill_keeps_separate_listings_apart
    shas = Array.new(4) { next_sha }
    note = shas.first(3).each_with_index.map do |sha, index|
      File.write(File.join(@work, "logs", "#{sha}.lane.log"), output([pardon_line(ROW, 97.0)]))
      "## 2026-11-2#{index}T10:00:00Z: #{ROW} refused a pardon at #{sha}\n\n- 2026-11-2#{index}T09:00:00Z #{sha} (pull nil): pardoned\n" \
        "- 2026-11-2#{index}T09:30:00Z #{"e" * 39}#{index} (pull nil): clean\n\n"
    end.join
    File.write(File.join(@work, "investigations", "#{ROW}.md"), note)
    File.write(File.join(@work, "state", "pardon_history.json"),
               JSON.generate(ROW => [{ "sha" => shas[3], "pull" => 84, "at" => "2026-11-30T10:00:00Z", "pardoned" => true }]))
    capture_io { @poster.send(:backfill_investigation, ROW) }
    runs = investigations.fetch(ROW).fetch("runs")
    assert_equal [1, 1, 2, 2, 3, 3], runs.reject { |run| run["segment"].nil? }.map { |run| run["segment"] }.sort
    assert_equal 3, runs.count { |run| run["pull"].nil? && run["pardoned"] == false }, "main's clean runs are kept"
    assert_equal 1, @poster.send(:most_main_pardons_in_a_window, investigations.fetch(ROW))
    crossed = "gate crossed: #{ROW} / #{GATE}: measured 97.0, gate is >= 100.0; not pardoned: crossed again in the re-run (97.0)\n"
    assert_equal "failure", judge(84, [crossed], verdict: "tap-latency lane: FAIL (1 of 10 gates crossed)", state: "failure").first
  end

  def test_backfill_joins_listings_that_share_a_run
    a, b, c = Array.new(3) { next_sha }
    listing = ->(heading_sha, list) { "## 2026-11-20T10:00:00Z: #{ROW} refused a pardon at #{heading_sha}\n\n" + list.map { |sha, outcome| "- 2026-11-20T0#{[a, b, c].index(sha)}:00:00Z #{sha} (pull nil): #{outcome}\n" }.join + "\n" }
    File.write(File.join(@work, "investigations", "#{ROW}.md"), listing.call(b, [[a, "pardoned"], [b, "pardoned"]]) + listing.call(c, [[b, "pardoned"], [c, "pardoned"]]))
    File.write(File.join(@work, "state", "pardon_history.json"), JSON.generate(ROW => [{ "sha" => c, "pull" => nil, "at" => "2026-11-20T02:00:00Z", "pardoned" => true }]))
    capture_io { @poster.send(:backfill_investigation, ROW) }
    assert_equal [nil, nil, nil], investigations.fetch(ROW).fetch("runs").map { |run| run["segment"] }
    assert_equal 3, @poster.send(:most_main_pardons_in_a_window, investigations.fetch(ROW))
  end

  def test_a_record_of_the_wrong_shape_tracks_nothing_and_leaves_main_s_result
    open_on_main
    path = File.join(@work, "state", "investigations.json")
    File.write(path, JSON.generate(ROW => "not a record"))
    assert_equal "success", judge(nil, []).first
    assert_equal "failure", judge(84, [pardon_line(ROW, 99.0)]).first
  end

  def assert_a_record_of_this_shape_tracks_nothing(record)
    open_on_main
    File.write(File.join(@work, "state", "investigations.json"), JSON.generate(ROW => record))
    assert_equal "success", judge(nil, []).first
    assert_equal "failure", judge(84, [pardon_line(ROW, 99.0)]).first
  end

  def test_a_record_whose_runs_are_not_a_list_tracks_nothing
    assert_a_record_of_this_shape_tracks_nothing("note_offset" => 0, "runs" => {})
  end

  def test_a_record_whose_note_offset_is_not_a_number_tracks_nothing
    assert_a_record_of_this_shape_tracks_nothing("note_offset" => [], "runs" => [])
  end

  def test_a_record_whose_run_values_are_not_a_table_tracks_nothing
    open_on_main
    record = investigations.fetch(ROW)
    record.fetch("runs").first["values"] = []
    File.write(File.join(@work, "state", "investigations.json"), JSON.generate(ROW => record))
    assert_equal "success", judge(nil, []).first
    assert_equal "failure", judge(84, [pardon_line(ROW, 99.0)]).first
  end

  def test_renamed_files_count_by_their_old_path_too
    assert_equal ["a.cr", "b.cr"], @poster.send(:paths_of, { "filename" => "a.cr", "previous_filename" => "b.cr" })
  end
  # A pardon line the crossing parser cannot read ("pardoned: ROW / GATE: 99.0 once").
  def unreadable_pardon_line(row)
    "pardoned: #{row} / #{GATE}: 99.0 once\n"
  end

  def test_a_row_not_broken_on_main_whose_crossing_cannot_be_read_still_fails
    judge(81, [pardon_line(ROW, 99.0)])
    judge(84, [pardon_line(ROW, 99.0)])
    assert_equal "failure", judge(86, [pardon_line(ROW, 99.0)]).first # opens on pull requests only
    state, verdict, tracked = judge(90, [unreadable_pardon_line(ROW)])
    assert_equal "failure", state
    assert_empty tracked
    assert_includes verdict, "#{ROW} pardoned in 4 of its last 4 runs"
    assert_includes verdict, "not broken on main: #{ROW} (main itself pardoned at most 0 in 10 of its runs; 3 needed)"
  end

  def test_a_row_broken_on_main_whose_crossing_cannot_be_read_still_fails
    open_on_main
    state, verdict, tracked = judge(84, [unreadable_pardon_line(ROW)])
    assert_equal "failure", state
    assert_empty tracked
    assert_includes verdict, "#{ROW} pardoned in 4 of its last 4 runs"
  end
  def test_a_row_broken_on_main_with_one_readable_and_one_unreadable_pardon_line_still_fails
    open_on_main
    state, verdict, tracked = judge(84, [pardon_line(ROW, 99.0), unreadable_pardon_line(ROW).sub(GATE, "stall_count")])
    assert_equal "failure", state
    assert_empty tracked
    assert_includes verdict, "worse than on main: #{ROW} (unreadable line: pardoned: #{ROW} / stall_count: 99.0 once)"
  end

  def test_a_row_broken_on_main_with_an_unreadable_gate_crossed_line_still_fails
    open_on_main
    unreadable = "gate crossed: #{ROW} / stall_count: 7 over the gate of 0\n"
    state, verdict, tracked = judge(84, [pardon_line(ROW, 99.0), unreadable], verdict: "tap-latency lane: FAIL (1 of 10 gates crossed)", state: "failure")
    assert_equal "failure", state
    assert_empty tracked
    assert verdict.start_with?("tap-latency lane: FAIL (1 of 10 gates crossed)"), verdict
  end
  def test_a_crossed_line_that_names_no_row_in_the_lane_s_form_tracks_nothing
    open_on_main
    ["gate crossed: #{ROW}: measured 98.0, gate is >= 100.0\n",
     "gate crossed: press/stall_count: measured 1, gate is <= 0\n",
     "gate crossed:press / stall_count: measured 1, gate is <= 0\n",
     "gate crossed: press\t/ stall_count: measured 1, gate is <= 0\n"].each do |odd|
      crossed = "gate crossed: #{ROW} / #{GATE}: measured 98.0, gate is >= 100.0; not pardoned: crossed again in the re-run (99.0)\n"
      state, verdict, tracked = judge(84, [crossed, odd], verdict: "tap-latency lane: FAIL (2 of 10 gates crossed)", state: "failure")
      assert_equal "failure", state, odd
      assert_empty tracked, odd
      assert verdict.start_with?("tap-latency lane: FAIL (2 of 10 gates crossed)"), verdict
    end
  end

  # The analysis test's fixture row, as it once reached the lane log.
  FIXTURE_LINE = "re-run of r crossed taps_analyzed (99), which held in the first run\n"

  def test_a_pardon_line_for_a_row_the_run_did_not_run_is_ignored
    open_on_main
    state, verdict, tracked = judge(84, [pardon_line(ROW, 99.0), pardon_line("effect_99_other", 1.0)])
    assert_equal "success", state
    assert_includes verdict, "broken on main, tracked: #{ROW}"
    assert_equal [ROW], tracked.map { |judged| judged[:row] }
  end

  def test_the_analysis_test_s_fixture_line_leaves_tracking_on
    open_on_main
    logged = []
    @poster.define_singleton_method(:log) { |message| logged << message }
    state, verdict, tracked = judge(84, [FIXTURE_LINE, pardon_line(ROW, 99.0)])
    assert_equal "success", state
    assert_includes verdict, "broken on main, tracked: #{ROW}"
    assert_equal [ROW], tracked.map { |judged| judged[:row] }
    assert(logged.any? { |message| message.include?("rows this run did not run (r)") }, logged.inspect)
    assert(logged.none? { |message| message.include?("no row is tracked for this run") }, logged.inspect)
  end

  def test_a_crossed_gate_on_a_row_the_run_did_not_run_keeps_the_lane_s_fail
    open_on_main
    crossed = "gate crossed: #{ROW} / #{GATE}: measured 98.0, gate is >= 100.0; not pardoned: crossed again in the re-run (99.0)\n" \
              "gate crossed: effect_99_other / stall_count: measured 1, gate is <= 0\n"
    state, verdict, tracked = judge(84, [FIXTURE_LINE, crossed], verdict: "tap-latency lane: FAIL (2 of 10 gates crossed)", state: "failure")
    assert_equal "failure", state
    assert verdict.start_with?("tap-latency lane: FAIL (2 of 10 gates crossed)"), verdict
    assert_equal [ROW], tracked.map { |judged| judged[:row] }
  end

  def test_an_unreadable_re_run_line_for_the_row_counts_as_worse
    open_on_main
    odd = "re-run of #{ROW} crossed stall_count with 3 stalls\n"
    state, _verdict, tracked = judge(84, [pardon_line(ROW, 99.0), odd])
    assert_equal "failure", state
    assert_empty tracked
  end

  # A row the lane ran past the poster's row limit: its pardon never reaches
  # the history, so the run tracks nothing rather than skipping the line.
  def test_a_pardon_on_a_row_past_the_row_limit_tracks_nothing
    open_on_main
    logged = []
    @poster.define_singleton_method(:log) { |message| logged << message }
    list_of_filler_rows = (1..CheckTapLatencyForOpenBranches::MAXIMUM_ROWS_PER_RUN).map { |number| "effect_filler_#{number}" }
    text = "#{pardon_line(ROW, 99.0)}#{pardon_line("effect_99_past_limit", 1.0)}" \
           "rows run: #{ROW},#{list_of_filler_rows.join(",")},effect_99_past_limit\n#{PASS}\n"
    state, _verdict, tracked = @poster.send(:apply_pardon_history, next_sha, 84, "success", PASS, text,
                                            list_of_changed_paths: ["src/ui/views/accordion.cr"], lane_rules: RULES)
    assert_equal "failure", state
    assert_empty tracked
    assert(logged.any? { |message| message.include?("no row is tracked for this run") }, logged.inspect)
    assert(logged.none? { |message| message.include?("rows this run did not run") }, logged.inspect)
  end
end
