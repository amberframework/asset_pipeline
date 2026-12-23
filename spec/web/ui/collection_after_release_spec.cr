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
    it "is a third of the libraries' data and the live heap together" do
      UI::CollectionAfterRelease.estimated_trigger(54_000_000_u64, 0_u64).should eq(18_000_000_u64)
      UI::CollectionAfterRelease.estimated_trigger(54_000_000_u64, 6_000_000_u64).should eq(20_000_000_u64)
    end

    it "is 0 below three bytes, so nothing is due" do
      UI::CollectionAfterRelease.estimated_trigger(0_u64, 0_u64).should eq(0_u64)
      UI::CollectionAfterRelease.estimated_trigger(2_u64, 0_u64).should eq(0_u64)
      UI::CollectionAfterRelease.estimated_trigger(2_u64, 1_u64).should eq(1_u64)
    end
  end

  describe UI::CollectionAfterRelease::TriggerTracker do
    it "gives the estimate until it has learned the trigger, then the learned one" do
      tracker = UI::CollectionAfterRelease::TriggerTracker.new
      tracker.trigger_bytes_or(0_u64).should eq(0_u64)
      tracker.trigger_bytes_or(40_u64).should eq(40_u64)
      tracker.observe(1_u64, 70_u64, 0_u64)
      tracker.trigger_bytes_or(40_u64).should eq(40_u64)
      tracker.observe(2_u64, 3_u64, 0_u64) # the allocating thread's collection
      tracker.trigger_bytes_or(40_u64).should eq(70_u64)
      tracker.trigger_bytes_or(90_u64).should eq(70_u64)
    end

    it "keeps the estimate through a collection this module started" do
      tracker = UI::CollectionAfterRelease::TriggerTracker.new
      tracker.observe(1_u64, 30_u64, 0_u64)
      tracker.observe(2_u64, 1_u64, 2_u64)
      tracker.trigger_bytes_or(40_u64).should eq(40_u64)
    end

    it "learns the trigger from the bytes seen just before a collection it did not start" do
      tracker = UI::CollectionAfterRelease::TriggerTracker.new
      tracker.observe(1_u64, 10_u64, 0_u64)
      tracker.observe(1_u64, 70_u64, 0_u64)
      tracker.observe(2_u64, 3_u64, 0_u64)
      tracker.trigger_bytes.should eq(70_u64)
    end

    it "keeps the trigger through a run of early collections, observed one turn after each ends" do
      tracker = UI::CollectionAfterRelease::TriggerTracker.new
      tracker.observe(1_u64, 100_u64, 0_u64)
      tracker.observe(2_u64, 4_u64, 0_u64) # the allocating thread's collection: trigger 100
      collection_number = 2_u64
      bytes = 4_u64
      5.times do
        bytes += 60
        tracker.observe(collection_number, bytes, collection_number) # the turn that asks for one
        collection_number += 1
        bytes = 2_u64
        tracker.observe(collection_number, bytes, collection_number) # the next turn, after it ran
        tracker.trigger_bytes.should eq(100_u64)
      end
    end

    it "learns again when the allocating thread collects between two early ones" do
      tracker = UI::CollectionAfterRelease::TriggerTracker.new
      tracker.observe(1_u64, 100_u64, 0_u64)
      tracker.observe(2_u64, 5_u64, 0_u64)
      tracker.observe(3_u64, 2_u64, 3_u64)
      tracker.observe(3_u64, 90_u64, 3_u64)
      tracker.observe(4_u64, 1_u64, 3_u64)
      tracker.trigger_bytes.should eq(90_u64)
    end

    it "has no trigger before its first observed collection" do
      tracker = UI::CollectionAfterRelease::TriggerTracker.new
      tracker.observe(1_u64, 50_u64, 0_u64)
      tracker.trigger_bytes.should eq(0_u64)
    end
  end
end
