require "minitest/autorun"
require "tmpdir"
require_relative "pet_tracker_latency"
require_relative "../../../scripts/check_tap_latency_for_open_branches"

class PetTrackerLatencyTest < Minitest::Test
  MS = 1_000_000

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
      assert_raises(ArgumentError) { PetTrackerLatency.read(dir) }
      actions[3][3] = "signin"
      File.write(file, actions.map(&:to_csv).join)
      error = assert_raises(ArgumentError) { PetTrackerLatency.read(dir) }
      assert_equal "unexpected action or page at 4", error.message
    end
  end

  def test_missing_empty_and_incomplete_traces_are_rejected
    Dir.mktmpdir do |dir|
      assert_raises(Errno::ENOENT) { PetTrackerLatency.read(dir) }
      %w[display actions passes].each { |key| File.write(File.join(dir, "profile-mac-#{key}.csv"), "") }
      assert_raises(ArgumentError) { PetTrackerLatency.read(dir) }
    end
    ticks = (0..3000).map { |i| i * 10 * MS }
    cues = PetTrackerLatency::STORY.map { |time, _, _| (time * 1e9).round }
    passes = cues.map { |at| [at, at + MS] }
    [[], ticks.take(2000), ticks.reverse, ticks + [ticks.last]].each do |bad|
      assert_raises(ArgumentError) { PetTrackerLatency.measure(bad, cues, passes) }
    end
    [[], passes.reverse, passes.drop(1), [[5, 4]]].each do |bad|
      assert_raises(ArgumentError) { PetTrackerLatency.measure(ticks, cues, bad) }
    end
    assert_raises(ArgumentError) { PetTrackerLatency.measure(ticks, cues.drop(1), passes) }
  end
end
