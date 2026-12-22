# A rendered native view tree node: pairs a `NativeHandle` with its children to
# mirror the platform view hierarchy produced by a platform renderer.

require "./native_handle"
require "./callback_registry"

module UI
  # :nodoc:
  # The Crystal end of one native control's callback. The renderer registers
  # its token once, when it creates the native control; `UI::MountedScreen`
  # points it at the view that replaces the control's view on each patch, so
  # a tap always reaches the newest view's handler.
  abstract class ControlBinding
    abstract def token : UInt64

    # Points the binding at *view*. False when *view* cannot use this
    # native control's callback (another kind of control, or it gained or
    # lost its handler), so the control must be mounted again.
    abstract def rebind(view : View) : Bool
  end

  # :nodoc:
  # The Crystal end of a native view's named accessibility actions
  # (`UI::View#accessibility_actions`). The renderer registers one token per
  # action when it mounts the view; `UI::MountedScreen` points the tokens at
  # the newest view's actions on each patch, so a rebuilt block reaches the
  # native action without mounting the view again.
  class AccessibilityActionBinding
    # One callback token per action, in the order of the actions.
    getter list_of_tokens : Array(UInt64)

    @list_of_actions : Array(AccessibilityAction)

    def initialize(@list_of_actions : Array(AccessibilityAction))
      @list_of_tokens = Array(UInt64).new(@list_of_actions.size) do |index|
        CallbackRegistry.register(-> { fire(index) })
      end
    end

    # Whether *list_of_actions* has the same action names, in the same
    # order, as the actions the native view offers.
    def offers_the_same_names?(list_of_actions : Array(AccessibilityAction)) : Bool
      return false unless list_of_actions.size == @list_of_actions.size
      list_of_actions.each_with_index do |action, index|
        return false unless action.name == @list_of_actions[index].name
      end
      true
    end

    # Points the native actions at *list_of_actions*. False when the names
    # differ, so the view must be mounted again.
    def rebind(list_of_actions : Array(AccessibilityAction)) : Bool
      return false unless offers_the_same_names?(list_of_actions)
      @list_of_actions = list_of_actions
      true
    end

    private def fire(index : Int32) : Nil
      if action = @list_of_actions[index]?
        action.call
      end
    end
  end

  # :nodoc:
  # Mounts only some children of a stack: the rows a scroll view shows
  # (phase 3 of the view-layer plan, `UI::AppKit::VisibleRows`). The other
  # children of the stack's `NativeView` are placeholders. `UI::MountedScreen`
  # patches the mounted rows and hands the mounter the newest row views, so a
  # row mounted later (scrolled into view) shows the screen as it is then.
  abstract class RowMounter
    # Whether row *index* is mounted (else its native child is a placeholder).
    abstract def mounted?(index : Int32) : Bool

    # The row views and which of them are mounted, after a patch replaced
    # them (rows may have been added, removed or moved).
    abstract def update_rows(list_of_views : Array(View), list_of_mounted : Array(Bool)) : Nil

    # Updates stored row views when row count and mounted flags did not change,
    # avoiding a scratch mounted-flag array on the common aligned patch path.
    def update_views_in_place(list_of_views : Array(View)) : Nil
      update_rows(list_of_views, Array(Bool).new(list_of_views.size) { |index| mounted?(index) })
    end

    # A placeholder for a row a patch added (mounted when it comes into
    # view).
    abstract def placeholder_for_new_row : NativeView

    # Patches *native*, which shows *previous*, to show *view*, and returns
    # the view that shows it (*native*, or a new one when it could not be
    # patched). `UI::MountedScreen` sets it, so a mounter can reuse the view
    # of a row it took out for a row it mounts.
    property row_patcher : Proc(View, NativeView, View, NativeView)? = nil

    # Puts *native*, the new view of the mounted row at *index*, where the
    # row's old view was in the native stack (a patch mounted the row again).
    abstract def put_mounted_row(index : Int32, native : NativeView) : Nil

    # Arranges the native stack in the order of *list_of_natives*, the
    # stack's new children after a keyed patch (*list_of_mounted* says which
    # are mounted rows), without *list_of_removed*.
    abstract def arrange_rows(list_of_natives : Array(NativeView), list_of_mounted : Array(Bool), list_of_removed : Array(NativeView)) : Nil

    # Stops watching the scroll view (the stack is torn down, retired or
    # collected).
    abstract def stop! : Nil
  end

  # A rendered native view tree node wrapping a platform-specific handle.
  #
  # `NativeView` is the output of a platform renderer (AppKit, UIKit, Android).
  # It forms a tree structure mirroring the native view hierarchy, with each
  # node owning:
  #
  # - A `NativeHandle` to the platform object (NSView, UIView, Android View)
  # - An array of child `NativeView` nodes
  # - An array of callback IDs registered via `CallbackRegistry`
  #
  # ## Lifecycle States
  #
  # ```
  # Created -> Attached -> Detached -> TornDown
  #                |                      ^
  #                +----------------------+
  #                  (teardown! from Attached)
  # ```
  #
  # - `Created`: The view has been constructed but not yet added to a parent.
  # - `Attached`: The view is part of an active native view hierarchy.
  # - `Detached`: The view was removed from its parent but not yet torn down.
  #   Resources are still held; the view could potentially be re-attached.
  # - `TornDown`: All resources have been released. The view is dead and
  #   must not be used.
  #
  # ## Deterministic Cleanup
  #
  # `teardown!` performs post-order recursive cleanup:
  #
  # 1. Tear down all children (depth-first, children before parent)
  # 2. Unregister all callbacks from `CallbackRegistry`
  # 3. Release the `NativeHandle`
  # 4. Transition to `TornDown` state
  #
  # This ensures native child views are removed before their parent, which
  # is required by both AppKit and Android view hierarchies.
  class NativeView
    enum State
      Created
      Attached
      Detached
      TornDown
    end

    # The native platform object handle.
    getter handle : NativeHandle

    # Ordered list of child native views.
    getter children : Array(NativeView)

    # Current lifecycle state.
    getter state : State

    # IDs of callbacks registered via `CallbackRegistry` that belong to
    # this view. Cleaned up during `teardown!`.
    @callback_ids : Array(UInt64)

    # The control's callback, for the controls whose views a patch can
    # replace (`UI::MountedScreen`); nil for every other view.
    getter control_binding : ControlBinding? = nil

    # The view's named accessibility actions; nil when it has none.
    getter accessibility_action_binding : AccessibilityActionBinding? = nil

    # :nodoc:
    # The mounter of a stack whose rows are mounted only while on screen;
    # nil for every other view.
    property row_mounter : RowMounter? = nil

    def initialize(@handle : NativeHandle, @children : Array(NativeView) = [] of NativeView)
      @state = State::Created
      @callback_ids = [] of UInt64
    end

    # Add a child to this view's children array.
    #
    # Raises if this view has been torn down.
    def add_child(child : NativeView) : Nil
      check_not_torn_down!
      @children << child
    end

    # Remove a specific child from this view's children array.
    #
    # Returns `true` if the child was found and removed, `false` otherwise.
    # Does NOT tear down the removed child -- the caller is responsible for
    # that if the child is no longer needed.
    def remove_child(child : NativeView) : Bool
      check_not_torn_down!
      deleted = false
      @children.reject! do |c|
        if c.same?(child)
          deleted = true
          true
        else
          false
        end
      end
      deleted
    end

    # Remove all children from this view's children array.
    #
    # Does NOT tear down the removed children -- the caller is responsible
    # for that if the children are no longer needed.
    def remove_all_children : Nil
      check_not_torn_down!
      @children.clear
    end

    # Transition this view to the `Attached` state.
    #
    # Raises if the view is already torn down.
    def attach! : Nil
      check_not_torn_down!
      @state = State::Attached
    end

    # Transition this view to the `Detached` state.
    #
    # Raises if the view is already torn down.
    def detach! : Nil
      check_not_torn_down!
      @state = State::Detached
    end

    # Register a callback `Proc` in the `CallbackRegistry` and track its
    # ID for cleanup during `teardown!`.
    #
    # Returns the callback ID for passing to the native side.
    def register_callback(callback : Proc(Nil)) : UInt64
      check_not_torn_down!
      id = CallbackRegistry.register(callback)
      @callback_ids << id
      id
    end

    # Track a callback ID that was registered directly against CallbackRegistry.
    #
    # This is useful for typed callback registries that return IDs but do not
    # route through `register_callback`.
    def track_callback_id(id : UInt64) : UInt64
      check_not_torn_down!
      @callback_ids << id
      id
    end

    # Register a callback block and track its ID for cleanup during `teardown!`.
    def register_callback(&block : -> Nil) : UInt64
      register_callback(block)
    end

    # :nodoc:
    # Keeps *binding* with this native view and its token with the view's
    # callbacks, which `teardown!` unregisters.
    def attach_control_binding(binding : ControlBinding?) : Nil
      check_not_torn_down!
      return unless binding
      @control_binding = binding
      @callback_ids << binding.token
    end

    # :nodoc:
    # Keeps *binding* with this native view and its tokens with the view's
    # callbacks, which `teardown!` unregisters.
    def attach_accessibility_action_binding(binding : AccessibilityActionBinding) : Nil
      check_not_torn_down!
      @accessibility_action_binding = binding
      @callback_ids.concat(binding.list_of_tokens)
    end

    # :nodoc:
    # Replaces the child list after a patch moved, added or removed native
    # children (`UI::MountedScreen`); the native views are already in place.
    def replace_children(list_of_children : Array(NativeView)) : Nil
      check_not_torn_down!
      @children = list_of_children
    end

    # Perform post-order recursive cleanup of this view and all descendants.
    #
    # 1. Recursively tears down all children (depth-first)
    # 2. Clears the children array
    # 3. Unregisters all tracked callbacks from `CallbackRegistry`
    # 4. Releases the `NativeHandle`
    # 5. Transitions to `TornDown` state
    #
    # This method is idempotent: calling it on an already-torn-down view
    # is a safe no-op.
    def teardown! : Nil
      return if @state.torn_down?

      # A stack that mounts its rows on scroll stops watching first.
      if row_mounter = @row_mounter
        row_mounter.stop!
      end

      # Post-order: children first
      @children.each(&.teardown!)
      @children.clear

      # Unregister all callbacks
      CallbackRegistry.unregister(@callback_ids)
      @callback_ids.clear

      # Release the native handle
      @handle.release!

      @state = State::TornDown
    end

    # GC safety net. If the view was never explicitly torn down, attempt
    # to clean up. Always prefer calling `teardown!` explicitly.
    def finalize
      return if @state.torn_down?
      # During finalization, children may have already been collected.
      # Only release our own handle and callbacks.
      if row_mounter = @row_mounter
        row_mounter.stop!
      end
      CallbackRegistry.unregister(@callback_ids) unless @callback_ids.empty?
      @handle.release! unless @handle.released?
      @state = State::TornDown
    end

    # Yields every row mounter in this subtree.
    def each_row_mounter(&block : RowMounter ->) : Nil
      if mounter = @row_mounter
        yield mounter
      end
      @children.each(&.each_row_mounter(&block))
    end

    # Stops every row mounter in this subtree from mounting rows (the
    # subtree left the screen and is torn down later).
    def stop_row_mounters : Nil
      if mounter = @row_mounter
        mounter.stop!
      end
      @children.each(&.stop_row_mounters)
    end

    # Returns `true` if the view has been torn down.
    def torn_down? : Bool
      @state.torn_down?
    end

    private def check_not_torn_down! : Nil
      if @state.torn_down?
        raise "NativeView has been torn down and cannot be modified"
      end
    end
  end
end
