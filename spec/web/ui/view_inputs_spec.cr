require "spec"
require "../../../src/ui"

# `UI::View#native_inputs_match?` and `#adopt_native_state_from`, which
# `UI::MountedScreen` uses to decide what a patch must change (phase 2 of the
# view-layer plan). Pure Crystal: no native renderer needed.
describe "UI::View#native_inputs_match?" do
  it "matches two views built the same way, children included" do
    built_first = UI::VStack.new(spacing: 4.0)
    built_first << UI::Label.new("Inbox")
    built_second = UI::VStack.new(spacing: 4.0)
    built_second << UI::Label.new("Inbox")
    built_first.native_inputs_match?(built_second).should be_true
  end

  it "differs on a changed input, deep in the tree" do
    built_first = UI::VStack.new
    built_first << UI::Label.new("Inbox")
    built_second = UI::VStack.new
    built_second << UI::Label.new("Archive")
    built_first.native_inputs_match?(built_second).should be_false
    built_first.native_inputs_match?(built_second, except: {"children"}).should be_true
  end

  it "differs on another class or another child count" do
    UI::Label.new("a").native_inputs_match?(UI::Button.new("a")).should be_false
    one_child = UI::HStack.new
    one_child << UI::Label.new("a")
    UI::HStack.new.native_inputs_match?(one_child).should be_false
  end

  it "skips the inputs named in except" do
    UI::Label.new("a").native_inputs_match?(UI::Label.new("b"), except: {"text"}).should be_true
  end

  it "still differs on an input that is not skipped when a skipped one differs too" do
    first = UI::Button.new("Save") { }
    second = UI::Button.new("Send") { }
    first.native_inputs_match?(second, except: {"on_tap"}).should be_false
    first.native_inputs_match?(second, except: {"on_tap", "label"}).should be_true
  end

  it "compares blocks by identity, so a freshly built block never matches" do
    shared_block = ->(_is_on : Bool) { }
    first = UI::Toggle.new("Wi-Fi", true)
    first.on_change = shared_block
    second = UI::Toggle.new("Wi-Fi", true)
    second.on_change = shared_block
    first.native_inputs_match?(second).should be_true
    fresh = UI::Toggle.new("Wi-Fi", true) { |_is_on| }
    first.native_inputs_match?(fresh).should be_false
    first.native_inputs_match?(fresh, except: {"on_change"}).should be_true
  end

  it "never compares runtime state (native handles)" do
    mounted = UI::Label.new("a")
    mounted.swiftkit_state_handle = Pointer(Void).new(0x10_u64)
    UI::Label.new("a").native_inputs_match?(mounted).should be_true
  end
end

describe "UI::View#adopt_native_state_from" do
  it "copies the native state handles down the tree" do
    mounted = UI::VStack.new
    mounted_label = UI::Label.new("a")
    mounted_label.swiftkit_state_handle = Pointer(Void).new(0x20_u64)
    mounted << mounted_label
    rebuilt = UI::VStack.new
    rebuilt_label = UI::Label.new("a")
    rebuilt << rebuilt_label
    rebuilt.adopt_native_state_from(mounted)
    rebuilt_label.swiftkit_state_handle.should eq(Pointer(Void).new(0x20_u64))
  end
end
