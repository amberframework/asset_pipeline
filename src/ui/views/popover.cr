# Lightweight transient overlay anchored to a host view.
# Part of the asset_pipeline cross-platform UI::View catalog.

require "../view"

# Top-level namespace for the asset_pipeline cross-platform UI system.
module UI
  # Popover — Lightweight transient overlay anchored to a host view.
  class Popover < View
    property content : View? = nil
    property is_presented : Bool = false
    property arrow_edge : Symbol = :bottom # :top, :bottom, :leading, :trailing
    property preferred_width : Float64? = nil
    property preferred_height : Float64? = nil
    property on_dismiss : Proc(Nil)? = nil

    # Phase 5 v2 — Apple semantic material override. nil = HIG-canonical
    # default :popover (NSVisualEffectMaterialPopover on macOS,
    # .regularMaterial via .presentationBackground on iOS 16.4+).
    # Applies before iOS 26 and macOS 26; from 26 on the system draws it.
    property material_semantic : Symbol? = nil

    # The label of a button that opens and closes the popover, anchored to
    # it. On the web the popover is a `[popover]` element tied to the button
    # with CSS anchor positioning, flipped to the side that fits so it stays
    # fully inside the window; on macOS it is an `NSPopover` shown from the
    # button, which the system keeps on screen. nil renders the popover on
    # its own, as before.
    property trigger_label : String? = nil

    def initialize(@content : View? = nil, @arrow_edge : Symbol = :bottom)
    end

    def accept(visitor : PlatformVisitor)
      visitor.visit(self)
    end
  end

  # Presentation state for a Popover (is_presenting flag + the underlying view).
  class PopoverPresenter
    property popover : Popover
    property anchor : View? = nil
    property is_presenting : Bool = false

    def initialize(@popover : Popover, @anchor : View? = nil)
    end

    def present
      @is_presenting = true
      @popover.is_presented = true
    end

    def dismiss
      @is_presenting = false
      @popover.is_presented = false
      @popover.on_dismiss.try(&.call)
    end
  end
end
