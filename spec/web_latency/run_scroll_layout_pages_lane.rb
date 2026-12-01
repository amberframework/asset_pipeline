# Runs the web lane for the scroll and grid layout wave's catalog pages (BUILD_PLAN C7):
# the same pinned and verified Chrome for Testing as the control lane
# (run_web_latency_lane.rb), the scroll layout probe, and its gates in
# scroll_layout_thresholds.yml.
#
#   /usr/bin/ruby spec/web_latency/run_scroll_layout_pages_lane.rb [--out DIR] [--cache DIR]
#
# Exit status: 0 every gate passed; 1 a gate was crossed; 2 the lane could
# not run.
require_relative "run_web_latency_lane"

class RunScrollLayoutPagesLane < RunWebLatencyLane
  # The scroll layout lane runs only its own probe; the control lane's overlay
  # pages are judged there.
  def extra_probes
    []
  end

  private

  def build_probe(name = "scroll_layout_pages_probe")
    super(name)
  end

  def thresholds_path
    File.join(LANE_DIR, "scroll_layout_thresholds.yml")
  end

  # The control lane's Reduce Motion checks read the lifecycle page; the
  # scroll layout pages have no timed motion; their checks are gates.
  def reduced_motion_checks(_result)
    {}
  end
end

exit RunScrollLayoutPagesLane.new(ARGV).perform if $PROGRAM_NAME == __FILE__
