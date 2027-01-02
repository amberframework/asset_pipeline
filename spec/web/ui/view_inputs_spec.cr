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

  it "differs between a button without a style and one with a chosen Default" do
    unstyled = UI::Button.new("Start route", role: :primary)
    chosen = UI::Button.new("Start route", role: :primary, style: UI::ButtonStyle::Default)
    unstyled.native_inputs_match?(chosen).should be_false
    chosen.style = nil
    unstyled.native_inputs_match?(chosen).should be_true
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

# A view makes its accessibility and shadow lists only when one is read or
# set: a screen built again on every tap builds hundreds of views, and four
# empty lists each were a quarter of what row 28 of the tap-latency probe
# allocated per tap (asset_pipeline #56).
describe "UI::View lists made on first use" do
  it "builds a view without making any list" do
    label = UI::Label.new("a")
    label.@accessibility_traits.should be_nil
    label.@accessibility_actions.should be_nil
    label.@list_of_inner_shadows.should be_nil
    label.@list_of_drop_shadows.should be_nil
    label.has_accessibility_traits?.should be_false
    label.has_accessibility_trait?(:selected).should be_false
    label.has_accessibility_actions?.should be_false
    label.has_surface_style?.should be_false
    label.@accessibility_traits.should be_nil
  end

  it "allocates its lists only when they are read" do
    GC.disable
    begin
      UI::Label.new("warm up").accessibility_traits
      before = GC.stats.total_bytes
      list_of_labels = Array(UI::Label).new(1000) { UI::Label.new("a") }
      built = GC.stats.total_bytes - before
      list_of_labels.each do |label|
        label.accessibility_traits
        label.accessibility_actions
        label.list_of_inner_shadows
        label.list_of_drop_shadows
      end
      read = GC.stats.total_bytes - before - built
      # Four empty lists are four 32-byte objects. Boehm counts bytes by the
      # free list it hands out, so the figure per label is rough: at least
      # one list's worth. Built eagerly, reading them would allocate nothing.
      (read // 1000).should be >= 32
      list_of_labels.first.has_accessibility_traits?.should be_false
    ensure
      GC.enable
    end
  end

  it "keeps what is added through the getter" do
    label = UI::Label.new("a")
    label.accessibility_traits << :selected
    label.accessibility_actions << UI::AccessibilityAction.new("Archive") { }
    label.has_accessibility_trait?(:selected).should be_true
    label.has_accessibility_trait?(:not_enabled).should be_false
    label.has_accessibility_actions?.should be_true
  end

  it "matches a view whose empty list was read against one that never made it" do
    read = UI::Label.new("a")
    read.accessibility_traits
    read.accessibility_actions
    read.list_of_inner_shadows
    read.list_of_drop_shadows
    fresh = UI::Label.new("a")
    read.native_inputs_match?(fresh).should be_true
    fresh.native_inputs_match?(read).should be_true
    read.surface_style_matches?(fresh).should be_true
    fresh.surface_style_matches?(read).should be_true
  end

  it "differs once either list holds one item" do
    fresh = UI::Label.new("a")
    selected = UI::Label.new("a")
    selected.accessibility_traits = [:selected]
    fresh.native_inputs_match?(selected).should be_false
    selected.native_inputs_match?(fresh).should be_false
    fresh.native_inputs_match?(selected, except: {"accessibility_traits"}).should be_true
    shadowed = UI::Label.new("a")
    shadowed.list_of_drop_shadows = [UI::DropShadow.new(UI::Color.new(r: 0.0, g: 0.0, b: 0.0, a: 0.4), offset_y: 2.0, blur_radius: 6.0)]
    fresh.surface_style_matches?(shadowed).should be_false
    shadowed.surface_style_matches?(fresh).should be_false
    shadowed.has_surface_style?.should be_true
  end
end
