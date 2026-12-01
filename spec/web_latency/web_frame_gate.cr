require "json"

# The web lanes' dropped-frame rule, shared by web_latency_probe.cr (with its
# effect pages), overlay_pages_probe.cr and surfaces_pages_probe.cr. The
# macOS tap-latency lane applies the same rule
# (spec/native_macos/latency/frame_gate.rb).
#
# A frame is dropped when a stretch of main-thread work runs longer than one
# refresh interval of the display under test. A stretch is tasks run back to
# back: tasks less than STRETCH_GAP_MICROSECONDS apart (or nested) are one
# stretch, since a gap that short leaves no time to produce a frame. The
# refresh interval is measured, never assumed: the median gap between
# REFRESH_SAMPLES requestAnimationFrame callbacks on the page (16.67 ms at
# 60 Hz, 8.33 ms at 120 Hz).
#
# The 4 ms budget stays a p95 of main-thread time per refresh interval, with
# the work binned into intervals of the measured length. A bin cannot hold
# more work than its own length, so the dropped-frame rule counts stretches,
# not bins; the busiest bin (max_ms) is recorded, not gated.
module WebFrameGate
  # Main-thread tasks less than this far apart are one stretch of work.
  STRETCH_GAP_MICROSECONDS = 1_000.0
  # The requestAnimationFrame gaps whose median is the refresh interval.
  REFRESH_SAMPLES = 120

  # A page expression that resolves to the median gap, in milliseconds,
  # between REFRESH_SAMPLES requestAnimationFrame callbacks.
  REFRESH_INTERVAL_SCRIPT = <<-JS
    new Promise((resolve) => {
      const stamps = [];
      const step = (time) => {
        stamps.push(time);
        if (stamps.length <= #{REFRESH_SAMPLES}) { requestAnimationFrame(step); return; }
        const gaps = stamps.slice(1).map((t, i) => t - stamps[i]).sort((a, b) => a - b);
        resolve(gaps[Math.floor(gaps.length / 2)]);
      };
      requestAnimationFrame(step);
    })
    JS

  # One main-thread task: its start and finish in trace microseconds.
  alias TaskSpan = {Float64, Float64}

  # The page gave no refresh interval, so no frame can be judged.
  class NoRefreshIntervalError < Exception
  end

  # The main thread's cost per refresh interval over a traced window, and
  # its stretches of work longer than one refresh interval.
  struct MainThreadCost
    include JSON::Serializable

    getter frames : Int32 = 0
    getter p95_ms : Float64 = -1.0
    getter max_ms : Float64 = -1.0
    getter refresh_interval_ms : Float64 = -1.0
    getter frames_over_refresh : Int32 = 0
    getter longest_work_ms : Float64 = -1.0

    def initialize(@frames : Int32, @p95_ms : Float64, @max_ms : Float64, @refresh_interval_ms : Float64,
                   @frames_over_refresh : Int32, @longest_work_ms : Float64)
    end

    # The placeholder a result holds before anything was traced.
    def self.unmeasured : MainThreadCost
      new(0, -1.0, -1.0, -1.0, -1, -1.0)
    end

    # The cost from the work in each refresh interval (*list_of_bin_ms*) and
    # the lengths of the stretches of work (*list_of_stretch_lengths_ms*),
    # judged against *interval_ms*.
    def self.from_work(list_of_bin_ms : Array(Float64), list_of_stretch_lengths_ms : Array(Float64), interval_ms : Float64) : MainThreadCost
      sorted = list_of_bin_ms.sort
      p95 = sorted[((sorted.size - 1) * 0.95).round.to_i]
      new(sorted.size, p95.round(3), sorted.last.round(3), interval_ms,
        list_of_stretch_lengths_ms.count { |ms| ms > interval_ms }, (list_of_stretch_lengths_ms.max? || 0.0).round(3))
    end
  end

  # The refresh interval *measured_ms* the page reported, rounded to the
  # microsecond; raises when the page gave none.
  def self.checked_refresh_interval(measured_ms : Float64) : Float64
    raise NoRefreshIntervalError.new("requestAnimationFrame gave no refresh interval") unless measured_ms > 0
    measured_ms.round(3)
  end

  # The main-thread work, in milliseconds, in each bin *interval_ms* long
  # from *window_start* to *window_end* (trace microseconds); work outside
  # the window is left out. *trailing_bins* adds empty bins after the
  # window's last.
  def self.work_per_interval_ms(list_of_spans : Array(TaskSpan), window_start : Float64, window_end : Float64,
                                interval_ms : Float64, trailing_bins : Int32 = 0) : Array(Float64)
    bin_microseconds = interval_ms * 1000.0
    bins = Array.new(((window_end - window_start) / bin_microseconds).ceil.to_i + trailing_bins, 0.0)
    list_of_spans.each do |(task_start, task_finish)|
      start = Math.max(task_start, window_start)
      finish = Math.min(task_finish, window_end)
      index = ((start - window_start) / bin_microseconds).to_i
      while start < finish && index < bins.size
        bin_end = window_start + (index + 1) * bin_microseconds
        bins[index] += Math.min(finish, bin_end) - start
        start = bin_end
        index += 1
      end
    end
    bins.map { |microseconds| microseconds / 1000.0 }
  end

  # The lengths, in milliseconds, of the stretches of work in
  # *list_of_spans*: tasks less than STRETCH_GAP_MICROSECONDS apart (or
  # nested) are one stretch.
  def self.work_stretch_lengths_ms(list_of_spans : Array(TaskSpan)) : Array(Float64)
    list_of_stretches = [] of TaskSpan
    list_of_spans.sort_by(&.[0]).each do |(start, finish)|
      last = list_of_stretches.last?
      if last && start - last[1] < STRETCH_GAP_MICROSECONDS
        list_of_stretches[-1] = {last[0], Math.max(last[1], finish)}
      else
        list_of_stretches << {start, finish}
      end
    end
    list_of_stretches.map { |stretch| (stretch[1] - stretch[0]) / 1000.0 }
  end
end
