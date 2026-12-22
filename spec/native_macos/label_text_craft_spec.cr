require "spec"
require "../../src/ui"

# A label's tracking, line height and trailing link on AppKit: tracking and
# line height draw on the plain AppKit label as kerning and line spacing; a
# label with a trailing link keeps the SwiftUI text that holds the link run;
# a screen update hands the mounted link the next block in place. Nothing
# here opens a window. The inputs and web output are in
# spec/web/ui/label_text_craft_spec.cr.
{% if flag?(:macos) %}
  module LabelTextCraftSpec
    def self.appkit_leaf?(native : UI::NativeView) : Bool
      LibSwiftKitAppKitLeaves.apsk_view_is_appkit_leaf(native.handle.ptr!) == 1
    end

    # Fires the label's link callback as a click on the link does.
    def self.click_link(native : UI::NativeView) : Nil
      binding = native.control_binding.should be_a(UI::Native::TrailingLinkBinding)
      UI::CallbackRegistry.invoke_swiftkit(binding.token, 0.0)
    end

    # Records the strings the populator sends, by setter.
    class RecordingSender < UI::Native::Populator::Sender
      getter strings = {} of Symbol => String

      def set_color(target : String, setter : Symbol, color : UI::Color?)
      end

      def set_number(target : String, setter : Symbol, value : Float64?)
      end

      def set_bool(target : String, setter : Symbol, value : Bool?)
      end

      def set_string(target : String, setter : Symbol, value : String?)
        strings[setter] = value if value
      end
    end

    def self.linked_label(&on_tap : -> Nil) : UI::Label
      label = UI::Label.new("Choose where results are saved.")
      label.trailing_link_text = "How saving works"
      label.on_trailing_link_tap = on_tap
      label
    end
  end

  describe "UI::Label text craft on AppKit" do
    # The kerning and line spacing themselves are checked in
    # LabelTextCraftTests.swift.
    it "keeps the plain AppKit label for tracking" do
      label = UI::Label.new("STANDING BY")
      label.tracking = 1.5
      LabelTextCraftSpec.appkit_leaf?(UI::AppKit::Renderer.new.full_remount(label)).should be_true
    end

    it "keeps the plain AppKit label for a line height" do
      label = UI::Label.new("Saved to /Users/example/Documents/report.txt")
      label.line_height = 16.0
      LabelTextCraftSpec.appkit_leaf?(UI::AppKit::Renderer.new.full_remount(label)).should be_true
    end

    it "mounts the SwiftUI text for a label with a trailing link" do
      native = UI::AppKit::Renderer.new.full_remount(LabelTextCraftSpec.linked_label { })
      LabelTextCraftSpec.appkit_leaf?(native).should be_false
    end

    it "binds the mounted link to its block" do
      tapped = 0
      native = UI::AppKit::Renderer.new.full_remount(LabelTextCraftSpec.linked_label { tapped += 1 })
      LabelTextCraftSpec.click_link(native)
      tapped.should eq(1)
    end

    it "makes no binding for a link with no block, which opens its URL" do
      label = UI::Label.new("Read more.")
      label.trailing_link_text = "Docs"
      label.trailing_link_url = "https://example.com"
      UI::AppKit::Renderer.new.full_remount(label).control_binding.should be_nil
    end

    it "still calls the block of a link whose URL is refused" do
      tapped = 0
      label = LabelTextCraftSpec.linked_label { tapped += 1 }
      label.trailing_link_url = "javascript:alert(1)"
      native = UI::AppKit::Renderer.new.full_remount(label)
      LabelTextCraftSpec.appkit_leaf?(native).should be_false
      LabelTextCraftSpec.click_link(native)
      tapped.should eq(1)
    end

    it "hands native no URL to open for a refused URL, and the URL for an accepted one" do
      refused = UI::Label.new("Read more.")
      refused.trailing_link_text = "Docs"
      refused.trailing_link_url = "JavaScript:alert(1)"
      refused_sender = LabelTextCraftSpec::RecordingSender.new
      UI::Native::Populator.populate_label("l", refused, refused_sender)
      refused_sender.strings[:setTrailingLinkText].should eq("Docs")
      refused_sender.strings.has_key?(:setTrailingLinkUrl).should be_false
      UI::AppKit::Renderer.new.full_remount(refused).control_binding.should be_nil

      accepted = UI::Label.new("Read more.")
      accepted.trailing_link_text = "Docs"
      accepted.trailing_link_url = "HTTPS://example.com/docs"
      accepted_sender = LabelTextCraftSpec::RecordingSender.new
      UI::Native::Populator.populate_label("l", accepted, accepted_sender)
      accepted_sender.strings[:setTrailingLinkUrl].should eq("HTTPS://example.com/docs")
    end

    it "keeps the plain AppKit label, with no binding, for empty link text" do
      label = UI::Label.new("Read more.")
      label.trailing_link_text = ""
      label.on_trailing_link_tap = -> { }
      native = UI::AppKit::Renderer.new.full_remount(label)
      LabelTextCraftSpec.appkit_leaf?(native).should be_true
      native.control_binding.should be_nil
    end
  end

  describe UI::MountedScreen, "label trailing link" do
    build_screen = ->(calls : Array(String), name : String) do
      screen = UI::VStack.new
      screen << LabelTextCraftSpec.linked_label { calls << name }
      screen
    end

    it "keeps the mounted label and calls the next block after an update" do
      calls = [] of String
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build_screen.call(calls, "first"))
      second = build_screen.call(calls, "second")
      summary = mounted.update(second)
      summary.mounted_view_count.should eq(0)
      summary.root_replaced?.should be_false
      LabelTextCraftSpec.click_link(mounted.native_view.children[0])
      calls.should eq(["second"])
    end

    it "keeps a label whose block has no link text to call it" do
      build = -> do
        screen = UI::VStack.new
        label = UI::Label.new("Saved")
        label.on_trailing_link_tap = -> { }
        screen << label
        screen
      end
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build.call)
      mounted.update(build.call).mounted_view_count.should eq(0)
    end

    it "mounts the label again when its link loses its block" do
      calls = [] of String
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, build_screen.call(calls, "first"))
      plain = UI::VStack.new
      label = UI::Label.new("Choose where results are saved.")
      label.trailing_link_text = "How saving works"
      plain << label
      mounted.update(plain).mounted_view_count.should eq(1)
    end
  end
{% end %}
