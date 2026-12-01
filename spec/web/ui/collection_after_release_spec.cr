require "spec"
require "../../../src/ui"

describe UI::CollectionAfterRelease do
  describe ".collection_due?" do
    it "is due right after a release once the allocation reaches the trigger fraction" do
      UI::CollectionAfterRelease.collection_due?(60_u64, 100_u64, 20.milliseconds, false).should be_true
    end

    it "waits while the allocation is below the trigger fraction" do
      UI::CollectionAfterRelease.collection_due?(59_u64, 100_u64, 20.milliseconds, false).should be_false
    end

    it "waits until a trigger has been seen" do
      UI::CollectionAfterRelease.collection_due?(1_000_u64, 0_u64, 20.milliseconds, false).should be_false
    end

    it "waits while a mouse button is held, so a drag is never interrupted" do
      UI::CollectionAfterRelease.collection_due?(90_u64, 100_u64, 20.milliseconds, true).should be_false
    end

    it "waits when the last release is older than the release window" do
      UI::CollectionAfterRelease.collection_due?(90_u64, 100_u64, 150.milliseconds, false).should be_false
    end
  end

  describe UI::CollectionAfterRelease::TriggerTracker do
    it "learns the trigger from the bytes seen just before a collection it did not start" do
      tracker = UI::CollectionAfterRelease::TriggerTracker.new
      tracker.observe(1_u64, 10_u64, false)
      tracker.observe(1_u64, 70_u64, false)
      tracker.observe(2_u64, 3_u64, false)
      tracker.trigger_bytes.should eq(70_u64)
    end

    it "keeps the learned trigger across a collection it started itself" do
      tracker = UI::CollectionAfterRelease::TriggerTracker.new
      tracker.observe(1_u64, 70_u64, false)
      tracker.observe(2_u64, 5_u64, false)
      tracker.observe(2_u64, 45_u64, false)
      tracker.observe(3_u64, 2_u64, true)
      tracker.trigger_bytes.should eq(70_u64)
    end

    it "has no trigger before its first observed collection" do
      tracker = UI::CollectionAfterRelease::TriggerTracker.new
      tracker.observe(1_u64, 50_u64, false)
      tracker.trigger_bytes.should eq(0_u64)
    end
  end
end
