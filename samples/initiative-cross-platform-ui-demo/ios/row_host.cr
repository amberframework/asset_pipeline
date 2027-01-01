# Mounts a row through `UI::MountedScreen` and changes it, for the unit tests
# in UnitTests/CascadeRowTests.swift.
#
# C ABI:
#   void* cascade_row_mount(const char* row, double width, int natural)
#                         — mounts a row and returns its UIStackView, which
#                           the screen owns until the next mount.
#   int cascade_row_update(const char* row, double width, int natural)
#                         — changes the mounted row; 1 when it was kept, 0
#                           when it was mounted again.
#
# A row is written "id,role,style,label,options;..." with an empty id, role or
# style for one that is not set, and "~" for a spacer. The options are optional
# and joined with "+": "disabled", "symbol", "background", "foreground",
# "radius", "size" (a larger font) and "text" (a `UI::Label`, not a button).
# One more option puts the button inside another view: "overlay" (a ZStack),
# "column" (above a caption), "card", "nest" (a row with an "X" button),
# "natnest" (the same row with `natural_widths`) and "inscroll" (a vertical
# scroll view 90 points wide). "scroll" and "vscroll" are a horizontal and a
# vertical scroll view of eight labels, 120 by 44 points, and "field" is a
# `UI::TextField`; these three take the label as their text.
# A width of 0 lets the row be as wide as it likes.

{% if flag?(:ios) %}
  require "../../../src/ui/mounted_screen"

  module CascadeRowHost
    LARGER_FONT = UI::Font.new(size: 24.0)

    @@screen : UI::MountedScreen? = nil

    def self.mount(text : String, width : Float64, natural : Bool) : Void*
      screen = UI::MountedScreen.new(UI::UIKit::Renderer.new, row(text, width, natural))
      @@screen = screen
      screen.native_view.handle.ptr!
    end

    def self.update(text : String, width : Float64, natural : Bool) : Bool
      return false unless screen = @@screen
      !screen.update(row(text, width, natural)).root_replaced?
    end

    private def self.row(text : String, width : Float64, natural : Bool) : UI::HStack
      row = UI::HStack.new(spacing: 12.0)
      row.natural_widths = natural
      if width > 0
        row.minimum_width = width
        row.maximum_width = width
      end
      text.split(';', remove_empty: true).each { |child| row << child(child) }
      row
    end

    private def self.child(text : String) : UI::View
      return UI::Spacer.new if text == "~"
      id, role, style, label, options = "#{text},,".split(',')
      list_of_options = options.split('+')
      return text_label(id, label, list_of_options) if list_of_options.includes?("text")
      return scroll_view(id, label, horizontal: true) if list_of_options.includes?("scroll")
      return scroll_view(id, label, horizontal: false) if list_of_options.includes?("vscroll")
      return text_field(id, label) if list_of_options.includes?("field")
      around(button(id, role, style, label, list_of_options), list_of_options)
    end

    private def self.button(id : String, role : String, style : String, label : String, list_of_options : Array(String)) : UI::Button
      button = UI::Button.new(label)
      button.id = id unless id.empty?
      button.role = role_named(role)
      button.style = UI::ButtonStyle.parse(style) unless style.empty?
      button.minimum_height = InitiativeDemo::PHONE_BUTTON_HEIGHT
      button.maximum_height = InitiativeDemo::PHONE_BUTTON_HEIGHT
      button.disabled = list_of_options.includes?("disabled")
      button.symbol = "star" if list_of_options.includes?("symbol")
      button.background = UI::Color.new(r: 1.0, g: 0.9, b: 0.6) if list_of_options.includes?("background")
      button.foreground_color = UI::Color.new(r: 0.6, g: 0.1, b: 0.1) if list_of_options.includes?("foreground")
      button.corner_radius = 8.0 if list_of_options.includes?("radius")
      button.font = LARGER_FONT if list_of_options.includes?("size")
      button
    end

    # The view that stands in the row: *button* itself, or the view around it.
    private def self.around(button : UI::Button, list_of_options : Array(String)) : UI::View
      if list_of_options.includes?("overlay")
        overlay = UI::ZStack.new
        overlay << button
        overlay
      elsif list_of_options.includes?("column")
        column = UI::VStack.new(spacing: 2.0)
        column << button
        column << UI::Label.new("caption")
        column
      elsif list_of_options.includes?("card")
        UI::Card.new(button)
      elsif list_of_options.includes?("nest") || list_of_options.includes?("natnest")
        inner = UI::HStack.new(spacing: 4.0)
        inner.natural_widths = list_of_options.includes?("natnest")
        inner << button
        inner << UI::Button.new("X", style: UI::ButtonStyle::Bordered)
        inner
      elsif list_of_options.includes?("inscroll")
        scroll = UI::ScrollView.new(button)
        scroll.frame_width = 90.0
        scroll.frame_height = 44.0
        scroll
      else
        button
      end
    end

    private def self.scroll_view(id : String, text : String, horizontal : Bool) : UI::ScrollView
      content = horizontal ? eight_labels(UI::HStack.new(spacing: 4.0), text) : eight_labels(UI::VStack.new(spacing: 4.0), text)
      scroll = UI::ScrollView.new(content)
      scroll.scroll_horizontal = horizontal
      scroll.scroll_vertical = !horizontal
      scroll.frame_width = 120.0
      scroll.frame_height = 44.0
      scroll.id = id unless id.empty?
      scroll
    end

    private def self.eight_labels(stack : UI::HStack | UI::VStack, text : String) : UI::View
      8.times { |index| stack << UI::Label.new("#{text} #{index}") }
      stack
    end

    private def self.text_field(id : String, text : String) : UI::TextField
      field = UI::TextField.new(text)
      field.id = id unless id.empty?
      field
    end

    private def self.text_label(id : String, text : String, list_of_options : Array(String)) : UI::Label
      label = UI::Label.new(text)
      label.id = id unless id.empty?
      label.font = LARGER_FONT if list_of_options.includes?("size")
      label
    end

    private def self.role_named(name : String) : Symbol
      case name
      when "primary"     then :primary
      when "secondary"   then :secondary
      when "destructive" then :destructive
      else                    :default
      end
    end
  end

  fun cascade_row_mount(row : LibC::Char*, width : Float64, natural : Int32) : Void*
    CascadeBridge.initialize_runtime
    CascadeRowHost.mount(String.new(row), width, natural != 0)
  end

  fun cascade_row_update(row : LibC::Char*, width : Float64, natural : Int32) : Int32
    CascadeRowHost.update(String.new(row), width, natural != 0) ? 1 : 0
  end
{% end %}
