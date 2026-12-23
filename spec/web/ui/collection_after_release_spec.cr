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

  describe UI::CollectionAfterRelease::TriggerTracker do
    it "learns the trigger from the bytes seen just before a collection it did not start" do
      tracker = UI::CollectionAfterRelease::TriggerTracker.new
      tracker.observe(1_u64, 10_u64, 0_u64, false)
      tracker.observe(1_u64, 70_u64, 0_u64, false)
      tracker.observe(2_u64, 3_u64, 0_u64, false)
      tracker.trigger_bytes.should eq(70_u64)
    end

    it "keeps the trigger through a run of early collections, observed one turn after each ends" do
      tracker = UI::CollectionAfterRelease::TriggerTracker.new
      tracker.observe(1_u64, 100_u64, 0_u64, false)
      tracker.observe(2_u64, 4_u64, 0_u64, false) # the allocating thread's collection: trigger 100
      collection_number = 2_u64
      bytes = 4_u64
      5.times do
        bytes += 60
        tracker.observe(collection_number, bytes, collection_number, false) # the turn that asks for one
        collection_number += 1
        bytes = 2_u64
        tracker.observe(collection_number, bytes, collection_number, false) # the next turn, after it ran
        tracker.trigger_bytes.should eq(100_u64)
      end
    end

    it "waits out a turn between its own collection and the note of it" do
      tracker = UI::CollectionAfterRelease::TriggerTracker.new
      tracker.observe(1_u64, 100_u64, 0_u64, false)
      tracker.observe(2_u64, 4_u64, 0_u64, false) # the allocating thread's: trigger 100
      tracker.observe(2_u64, 60_u64, 0_u64, false)
      tracker.observe(3_u64, 1_u64, 0_u64, true) # its own, not noted yet
      tracker.trigger_bytes.should eq(100_u64)
      tracker.observe(3_u64, 2_u64, 3_u64, false) # noted
      tracker.trigger_bytes.should eq(100_u64)
      tracker.observe(3_u64, 80_u64, 3_u64, false)
      tracker.observe(4_u64, 1_u64, 3_u64, false) # the allocating thread's again
      tracker.trigger_bytes.should eq(80_u64)
    end

    it "keeps the trigger when the allocating thread collects after its own with no turn between them" do
      tracker = UI::CollectionAfterRelease::TriggerTracker.new
      tracker.observe(1_u64, 100_u64, 0_u64, false)
      tracker.observe(2_u64, 4_u64, 0_u64, false)  # the allocating thread's: trigger 100
      tracker.observe(2_u64, 65_u64, 0_u64, false) # the turn that asks for a collection
      tracker.observe(4_u64, 1_u64, 3_u64, false)  # 3 was its own, 4 the allocating thread's
      tracker.trigger_bytes.should eq(100_u64)
      tracker.observe(4_u64, 90_u64, 3_u64, false)
      tracker.observe(5_u64, 1_u64, 3_u64, false) # the next one is learned again
      tracker.trigger_bytes.should eq(90_u64)
    end

    it "keeps the trigger in that order when a turn also fell between its own collection and the note of it" do
      tracker = UI::CollectionAfterRelease::TriggerTracker.new
      tracker.observe(1_u64, 100_u64, 0_u64, false)
      tracker.observe(2_u64, 4_u64, 0_u64, false)
      tracker.observe(2_u64, 65_u64, 0_u64, false)
      tracker.observe(3_u64, 1_u64, 0_u64, true)
      tracker.observe(4_u64, 2_u64, 3_u64, false)
      tracker.trigger_bytes.should eq(100_u64)
    end

    it "keeps the trigger when the allocating thread collects just before its own" do
      tracker = UI::CollectionAfterRelease::TriggerTracker.new
      tracker.observe(1_u64, 100_u64, 0_u64, false)
      tracker.observe(2_u64, 4_u64, 0_u64, false)
      tracker.observe(2_u64, 65_u64, 0_u64, false)
      tracker.observe(4_u64, 1_u64, 4_u64, false) # 3 the allocating thread's, 4 its own
      tracker.trigger_bytes.should eq(100_u64)
    end

    it "learns again when the allocating thread collects between two early ones" do
      tracker = UI::CollectionAfterRelease::TriggerTracker.new
      tracker.observe(1_u64, 100_u64, 0_u64, false)
      tracker.observe(2_u64, 5_u64, 0_u64, false)
      tracker.observe(3_u64, 2_u64, 3_u64, false)
      tracker.observe(3_u64, 90_u64, 3_u64, false)
      tracker.observe(4_u64, 1_u64, 3_u64, false)
      tracker.trigger_bytes.should eq(90_u64)
    end

    it "has no trigger before its first observed collection" do
      tracker = UI::CollectionAfterRelease::TriggerTracker.new
      tracker.observe(1_u64, 50_u64, 0_u64, false)
      tracker.trigger_bytes.should eq(0_u64)
      tracker.observe(1_u64, 60_u64, 0_u64, false) # still the same collection
      tracker.trigger_bytes.should eq(0_u64)
    end

    it "learns nothing when no allocation was seen before a collection, and learns from 1 byte on" do
      tracker = UI::CollectionAfterRelease::TriggerTracker.new
      tracker.observe(1_u64, 0_u64, 0_u64, false)
      tracker.observe(2_u64, 1_u64, 0_u64, false)
      tracker.trigger_bytes.should eq(0_u64)
      tracker.observe(3_u64, 5_u64, 0_u64, false)
      tracker.trigger_bytes.should eq(1_u64)
    end
  end
end
