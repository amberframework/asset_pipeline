require "spec"
require "../../src/ui"
require "log/spec"

# A button's `keyboard_shortcut` becomes the key equivalent of its native
# button. Nothing here opens a window.
{% if flag?(:macos) %}
  module KeyboardShortcutSpec
    alias Bridge = UI::AppKit::LibObjCBridge

    def self.sel(name : String) : Void*
      Bridge.sel_registerName(name)
    end

    # The first NSButton in a native view, or a null pointer.
    def self.first_button(pointer : Void*) : Void*
      button_class = Bridge.objc_getClass("NSButton")
      return pointer if Bridge.objc_send_id(pointer, sel("isKindOfClass:"), button_class).address != 0
      list_of_subviews = Bridge.objc_send(pointer, sel("subviews"))
      return Pointer(Void).null if list_of_subviews.null?
      Bridge.objc_send(list_of_subviews, sel("count")).address.times do |index|
        found = first_button(Bridge.objc_send_long(list_of_subviews, sel("objectAtIndex:"), index.to_i64))
        return found unless found.null?
      end
      Pointer(Void).null
    end

    def self.key_equivalent(native : UI::NativeView) : String?
      button = first_button(native.handle.ptr!)
      return nil if button.null?
      text = Bridge.objc_send(button, sel("keyEquivalent"))
      return nil if text.null?
      String.new(Bridge.objc_send(text, sel("UTF8String")).as(UInt8*))
    end

    def self.modifier_mask(native : UI::NativeView) : UInt64
      button = first_button(native.handle.ptr!)
      return 0_u64 if button.null?
      Bridge.objc_send(button, sel("keyEquivalentModifierMask")).address
    end
  end

  describe UI::FontRegistry do
    it "registers a font file, and reports a second registration as done" do
      font_path = "/System/Library/Fonts/Supplemental/Arial.ttf"
      pending!("no font file at #{font_path}") unless File.exists?(font_path)
      UI::FontRegistry.register_bundled_font_file(font_path).should be_true
      UI::FontRegistry.register_bundled_font_file(font_path).should be_true
    end

    it "reports a file that is missing" do
      UI::FontRegistry.register_bundled_font_file("/nonexistent/font.ttf").should be_false
    end
  end

  describe UI::AppKit::Renderer, "keyboard shortcut" do
    it "leaves a button with no shortcut without a key equivalent" do
      native = UI::AppKit::Renderer.new.full_remount(UI::Button.new("Save") { })
      KeyboardShortcutSpec.key_equivalent(native).should eq("")
    end

    it "gives a button the return key" do
      button = UI::Button.new("Save") { }
      button.keyboard_shortcut = UI::KeyboardShortcut.new(:return)
      KeyboardShortcutSpec.key_equivalent(UI::AppKit::Renderer.new.full_remount(button)).should eq("\r")
    end

    it "gives a button a letter with its modifiers" do
      button = UI::Button.new("Close") { }
      button.keyboard_shortcut = UI::KeyboardShortcut.new("w", [:command])
      native = UI::AppKit::Renderer.new.full_remount(button)
      KeyboardShortcutSpec.key_equivalent(native).should eq("w")
      (KeyboardShortcutSpec.modifier_mask(native) & (1_u64 << 20)).should eq(1_u64 << 20)
    end

    it "builds a styled button, which SwiftUI draws, with its shortcut" do
      tapped = [] of Bool
      button = UI::Button.new("Save") { tapped << true }
      button.corner_radius = 8.0
      button.keyboard_shortcut = UI::KeyboardShortcut.new(:return)
      native = UI::AppKit::Renderer.new.full_remount(button)
      # The facade has no NSButton: the key reaches SwiftUI's
      # `.keyboardShortcut` through the overrides (see
      # spec/web/ui/renderers/swiftkit/button_overrides_spec.cr), not a
      # search for a button inside the view.
      KeyboardShortcutSpec.first_button(native.handle.ptr!).null?.should be_true
      tapped.should be_empty
    end

    it "logs a shortcut on a view that is not a button, and leaves it out" do
      column = UI::VStack.new
      column << UI::Button.new("Save") { }
      column.keyboard_shortcut = UI::KeyboardShortcut.new(:return)
      Log.capture do |logs|
        UI::AppKit::Renderer.new.full_remount(column)
        logs.check(:warn, /UI::VStack: keyboard_shortcut return is honored on UI::Button only/)
      end
    end
  end
{% end %}
