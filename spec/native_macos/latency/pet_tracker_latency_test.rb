require "minitest/autorun"
require "tmpdir"
require_relative "pet_tracker_latency"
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
end
