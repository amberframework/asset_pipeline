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
# A row is written "id,role,style,label;..." with an empty role or style for
# one that is not set, and "~" for a spacer. A width of 0 lets the row be as
# wide as it likes.

{% if flag?(:ios) %}
  require "../../../src/ui/mounted_screen"

  module CascadeRowHost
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
      id, role, style, label = text.split(',')
      button = UI::Button.new(label)
      button.id = id
      button.role = role_named(role)
      button.style = UI::ButtonStyle.parse(style) unless style.empty?
      button.minimum_height = InitiativeDemo::PHONE_BUTTON_HEIGHT
      button.maximum_height = InitiativeDemo::PHONE_BUTTON_HEIGHT
      button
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
