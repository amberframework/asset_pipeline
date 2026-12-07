require "../spec_helper"
require "../../web_latency/web_frame_gate"

# The web lanes' dropped-frame rule (spec/web_latency/web_frame_gate.cr):
# stretches of main-thread work longer than one measured refresh interval.
# Times are trace microseconds.
describe WebFrameGate do
  describe ".work_stretch_lengths_ms" do
    it "joins tasks less than 1 ms apart, and nested tasks, into one stretch" do
      list_of_spans = [{0.0, 9_000.0}, {9_500.0, 18_500.0}, {2_000.0, 3_000.0}]
      WebFrameGate.work_stretch_lengths_ms(list_of_spans).should eq([18.5])
    end

    it "keeps tasks 1 ms or more apart as separate stretches, in any order" do
      list_of_spans = [{11_000.0, 20_000.0}, {0.0, 9_000.0}]
      WebFrameGate.work_stretch_lengths_ms(list_of_spans).should eq([9.0, 9.0])
    end

    it "returns nothing for no tasks" do
      WebFrameGate.work_stretch_lengths_ms([] of WebFrameGate::TaskSpan).should be_empty
    end
  end

  describe ".work_per_interval_ms" do
    it "splits a task across bins one refresh interval long" do
      list_of_spans = [{5_000.0, 20_000.0}]
      WebFrameGate.work_per_interval_ms(list_of_spans, 0.0, 20_000.0, 10.0).should eq([5.0, 10.0])
    end

    it "leaves out work outside the window and adds trailing empty bins" do
      list_of_spans = [{-5_000.0, 5_000.0}, {25_000.0, 30_000.0}]
      WebFrameGate.work_per_interval_ms(list_of_spans, 0.0, 20_000.0, 10.0, trailing_bins: 1).should eq([5.0, 0.0, 0.0])
    end
  end

  describe WebFrameGate::MainThreadCost do
    describe ".from_work" do
      it "counts a stretch longer than the interval as a dropped frame, though no bin holds more than the interval" do
        # 16.4 ms of back-to-back work at 60 Hz makes its refresh; 16.8 ms does not.
        cost = WebFrameGate::MainThreadCost.from_work([16.4, 0.4], [16.4, 16.8], 16.667)
        cost.frames.should eq(2)
        cost.max_ms.should eq(16.4)
        cost.refresh_interval_ms.should eq(16.667)
        cost.frames_over_refresh.should eq(1)
        cost.longest_work_ms.should eq(16.8)
      end

      it "judges against a 120 Hz interval when that is what was measured" do
        cost = WebFrameGate::MainThreadCost.from_work([4.0], [9.0], 8.333)
        cost.frames_over_refresh.should eq(1)
      end
    end
  end

  describe ".checked_refresh_interval" do
    it "rounds the measured interval to the microsecond" do
      WebFrameGate.checked_refresh_interval(16.66666).should eq(16.667)
    end

    it "raises when the page measured no interval, instead of assuming 60 Hz" do
      expect_raises(WebFrameGate::NoRefreshIntervalError) { WebFrameGate.checked_refresh_interval(-1.0) }
      expect_raises(WebFrameGate::NoRefreshIntervalError) { WebFrameGate.checked_refresh_interval(0.0) }
    end
  end
end
