# Unit tests for the web latency lane runners: which probes each lane runs
# after its own, and that a subclass's build_probe still takes the probe name
# the base perform passes it. Standard library only; builds and runs nothing:
#
#   /usr/bin/ruby spec/web_latency/run_web_latency_lane_test.rb
require "minitest/autorun"
require_relative "run_surfaces_pages_lane"

class RunWebLatencyLaneTest < Minitest::Test
  # Records the probe names perform would build, instead of compiling them.
  module RecordsBuilds
    def list_of_built_probes
      @list_of_built_probes ||= []
    end

    private

    def build_probe(*arguments)
      list_of_built_probes << super(*arguments)
    end

    def run!(*command)
      return command.last if command[1] == "build"
      ""
    end
  end

  def test_control_lane_runs_the_overlay_pages_after_its_own
    lane = RunWebLatencyLane.new([])
    assert_equal [["overlay_pages_probe", "overlay_thresholds.yml", "overlays"]], lane.extra_probes
  end

  def test_surfaces_lane_runs_no_extra_probes
    assert_equal [], RunSurfacesPagesLane.new([]).extra_probes
  end

  def test_surfaces_build_probe_takes_an_optional_name
    arity = RunSurfacesPagesLane.instance_method(:build_probe).arity
    assert_equal(-1, arity, "build_probe must accept the name the base perform passes")
  end

  def test_surfaces_build_probe_defaults_to_the_surfaces_probe
    lane = RunSurfacesPagesLane.new([])
    lane.extend(RecordsBuilds)
    lane.send(:build_probe)
    lane.send(:build_probe, "overlay_pages_probe")
    assert_equal %w[surfaces_pages_probe overlay_pages_probe], lane.list_of_built_probes.map { |path| File.basename(path) }
  end

  def test_every_extra_probe_and_thresholds_file_exists
    [RunWebLatencyLane, RunSurfacesPagesLane].each do |lane_class|
      lane_class.new([]).extra_probes.each do |probe_name, thresholds, _label|
        assert File.exist?(File.join(RunWebLatencyLane::LANE_DIR, "#{probe_name}.cr")), "#{lane_class}: #{probe_name}.cr"
        assert File.exist?(File.join(RunWebLatencyLane::LANE_DIR, thresholds)), "#{lane_class}: #{thresholds}"
      end
    end
  end
end
