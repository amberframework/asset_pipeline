require "spec"
require "../../src/ui"

# `UI::TextFieldStyle::Plain` and `UI::TextField#placeholder_color` on the
# AppKit text field. Nothing here opens a window.
{% if flag?(:macos) %}
  module TextFieldPlainStyleSpec
    alias Bridge = UI::AppKit::LibObjCBridge

    def self.field_pointer(view : UI::TextField) : Void*
      UI::AppKit::Renderer.new.full_remount(view).handle.ptr!
    end
  end

  describe UI::AppKit::Renderer, "plain text field" do
    it "keeps the bezel and the system placeholder on an automatic field" do
      pointer = TextFieldPlainStyleSpec.field_pointer(UI::TextField.new("Name"))
      UI::AppKit::LibObjCBridge.ap_text_field_is_plain(pointer).should eq(0)
      UI::AppKit::LibObjCBridge.ap_text_field_has_placeholder_color(pointer).should eq(0)
    end

    it "takes the border, bezel and background off a plain field" do
      field = UI::TextField.new("Name")
      field.style = UI::TextFieldStyle::Plain
      pointer = TextFieldPlainStyleSpec.field_pointer(field)
      UI::AppKit::LibObjCBridge.ap_text_field_is_plain(pointer).should eq(1)
    end

    it "keeps the system focus ring on a plain field" do
      field = UI::TextField.new("Name")
      field.style = UI::TextFieldStyle::Plain
      UI::AppKit::LibObjCBridge.ap_text_field_shows_focus_ring(TextFieldPlainStyleSpec.field_pointer(field)).should eq(1)
    end

    it "colors the placeholder" do
      field = UI::TextField.new("Name")
      field.placeholder_color = UI::Color.new(r: 0.5, g: 0.5, b: 0.5)
      UI::AppKit::LibObjCBridge.ap_text_field_has_placeholder_color(TextFieldPlainStyleSpec.field_pointer(field)).should eq(1)
    end

    it "leaves a field with no placeholder text alone" do
      field = UI::TextField.new("")
      field.placeholder_color = UI::Color.new(r: 0.5, g: 0.5, b: 0.5)
      UI::AppKit::LibObjCBridge.ap_text_field_has_placeholder_color(TextFieldPlainStyleSpec.field_pointer(field)).should eq(0)
    end
  end
{% end %}
