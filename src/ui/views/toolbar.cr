# Top-of-screen toolbar container hosting buttons and other tools.
# Part of the asset_pipeline cross-platform UI::View catalog.

require "../view"

# Top-level namespace for the asset_pipeline cross-platform UI system.
module UI
  # Toolbar — Top-of-screen toolbar container hosting buttons and other tools.
  class Toolbar < View
    record ToolbarItem,
      id : String = "",
      label : String = "",
      icon : String? = nil,
      action : Proc(Nil)? = nil

    property items : Array(ToolbarItem) = [] of ToolbarItem
    property title : String? = nil
    property shows_title : Bool = true

    # Phase 5 v2 — Apple semantic material override. nil = HIG-canonical
    # default :system_resolved (SwiftUI's `.toolbarBackground(.bar, for:)`
    # handles toolbar chrome).
    property material_semantic : Symbol? = nil

    def initialize(@title : String? = nil)
      @id = "toolbar"
    end

    # Assigns an action key when a caller supplies only the label.
    def add_item(label : String, &block : -> Nil) : Nil
      add_item(action_id(label), label, &block)
    end

    # Assigns the same key to a toolbar item without a callback.
    def add_item(label : String) : Nil
      add_item(action_id(label), label)
    end

    private def action_id(label : String) : String
      raise ArgumentError.new("A toolbar action needs a label") if label.blank?
      "action:#{label}"
    end

    def add_item(id : String, label : String, icon : String? = nil, &block : -> Nil)
      @items << ToolbarItem.new(id: id, label: label, icon: icon, action: block)
    end

    def add_item(id : String, label : String, icon : String? = nil)
      @items << ToolbarItem.new(id: id, label: label, icon: icon)
    end

    def accept(visitor : PlatformVisitor)
      visitor.visit(self)
    end
  end
end
