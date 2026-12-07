# frame_gate.rb: the dropped-frame rule of the macOS tap-latency lane, shared
# by effect_frame_cost.rb (the effect rows' gate) and tap_latency_analysis.rb
# (the dropped-frame column). The web latency lane applies the same rule
# (spec/web_latency/web_latency_probe.cr).
#
# A frame is dropped when the main thread cannot hand Core Animation a frame
# before the display's next refresh. The display under test sets that
# deadline: one refresh interval, measured from the probe's display link (the
# median gap between its VSYNC ticks in rows.txt), never assumed. At 60 Hz it
# is 16.67 ms; at 120 Hz it is 8.33 ms.
#
# The rule counts stretches of main-thread work longer than one refresh
# interval. A stretch is run-loop passes (ITER_START to ITER_END) run back to
# back: passes less than STRETCH_GAP_NS apart are one stretch, since a gap
# that short leaves no time to produce a frame. A stretch longer than the
# interval keeps the display from getting a frame on time.
#
# The 4 ms budget stays a p95 of main-thread time per refresh interval (work
# binned tick to tick). A bin cannot hold more work than its own length, so
# the dropped-frame rule counts stretches, not bins: 16.1 to 16.4 ms of work
# in a 16.67 ms refresh still makes that refresh, and the old fixed 16 ms
# limit on bins failed it.
module FrameGate
  STRETCH_GAP_NS = 1_000_000

  module_function

  # The display's refresh interval in nanoseconds: the median gap between
  # consecutive display-link *ticks* (sorted, in nanoseconds), or nil when
  # there are fewer than two.
  def refresh_interval_ns(ticks)
    gaps = ticks.each_cons(2).map { |earlier_tick, later_tick| later_tick - earlier_tick }.select(&:positive?)
    return nil if gaps.empty?
    gaps.sort[gaps.size / 2]
  end

  # The stretches of main-thread work in *passes* ([start, finish] in
  # nanoseconds): passes less than STRETCH_GAP_NS apart merge into one
  # [start, finish] stretch.
  def stretches(passes)
    passes.sort_by(&:first).each_with_object([]) do |(start, finish), list_of_stretches|
      last = list_of_stretches.last
      if last && start - last[1] < STRETCH_GAP_NS
        last[1] = [last[1], finish].max
      else
        list_of_stretches << [start, finish]
      end
    end
  end

  # The stretches of *passes* longer than *interval_ns*.
  def stretches_over(passes, interval_ns)
    stretches(passes).select { |start, finish| finish - start > interval_ns }
  end
end
