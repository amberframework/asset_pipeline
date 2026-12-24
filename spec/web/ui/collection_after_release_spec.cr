require "spec"
require "../../../src/ui"

describe UI::CollectionAfterRelease do
  describe ".collection_due?" do
    it "is due right after an activation once the allocation reaches the trigger share" do
      UI::CollectionAfterRelease.collection_due?(60_u64, 100_u64, 20.milliseconds, false).should be_true
    end

    it "waits while the allocation is below the trigger share" do
      UI::CollectionAfterRelease.collection_due?(59_u64, 100_u64, 20.milliseconds, false).should be_false
    end

    it "waits until a trigger has been seen" do
      UI::CollectionAfterRelease.collection_due?(1_000_u64, 0_u64, 20.milliseconds, false).should be_false
    end

    it "waits while a mouse button is held, so a drag is never interrupted" do
      UI::CollectionAfterRelease.collection_due?(90_u64, 100_u64, 20.milliseconds, true).should be_false
    end

    it "waits when the last activation is older than the activation window" do
      UI::CollectionAfterRelease.collection_due?(90_u64, 100_u64, 150.milliseconds, false).should be_false
    end
  end

  describe ".estimated_trigger" do
    it "is a third of the loaded data and twice the live heap together" do
      UI::CollectionAfterRelease.estimated_trigger(54_000_000_u64, 0_u64).should eq(18_000_000_u64)
      UI::CollectionAfterRelease.estimated_trigger(54_000_000_u64, 6_000_000_u64).should eq(22_000_000_u64)
    end

    it "is 0 below three bytes, so nothing is due" do
      UI::CollectionAfterRelease.estimated_trigger(0_u64, 0_u64).should eq(0_u64)
      UI::CollectionAfterRelease.estimated_trigger(2_u64, 0_u64).should eq(0_u64)
      UI::CollectionAfterRelease.estimated_trigger(1_u64, 1_u64).should eq(1_u64)
    end
  end

  # Each observation gives all bytes allocated before the last collection, so
  # the difference between two numbers is what one collection waited for.
  describe UI::CollectionAfterRelease::TriggerTracker do
    it "has no trigger before its first observed collection" do
      tracker = UI::CollectionAfterRelease::TriggerTracker.new
      tracker.observe(1_u64, 50_u64, 0_u64, 40_u64, false)
      tracker.observe(1_u64, 50_u64, 0_u64, 40_u64, false)
      tracker.trigger_bytes.should eq(0_u64)
    end

    it "learns the bytes allocated between two collections when it did not start the second" do
      tracker = UI::CollectionAfterRelease::TriggerTracker.new
      tracker.observe(1_u64, 10_u64, 0_u64, 40_u64, false)
      tracker.observe(2_u64, 80_u64, 0_u64, 40_u64, false)
      tracker.trigger_bytes.should eq(70_u64)
    end

    it "keeps the trigger through a run of its own collections, and learns again after them" do
      tracker = UI::CollectionAfterRelease::TriggerTracker.new
      tracker.observe(1_u64, 0_u64, 0_u64, 40_u64, false)
      tracker.observe(2_u64, 100_u64, 0_u64, 40_u64, false)
      (3_u64..7_u64).each do |number|
        tracker.observe(number, 100_u64 + (number - 2) * 60, number, 40_u64, false)
        tracker.trigger_bytes.should eq(100_u64)
      end
      tracker.observe(8_u64, 490_u64, 7_u64, 40_u64, false)
      tracker.trigger_bytes.should eq(90_u64)
    end

    it "waits out a turn between its own collection and the note of it" do
      tracker = UI::CollectionAfterRelease::TriggerTracker.new
      tracker.observe(1_u64, 0_u64, 0_u64, 40_u64, false)
      tracker.observe(2_u64, 100_u64, 0_u64, 40_u64, false)
      tracker.observe(3_u64, 160_u64, 0_u64, 40_u64, true) # its own, not noted yet
      tracker.trigger_bytes.should eq(100_u64)
      tracker.observe(3_u64, 160_u64, 3_u64, 40_u64, false) # noted
      tracker.trigger_bytes.should eq(100_u64)
      tracker.observe(4_u64, 240_u64, 3_u64, 40_u64, false)
      tracker.trigger_bytes.should eq(80_u64)
    end

    it "learns nothing from two collections since the last turn, and learns from the next one" do
      tracker = UI::CollectionAfterRelease::TriggerTracker.new
      tracker.observe(1_u64, 0_u64, 0_u64, 40_u64, false)
      tracker.observe(3_u64, 160_u64, 2_u64, 40_u64, false)
      tracker.trigger_bytes.should eq(0_u64)
      tracker.observe(4_u64, 260_u64, 2_u64, 40_u64, false)
      tracker.trigger_bytes.should eq(100_u64)
    end

    describe "#trigger_bytes_or" do
      it "gives the estimate until it has learned the trigger, then the learned one" do
        tracker = UI::CollectionAfterRelease::TriggerTracker.new
        tracker.trigger_bytes_or(0_u64).should eq(0_u64)
        tracker.trigger_bytes_or(40_u64).should eq(40_u64)
        tracker.observe(1_u64, 0_u64, 0_u64, 40_u64, false)
        tracker.observe(2_u64, 30_u64, 2_u64, 40_u64, false) # its own
        tracker.trigger_bytes_or(40_u64).should eq(40_u64)
        tracker.observe(3_u64, 100_u64, 2_u64, 40_u64, false)
        tracker.trigger_bytes_or(40_u64).should eq(70_u64)
      end

      it "gives the estimate again once it has doubled since the trigger was learned" do
        tracker = UI::CollectionAfterRelease::TriggerTracker.new
        tracker.observe(1_u64, 0_u64, 0_u64, 40_u64, false)
        tracker.observe(2_u64, 10_u64, 0_u64, 40_u64, false)
        tracker.trigger_bytes_or(79_u64).should eq(10_u64)
        tracker.trigger_bytes_or(80_u64).should eq(80_u64)
        # Learned again with the larger heap: valid until that one doubles.
        tracker.observe(3_u64, 35_u64, 0_u64, 80_u64, false)
        tracker.trigger_bytes_or(80_u64).should eq(25_u64)
        tracker.trigger_bytes_or(159_u64).should eq(25_u64)
        tracker.trigger_bytes_or(160_u64).should eq(160_u64)
      end

      it "gives the estimate when the trigger was learned before there was one" do
        tracker = UI::CollectionAfterRelease::TriggerTracker.new
        tracker.observe(1_u64, 0_u64, 0_u64, 0_u64, false)
        tracker.observe(2_u64, 10_u64, 0_u64, 0_u64, false)
        tracker.trigger_bytes_or(40_u64).should eq(40_u64)
      end
    end
  end
end
