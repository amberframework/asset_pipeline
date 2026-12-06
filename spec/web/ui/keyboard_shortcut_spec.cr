require "spec"
require "../../../src/ui"

# `UI::KeyboardShortcut`, `UI::View#touch_passthrough` and
# `UI::FontRegistry`: the inputs and what the web renderer emits. The AppKit
# side is in spec/native_macos/keyboard_shortcut_spec.cr.
describe UI::KeyboardShortcut do
  it "takes a symbol or a string as its key" do
    UI::KeyboardShortcut.new(:escape).key.should eq("escape")
    UI::KeyboardShortcut.new("s", [:command]).key.should eq("s")
  end

  it "writes itself out, modifiers first" do
    UI::KeyboardShortcut.new("s", [:command, :shift]).canonical.should eq("Shift+Command+s")
    UI::KeyboardShortcut.new(:return).canonical.should eq("return")
  end

  it "gives AppKit the character a named key types" do
    UI::KeyboardShortcut.new(:return).appkit_key_equivalent.should eq("\r")
    UI::KeyboardShortcut.new(:escape).appkit_key_equivalent.should eq("\e")
    UI::KeyboardShortcut.new(:tab).appkit_key_equivalent.should eq("\t")
    UI::KeyboardShortcut.new(:space).appkit_key_equivalent.should eq(" ")
    UI::KeyboardShortcut.new("w").appkit_key_equivalent.should eq("w")
  end

  it "numbers the modifiers as AppKit does" do
    UI::KeyboardShortcut.new("w").appkit_modifier_mask.should eq(0_u64)
    UI::KeyboardShortcut.new("w", [:command]).appkit_modifier_mask.should eq(1_u64 << 20)
    UI::KeyboardShortcut.new("w", [:shift, :option]).appkit_modifier_mask.should eq((1_u64 << 17) | (1_u64 << 19))
  end

  it "matches a shortcut built the same way, as a view input" do
    first = UI::Button.new("Save") { }
    first.keyboard_shortcut = UI::KeyboardShortcut.new(:return)
    second = UI::Button.new("Save") { }
    second.keyboard_shortcut = UI::KeyboardShortcut.new(:return)
    first.native_inputs_match?(second, except: {"on_tap"}).should be_true
    second.keyboard_shortcut = UI::KeyboardShortcut.new(:escape)
    first.native_inputs_match?(second, except: {"on_tap"}).should be_false
  end

  it "is set by with_keyboard_shortcut" do
    button = UI::Button.new("Close") { }
    button.with_keyboard_shortcut("w", [:command]).should be(button)
    button.keyboard_shortcut.should eq(UI::KeyboardShortcut.new("w", [:command]))
  end
end

describe UI::Web::Renderer, "keyboard shortcut and touch passthrough" do
  it "emits the shortcut, and an access key for a one-character key" do
    button = UI::Button.new("Close") { }
    button.keyboard_shortcut = UI::KeyboardShortcut.new("w", [:command])
    html = UI::Web::Renderer.new.render(button)
    html.should contain("data-keyboard-shortcut=\"Command+w\"")
    html.should contain("accesskey=\"w\"")
  end

  it "emits no access key for a named key" do
    button = UI::Button.new("Save") { }
    button.keyboard_shortcut = UI::KeyboardShortcut.new(:return)
    html = UI::Web::Renderer.new.render(button)
    html.should contain("data-keyboard-shortcut=\"return\"")
    html.should_not contain("accesskey")
  end

  it "lets pointer input through a passthrough view" do
    badge = UI::Label.new("New")
    badge.touch_passthrough = true
    UI::Web::Renderer.new.render(badge).should contain("pointer-events: none")
    UI::Web::Renderer.new.render(UI::Label.new("New")).should_not contain("pointer-events: none")
  end
end

describe UI::FontRegistry do
  it "reports a file it cannot register" do
    UI::FontRegistry.register_bundled_font_file("/nonexistent/font.ttf").should be_false
  end
end
