require "spec"
require "../../src/ui"
require "./support/own_process"

# When the garbage collector stops an app (`UI::CollectionAfterRelease`), with
# the real collector thread and without a window.
{% if flag?(:macos) %}
  module CollectionAfterReleaseSpec
    # Releases a control and goes through run-loop turns, one after another
    # without a pause, until the collector thread has collected. Returns
    # whether it did within a second.
    def self.release_until_collected : Bool
      before = GC.prof_stats.gc_no
      give_up_at = Time.instant + 1.second
      UI::CollectionAfterRelease.note_control_activated
      while Time.instant < give_up_at
        UI::CollectionAfterRelease.consider_collecting
        if GC.prof_stats.gc_no > before
          # The turns right after the threads run again, in which the
          # collector thread has not yet noted its collection.
          2_000.times { UI::CollectionAfterRelease.consider_collecting }
          return true
        end
      end
      false
    end

    # Allocates until *byte_count* bytes have been allocated since the last
    # collection.
    def self.allocate(byte_count : UInt64) : Nil
      while GC.prof_stats.bytes_since_gc < byte_count
        Bytes.new(4_096)
      end
    end
  end

  describe UI::CollectionAfterRelease do
    it_in_its_own_process "never learns the trigger from a collection it started itself" do
      collections = UI::CollectionAfterRelease
      collections.start
      # A collection this module did not start, seen after 4 MB: the trigger.
      CollectionAfterReleaseSpec.allocate(4_000_000)
      collections.consider_collecting
      GC.collect
      collections.consider_collecting
      learned = collections.learned_trigger_bytes
      learned.should be >= 4_000_000

      100.times do
        CollectionAfterReleaseSpec.allocate(learned * 65 // 100)
        CollectionAfterReleaseSpec.release_until_collected.should be_true
        collections.learned_trigger_bytes.should eq(learned)
      end
    end
  end
{% end %}
