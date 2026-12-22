# `UI::MountedScreen`: a screen mounted on the AppKit or UIKit renderer and
# kept between state changes, so a change patches the native views instead of
# rebuilding them (phase 2 of the view-layer plan).

{% if flag?(:macos) || flag?(:ios) %}
  require "./view"
  require "./patch_diff"
  require "./native/main_thread"
  require "./native/native_view"
  require "./native/action_wiring"
  {% if flag?(:ios) %}
    require "./renderers/uikit_renderer"
  {% else %}
    require "./renderers/appkit_renderer"
  {% end %}

  module UI
    # A screen mounted on a native renderer, kept between updates.
    #
    # `update` takes a freshly built view tree, matches it against the mounted
    # one by identity (a view's `id`, or else its position among its
    # siblings), and changes only what differs:
    #
    # - a label's text; a button's title, disabled state and colors; a
    #   toggle's value; an image's URL (the mounted image view loads the new
    #   one): set on the mounted native control, in place;
    # - a control's tap, flip or typing callback: pointed at the new view, so
    #   the next tap runs the newest block or action;
    # - the children of a `VStack` or `HStack`: added, removed or moved;
    # - any other difference: that subtree alone is mounted again.
    #
    # Views that match keep their native views, hosting controllers included,
    # so a tap costs the main thread the diff and a few property changes, not
    # a new screen. A text field or toggle is kept while the screen's value
    # is the value it shows (the person's last entry, or else the value it
    # was mounted or set with; a named field's screen value is its
    # `UI::FormState` value). When they differ, the screen's value wins, as
    # in a full rebuild: a screen that keeps typed text must pass it back.
    #
    # Native views a patch takes out of the screen are released by a later
    # `UI::MainQueue` drain, not during the patch: an `update` called from a
    # control's own tap may remove that control while its native action is
    # still on the stack, and a host swapping the root still sends messages
    # to the old one.
    #
    # Main thread only, like the renderer.
    #
    # ```
    # screen = renderer.mount(build_screen)
    # window.content_view = screen.native_view
    # # ... after a state change:
    # summary = screen.update(build_screen)
    # window.content_view = screen.native_view if summary.root_replaced?
    # ```
    class MountedScreen
      include PatchSource

      # Maximum individual property-change transitions within one container
      # before the container coalesces them into a single fade transition on
      # that nearest changed container (or its enclosing `ScrollView` viewport).
      BULK_PROPERTY_TRANSITION_LIMIT = 4_u32

      # Keeps the chrome and each visited page mounted independently.
      class Routes
        include PatchSource

        @pages = {} of String => MountedScreen
        @chrome : MountedScreen?
        @current : String?

        # Starts with no active route and no shared chrome.
        def initialize(@renderer : NativeRenderer)
        end

        # Finds a previously mounted route without navigating.
        def []?(route : String) : MountedScreen?
          @pages[route]?
        end

        # Patches shared chrome without changing the active route.
        def chrome(view : View) : MountedScreen
          if screen = @chrome
            screen.update(view)
            screen
          else
            @chrome = @renderer.mount(view)
          end
        end

        # Visits a nonblank route. Only the first visit mounts a new page.
        def show(route : String, view : View) : MountedScreen
          raise ArgumentError.new("A route cannot be blank") if route.blank?
          previous = @current
          if screen = @pages[route]?
            summary = screen.update_on_main_thread(view, self)
          else
            screen = @pages[route] = @renderer.mount(view)
          end
          @current = route
          if previous && previous != route && !summary.try(&.root_replaced?)
            event = PatchEvent.new(:root_replaced, view.id.presence || route, [] of UInt32)
            screen.dispatch_patch(event)
            dispatch_patch(event) unless event.propagation_stopped?
            screen.transition_root(event)
          end
          screen
        end

        # Releases every route and the chrome on a window or text-scale reset.
        def reset : Nil
          @pages.each_value(&.teardown!)
          @pages.clear
          @chrome.try(&.teardown!)
          @chrome = nil
          @current = nil
        end
      end

      {% if flag?(:ios) %}
        alias NativeRenderer = UIKit::Renderer
      {% else %}
        alias NativeRenderer = AppKit::Renderer
      {% end %}

      # Inputs a patch sets on any mounted view instead of mounting it again: a
      # rebuilt action block is pointed at through the view's binding, and the
      # selected and not-enabled traits are set in place.
      ACCESSIBILITY_PATCHED_INPUTS = {"accessibility_actions", "accessibility_traits"}

      # Inputs a patch sets on a mounted control instead of mounting it again.
      LABEL_PATCHED_INPUTS       = {"text", "on_trailing_link_tap", *ACCESSIBILITY_PATCHED_INPUTS}
      BUTTON_PATCHED_INPUTS      = {"label", "disabled", "background", "foreground_color", "corner_radius", "on_tap", "action", "on_outcome", *ACCESSIBILITY_PATCHED_INPUTS}
      ICON_BUTTON_PATCHED_INPUTS = {"on_tap", "action", "on_outcome", *ACCESSIBILITY_PATCHED_INPUTS}
      TOGGLE_PATCHED_INPUTS      = {"is_on", "on_change", "action_builder", "on_outcome", *ACCESSIBILITY_PATCHED_INPUTS}
      # C6c row 62: an expressive slider keeps its native control (and a
      # running action) across a patch.
      SLIDER_PATCHED_INPUTS = {"value", "on_change", "action_builder", "on_outcome", *ACCESSIBILITY_PATCHED_INPUTS}
      # C6c row 11: a floating label field shows a new error message in place.
      # `style`, `placeholder` and `placeholder_color` stay compared inputs:
      # the AppKit field builds its colored placeholder from the placeholder
      # text and the font once, at mount, so a change mounts the field again.
      TEXT_FIELD_PATCHED_INPUTS  = {"text", "on_change", "error_message", *ACCESSIBILITY_PATCHED_INPUTS}
      ASYNC_IMAGE_PATCHED_INPUTS = {"url", *ACCESSIBILITY_PATCHED_INPUTS}
      STACK_CHILDREN             = {"children", *ACCESSIBILITY_PATCHED_INPUTS}
      # A view's surface style (`UI::View#background_fill_color` and the
      # rest) and its interaction looks (`UI::View#interaction_feedback`,
      # `#preview_state`, a button's hovered and pressed faces): set on the
      # mounted view in place when it can carry them.
      SURFACE_INPUTS = {"background_fill_color", "linear_gradient", "list_of_inner_shadows", "list_of_drop_shadows",
                        "interaction_feedback", "preview_state", "hovered_surface_style", "pressed_surface_style"}
      SCROLL_CONTENT = {"content", *ACCESSIBILITY_PATCHED_INPUTS}
      # A tabbed form's sections live in the column it mounts as, which the
      # patch compares and patches (`patch_tabbed_form`).
      FORM_SECTIONS = {"sections", *ACCESSIBILITY_PATCHED_INPUTS}

      # What one `update` changed.
      class PatchSummary
        @events : Array(PatchEvent)?
        @previous_view : View?
        @current_view : View?

        # Views whose mounted native control got a new property value.
        getter patched_view_count : UInt32 = 0_u32

        # Subtrees mounted again, or mounted for the first time.
        getter mounted_view_count : UInt32 = 0_u32

        # Native subtrees taken out of the screen.
        getter removed_view_count : UInt32 = 0_u32

        # View nodes visited during this update's single tree walk.
        getter visited_view_count : UInt32 = 0_u32

        # Native patch transitions dispatched during this update.
        getter transition_count : UInt32 = 0_u32

        # The root itself was mounted again: show `MountedScreen#native_view`
        # in place of the old root.
        getter? root_replaced : Bool = false

        # Ordered logical changes, including canceled transitions.
        # Materialized on demand when no patch listeners were attached during
        # the update, keeping the listener-free fast path free of event
        # allocations.
        def events : Array(PatchEvent)
          if recorded = @events
            return recorded
          end
          previous = @previous_view
          current = @current_view
          @previous_view = nil
          @current_view = nil
          computed = if previous && current
                       list = PatchDiff.new(previous, current).events
                       if @root_replaced && !list.any?(&.kind.root_replaced?)
                         list << PatchEvent.new(:root_replaced, current.id.presence || "root/", [] of UInt32)
                       end
                       list
                     else
                       [] of PatchEvent
                     end
          @events = computed
        end

        protected def set_recorded_events(events : Array(PatchEvent)) : Nil
          @events = events
          @previous_view = nil
          @current_view = nil
        end

        protected def set_lazy_views(previous : View, current : View) : Nil
          @previous_view = previous
          @current_view = current
        end

        protected def count_patched_view : Nil
          @patched_view_count += 1_u32
        end

        protected def count_mounted_view : Nil
          @mounted_view_count += 1_u32
        end

        protected def count_removed_view : Nil
          @removed_view_count += 1_u32
        end

        protected def count_visited_view : Nil
          @visited_view_count += 1_u32
        end

        protected def count_transition : Nil
          @transition_count += 1_u32
        end

        protected def mark_root_replaced : Nil
          @root_replaced = true
        end
      end

      private alias Frame = StaticArray(Float64, 4)
      private ZERO_FRAME = Frame.new(0.0)

      private record PendingTransition,
        kind : PatchEvent::Kind,
        native : NativeView,
        frame : Frame,
        has_frame : Bool = false,
        event : PatchEvent? = nil

      private record ContainerSpan,
        native : NativeView,
        start_index : UInt32,
        end_index : UInt32

      private record WalkCheckpoint,
        transition_size : UInt32,
        event_size : UInt32,
        span_size : UInt32,
        property_change_count : UInt32,
        last_coalesced_native : NativeView?

      # Scratch state carried through one single-walk `patch_or_mount`.
      # Reused across updates on the main thread so listener-free updates
      # allocate no event arrays, paths, ancestors, identity strings, or
      # stringified change records.
      private class PatchWalk
        getter? record_events : Bool = false
        getter? record_transitions : Bool = false
        getter transitions = [] of PendingTransition
        getter container_spans = [] of ContainerSpan
        getter events : Array(PatchEvent)? = nil
        getter path = [] of UInt32
        getter old_path = [] of UInt32
        @ancestor_views = [] of View
        @ancestor_ids = [] of String?
        getter depth : UInt8 = 0_u8
        getter property_change_count : UInt32 = 0_u32
        property last_coalesced_native : NativeView? = nil
        property root_native : NativeView? = nil

        def reset(root_native : NativeView, *, record_events : Bool, record_transitions : Bool) : Nil
          @root_native = root_native
          @record_events = record_events
          @record_transitions = record_transitions
          @transitions.clear
          @container_spans.clear
          @events = record_events ? [] of PatchEvent : nil
          @path.clear
          @old_path.clear
          @ancestor_views.clear
          @ancestor_ids.clear
          @depth = 0_u8
          @property_change_count = 0_u32
          @last_coalesced_native = nil
        end

        def clear_references : Nil
          @transitions.clear
          @container_spans.clear
          @events = nil
          @path.clear
          @old_path.clear
          @ancestor_views.clear
          @ancestor_ids.clear
          @depth = 0_u8
          @property_change_count = 0_u32
          @last_coalesced_native = nil
          @root_native = nil
        end

        def checkpoint : WalkCheckpoint
          WalkCheckpoint.new(
            @transitions.size.to_u32,
            (@events.try(&.size) || 0).to_u32,
            @container_spans.size.to_u32,
            @property_change_count,
            @last_coalesced_native
          )
        end

        def truncate(mark : WalkCheckpoint) : Nil
          @transitions.truncate(0, mark.transition_size.to_i32)
          if list = @events
            list.truncate(0, mark.event_size.to_i32)
          end
          @container_spans.truncate(0, mark.span_size.to_i32)
          @property_change_count = mark.property_change_count
          @last_coalesced_native = mark.last_coalesced_native
        end

        def identity_of(view : View, segments : Array(UInt32), length : UInt32 = segments.size.to_u32) : String
          if id = view.id
            return id unless id.blank?
          end
          String.build do |io|
            io << "root/"
            index = 0_u32
            while index < length
              io << '/' if index > 0_u32
              io << segments[index]
              index += 1_u32
            end
          end
        end

        def materialized_ancestors : Array(String)
          count = @ancestor_views.size
          result = Array(String).new(count)
          index = 0
          while index < count
            cached = @ancestor_ids[index]
            unless cached
              cached = identity_of(@ancestor_views[index], @path, index.to_u32)
              @ancestor_ids[index] = cached
            end
            result << cached
            index += 1
          end
          result
        end

        def record_property_transition(native : NativeView) : Nil
          return unless @record_transitions
          @property_change_count += 1_u32
          @transitions << PendingTransition.new(:property_changed, native, ZERO_FRAME)
        end

        def record_property_event(view : View, changes : Array(PatchEvent::Change), native : NativeView?) : Nil
          event = PatchEvent.new(:property_changed, identity_of(view, @path), @path.dup, changes, @old_path.dup, materialized_ancestors)
          if list = @events
            list << event
          end
          if @record_transitions && native
            @property_change_count += 1_u32
            @transitions << PendingTransition.new(:property_changed, native, ZERO_FRAME, event: event)
          end
        end

        def record_inserted(view : View, native : NativeView?) : Nil
          event : PatchEvent? = nil
          if list = @events
            created = PatchEvent.new(:inserted, identity_of(view, @path), @path.dup, [] of PatchEvent::Change, nil, materialized_ancestors)
            list << created
            event = created
          end
          if @record_transitions && native
            @transitions << PendingTransition.new(:inserted, native, ZERO_FRAME, event: event)
          end
        end

        def record_removed(view : View, native : NativeView?, frame : Frame, has_frame : Bool, old_index : UInt32) : Nil
          event : PatchEvent? = nil
          if list = @events
            @old_path << old_index
            created = PatchEvent.new(:removed, identity_of(view, @old_path), @old_path.dup, [] of PatchEvent::Change, nil, materialized_ancestors)
            @old_path.pop
            list << created
            event = created
          end
          if @record_transitions && native
            @transitions << PendingTransition.new(:removed, native, frame, has_frame: has_frame, event: event)
          end
        end

        def record_moved(view : View, native : NativeView?, frame : Frame, has_frame : Bool, old_index : UInt32, new_index : UInt32) : Nil
          event : PatchEvent? = nil
          if list = @events
            @path << new_index
            @old_path << old_index
            created = PatchEvent.new(:moved, identity_of(view, @path), @path.dup, [] of PatchEvent::Change, @old_path.dup, materialized_ancestors)
            @old_path.pop
            @path.pop
            list << created
            event = created
          end
          if @record_transitions && native
            @transitions << PendingTransition.new(:moved, native, frame, has_frame: has_frame, event: event)
          end
        end

        # Compares an unmounted row slot (e.g., an offscreen visible-rows placeholder)
        # inline without allocating a PatchDiff instance or eager ancestor strings.
        def diff_unmounted_slot(previous : View, child : View, old_index : UInt32, new_index : UInt32, summary : PatchSummary) : Nil
          summary.count_visited_view
          if previous.class != child.class
            record_removed(previous, nil, ZERO_FRAME, false, old_index)
            with_child_slot(old_index, new_index) do
              record_inserted(child, nil)
            end
            return
          end
          if new_index != old_index
            record_moved(child, nil, ZERO_FRAME, false, old_index, new_index)
          end
          with_child_slot(old_index, new_index) do
            diff_unmounted_subtree(previous, child, summary)
          end
        end

        private def diff_unmounted_subtree(previous : View, view : View, summary : PatchSummary) : Nil
          if changes = view.patch_changes(previous)
            record_property_event(view, changes, nil)
          end
          if (previous.is_a?(VStack) && view.is_a?(VStack)) ||
             (previous.is_a?(HStack) && view.is_a?(HStack)) ||
             (previous.is_a?(ZStack) && view.is_a?(ZStack))
            before = previous.children
            after = view.children
            return if before.empty? && after.empty?
            diff_unmounted_children(previous, view, before, after, summary)
            return
          end
          before = PatchDiff.children(previous)
          after = PatchDiff.children(view)
          return if before.empty? && after.empty?
          diff_unmounted_children(previous, view, before, after, summary)
        end

        private def diff_unmounted_children(previous_parent : View, parent : View, before : Array(View), after : Array(View), summary : PatchSummary) : Nil
          raise ArgumentError.new("Patch depth exceeds 255") if @depth == UInt8::MAX
          if aligned_views?(before, after)
            @depth += 1_u8
            @ancestor_views << parent
            @ancestor_ids << nil
            begin
              index = 0
              while index < after.size
                slot_index = index.to_u32
                diff_unmounted_slot(before[index], after[index], slot_index, slot_index, summary)
                index += 1
              end
            ensure
              @depth -= 1_u8
              @ancestor_views.pop
              @ancestor_ids.pop
            end
          elsif list = @events
            PatchDiff.append_children(previous_parent, parent, @path, @old_path, materialized_ancestors, list)
          end
        end

        private def aligned_views?(before : Array(View), after : Array(View)) : Bool
          return false unless before.size == after.size
          index = 0
          while index < after.size
            return false unless after[index].id == before[index].id
            index += 1
          end
          true
        end

        def enter_container(view : View, container_native : NativeView, *, is_scroll_viewport : Bool = false, &) : Nil
          raise ArgumentError.new("Patch depth exceeds 255") if @depth == UInt8::MAX
          @depth += 1_u8
          pushed_ancestor = false
          if @record_events
            @ancestor_views << view
            @ancestor_ids << nil
            pushed_ancestor = true
          end
          start_transitions = @transitions.size.to_u32
          start_props = @property_change_count
          previous_coalesced = @last_coalesced_native
          @last_coalesced_native = nil
          succeeded = false
          begin
            yield
            succeeded = true
          ensure
            @depth -= 1_u8
            if pushed_ancestor
              @ancestor_views.pop
              @ancestor_ids.pop
            end
          end
          return unless succeeded
          props_here = @property_change_count - start_props
          if is_scroll_viewport
            promote_scroll_viewport(container_native, start_transitions)
            return
          end
          if props_here > BULK_PROPERTY_TRANSITION_LIMIT && @record_transitions
            if @record_events
              @container_spans << ContainerSpan.new(container_native, start_transitions, @transitions.size.to_u32)
              @property_change_count = start_props + 1_u32
              @last_coalesced_native = container_native
            else
              coalesce_property_transitions_in_place(container_native, start_transitions)
              @property_change_count = start_props + 1_u32
              @last_coalesced_native = container_native
            end
          else
            @last_coalesced_native = previous_coalesced
          end
        end

        def with_child_slot(old_index : UInt32, new_index : UInt32, &)
          if @record_events
            @path << new_index
            @old_path << old_index
            begin
              yield
            ensure
              @old_path.pop
              @path.pop
            end
          else
            yield
          end
        end

        private def promote_scroll_viewport(scroll_native : NativeView, start_transitions : UInt32) : Nil
          coalesced = @last_coalesced_native
          return unless coalesced
          if @record_events
            unless @container_spans.empty?
              last_span = @container_spans.last
              if last_span.native.same?(coalesced) && last_span.start_index >= start_transitions
                @container_spans[@container_spans.size - 1] = ContainerSpan.new(scroll_native, last_span.start_index, last_span.end_index)
                @last_coalesced_native = scroll_native
              end
            end
          else
            index = @transitions.size - 1
            while index >= start_transitions.to_i32
              entry = @transitions[index]
              if entry.kind.property_changed? && entry.native.same?(coalesced)
                @transitions[index] = PendingTransition.new(:property_changed, scroll_native, ZERO_FRAME)
                @last_coalesced_native = scroll_native
                break
              end
              index -= 1
            end
          end
        end

        private def coalesce_property_transitions_in_place(container_native : NativeView, start_transitions : UInt32) : Nil
          write = start_transitions.to_i32
          read = write
          total = @transitions.size
          while read < total
            entry = @transitions[read]
            unless entry.kind.property_changed?
              @transitions[write] = entry
              write += 1
            end
            read += 1
          end
          @transitions.truncate(0, write)
          @transitions << PendingTransition.new(:property_changed, container_native, ZERO_FRAME)
        end
      end

      # One detached candidate, scoped to the next update. This lets a
      # validated submission build a new card during its success animation.
      @prepared_child : Tuple(View, NativeView)?

      # Prepares one keyed child for insertion by the next branded patch.
      # A superseded or unused candidate releases all its callback tokens.
      def prepare_child(child : View) : Nil
        UI::MainThread.assert!("UI::MountedScreen#prepare_child")
        identity = child.id
        raise ArgumentError.new("A prepared child needs an id") unless identity && !identity.empty?
        discard_prepared_child
        @prepared_child = {child, @renderer.render_subtree(child)}
      end

      private def discard_prepared_child : Nil
        if prepared = @prepared_child
          @prepared_child = nil
          prepared[1].teardown!
        end
      end

      # The mounted root native view; after an update that reports
      # `root_replaced?`, a new one.
      getter native_view : NativeView

      # The view tree the native views show now.
      getter view : View

      # Native views taken out of the screen, released by the next
      # `UI::MainQueue` drain (see `release_retired_views_later`).
      @list_of_retired_views = [] of NativeView

      # Reusable single-walk state for `update` and `patch_row` (main thread only).
      @walk = PatchWalk.new
      @row_walk = PatchWalk.new

      # Whether the last `update` raised partway, so the native views must be
      # mounted again from the view tree.
      getter? needs_a_full_mount = false

      def initialize(@renderer : NativeRenderer, @view : View)
        @native_view = @renderer.full_remount(@view)
        hand_row_mounters_the_patcher
      end

      # Patches the mounted native views to show *new_view*, and keeps it as
      # the mounted tree.
      #
      # When a patch raises partway (a subtree that fails to render), the
      # native views no longer match the mounted tree; the error propagates
      # and the next `update` mounts the whole screen again instead of
      # patching it.
      def update(new_view : View) : PatchSummary
        update_on_main_thread(new_view)
      end

      protected def update_on_main_thread(new_view : View, routes : Routes? = nil) : PatchSummary
        UI::MainThread.assert!("UI::MountedScreen#update")
        summary = PatchSummary.new
        previous_view = @view
        previous_root = @native_view
        has_screen_listeners = listener_count > 0_u16
        has_route_listeners = !routes.nil? && routes.listener_count > 0_u16
        walk = @walk
        walk.reset(previous_root, record_events: has_screen_listeners, record_transitions: true)

        if needs_a_full_mount? || previous_view.id != new_view.id
          summary.count_visited_view
          @native_view = @renderer.full_remount(new_view)
          summary.count_mounted_view
        else
          begin
            @native_view = patch_or_mount(previous_view, previous_root, new_view, summary, walk)
          rescue error
            @needs_a_full_mount = true
            walk.clear_references
            raise error
          end
        end

        @needs_a_full_mount = false
        @view = new_view

        root_was_replaced = !@native_view.same?(previous_root)
        if root_was_replaced
          summary.mark_root_replaced
          # The window keeps its own reference until the new root replaces it.
          retire(previous_root)
        end

        hand_row_mounters_the_patcher if summary.mounted_view_count > 0_u32

        if has_screen_listeners
          recorded_events = walk.events || [] of PatchEvent
          transitions = walk.transitions.dup
          spans = walk.container_spans.dup
          walk.clear_references
          if root_was_replaced && !recorded_events.any?(&.kind.root_replaced?)
            root_event = PatchEvent.new(:root_replaced, new_view.id.presence || "root/", [] of UInt32)
            recorded_events << root_event
            transitions << PendingTransition.new(:root_replaced, @native_view, ZERO_FRAME, event: root_event)
          end
          summary.set_recorded_events(recorded_events)
          recorded_events.each do |event|
            dispatch_patch(event)
            if event.kind.root_replaced? && !event.propagation_stopped?
              routes.try(&.dispatch_patch(event))
            end
          end
          run_listener_transitions(transitions, spans, summary)
        else
          summary.set_lazy_views(previous_view, new_view)
          if root_was_replaced
            walk.clear_references
            prevented = false
            if has_route_listeners && routes
              root_event = PatchEvent.new(:root_replaced, new_view.id.presence || "root/", [] of UInt32)
              routes.dispatch_patch(root_event)
              prevented = root_event.default_prevented?
            end
            unless prevented
              reduced = LibSwiftKitBridge.apsk_patch_reduced
              motion = Motion.for(@renderer.design_tokens)
              fire_transition(:root_replaced, @native_view, ZERO_FRAME, false, motion, reduced, summary)
            end
          elsif !walk.transitions.empty?
            reduced = LibSwiftKitBridge.apsk_patch_reduced
            motion = Motion.for(@renderer.design_tokens)
            walk.transitions.each do |entry|
              fire_transition(entry.kind, entry.native, entry.frame, entry.has_frame, motion, reduced, summary)
            end
            walk.clear_references
          else
            walk.clear_references
          end
        end
        summary
      ensure
        @walk.clear_references
        release_retired_views_later
        discard_prepared_child
      end

      protected def transition_root(event : PatchEvent) : Nil
        return if event.default_prevented?
        reduced = LibSwiftKitBridge.apsk_patch_reduced
        motion = Motion.for(@renderer.design_tokens)
        fire_transition(event.kind, @native_view, ZERO_FRAME, false, motion, reduced, nil)
      end

      private def run_listener_transitions(transitions : Array(PendingTransition), spans : Array(ContainerSpan), summary : PatchSummary) : Nil
        return if transitions.empty?
        reduced = LibSwiftKitBridge.apsk_patch_reduced
        motion = Motion.for(@renderer.design_tokens)
        if spans.empty?
          transitions.each do |entry|
            next if entry.event.try(&.default_prevented?)
            fire_transition(entry.kind, entry.native, entry.frame, entry.has_frame, motion, reduced, summary)
          end
          return
        end

        suppressed = Array(Bool).new(transitions.size, false)
        coalesced_containers = [] of NativeView
        spans.each do |span|
          unprevented = 0_u32
          prevented = 0_u32
          index = span.start_index.to_i32
          limit = span.end_index.to_i32
          while index < limit
            entry = transitions[index]
            if entry.kind.property_changed? && !suppressed[index]
              if entry.event.try(&.default_prevented?)
                prevented += 1_u32
              else
                unprevented += 1_u32
              end
            end
            index += 1
          end
          next unless prevented == 0_u32 && unprevented > BULK_PROPERTY_TRANSITION_LIMIT
          index = span.start_index.to_i32
          while index < limit
            suppressed[index] = true if transitions[index].kind.property_changed?
            index += 1
          end
          coalesced_containers << span.native unless coalesced_containers.any?(&.same?(span.native))
        end

        transitions.each_with_index do |entry, index|
          next if suppressed[index]
          next if entry.event.try(&.default_prevented?)
          fire_transition(entry.kind, entry.native, entry.frame, entry.has_frame, motion, reduced, summary)
        end
        coalesced_containers.each do |container_native|
          fire_transition(:property_changed, container_native, ZERO_FRAME, false, motion, reduced, summary)
        end
      end

      private def capture_frame(root : NativeView?, target : NativeView) : {Frame, Bool}
        frame = ZERO_FRAME
        return {frame, false} unless root && root.handle.valid? && target.handle.valid?
        ok = LibSwiftKitBridge.apsk_patch_frame(root.handle.ptr!, target.handle.ptr!, frame.to_unsafe)
        {frame, ok}
      end

      private def fire_transition(kind : PatchEvent::Kind, target : NativeView, frame : Frame, has_frame : Bool,
                                  motion : Motion, reduced : Bool, summary : PatchSummary?) : Nil
        return unless @native_view.handle.valid? && target.handle.valid?
        token = 0_u64
        if kind.removed?
          # Only the actual retired subtree may leave the next-drain list.
          return unless has_frame && @list_of_retired_views.delete(target)
          retired = target
          token = CallbackRegistry.register { MainQueue.post { retired.teardown! } }
        elsif kind.moved? && !has_frame
          return
        end
        time = PatchEvent.duration_for(kind, motion, reduced: reduced)
        summary.try(&.count_transition)
        LibSwiftKitBridge.apsk_patch_transition(@native_view.handle.ptr!, target.handle.ptr!, kind.value,
          frame.to_unsafe, time.total_seconds, reduced, token, ->(id : UInt64) {
            CallbackRegistry.call(id)
            CallbackRegistry.unregister(id)
          })
      end

      private def native_at_from(base : NativeView, relative_path : Array(UInt32), offset : UInt32) : NativeView?
        target = base
        index = offset
        limit = relative_path.size.to_u32
        while index < limit
          child_index = relative_path[index]
          if binding = target.control_binding.as?(Native::AppleControlBinding)
            child_index = binding.inputs.native_index(child_index) || return nil
          end
          target = target.children[child_index]? || return nil
          index += 1_u32
        end
        target if target.handle.valid?
      end

      # Patches *native*, which shows *previous*, to show *view* (a row a
      # row mounter reuses for another row); returns the view that shows it.
      def patch_row(previous : View, native : NativeView, view : View) : NativeView
        @row_walk.reset(native, record_events: false, record_transitions: false)
        patched = patch_or_mount(previous, native, view, PatchSummary.new, @row_walk)
        @row_walk.clear_references
        retire(native) unless patched.same?(native)
        release_retired_views_later
        patched
      ensure
        @row_walk.clear_references
      end

      # Lets every row mounter of the screen reuse the views of rows it took
      # out (newly mounted stacks have none yet).
      private def hand_row_mounters_the_patcher : Nil
        patcher = ->patch_row(View, NativeView, View)
        @native_view.each_row_mounter { |mounter| mounter.row_patcher ||= patcher }
      end

      # Releases every native view of the screen.
      def teardown! : Nil
        discard_prepared_child
        release_retired_views
        @native_view.teardown!
      end

      # Releases the native views earlier updates took out of the screen.
      # `update` posts this to `UI::MainQueue`; a host or spec without a
      # main queue can call it directly.
      def release_retired_views : Nil
        list_of_retired = @list_of_retired_views
        @list_of_retired_views = [] of NativeView
        list_of_retired.each(&.teardown!)
      end

      private def retire(native : NativeView) : Nil
        # A retired scroll list stops mounting rows before it is torn down.
        native.stop_row_mounters
        @list_of_retired_views << native
      end

      private def release_retired_views_later : Nil
        return if @list_of_retired_views.empty?
        UI::MainQueue.post { release_retired_views }
      end

      private def patch_or_mount(previous : View, native : NativeView, view : View, summary : PatchSummary, walk : PatchWalk) : NativeView
        mark = walk.checkpoint
        return native if patch_in_place(previous, native, view, summary, walk)
        walk.truncate(mark)
        summary.count_mounted_view
        # Rendered the way the view it replaces was (a list row, a view in a
        # row line).
        replacement = @renderer.render_replacement(view, native)
        if previous.is_a?(UI::Skeleton) && !view.is_a?(UI::Skeleton)
          LibSwiftKitBridge.apsk_reveal_content(replacement.handle.ptr!, (summary.mounted_view_count - 1).to_u32)
        end
        if previous.class == view.class && previous.id == view.id
          if walk.record_events?
            record_replaced_same_class_events(previous, view, replacement, walk)
          elsif walk.record_transitions? && view.has_patch_changes?(previous)
            walk.record_property_transition(replacement)
          end
        end
        replacement
      end

      private def record_replaced_same_class_events(previous : View, view : View, replacement : NativeView, walk : PatchWalk) : Nil
        events = walk.events
        return unless events
        start = events.size
        base_depth = walk.path.size.to_u32
        PatchDiff.append_subtree(previous, view, walk.path, walk.old_path, walk.materialized_ancestors, events)
        return unless walk.record_transitions?
        index = start
        while index < events.size
          event = events[index]
          if event.kind.property_changed? || event.kind.inserted?
            if target = native_at_from(replacement, event.path, base_depth)
              walk.transitions << PendingTransition.new(event.kind, target, ZERO_FRAME, event: event)
            end
          end
          index += 1
        end
      end

      private def patch_child_at(previous : View, previous_native : NativeView, view : View,
                                 old_index : UInt32, new_index : UInt32, summary : PatchSummary, walk : PatchWalk) : NativeView
        if previous.class != view.class
          summary.count_visited_view
          frame, has_frame = walk.record_transitions? ? capture_frame(walk.root_native, previous_native) : {ZERO_FRAME, false}
          walk.record_removed(previous, previous_native, frame, has_frame, old_index)
          summary.count_mounted_view
          replacement = @renderer.render_replacement(view, previous_native)
          if previous.is_a?(UI::Skeleton) && !view.is_a?(UI::Skeleton)
            LibSwiftKitBridge.apsk_reveal_content(replacement.handle.ptr!, (summary.mounted_view_count - 1).to_u32)
          end
          walk.with_child_slot(old_index, new_index) do
            walk.record_inserted(view, replacement)
          end
          return replacement
        end
        walk.with_child_slot(old_index, new_index) do
          patch_or_mount(previous, previous_native, view, summary, walk)
        end
      end

      # Whether *native* now shows *view* (it showed *previous*). False when
      # it must be mounted again; then nothing of *native* has changed.
      private def patch_in_place(previous : View, native : NativeView, view : View, summary : PatchSummary, walk : PatchWalk) : Bool
        summary.count_visited_view
        return false unless previous.class == view.class && previous.id == view.id
        if walk.record_events?
          if changes = view.patch_changes(previous)
            walk.record_property_event(view, changes, native)
          end
        end
        if (binding = native.control_binding).is_a?(Native::AppleControlBinding)
          return patch_apple_control(previous, native, binding, view, summary, walk)
        end
        return false unless accessibility_actions_rebind?(native, view)
        surface_changed = !view.surface_style_matches?(previous)
        faces_changed = !view.interaction_faces_match?(previous)
        look_changed = !view.interaction_look_matches?(previous)
        # Checked before anything is patched, so a view mounted again has
        # nothing of its native view changed.
        return false if (surface_changed || faces_changed || look_changed) && !@renderer.surface_restylable?(native)
        own_property_recorded = false
        unless walk.record_events?
          if surface_changed || faces_changed || look_changed
            walk.record_property_transition(native)
            own_property_recorded = true
          end
        end
        return false unless patch_view(previous, native, view, summary, walk, own_property_recorded)
        # Each part is set on its own: a resting surface, a face, or the
        # look alone, so a preview-state step redraws no face.
        @renderer.restyle_surface(native, view) if surface_changed
        @renderer.restyle_interaction_faces(native, previous, view) if faces_changed
        interaction_inputs_changed = surface_changed || faces_changed || look_changed
        if interaction_inputs_changed || interaction_disabled_changed?(previous, view)
          @renderer.update_interaction_look(native, view) if view.has_interaction_states? || previous.has_interaction_states?
        end
        summary.count_patched_view if interaction_inputs_changed
        a11y_changed = patch_accessibility(previous, native, view, summary)
        if a11y_changed && !own_property_recorded && !walk.record_events?
          walk.record_property_transition(native)
        end
        true
      end

      # A branded grid owns rows of stacks and a branded stack may live in
      # a decorated wrapper. Only SwiftKit knows those internal layout nodes.
      private def patch_apple_control(previous : View, native : NativeView, binding : Native::AppleControlBinding, view : View, summary : PatchSummary, walk : PatchWalk) : Bool
        return false if (view.is_a?(Button) || view.is_a?(IconButton)) && view.action
        return false if (view.is_a?(Toggle) || view.is_a?(Slider)) && view.action_builder
        before = binding.inputs
        after = Native::AppleControlInputs.describe(view)
        return false unless binding.can_rebind?(view)
        children = after.list_of_children
        arrangeable = view.is_a?(Grid) || view.is_a?(VStack) || view.is_a?(HStack)
        # A fixed wrapper can patch existing slots, but cannot install a
        # replacement. Refuse structural changes before touching the wrapper.
        unless arrangeable || (before.list_of_children.empty? && children.empty?)
          return false unless children_line_up?(before.list_of_children, children)
          children.each_with_index do |child, index|
            return false unless before.list_of_children[index].class == child.class
          end
        end
        changed = before.properties != after.properties
        if changed
          return false unless LibSwiftKitBridge.apsk_brand_patch(native.handle.ptr!, before.properties.to_unsafe, after.properties.to_unsafe)
          walk.record_property_transition(native) unless walk.record_events?
        end
        unless before.list_of_children.empty? && children.empty?
          if before.has_hidden_children? || after.has_hidden_children?
            silent_walk = @row_walk
            silent_walk.reset(native, record_events: false, record_transitions: false)
            ok = patch_apple_children(view, native, before, after, arrangeable, summary, silent_walk)
            silent_walk.clear_references
            return false unless ok
            if walk.record_events?
              record_hidden_apple_children_events(previous, view, native, after, walk)
            end
          else
            return false unless patch_apple_children(view, native, before, after, arrangeable, summary, walk)
          end
        end
        summary.count_patched_view if changed
        binding.inputs = after
        binding.rebind(view)
      end

      private def record_hidden_apple_children_events(previous : View, view : View, native : NativeView,
                                                      after : Native::AppleControlInputs, walk : PatchWalk) : Nil
        events = walk.events
        return unless events
        start = events.size
        base_depth = walk.path.size.to_u32
        PatchDiff.append_children(previous, view, walk.path, walk.old_path, walk.materialized_ancestors, events)
        return unless walk.record_transitions?
        index = start
        while index < events.size
          event = events[index]
          if event.kind.property_changed? || event.kind.inserted?
            if target = native_at_from(native, event.path, base_depth)
              walk.transitions << PendingTransition.new(event.kind, target, ZERO_FRAME, event: event)
            end
          end
          index += 1
        end
      end

      private def patch_apple_children(parent_view : View, container : NativeView, before : Native::AppleControlInputs, after : Native::AppleControlInputs,
                                       arrangeable : Bool, summary : PatchSummary, walk : PatchWalk) : Bool
        previous = before.list_of_children
        views = after.list_of_children
        current = container.children
        natives : Array(NativeView)? = nil
        ok = true
        walk.enter_container(parent_view, container, is_scroll_viewport: parent_view.is_a?(UI::ScrollView)) do
          unless arrangeable
            index = 0
            while index < views.size
              slot_index = index.to_u32
              unless walk.with_child_slot(slot_index, slot_index) { patch_in_place(previous[index], current[index], views[index], summary, walk) }
                ok = false
                break
              end
              index += 1
            end
            next
          end

          # The common aligned path needs no scratch array until a slot changes.
          if children_line_up?(previous, views)
            views.each_with_index do |child, index|
              slot_index = index.to_u32
              native = patch_child_at(previous[index], current[index], child, slot_index, slot_index, summary, walk)
              next if native.same?(current[index])
              (natives ||= current.dup)[index] = native
            end
            next unless natives
          else
            natives = Array(NativeView).new(views.size)
            match_apple_children(container, previous, views, natives, summary, walk)
          end
          if replacement_natives = natives
            pointers = replacement_natives.map(&.handle.ptr!)
            unless LibSwiftKitBridge.apsk_brand_arrange(container.handle.ptr!, after.properties.to_unsafe, pointers.to_unsafe, pointers.size.to_u32)
              ok = false
              next
            end
            container.replace_children(replacement_natives)
            survivors = Set(UInt64).new
            replacement_natives.each { |native| survivors << native.object_id }
            current.each do |child|
              next if survivors.includes?(child.object_id)
              retire(child)
              summary.count_removed_view
            end
          end
        end
        ok
      ensure
        # Until arrangement succeeds, only preexisting children belong to the
        # container. This also covers an adopted candidate and partial matches.
        if natives && !natives.same?(container.children)
          natives.each { |native| native.teardown! unless container.children.includes?(native) }
        end
      end

      private def match_apple_children(container : NativeView, previous : Array(View), views : Array(View),
                                       natives : Array(NativeView), summary : PatchSummary, walk : PatchWalk) : Nil
        old_keys = child_keys(previous)
        new_keys = child_keys(views)
        unless old_keys && new_keys
          old_keys = positional_keys(previous)
          new_keys = positional_keys(views)
        end
        by_key = {} of String => {View, NativeView, UInt32}
        previous.each_with_index { |child, index| by_key[old_keys[index]] = {child, container.children[index], index.to_u32} }
        matched = Array({View, NativeView, UInt32}?).new(views.size) { |index| by_key.delete(new_keys[index]) }

        # Emit removals first (ascending old index), matching PatchDiff order
        # and capturing pre-arrangement frames before apsk_brand_arrange runs.
        by_key.each_value do |entry|
          removed_view, removed_native, old_index = entry
          frame, has_frame = walk.record_transitions? ? capture_frame(walk.root_native, removed_native) : {ZERO_FRAME, false}
          walk.record_removed(removed_view, removed_native, frame, has_frame, old_index)
        end

        views.each_with_index do |child, index|
          new_index = index.to_u32
          natives << if entry = matched[index]
            prev_view, prev_native, old_index = entry
            if prev_view.class == child.class
              if new_index != old_index
                frame, has_frame = walk.record_transitions? ? capture_frame(walk.root_native, prev_native) : {ZERO_FRAME, false}
                walk.record_moved(child, prev_native, frame, has_frame, old_index, new_index)
              end
              walk.with_child_slot(old_index, new_index) do
                patch_or_mount(prev_view, prev_native, child, summary, walk)
              end
            else
              patch_child_at(prev_view, prev_native, child, old_index, new_index, summary, walk)
            end
          else
            inserted = insert_apple_child(child, summary)
            walk.with_child_slot(new_index, new_index) do
              walk.record_inserted(child, inserted)
            end
            inserted
          end
        end
      end

      private def insert_apple_child(child : View, summary : PatchSummary) : NativeView
        if (prepared = @prepared_child) && prepared[0].id == child.id && prepared[0].class == child.class
          @row_walk.reset(prepared[1], record_events: false, record_transitions: false)
          native = patch_or_mount(prepared[0], prepared[1], child, summary, @row_walk)
          @row_walk.clear_references
          @prepared_child = nil if native.same?(prepared[1])
          return native
        end
        summary.count_mounted_view
        @renderer.render_subtree(child)
      end

      # Whether a control with an interaction look was enabled or disabled
      # by the patch; its look then rests or follows the pointer again. Only
      # a button patches `disabled` in place; an icon button or toggle whose
      # `disabled` changes is mounted again, and its new look starts in the
      # new state.
      private def interaction_disabled_changed?(previous : View, view : View) : Bool
        view.has_interaction_states? && view.disabled_for_interaction? != previous.disabled_for_interaction?
      end

      # Whether *native*'s named actions can run *view*'s blocks: both have
      # none, or they carry the same names.
      private def accessibility_actions_rebind?(native : NativeView, view : View) : Bool
        binding = native.accessibility_action_binding
        return !view.has_accessibility_actions? unless binding
        binding.offers_the_same_names?(view.accessibility_actions)
      end

      # Points *native*'s named actions at *view*'s blocks and sets a changed
      # selected or not-enabled trait. Runs after the kind's own patch, so a
      # button patch that re-applied `disabled` cannot leave a `:not_enabled`
      # view enabled. Returns true when a trait changed natively.
      private def patch_accessibility(previous : View, native : NativeView, view : View, summary : PatchSummary) : Bool
        if binding = native.accessibility_action_binding
          binding.rebind(view.accessibility_actions)
        end
        {% if flag?(:macos) %}
          if @renderer.patch_accessibility_traits(native, previous, view)
            summary.count_patched_view
            return true
          end
        {% end %}
        false
      end

      # The patch for each kind of view; surface inputs are left to
      # `patch_in_place`, and named actions and traits to `patch_accessibility`.
      private def patch_view(previous : View, native : NativeView, view : View, summary : PatchSummary, walk : PatchWalk, own_property_recorded : Bool) : Bool
        if view.is_a?(UI::VStack) && previous.is_a?(UI::VStack)
          patch_stack(previous, native, view, summary, walk)
        elsif view.is_a?(UI::HStack) && previous.is_a?(UI::HStack)
          patch_stack(previous, native, view, summary, walk)
        elsif view.is_a?(UI::ZStack) && previous.is_a?(UI::ZStack)
          patch_overlay(previous, native, view, summary, walk)
        elsif view.is_a?(UI::ScrollView) && previous.is_a?(UI::ScrollView)
          patch_scroll_view(previous, native, view, summary, walk)
        elsif view.is_a?(UI::Form) && previous.is_a?(UI::Form) && view.has_tabbed_sections? && previous.has_tabbed_sections?
          patch_tabbed_form(previous, native, view, summary, walk)
        elsif view.is_a?(UI::Label) && previous.is_a?(UI::Label)
          patch_label(previous, native, view, summary, walk, own_property_recorded)
        elsif view.is_a?(UI::Button) && previous.is_a?(UI::Button)
          patch_button(previous, native, view, summary, walk, own_property_recorded)
        elsif view.is_a?(UI::IconButton) && previous.is_a?(UI::IconButton)
          patch_icon_button(previous, native, view)
        elsif view.is_a?(UI::Toggle) && previous.is_a?(UI::Toggle)
          patch_toggle(previous, native, view, summary, walk, own_property_recorded)
        elsif view.is_a?(UI::TextField) && previous.is_a?(UI::TextField)
          patch_text_field(previous, native, view, walk, own_property_recorded)
        elsif view.is_a?(UI::AsyncImage) && previous.is_a?(UI::AsyncImage)
          patch_async_image(previous, native, view, summary, walk, own_property_recorded)
        elsif view.is_a?(UI::Slider) && previous.is_a?(UI::Slider) && view.style.expressive? && previous.style.expressive?
          # C6c row 62: expressive slider
          patch_slider(previous, native, view, summary, walk, own_property_recorded)
        else
          keep_if_unchanged(previous, view)
        end
      end

      # Any other view: kept when nothing about it differs, callbacks
      # included; otherwise mounted again.
      private def keep_if_unchanged(previous : View, view : View) : Bool
        return false unless view.native_inputs_match?(previous, except: ACCESSIBILITY_PATCHED_INPUTS + SURFACE_INPUTS)
        view.adopt_native_state_from(previous)
        true
      end

      # A form with a tabbed section, mounted as its column of stacks
      # (`Form#tabbed_sections_view`): the form's own inputs must match, and
      # the column is patched as a stack, so a tab, a panel or a field's
      # control that is unchanged keeps its native view (a switch keeps its
      # running action) and only what changed is set or mounted again.
      private def patch_tabbed_form(previous : UI::Form, native : NativeView, view : UI::Form, summary : PatchSummary, walk : PatchWalk) : Bool
        return false unless view.native_inputs_match?(previous, except: FORM_SECTIONS + SURFACE_INPUTS)
        if walk.record_events?
          # Tabbed form wraps logical fields in synthetic section stacks; patch
          # the synthetic stacks silently and emit logical field events.
          silent_walk = @row_walk
          silent_walk.reset(native, record_events: false, record_transitions: false)
          ok = patch_stack(previous.tabbed_sections_view, native, view.tabbed_sections_view, summary, silent_walk)
          silent_walk.clear_references
          return false unless ok
          if events = walk.events
            PatchDiff.append_children(previous, view, walk.path, walk.old_path, walk.materialized_ancestors, events)
          end
          true
        else
          patch_stack(previous.tabbed_sections_view, native, view.tabbed_sections_view, summary, walk)
        end
      end

      private def patch_stack(previous : UI::VStack | UI::HStack, native : NativeView, view : UI::VStack | UI::HStack, summary : PatchSummary, walk : PatchWalk) : Bool
        return false unless view.native_inputs_match?(previous, except: STACK_CHILDREN + SURFACE_INPUTS)
        # One native child per child view is what the stack patch relies on.
        return false unless native.children.size == previous.children.size
        # A container that cannot hold the new children (a list row laid
        # out by frame) is mounted again.
        return false unless @renderer.holds_children?(native, view)
        return true if previous.children.empty? && view.children.empty?
        if row_mounter = native.row_mounter
          walk.enter_container(view, native) do
            patch_visible_rows(previous.children, native, view.children, row_mounter, summary, walk)
          end
          return true
        end
        walk.enter_container(view, native) do
          patch_stack_children(previous.children, native, view.children, summary, walk)
        end
        true
      end

      # The rows of a scrolling stack that mounts only the rows on screen:
      # rows are matched by key as in `patch_stack_children`; a mounted row
      # is patched in place (or mounted again), a row not mounted keeps its
      # placeholder, and an added row gets a placeholder the mounter fills
      # when the row is in view. The mounter keeps the newest views.
      private def patch_visible_rows(list_of_previous : Array(View), container : NativeView, list_of_views : Array(View),
                                     row_mounter : RowMounter, summary : PatchSummary, walk : PatchWalk) : Bool
        if children_line_up?(list_of_previous, list_of_views)
          patch_visible_rows_in_order(list_of_previous, container, list_of_views, row_mounter, summary, walk)
          return true
        end
        previous_keys = child_keys(list_of_previous)
        view_keys = child_keys(list_of_views)
        unless previous_keys && view_keys
          previous_keys = positional_keys(list_of_previous)
          view_keys = positional_keys(list_of_views)
        end

        previous_by_key = {} of String => Int32
        previous_keys.each_with_index { |key, index| previous_by_key[key] = index }

        list_of_removed = [] of NativeView
        list_of_mounted = Array(Bool).new(list_of_views.size, false)
        list_of_previous_indexes = view_keys.map { |key| previous_by_key.delete(key) }
        list_of_added_on_screen = added_rows_on_screen(list_of_previous_indexes, row_mounter)

        # Emit removals first (ascending old index), matching PatchDiff order
        # and capturing frames of mounted rows before arrange_rows detaches them.
        previous_by_key.each_value do |previous_index|
          removed_native = container.children[previous_index]
          list_of_removed << removed_native
          frame, has_frame = if walk.record_transitions? && row_mounter.mounted?(previous_index)
                               capture_frame(walk.root_native, removed_native)
                             else
                               {ZERO_FRAME, false}
                             end
          walk.record_removed(list_of_previous[previous_index], removed_native, frame, has_frame, previous_index.to_u32)
        end

        list_of_natives = list_of_views.map_with_index do |view, index|
          new_index = index.to_u32
          previous_index = list_of_previous_indexes[index]
          if previous_index.nil?
            # A row added between mounted rows is on screen: mount it now,
            # so it never shows as an empty placeholder.
            if list_of_added_on_screen[index]
              list_of_mounted[index] = true
              summary.count_mounted_view
              mounted = @renderer.render_list_row(view)
              walk.with_child_slot(new_index, new_index) do
                walk.record_inserted(view, mounted)
              end
              mounted
            else
              placeholder = row_mounter.placeholder_for_new_row
              if walk.record_events?
                walk.with_child_slot(new_index, new_index) do
                  walk.record_inserted(view, nil)
                end
              end
              placeholder
            end
          else
            old_index = previous_index.to_u32
            previous_native = container.children[previous_index]
            if row_mounter.mounted?(previous_index)
              list_of_mounted[index] = true
              prev_view = list_of_previous[previous_index]
              if prev_view.class == view.class
                if new_index != old_index
                  frame, has_frame = walk.record_transitions? ? capture_frame(walk.root_native, previous_native) : {ZERO_FRAME, false}
                  walk.record_moved(view, previous_native, frame, has_frame, old_index, new_index)
                end
                native = walk.with_child_slot(old_index, new_index) do
                  patch_or_mount(prev_view, previous_native, view, summary, walk)
                end
              else
                native = patch_child_at(prev_view, previous_native, view, old_index, new_index, summary, walk)
              end
              list_of_removed << previous_native unless native.same?(previous_native)
              native
            else
              if walk.record_events?
                walk.diff_unmounted_slot(list_of_previous[previous_index], view, old_index, new_index, summary)
              end
              previous_native
            end
          end
        end

        list_of_removed.each do |removed|
          retire(removed)
          summary.count_removed_view
        end
        row_mounter.arrange_rows(list_of_natives, list_of_mounted, list_of_removed)
        container.replace_children(list_of_natives)
        row_mounter.update_rows(list_of_views, list_of_mounted)
        true
      end

      # For each added row (no previous index), whether the kept rows on both
      # sides of it (or the one side at an end of the list) are mounted: then
      # it is on screen. One pass each way.
      private def added_rows_on_screen(list_of_previous_indexes : Array(Int32?), row_mounter : RowMounter) : Array(Bool)
        size = list_of_previous_indexes.size
        list_of_mounted_before = Array(Bool?).new(size, nil)
        mounted_before : Bool? = nil
        list_of_previous_indexes.each_with_index do |previous_index, index|
          list_of_mounted_before[index] = mounted_before
          mounted_before = row_mounter.mounted?(previous_index) if previous_index
        end
        list_of_on_screen = Array(Bool).new(size, false)
        mounted_after : Bool? = nil
        (size - 1).downto(0) do |index|
          if previous_index = list_of_previous_indexes[index]
            mounted_after = row_mounter.mounted?(previous_index)
          else
            before = list_of_mounted_before[index]
            has_a_neighbor = !before.nil? || !mounted_after.nil?
            list_of_on_screen[index] = has_a_neighbor && before != false && mounted_after != false
          end
        end
        list_of_on_screen
      end

      # The usual tap: every row keeps its place, and only mounted rows are
      # patched. Allocates no scratch arrays when no row is replaced.
      private def patch_visible_rows_in_order(list_of_previous : Array(View), container : NativeView, list_of_views : Array(View),
                                              row_mounter : RowMounter, summary : PatchSummary, walk : PatchWalk) : Nil
        current = container.children
        list_of_natives : Array(NativeView)? = nil
        list_of_views.each_with_index do |view, index|
          slot_index = index.to_u32
          previous_child = list_of_previous[index]
          if row_mounter.mounted?(index)
            previous_native = current[index]
            native = patch_child_at(previous_child, previous_native, view, slot_index, slot_index, summary, walk)
            next if native.same?(previous_native)
            row_mounter.put_mounted_row(index, native)
            retire(previous_native)
            summary.count_removed_view
            (list_of_natives ||= current.dup)[index] = native
          elsif walk.record_events?
            walk.diff_unmounted_slot(previous_child, view, slot_index, slot_index, summary)
          end
        end
        container.replace_children(list_of_natives) if list_of_natives
        row_mounter.update_views_in_place(list_of_views)
      end

      # Matches the children by key, patches or mounts each, then puts the
      # native children in order with as few stack changes as it can.
      private def patch_stack_children(list_of_previous : Array(View), container : NativeView, list_of_views : Array(View),
                                       summary : PatchSummary, walk : PatchWalk) : Nil
        if children_line_up?(list_of_previous, list_of_views)
          patch_children_in_order(list_of_previous, container, list_of_views, summary, walk)
          return
        end
        previous_keys = child_keys(list_of_previous)
        view_keys = child_keys(list_of_views)
        unless previous_keys && view_keys
          previous_keys = positional_keys(list_of_previous)
          view_keys = positional_keys(list_of_views)
        end

        previous_by_key = {} of String => {View, NativeView, UInt32}
        list_of_previous.each_with_index do |previous, index|
          previous_by_key[previous_keys[index]] = {previous, container.children[index], index.to_u32}
        end

        matched = Array({View, NativeView, UInt32}?).new(list_of_views.size) { |index| previous_by_key.delete(view_keys[index]) }

        list_of_removed = [] of NativeView
        # Emit removals first (ascending old index), capturing pre-arrangement frames.
        previous_by_key.each_value do |entry|
          removed_view, removed_native, old_index = entry
          list_of_removed << removed_native
          frame, has_frame = walk.record_transitions? ? capture_frame(walk.root_native, removed_native) : {ZERO_FRAME, false}
          walk.record_removed(removed_view, removed_native, frame, has_frame, old_index)
        end

        list_of_natives = list_of_views.map_with_index do |view, index|
          new_index = index.to_u32
          if entry = matched[index]
            previous, previous_native, old_index = entry
            if previous.class == view.class
              if new_index != old_index
                frame, has_frame = walk.record_transitions? ? capture_frame(walk.root_native, previous_native) : {ZERO_FRAME, false}
                walk.record_moved(view, previous_native, frame, has_frame, old_index, new_index)
              end
              native = walk.with_child_slot(old_index, new_index) do
                patch_or_mount(previous, previous_native, view, summary, walk)
              end
            else
              native = patch_child_at(previous, previous_native, view, old_index, new_index, summary, walk)
            end
            list_of_removed << previous_native unless native.same?(previous_native)
            native
          else
            summary.count_mounted_view
            mounted = @renderer.render_child_of(container, view)
            walk.with_child_slot(new_index, new_index) do
              walk.record_inserted(view, mounted)
            end
            mounted
          end
        end

        arrange_children(container, list_of_natives, list_of_removed, summary)
      end

      # Takes *list_of_removed* out of *container* and puts *list_of_natives*
      # in order with as few stack changes as it can.
      private def arrange_children(container : NativeView, list_of_natives : Array(NativeView), list_of_removed : Array(NativeView), summary : PatchSummary) : Nil
        list_of_current = container.children.reject { |child| list_of_removed.any?(&.same?(child)) }
        list_of_removed.each do |removed|
          @renderer.remove_arranged_child(container, removed)
          retire(removed)
          summary.count_removed_view
        end
        list_of_natives.each_with_index do |native, index|
          current = list_of_current[index]?
          next if current && current.same?(native)
          if moved_from = list_of_current.index(&.same?(native))
            list_of_current.delete_at(moved_from)
            @renderer.remove_arranged_child(container, native)
          end
          @renderer.insert_arranged_child(container, native, index)
          list_of_current.insert(index, native)
        end
        container.replace_children(list_of_natives)
      end

      # A ZStack's children are patched in place or the ZStack is mounted
      # again (its children are plain overlaid subviews, not a stack).
      private def patch_overlay(previous : UI::ZStack, native : NativeView, view : UI::ZStack, summary : PatchSummary, walk : PatchWalk) : Bool
        return false unless view.native_inputs_match?(previous, except: STACK_CHILDREN + SURFACE_INPUTS)
        return false unless view.children.size == previous.children.size && native.children.size == previous.children.size
        return true if view.children.empty?
        ok = true
        walk.enter_container(view, native) do
          index = 0
          while index < view.children.size
            slot_index = index.to_u32
            unless walk.with_child_slot(slot_index, slot_index) { patch_in_place(previous.children[index], native.children[index], view.children[index], summary, walk) }
              ok = false
              break
            end
            index += 1
          end
        end
        ok
      end

      private def patch_scroll_view(previous : UI::ScrollView, native : NativeView, view : UI::ScrollView, summary : PatchSummary, walk : PatchWalk) : Bool
        return false unless view.native_inputs_match?(previous, except: SCROLL_CONTENT + SURFACE_INPUTS)
        previous_content = previous.content
        content = view.content
        return previous_content.nil? if content.nil?
        return false unless previous_content && native.children.size == 1
        ok = false
        walk.enter_container(view, native, is_scroll_viewport: true) do
          walk.with_child_slot(0_u32, 0_u32) do
            ok = patch_in_place(previous_content, native.children[0], content, summary, walk)
          end
        end
        ok
      end

      # A new URL loads into the mounted image view, which keeps showing the old
      # image until the new one is decoded (or empties if it fails); a load
      # still running for the old URL is canceled, so its image never lands
      # after the new one.
      private def patch_async_image(previous : UI::AsyncImage, native : NativeView, view : UI::AsyncImage,
                                    summary : PatchSummary, walk : PatchWalk, own_property_recorded : Bool) : Bool
        return false unless view.native_inputs_match?(previous, except: ASYNC_IMAGE_PATCHED_INPUTS + SURFACE_INPUTS)
        return keep_state(previous, view) if view.url == previous.url
        return false if view.url.empty? || previous.url.empty?
        view.adopt_native_state_from(previous)
        UI::Layout::LibSwiftKitLayout.apsk_layout_load_async_image(native.handle.ptr!, view.url, view.load_priority.url_session_priority)
        summary.count_patched_view
        walk.record_property_transition(native) unless own_property_recorded || walk.record_events?
        true
      end

      private def patch_label(previous : UI::Label, native : NativeView, view : UI::Label,
                              summary : PatchSummary, walk : PatchWalk, own_property_recorded : Bool) : Bool
        return false unless view.native_inputs_match?(previous, except: LABEL_PATCHED_INPUTS + SURFACE_INPUTS)
        if view.text == previous.text
          return false unless trailing_link_rebinds?(native, view)
          return keep_state(previous, view)
        end
        return false unless previous.swiftkit_state_handle
        return false unless trailing_link_rebinds?(native, view)
        view.adopt_native_state_from(previous)
        view.text = view.text
        summary.count_patched_view
        walk.record_property_transition(native) unless own_property_recorded || walk.record_events?
        true
      end

      # A label's trailing link keeps its mounted callback and calls the
      # next label's block. A link that gains or loses its block is mounted
      # again; a block with no link to call it changes nothing native.
      private def trailing_link_rebinds?(native : NativeView, view : UI::Label) : Bool
        binding = native.control_binding
        if binding.is_a?(Native::TrailingLinkBinding)
          binding.rebind(view)
        else
          !Native::TrailingLinkBinding.answers_link_taps?(view)
        end
      end

      private def patch_button(previous : UI::Button, native : NativeView, view : UI::Button,
                               summary : PatchSummary, walk : PatchWalk, own_property_recorded : Bool) : Bool
        return false unless view.native_inputs_match?(previous, except: BUTTON_PATCHED_INPUTS + SURFACE_INPUTS)
        return false unless previous.swiftkit_state_handle
        return false unless rebind_tap(native, view)
        changed_label = view.label != previous.label
        changed_disabled = view.disabled != previous.disabled
        changed_background = view.background != previous.background
        changed_foreground = view.foreground_color != previous.foreground_color
        changed_radius = view.corner_radius != previous.corner_radius
        return keep_state(previous, view) unless changed_label || changed_disabled || changed_background || changed_foreground || changed_radius
        # A plain AppKit button has no color or corner radius of its own;
        # mounted again, the button gets the SwiftUI facade that draws them.
        return false if (changed_background || changed_foreground || changed_radius) && appkit_leaf?(native)
        view.adopt_native_state_from(previous)
        # Each setter sends its value to the mounted native state.
        view.label = view.label if changed_label
        view.disabled = view.disabled if changed_disabled
        view.background = view.background if changed_background
        view.foreground_color = view.foreground_color if changed_foreground
        view.corner_radius = view.corner_radius if changed_radius
        summary.count_patched_view
        walk.record_property_transition(native) unless own_property_recorded || walk.record_events?
        true
      end

      private def patch_icon_button(previous : UI::IconButton, native : NativeView, view : UI::IconButton) : Bool
        return false unless view.native_inputs_match?(previous, except: ICON_BUTTON_PATCHED_INPUTS + SURFACE_INPUTS)
        return false unless rebind_tap(native, view)
        keep_state(previous, view)
      end

      private def rebind_tap(native : NativeView, view : UI::Button | UI::IconButton) : Bool
        if binding = native.control_binding
          binding.rebind(view)
        else
          !Native::TapBinding.answers_taps?(view)
        end
      end

      private def patch_toggle(previous : UI::Toggle, native : NativeView, view : UI::Toggle,
                               summary : PatchSummary, walk : PatchWalk, own_property_recorded : Bool) : Bool
        return false unless view.native_inputs_match?(previous, except: TOGGLE_PATCHED_INPUTS + SURFACE_INPUTS)
        return false unless previous.swiftkit_state_handle
        binding = native.control_binding
        if binding.is_a?(Native::ChangeBinding)
          return false unless binding.rebind(view)
        else
          return false if Native::ChangeBinding.answers_flips?(view)
        end
        # While the previous view's action runs, the switch shows the
        # person's flip and the outcome settles it; a patch leaves it alone.
        return keep_state(previous, view) if previous.running_an_action?
        # The switch shows the person's last flip, or else the last value
        # set; the screen's value wins when it differs.
        shown_value = previous.is_on
        if binding.is_a?(Native::ChangeBinding)
          reported_value = binding.last_reported_value
          shown_value = reported_value unless reported_value.nil?
        end
        return keep_state(previous, view) if view.is_on == shown_value
        view.adopt_native_state_from(previous)
        view.is_on = view.is_on
        binding.forget_reported_value if binding.is_a?(Native::ChangeBinding)
        summary.count_patched_view
        walk.record_property_transition(native) unless own_property_recorded || walk.record_events?
        true
      end

      # C6c row 62: the expressive slider, patched as the toggle is. While
      # the previous view's action runs the native slider keeps the
      # person's release (busy, then the outcome and any revert); otherwise
      # the screen's value wins when it differs from the value shown.
      private def patch_slider(previous : UI::Slider, native : NativeView, view : UI::Slider,
                               summary : PatchSummary, walk : PatchWalk, own_property_recorded : Bool) : Bool
        return false unless view.native_inputs_match?(previous, except: SLIDER_PATCHED_INPUTS + SURFACE_INPUTS)
        return false unless previous.swiftkit_state_handle
        binding = native.control_binding
        if binding.is_a?(Native::SliderReleaseBinding)
          return false unless binding.rebind(view)
        else
          return false if Native::SliderReleaseBinding.answers_releases?(view)
        end
        return keep_state(previous, view) if previous.running_an_action?
        shown_value = previous.value
        if binding.is_a?(Native::SliderReleaseBinding)
          reported_value = binding.last_reported_value
          shown_value = reported_value unless reported_value.nil?
        end
        return keep_state(previous, view) if view.value == shown_value
        view.adopt_native_state_from(previous)
        view.value = view.value
        binding.forget_reported_value if binding.is_a?(Native::SliderReleaseBinding)
        summary.count_patched_view
        walk.record_property_transition(native) unless own_property_recorded || walk.record_events?
        true
      end

      # A text field has no text setter. It is kept while the screen's text
      # is the text it shows (the person's last keystroke, or else the text
      # it was mounted with), and mounted again with the screen's text
      # otherwise, so clearing a field after a send clears it.
      private def patch_text_field(previous : UI::TextField, native : NativeView, view : UI::TextField,
                                   walk : PatchWalk, own_property_recorded : Bool) : Bool
        return false unless view.native_inputs_match?(previous, except: TEXT_FIELD_PATCHED_INPUTS + SURFACE_INPUTS)
        binding = native.control_binding
        if binding.is_a?(Native::TextBinding)
          shown_text = binding.last_reported_text || previous.text
          # A named field shows its FormState value, also when it is mounted
          # again below.
          target_text = screen_text(view)
          view.text = target_text
          return false unless target_text == shown_text
          return false unless binding.rebind(view)
        else
          return false unless view.on_change.nil? && view.name.nil? && view.text == previous.text
        end
        # C6c row 11: floating label field
        return false unless show_text_field_error(previous, native, view)
        if view.error_message != previous.error_message && !own_property_recorded && !walk.record_events?
          walk.record_property_transition(native)
        end
        keep_state(previous, view)
      end

      # C6c row 11: a floating label field animates a new error message in
      # place (AppKit); any other text field is mounted again when its
      # message changes.
      private def show_text_field_error(previous : UI::TextField, native : NativeView, view : UI::TextField) : Bool
        message = view.error_message
        return true if message == previous.error_message
        {% if flag?(:macos) %}
          if view.style.floating_label?
            message_pointer = message ? message.to_unsafe : Pointer(UInt8).null
            UI::Native::LibSwiftKitFloatingLabelField.apsk_floating_label_field_set_error(native.handle.ptr!, message_pointer)
            return true
          end
        {% end %}
        false
      end

      # The text the screen wants in *view*: for a named field, the current
      # `UI::FormState`'s value, which its typing updates; otherwise its
      # `text`.
      private def screen_text(view : UI::TextField) : String
        if (name = view.name) && (form_state = UI::FormState.current)
          if form_value = form_state[name]?
            return form_value
          end
        end
        view.text
      end

      # Whether *native* is a plain AppKit control (phase 3 of the view-layer
      # plan) rather than a SwiftUI hosting view.
      private def appkit_leaf?(native : NativeView) : Bool
        {% if flag?(:macos) %}
          LibSwiftKitAppKitLeaves.apsk_view_is_appkit_leaf(native.handle.ptr!) == 1
        {% else %}
          false
        {% end %}
      end

      private def keep_state(previous : View, view : View) : Bool
        view.adopt_native_state_from(previous)
        true
      end

      # Whether each child keeps its place: the same count, and the same `id`
      # (or none) at each position. This is the usual tap, and it needs no
      # key table.
      private def children_line_up?(list_of_previous : Array(View), list_of_views : Array(View)) : Bool
        return false unless list_of_previous.size == list_of_views.size
        index = 0
        while index < list_of_views.size
          return false unless list_of_views[index].id == list_of_previous[index].id
          index += 1
        end
        true
      end

      # Patches each child against the one at its own position; a child that
      # must be mounted again takes its predecessor's place in the stack.
      # Allocates no scratch arrays when every child patches in place.
      private def patch_children_in_order(list_of_previous : Array(View), container : NativeView, list_of_views : Array(View),
                                          summary : PatchSummary, walk : PatchWalk) : Nil
        current = container.children
        list_of_natives : Array(NativeView)? = nil
        list_of_views.each_with_index do |view, index|
          slot_index = index.to_u32
          previous_native = current[index]
          native = patch_child_at(list_of_previous[index], previous_native, view, slot_index, slot_index, summary, walk)
          next if native.same?(previous_native)
          @renderer.remove_arranged_child(container, previous_native)
          retire(previous_native)
          summary.count_removed_view
          @renderer.insert_arranged_child(container, native, index)
          (list_of_natives ||= current.dup)[index] = native
        end
        container.replace_children(list_of_natives) if list_of_natives
      end

      # Each child's key: its `id`, or its position. Nil when two children
      # share an id, so the caller matches by position instead.
      private def child_keys(list_of_children : Array(View)) : Array(String)?
        list_of_keys = PatchDiff.keys(list_of_children)
        list_of_keys.uniq.size == list_of_keys.size ? list_of_keys : nil
      end

      private def positional_keys(list_of_children : Array(View)) : Array(String)
        PatchDiff.positions(list_of_children)
      end
    end
  end
{% end %}

{% if flag?(:android) %}
  require "./renderers/android/mounted_screen"
{% end %}
