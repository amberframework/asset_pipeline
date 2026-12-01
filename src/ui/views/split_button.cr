# Split button: an action half and a menu half cut from one pill (BUILD_PLAN
# C6b, survey row 16).
# Part of the asset_pipeline cross-platform UI::View catalog.

require "../view"
require "./button"
require "./menu_button"
require "./hstack"

module UI
  # A button with a primary action on its leading half and a menu of
  # related actions on its trailing half, the Material 3 split button
  # (`AdwSplitButton` on GNOME, SwiftUI's `Menu(primaryAction:)`).
  #
  # ```
  # save = UI::SplitButton.new("Save") { document.save }
  # save.add_item("Save as…") { document.save_as }
  # save.add_item("Export") { document.export }
  # ```
  #
  # Motion: a press darkens the pressed half in the first frame and rounds
  # its inner corners on `spring-interactive`; the release springs back on
  # `spring-snappy`. While the menu is open the menu half becomes a full
  # circle and its chevron turns over, both on `spring-snappy`. Under Reduce
  # Motion each change is a 100 ms cross-fade.
  #
  # The web draws it as two buttons and a popover menu placed under the pill
  # by CSS anchor positioning, which flips to stay on screen. macOS draws it
  # with layers and opens a native `NSMenu`. Every other renderer draws its
  # fallback: a button and a pull-down menu button side by side.
  class SplitButton < View
    property label : String
    property on_tap : Proc(Nil)? = nil
    property list_of_items : Array(MenuButton::MenuItem) = [] of MenuButton::MenuItem

    def initialize(@label : String)
    end

    def initialize(@label : String, &block : -> Nil)
      @on_tap = block
    end

    # Adds a menu item that runs *block* when chosen.
    def add_item(label : String, icon : String? = nil, is_destructive : Bool = false, &block : -> Nil) : self
      @list_of_items << MenuButton::MenuItem.new(label: label, icon: icon, is_destructive: is_destructive, action: block)
      self
    end

    # Adds a menu item with no action yet.
    def add_item(label : String, icon : String? = nil, is_destructive : Bool = false) : self
      @list_of_items << MenuButton::MenuItem.new(label: label, icon: icon, is_destructive: is_destructive)
      self
    end

    # What VoiceOver reads for the menu half.
    def menu_accessibility_label : String
      "More options for #{accessibility_label || label}"
    end

    # The look on renderers with no split button of their own: the primary
    # button and a pull-down menu button side by side, 2 points apart.
    def fallback_view : View
      row = HStack.new(spacing: 2.0)
      primary = Button.new(label)
      primary.on_tap = on_tap
      primary.accessibility_label = accessibility_label
      menu = MenuButton.new(menu_accessibility_label)
      menu.is_pull_down = true
      menu.items = list_of_items.dup
      row << primary
      row << menu
      row.id = id
      row.test_id = test_id
      row.adopt_effects_from(self)
      row
    end

    def accept(visitor : PlatformVisitor)
      visitor.visit(self)
    end
  end
end
