require "minitest/autorun"
require "tmpdir"
require_relative "run_tap_latency_lane"
require_relative "../../../scripts/check_tap_latency_for_open_branches"

class PetTrackerLatencyTest < Minitest::Test
  MS = 1_000_000

  CLOCK_ERROR = "missing, incomplete or nonmonotonic display clock"
  ACTION_ERROR = "missing, late or out-of-order story actions"

  def rejects(message, &block)
    assert_equal message, assert_raises(ArgumentError, &block).message
  end

  def setup
    @ticks = (0..300).map { |i| i * 100 * MS }
    @actions = PetTrackerLatency::STORY.map { |time, _, _| (time * 1e9).round }
    @passes = @actions.map { |at| [at, at + MS] }
  end

  def test_first_display_tick
    [0, 50 * MS].each do |start|
      @ticks[0] = start
      assert_equal 22, PetTrackerLatency.measure(@ticks, @actions, @passes).size
    end
    [-1, 50 * MS + 1].each do |start|
      @ticks[0] = start
      rejects(CLOCK_ERROR) { PetTrackerLatency.measure(@ticks, @actions, @passes) }
    end
  end

  def test_last_display_tick
    finish = 30_000 * MS
    [finish - 50 * MS, finish].each do |stop|
      @ticks[-1] = stop
      assert_equal 22, PetTrackerLatency.measure(@ticks, @actions, @passes).size
    end
    [finish - 50 * MS - 1, finish + 1].each do |stop|
      @ticks[-1] = stop
      rejects(CLOCK_ERROR) { PetTrackerLatency.measure(@ticks, @actions, @passes) }
    end
  end

  def test_dispatch_window
    planned = @actions[3]
    [planned, planned + 100 * MS].each do |at|
      @actions[3] = at
      @passes[3] = [at, at + MS]
      assert_equal at, PetTrackerLatency.measure(@ticks, @actions, @passes)[3][:at]
    end
    [planned - 1, planned + 100 * MS + 1].each do |at|
      @actions[3] = at
      @passes[3] = [at, at + MS]
      rejects(ACTION_ERROR) { PetTrackerLatency.measure(@ticks, @actions, @passes) }
    end
  end

  def test_touching_passes_merge_but_overlapping_passes_fail
    @passes.insert(1, [MS, 2 * MS])
    assert_equal 2 * MS, PetTrackerLatency.measure(@ticks, @actions, @passes).first[:work]
    @passes[1][0] -= 1
    rejects("malformed main-thread pass") { PetTrackerLatency.measure(@ticks, @actions, @passes) }
  end

  def test_gap_ending_on_a_cue_belongs_only_to_the_preceding_action
    at = @actions[3]
    @ticks.delete(at - 100 * MS)
    samples = PetTrackerLatency.measure(@ticks, @actions, @passes)
    assert_equal 200 * MS, samples[2][:gap]
    assert_equal 100 * MS, samples[3][:gap]
    @ticks[@ticks.index(at)] += 1
    assert_equal 200 * MS + 1, PetTrackerLatency.measure(@ticks, @actions, @passes)[3][:gap]
  end

  def test_work_and_gap_starting_on_a_cue_belong_only_to_the_new_action
    at = @actions[3]
    @ticks.delete(at + 100 * MS)
    @passes[3] = [at, at + 2 * MS]
    samples = PetTrackerLatency.measure(@ticks, @actions, @passes)
    assert_equal [MS, 100 * MS], samples[2].values_at(:work, :gap)
    assert_equal [2 * MS, 200 * MS], samples[3].values_at(:work, :gap)
    @passes[3] = [at - MS, at]
    rejects("missing dispatch pass for 04_open") { PetTrackerLatency.measure(@ticks, @actions, @passes) }
  end

  def test_missing_or_blank_csv_cells
    Dir.mktmpdir do |dir|
      base = File.join(dir, "profile-mac")
      rows = {"display" => ["0"], "passes" => ["0", "1"], "actions" => ["0", "0", "ready", "signin"]}
      rows.each { |name, row| File.write("#{base}-#{name}.csv", row.to_csv) }
      rows.each do |name, row|
        path = "#{base}-#{name}.csv"
        row.each_index do |index|
          [nil, "", " "].each do |blank|
            bad = row.dup
            bad[index] = blank
            File.write(path, bad.to_csv)
            rejects("missing #{name} value at row 1, column #{index + 1}") { PetTrackerLatency.read(dir) }
          end
        end
        File.write(path, (row + ["extra"]).to_csv)
        rejects("extra #{name} value at row 1") { PetTrackerLatency.read(dir) }
        File.write(path, row.to_csv)
      end
    end
  end

  def test_selection_keeps_the_real_app_in_the_core_rows
    root = File.expand_path("../../..", __dir__)
    tree = TapLatencyRowSelection::FolderTree.new(root)
    selection = TapLatencyRowSelection.new(["samples/pet_tracker/bridge.cr"], head: tree, base: tree).perform
    assert_includes selection.list_of_core_rows, "pet_tracker"
    assert_includes selection.rows_for([]), "pet_tracker"
    assert_includes selection.list_of_selected_rows, "pet_tracker"
  end

  def test_one_interval_is_accepted_and_an_interior_stretch_one_nanosecond_longer_fails
    ticks = (0..3000).map { |i| i * 10 * MS }
    actions = PetTrackerLatency::STORY.map { |time, _, _| (time * 1e9).round }
    passes = actions.map { |at| [at, at + MS] }
    # The long pass straddles open. The last pass is fast.
    passes.insert(3, [actions[3] - 9 * MS, actions[3] - MS / 2])
    assert_equal 10 * MS, PetTrackerLatency.measure(ticks, actions, passes)[3][:work]
    assert_empty PetTrackerLatency.failures(PetTrackerLatency.measure(ticks, actions, passes))
    passes[3][0] -= 1
    result = PetTrackerLatency.measure(ticks, actions, passes)
    assert_equal 10 * MS + 1, result[3][:work]
    assert_includes PetTrackerLatency.failures(result), "04_open_work"
    refute_includes PetTrackerLatency.failures(result), "22_theme_work"
  end

  def test_gate_reasons_publish_the_comparison_used_by_the_poster
    sample = { key: "22_theme", work: 17 * MS, interval: 16 * MS, gap: 17 * MS, fps: 50.0 }
    gates = PetTrackerLatency.gates([sample])
    assert_equal ["gate is <= 16.0 ms", "gate is <= 16.0 ms", "gate is >= 58.0"], gates.map { |gate| gate[:reason] }
    assert_equal [false, false, true], gates.map { |gate| gate[:higher_is_better] }
  end

  def test_whole_frame_fps_and_sync_boundaries
    at_edge = [{ key: "01_ready", work: 11_760_000, interval: 11_760_000, gap: 12 * MS, fps: 58.0 }]
    assert_empty PetTrackerLatency.failures(at_edge)
    assert_equal %w[01_ready_work 01_ready_display 01_ready_fps],
      PetTrackerLatency.failures([at_edge.first.merge(work: 11_760_001, gap: 12 * MS + 1, fps: 57.999)])
    phone = at_edge.first.merge(platform: "iphone", interval: 16_666_667, gap: 17 * MS)
    assert_empty PetTrackerLatency.failures([phone])
    assert_equal ["01_ready_display"], PetTrackerLatency.failures([phone.merge(gap: 17 * MS + 1)])
    assert PetTrackerLatency.in_sync?(0, 100 * MS)
    refute PetTrackerLatency.in_sync?(0, 100 * MS + 1)
  end

  def test_reads_the_story_in_order_and_rejects_a_wrong_page_or_missing_beat
    Dir.mktmpdir do |dir|
      base = File.join(dir, "profile-mac")
      ticks = (0..3000).map { |i| i * 0.01 }
      File.write(base + "-display.csv", ticks.join("\n"))
      actions = PetTrackerLatency::STORY.map { |at, key, page| [at, at, key, page] }
      File.write(base + "-passes.csv", actions.map { |at, *_| [at, at + 0.001].to_csv }.join)
      file = base + "-actions.csv"
      File.write(file, actions.map(&:to_csv).join)
      assert_equal 22, PetTrackerLatency.read(dir).size
      File.write(file, actions.take(21).map(&:to_csv).join)
      rejects("missing, late or out-of-order story actions") { PetTrackerLatency.read(dir) }
      actions[3][3] = "signin"
      File.write(file, actions.map(&:to_csv).join)
      error = assert_raises(ArgumentError) { PetTrackerLatency.read(dir) }
      assert_equal "unexpected action or page at 4", error.message
    end
  end

  def test_missing_empty_and_incomplete_traces_are_rejected
    Dir.mktmpdir do |dir|
      error = assert_raises(Errno::ENOENT) { PetTrackerLatency.read(dir) }
      assert_equal "No such file or directory @ rb_sysopen - #{File.join(dir, "profile-mac-display.csv")}", error.message
      %w[display actions passes].each { |key| File.write(File.join(dir, "profile-mac-#{key}.csv"), "") }
      rejects(CLOCK_ERROR) { PetTrackerLatency.read(dir) }
    end
    ticks = (0..3000).map { |i| i * 10 * MS }
    cues = PetTrackerLatency::STORY.map { |time, _, _| (time * 1e9).round }
    passes = cues.map { |at| [at, at + MS] }
    [[], ticks.take(2000), ticks.reverse, ticks + [ticks.last]].each do |bad|
      rejects(CLOCK_ERROR) { PetTrackerLatency.measure(bad, cues, passes) }
    end
    [[], passes.reverse, passes.drop(1), [[5, 4]]].each do |bad|
      message = bad.empty? || bad == passes.drop(1) ? "missing dispatch pass for 01_ready" : "malformed main-thread pass"
      rejects(message) { PetTrackerLatency.measure(ticks, cues, bad) }
    end
    rejects(ACTION_ERROR) { PetTrackerLatency.measure(ticks, cues.drop(1), passes) }
  end

  def test_missing_application_is_visible_in_the_published_gate_table
    Dir.mktmpdir do |dir|
      lane = RunTapLatencyLane.new(["--only", "pet_tracker", "--out", dir])
      output, = capture_io do
        error = assert_raises(SystemExit) { lane.perform }
        assert_equal "exit", error.message
        assert_equal 2, error.status
      end
      assert_includes output.lines.map(&:chomp), "| pet_tracker | probe | complete | missing Pet Tracker executable | n/a | | FAIL |"
      assert_includes output, "tap-latency lane: FAIL (probe did not finish)"
    end
  end

  def test_probe_only_checkout_rebuilds_the_app_but_a_complete_restore_reuses_it
    Dir.mktmpdir do |dir|
      root = File.expand_path("../../..", __dir__)
      probe = File.join(dir, "tap_latency_probe")
      app = File.join(dir, "pet/PetTracker.app/Contents/MacOS/PetTracker")
      File.write(probe, "")
      # The lane's own make passes its variables on (MAKEFLAGS): each plan here
      # says itself which rows it runs.
      plan = lambda do |flags = ""|
        IO.popen([{ "MAKEFLAGS" => nil, "MFLAGS" => nil, "MAKELEVEL" => nil }, "make", "-n", "-C", root, "-o", probe,
                  "LATENCY_BUILD_DIR=#{dir}", "LATENCY_FLAGS=#{flags}", "test-latency-macos"], &:read)
      end
      builds = lambda { |flags| plan.call(flags).scan("bash samples/pet_tracker/build.sh mac").size }
      { "" => 1, "--report-only" => 1, "--only pet_tracker" => 1, "--only pet_tracker,press --shard 2/7" => 1, "--only press,pet_tracker --shard 2/7" => 1,
        "--only press,slow --shard 1/7" => 0, "--only effect_05_marquee --shard 3/7 --reference-dir /tmp/references" => 0 }.each do |flags, count|
        assert_equal count, builds.call(flags), "LATENCY_FLAGS=#{flags}"
      end
      FileUtils.mkdir_p(File.dirname(app))
      File.write(app, "")
      File.chmod(0o755, app)
      refute_includes plan.call, "bash samples/pet_tracker/build.sh mac"
      assert_includes plan.call, "--pet-tracker #{app}"
    end
  end

  # What the poster plans from: the lane's own list, story row first.
  def test_the_lane_lists_the_story_as_a_row_of_its_own
    Dir.mktmpdir do |dir|
      probe = File.join(dir, "probe")
      File.write(probe, "#!/bin/sh\necho '[]'\n")
      File.chmod(0o755, probe)
      output, = capture_io { assert_equal 0, RunTapLatencyLane.new(["--probe", probe, "--list-rows"]).perform }
      rows = JSON.parse(output.lines.last)
      assert_equal({ "name" => "pet_tracker", "baseline_row" => nil, "reference_only" => false }, rows.first)
      assert_equal 1, rows.count { |row| row["name"] == "pet_tracker" }
    end
  end

  # One shard with only the story, on a Mac with this many cores of other
  # work; *run* stands for the measured app.
  def story_shard(cores, &run)
    Dir.mktmpdir do |dir|
      probe = File.join(dir, "probe")
      File.write(probe, "#!/bin/sh\n[ -z \"$PROBE_LIST_EFFECT_ROWS\" ] || echo '[]'\n")
      File.chmod(0o755, probe)
      lane = RunTapLatencyLane.new(["--probe", probe, "--only", "pet_tracker", "--shard", "2/7", "--out", File.join(dir, "out")])
      load = OutsideLoad.new(10)
      load.define_singleton_method(:start) { nil }
      load.define_singleton_method(:between) { |_from, _to, _cpu| cores }
      lane.define_singleton_method(:start_shard) { @outside_load = load }
      status = nil
      output, = capture_io do
        PetTrackerLatency.stub(:run, ->(*_arguments) { run.call }) do
          begin
            status = lane.perform
          rescue SystemExit => error
            status = error.status
          end
        end
      end
      return [status, output.lines.map(&:chomp)]
    end
  end

  def test_a_shard_with_only_the_story_reports_like_any_other
    gate = { row: "pet_tracker", gate: "22_theme_work", higher_is_better: false, measured: 9.0, limit: 16.0, status: "PASS", reason: "gate is <= 16.0 ms" }
    status, lines = story_shard(0.4) { [gate] }
    assert_equal [0, "tap-latency lane: PASS (1 gates; 0 known failures held at baseline)"], [status, lines.last]
    assert_equal ["cores other work kept busy during each row: pet_tracker 0.4", "rows run: pet_tracker"], lines[-3, 2]
    assert_equal 1, lines.grep(/\Apet_tracker {7}22 actions in \d+\.\d s\z/).size
    assert_equal ["| pet_tracker | 22_theme_work | <= 16.0 | 9.0 | n/a |  | PASS |"], lines.grep(/\A\| pet_tracker/)

    crossed = gate.merge(measured: 17.0, status: "FAIL")
    assert_equal [1, "tap-latency lane: FAIL (1 of 1 gates crossed)"], story_shard(2.0) { [crossed] }.then { |code, text| [code, text.last] }
    assert_equal [3, "tap-latency lane: MAC BUSY (2.1 cores in use by other work; 1 of 1 gates crossed)"],
      story_shard(2.1) { [crossed] }.then { |code, text| [code, text.last] }
  end

  def test_a_story_that_does_not_finish_fails_its_shard_even_on_a_busy_mac
    status, lines = story_shard(5.6) { raise ArgumentError, "Pet Tracker profile did not finish before ready" }
    assert_equal [2, "tap-latency lane: FAIL (probe did not finish)"], [status, lines.last]
    assert_includes lines, "| pet_tracker | probe | complete | Pet Tracker profile did not finish before ready | n/a | | FAIL |"
    assert_empty lines.grep(/\Arows run:/)
  end

  def test_profile_failure_names_the_last_completed_stage
    Dir.mktmpdir do |dir|
      {"before ready" => nil, "before done" => "ready", "with a capture error" => "error",
       "while collecting traces" => "ok"}.each do |message, marker|
        launch = lambda do |env, *_|
          take = File.join(env.fetch("RUNNER_TEMP"), "take.fixture")
          Dir.mkdir(take)
          File.write(File.join(take, "ready"), "mac") if marker
          File.write(File.join(take, "done"), marker) if %w[error ok].include?(marker)
          false
        end
        PetTrackerLatency.stub(:system, launch) do
          rejects("Pet Tracker profile did not finish #{message}") { PetTrackerLatency.run(RbConfig.ruby, dir) }
        end
      end
    end
  end
end
