# Runs the web lane for the surfaces wave's catalog pages (BUILD_PLAN C5):
# the same pinned and verified Chrome for Testing as the control lane
# (run_web_latency_lane.rb), the surfaces probe, and its gates in
# surfaces_thresholds.yml.
#
#   /usr/bin/ruby spec/web_latency/run_surfaces_pages_lane.rb [--out DIR] [--cache DIR]
#
# Exit status: 0 every gate passed; 1 a gate was crossed; 2 the lane could
# not run.
require_relative "run_web_latency_lane"

class RunSurfacesPagesLane < RunWebLatencyLane
  private

  def build_probe
    output = File.join(REPO_ROOT, "build/web-latency/surfaces_pages_probe")
    FileUtils.mkdir_p(File.dirname(output))
    run!(@crystal, "build", File.join(LANE_DIR, "surfaces_pages_probe.cr"), "-o", output)
    output
  end

  def thresholds_path
    File.join(LANE_DIR, "surfaces_thresholds.yml")
  end

  # The control lane's Reduce Motion checks read the lifecycle page; the
  # surfaces probe checks its own fades and reports them as gates.
  def reduced_motion_checks(_result)
    {}
  end
end

exit RunSurfacesPagesLane.new(ARGV).perform if $PROGRAM_NAME == __FILE__
