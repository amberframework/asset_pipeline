require "spec"
require "../../src/ui"
require "../web/support/take_finalizer"

# An app that mounts a new screen on every change tears the old one down. Each
# finalizer left behind makes the garbage collector run more often.
{% if flag?(:macos) %}
  module FinalizersAfterTeardownSpec
    ROW_COUNT = 40_u8

    def self.mount_screen : UI::MountedScreen
      root = UI::VStack.new(spacing: 6.0)
      ROW_COUNT.times do |index|
        row = UI::HStack.new(spacing: 8.0)
        row << UI::Label.new("Row #{index}")
        row << UI::Button.new("Edit #{index}") { }
        row << UI::Toggle.new("On", index.even?)
        root << row
      end
      UI::MountedScreen.new(UI::AppKit::Renderer.new, root)
    end

    # *view* and every native view below it.
    def self.list_of_views(view : UI::NativeView) : Array(UI::NativeView)
      view.children.each_with_object([view]) { |child, list| list.concat(list_of_views(child)) }
    end

    def self.count_finalizers(list : Array(UI::NativeView)) : UInt32
      list.sum(0_u32) { |view| {view, view.handle}.count { |object| take_finalizer?(object) }.to_u32 }
    end
  end

  describe "the finalizers of a mounted AppKit screen" do
    it "are all there while the screen is mounted" do
      screen = FinalizersAfterTeardownSpec.mount_screen
      list = FinalizersAfterTeardownSpec.list_of_views(screen.native_view)
      # The root, and in each row the stack, a label, a button and a toggle.
      list.size.should be >= 161
      FinalizersAfterTeardownSpec.count_finalizers(list).should eq(2_u32 * list.size)
      screen.teardown!
    end

    it "are all gone after its teardown" do
      screen = FinalizersAfterTeardownSpec.mount_screen
      list = FinalizersAfterTeardownSpec.list_of_views(screen.native_view)
      screen.teardown!
      FinalizersAfterTeardownSpec.count_finalizers(list).should eq(0_u32)
    end
  end
{% end %}
