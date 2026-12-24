require "spec"
require "../../src/ui"
require "./support/own_process"

# Issue #268: when the garbage collector stops an app, and for how long. The
# specs run the real collector thread, and mount the 120-row screen of the
# tap-latency lane's `effect_28_image_load_priority_120` without a window.
{% if flag?(:macos) %}
  module CollectionAfterReleaseSpec
    alias Pages = UI::Native::LoadedDataPages

    # Waits for the collector thread, up to *deadline*.
    def self.wait_until(deadline : Time::Span = 5.seconds, &) : Bool
      give_up_at = Time.instant + deadline
      until yield
        return false if Time.instant > give_up_at
        sleep 2.milliseconds
      end
      true
    end

    # Allocates until *share* percent of the estimated trigger is reached,
    # as the taps of an app do.
    def self.allocate_up_to(share : UInt64) : Nil
      goal = UI::CollectionAfterRelease.estimated_trigger_bytes * share // 100
      while GC.prof_stats.bytes_since_gc < goal
        Bytes.new(4_096)
      end
    end

    # Page faults of the process so far, disk reads included.
    def self.page_faults : UInt64
      LibC.getrusage(LibC::RUSAGE_SELF, out usage)
      usage.ru_minflt.to_u64 + usage.ru_majflt.to_u64
    end

    @@faults_at_mark_start = 0_u64
    class_getter list_of_page_faults_per_mark = [] of UInt64

    # Notes the page faults of each collection's mark, during which every
    # thread is stopped. The callback allocates nothing: the list has room.
    def self.watch_marks : Nil
      @@list_of_page_faults_per_mark = Array(UInt64).new(64)
      LibGC.set_on_collection_event(->(event : LibGC::EventType) {
        case event
        when .mark_start? then @@faults_at_mark_start = page_faults
        when .mark_end?
          list = @@list_of_page_faults_per_mark
          list << page_faults - @@faults_at_mark_start if list.size < 64
        end
      })
    end

    def self.collection_number : UInt64
      GC.prof_stats.gc_no
    end

    # Releases a control and goes through run-loop turns, one after another
    # without a pause, until the collector thread has collected. Returns
    # whether it did within a second.
    def self.release_until_collected : Bool
      before = collection_number
      give_up_at = Time.instant + 1.second
      UI::CollectionAfterRelease.note_control_activated
      while Time.instant < give_up_at
        UI::CollectionAfterRelease.consider_collecting
        if collection_number > before
          # The turns right after the threads run again, in which the
          # collector thread has not yet noted its collection.
          2_000.times { UI::CollectionAfterRelease.consider_collecting }
          return true
        end
      end
      false
    end

    ROW_COUNT  = 120
    IMAGE_URLS = {"hero_image.png", "hero_image_alt.png"}.map do |file_name|
      "file://#{File.expand_path("latency/fixtures/#{file_name}", __DIR__)}"
    end

    # The lane's screen after *tap_count* taps (`TapLatencyProbe.build_screen`):
    # a button and a label over 120 rows of label, button, toggle and image.
    def self.build_screen(tap_count : UInt8) : UI::View
      root = UI::VStack.new(spacing: 6.0)
      root << UI::Button.new("Tap me") { }
      root << UI::Label.new("Taps: #{tap_count}")
      list = UI::VStack.new(spacing: 6.0)
      ROW_COUNT.times do |index|
        row = UI::HStack.new(spacing: 8.0)
        row << UI::Label.new("Row #{index} · item #{index * 7 + tap_count}")
        row << UI::Button.new("Edit #{index}") { }
        row << UI::Toggle.new("On", index.even?)
        image = UI::AsyncImage.new(IMAGE_URLS[tap_count % 2])
        image.load_priority = UI::LoadPriority::High
        image.minimum_width = 32.0
        image.maximum_width = 32.0
        image.aspect_ratio(16, 9)
        row << image
        list << row
      end
      scroller = UI::ScrollView.new(list)
      scroller.frame_height = 760.0
      root << scroller
      root
    end

    # Tap number *tap_count*: the tree is built again and patched. Returns
    # the bytes the build and the patch allocated.
    def self.tap(screen : UI::MountedScreen, tap_count : UInt8) : {UInt64, UInt64}
      before = GC.stats.total_bytes
      view = build_screen(tap_count)
      built = GC.stats.total_bytes
      screen.update(view)
      UI::MainQueue.drain
      {built - before, GC.stats.total_bytes - built}
    end
  end

  describe UI::CollectionAfterRelease do
    it_in_its_own_process "collects after a release before the collector has ever started a collection by itself" do
      collections = UI::CollectionAfterRelease
      spec = CollectionAfterReleaseSpec
      spec.watch_marks
      collections.start

      # The first turn's end asks for the estimate; no collection yet.
      collections.consider_collecting
      spec.wait_until { collections.estimated_trigger_bytes > 0 }.should be_true

      # Below the share of the trigger, a release starts nothing.
      before = spec.collection_number
      collections.note_control_activated
      collections.consider_collecting
      spec.wait_until(100.milliseconds) { spec.collection_number > before }.should be_false

      # Past it, the next release does.
      spec.allocate_up_to(70_u64)
      spec.collection_number.should eq(before)
      collections.note_control_activated
      collections.consider_collecting
      spec.wait_until { spec.collection_number > before }.should be_true

      # The collector thread read the pages before it stopped the app
      # (1,607 page faults without that).
      spec.wait_until { !spec.list_of_page_faults_per_mark.empty? }.should be_true
      spec.list_of_page_faults_per_mark.first.should be < 300

      # And the one after that, so later taps are protected too.
      after_first = spec.collection_number
      spec.wait_until { GC.prof_stats.bytes_since_gc < 1_000_000 }.should be_true
      spec.allocate_up_to(70_u64)
      collections.note_control_activated
      collections.consider_collecting
      spec.wait_until { spec.collection_number > after_first }.should be_true
    end

    it_in_its_own_process "never learns the trigger from a collection it started itself" do
      collections = UI::CollectionAfterRelease
      spec = CollectionAfterReleaseSpec
      collections.start
      collections.consider_collecting
      spec.wait_until { collections.estimated_trigger_bytes > 0 }.should be_true
      # A collection this module did not start, after more than 4 MB: the
      # trigger.
      while GC.prof_stats.bytes_since_gc < 4_000_000
        Bytes.new(4_096)
      end
      collections.consider_collecting
      GC.collect
      collections.consider_collecting
      learned = collections.learned_trigger_bytes
      learned.should be >= 4_000_000

      100.times do
        while GC.prof_stats.bytes_since_gc < learned * 65 // 100
          Bytes.new(4_096)
        end
        spec.release_until_collected.should be_true
        collections.learned_trigger_bytes.should eq(learned)
      end
    end
  end

  describe UI::Native::LoadedDataPages do
    describe ".read_pages" do
      page = 16_384_u64

      it "reads nothing of an empty section" do
        memory = Bytes.new(1)
        CollectionAfterReleaseSpec::Pages.read_pages(memory.to_unsafe, 0_u64, page).should eq(0_u32)
      end

      it "reads each page that the bytes reach once" do
        memory = Pointer(UInt8).malloc(page * 4)
        first_page = Pointer(UInt8).new((memory.address // page + 1) * page)
        pages = CollectionAfterReleaseSpec::Pages
        pages.read_pages(first_page, 1_u64, page).should eq(1_u32)
        pages.read_pages(first_page, page, page).should eq(1_u32)
        pages.read_pages(first_page, page + 1, page).should eq(2_u32)
        pages.read_pages(first_page + (page - 1), 1_u64, page).should eq(1_u32)
        pages.read_pages(first_page + (page - 1), 2_u64, page).should eq(2_u32)
      end
    end

    describe ".stays_loaded?" do
      it "is true for the program and the shared cache's libraries, false for other libraries and plug-ins" do
        pages = CollectionAfterReleaseSpec::Pages
        program, library, plug_in = 2_u32, 6_u32, 8_u32
        pages.stays_loaded?(program, 0_u32).should be_true
        pages.stays_loaded?(library, 0x80000000_u32).should be_true
        pages.stays_loaded?(library, 0x7fffffff_u32).should be_false
        pages.stays_loaded?(plug_in, 0_u32).should be_false
      end
    end

    describe ".read_all" do
      it "covers the data of the program and its macOS libraries, the same on each call" do
        total = CollectionAfterReleaseSpec::Pages.read_all
        # 27 MB of library data on macOS 27.2 with AppKit and SwiftUI loaded.
        total.should be > 10_000_000_u64
        CollectionAfterReleaseSpec::Pages.read_all.should eq(total)
      end
    end
  end

  describe "a tap on the 120-row screen" do
    it "stays within its allocation budget" do
      screen = UI::MountedScreen.new(UI::AppKit::Renderer.new, CollectionAfterReleaseSpec.build_screen(0_u8))
      (1_u8..3_u8).each { |tap_count| CollectionAfterReleaseSpec.tap(screen, tap_count) }
      build_bytes = 0_u64
      patch_bytes = 0_u64
      (4_u8..13_u8).each do |tap_count|
        built, patched = CollectionAfterReleaseSpec.tap(screen, tap_count)
        build_bytes += built
        patch_bytes += patched
      end
      # Measured on 2026-12-23: 635,136 bytes to build the tree of 605 views,
      # about 1 KB a view, and 7,476 to patch it.
      (build_bytes // 10).should be < 700_000_u64
      (patch_bytes // 10).should be < 16_384_u64
    end
  end
{% end %}
