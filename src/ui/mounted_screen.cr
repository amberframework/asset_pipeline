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
      SCROLL_CONTENT             = {"content", *ACCESSIBILITY_PATCHED_INPUTS}
      # A tabbed form's sections live in the column it mounts as, which the
      # patch compares and patches (`patch_tabbed_form`).
      FORM_SECTIONS = {"sections", *ACCESSIBILITY_PATCHED_INPUTS}

      # What one `update` changed.
      class PatchSummary
        # Ordered logical changes, including canceled transitions.
        getter events = [] of PatchEvent

        # Views whose mounted native control got a new property value.
        getter patched_view_count : UInt32 = 0_u32

        # Subtrees mounted again, or mounted for the first time.
        getter mounted_view_count : UInt32 = 0_u32

        # Native subtrees taken out of the screen.
        getter removed_view_count : UInt32 = 0_u32

        # The root itself was mounted again: show `MountedScreen#native_view`
        # in place of the old root.
        getter? root_replaced : Bool = false

        protected def count_patched_view : Nil
          @patched_view_count += 1_u32
        end

        protected def count_mounted_view : Nil
          @mounted_view_count += 1_u32
        end

        protected def count_removed_view : Nil
          @removed_view_count += 1_u32
        end

        protected def mark_root_replaced : Nil
          @root_replaced = true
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
        previous_root = @native_view
        events = PatchDiff.new(@view, new_view).events
        origins = capture_origins(events)
        if needs_a_full_mount? || @view.id != new_view.id
          @native_view = @renderer.full_remount(new_view)
          summary.count_mounted_view
        else
          begin
            @native_view = patch_or_mount(@view, previous_root, new_view, summary)
          rescue error
            @needs_a_full_mount = true
            raise error
          end
        end
        @needs_a_full_mount = false
        @view = new_view
        unless @native_view.same?(previous_root)
          summary.mark_root_replaced
          unless events.any?(&.kind.root_replaced?)
            events << PatchEvent.new(:root_replaced, new_view.id.presence || "root/", [] of UInt32)
          end
          # The window keeps its own reference until the new root replaces it.
          retire(previous_root)
        end
        hand_row_mounters_the_patcher if summary.mounted_view_count > 0
        summary.events.concat(events)
        events.each do |event|
          dispatch_patch(event)
          if event.kind.root_replaced? && !event.propagation_stopped?
            routes.try(&.dispatch_patch(event))
          end
          transition(event, origins[event]?) unless event.default_prevented?
        end
        summary
      ensure
        release_retired_views_later
        discard_prepared_child
      end

      private alias Frame = StaticArray(Float64, 4)
      private record Origin, native : NativeView, frame : Frame

      private def native_at(path : Array(UInt32)) : NativeView?
        target = @native_view
        path.each do |index|
          if binding = target.control_binding.as?(Native::AppleControlBinding)
            index = binding.inputs.native_index(index) || return
          end
          target = target.children[index]? || return
        end
        target if target.handle.valid?
      end

      private def capture_origins(events : Array(PatchEvent)) : Hash(PatchEvent, Origin)
        origins = {} of PatchEvent => Origin
        events.each do |event|
          next unless event.kind.moved? || event.kind.removed?
          next unless native = native_at(event.previous_path || event.path)
          frame = Frame.new(0.0)
          if LibSwiftKitBridge.apsk_patch_frame(@native_view.handle.ptr!, native.handle.ptr!, frame.to_unsafe)
            origins[event] = Origin.new(native, frame)
          end
        end
        origins
      end

      protected def transition_root(event : PatchEvent) : Nil
        transition(event, nil) unless event.default_prevented?
      end

      private def transition(event : PatchEvent, origin : Origin?) : Nil
        token = 0_u64
        frame = origin ? origin.frame : Frame.new(0.0)
        if event.kind.removed?
          # Only the actual retired subtree may leave the next-drain list.
          return unless origin && @list_of_retired_views.delete(origin.native)
          target = origin.native
          token = CallbackRegistry.register { MainQueue.post { target.teardown! } }
        else
          return if event.kind.moved? && !origin
          target = native_at(event.path) || return
        end
        reduced = LibSwiftKitBridge.apsk_patch_reduced
        time = event.duration(Motion.for(@renderer.design_tokens), reduced: reduced)
        LibSwiftKitBridge.apsk_patch_transition(@native_view.handle.ptr!, target.handle.ptr!, event.kind.value,
          frame.to_unsafe, time.total_seconds, reduced, token, ->(id : UInt64) {
            CallbackRegistry.call(id)
            CallbackRegistry.unregister(id)
          })
      end

      # Patches *native*, which shows *previous*, to show *view* (a row a
      # row mounter reuses for another row); returns the view that shows it.
      def patch_row(previous : View, native : NativeView, view : View) : NativeView
        patched = patch_or_mount(previous, native, view, PatchSummary.new)
        retire(native) unless patched.same?(native)
        release_retired_views_later
        patched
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

      private def patch_or_mount(previous : View, native : NativeView, view : View, summary : PatchSummary) : NativeView
        return native if patch_in_place(previous, native, view, summary)
        summary.count_mounted_view
        # Rendered the way the view it replaces was (a list row, a view in a
        # row line).
        replacement = @renderer.render_replacement(view, native)
        if previous.is_a?(UI::Skeleton) && !view.is_a?(UI::Skeleton)
          LibSwiftKitBridge.apsk_reveal_content(replacement.handle.ptr!, (summary.mounted_view_count - 1).to_u32)
        end
        replacement
      end

      # Whether *native* now shows *view* (it showed *previous*). False when
      # it must be mounted again; then nothing of *native* has changed.
      private def patch_in_place(previous : View, native : NativeView, view : View, summary : PatchSummary) : Bool
        return false unless previous.class == view.class && previous.id == view.id
        if (binding = native.control_binding).is_a?(Native::AppleControlBinding)
          return patch_apple_control(native, binding, view, summary)
        end
        return false unless accessibility_actions_rebind?(native, view)
        surface_changed = !view.surface_style_matches?(previous)
        faces_changed = !view.interaction_faces_match?(previous)
        look_changed = !view.interaction_look_matches?(previous)
        # Checked before anything is patched, so a view mounted again has
        # nothing of its native view changed.
        return false if (surface_changed || faces_changed || look_changed) && !@renderer.surface_restylable?(native)
        return false unless patch_view(previous, native, view, summary)
        # Each part is set on its own: a resting surface, a face, or the
        # look alone, so a preview-state step redraws no face.
        @renderer.restyle_surface(native, view) if surface_changed
        @renderer.restyle_interaction_faces(native, previous, view) if faces_changed
        interaction_inputs_changed = surface_changed || faces_changed || look_changed
        if interaction_inputs_changed || interaction_disabled_changed?(previous, view)
          @renderer.update_interaction_look(native, view) if view.has_interaction_states? || previous.has_interaction_states?
        end
        summary.count_patched_view if interaction_inputs_changed
        patch_accessibility(previous, native, view, summary)
        true
      end

      # A branded grid owns rows of stacks and a branded stack may live in
      # a decorated wrapper. Only SwiftKit knows those internal layout nodes.
      private def patch_apple_control(native : NativeView, binding : Native::AppleControlBinding, view : View, summary : PatchSummary) : Bool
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
        end
        unless before.list_of_children.empty? && children.empty?
          return false unless patch_apple_children(native, before, after, arrangeable, summary)
        end
        summary.count_patched_view if changed
        binding.inputs = after
        binding.rebind(view)
      end

      private def patch_apple_children(container : NativeView, before : Native::AppleControlInputs, after : Native::AppleControlInputs, arrangeable : Bool, summary : PatchSummary) : Bool
        previous = before.list_of_children
        views = after.list_of_children
        current = container.children
        natives = nil
        unless arrangeable
          return views.each_with_index.all? do |view, index|
            patch_in_place(previous[index], current[index], view, summary)
          end
        end

        # The common aligned path needs no scratch array until a slot changes.
        if children_line_up?(previous, views)
          views.each_with_index do |view, index|
            native = patch_or_mount(previous[index], current[index], view, summary)
            next if native.same?(current[index])
            (natives ||= current.dup)[index] = native
          end
          return true unless natives
        else
          natives = Array(NativeView).new(views.size)
          match_apple_children(container, previous, views, natives, summary)
        end
        pointers = natives.map(&.handle.ptr!)
        return false unless LibSwiftKitBridge.apsk_brand_arrange(container.handle.ptr!, after.properties.to_unsafe, pointers.to_unsafe, pointers.size.to_u32)
        container.replace_children(natives)
        survivors = Set(UInt64).new
        natives.each { |native| survivors << native.object_id }
        current.each do |child|
          next if survivors.includes?(child.object_id)
          retire(child)
          summary.count_removed_view
        end
        true
      ensure
        # Until arrangement succeeds, only preexisting children belong to the
        # container. This also covers an adopted candidate and partial matches.
        if natives && !natives.same?(container.children)
          natives.each { |native| native.teardown! unless container.children.includes?(native) }
        end
      end

      private def match_apple_children(container : NativeView, previous : Array(View), views : Array(View), natives : Array(NativeView), summary : PatchSummary) : Nil
        old_keys = child_keys(previous)
        new_keys = child_keys(views)
        unless old_keys && new_keys
          old_keys = positional_keys(previous)
          new_keys = positional_keys(views)
        end
        by_key = {} of String => {View, NativeView}
        previous.each_with_index { |child, index| by_key[old_keys[index]] = {child, container.children[index]} }
        views.each_with_index do |child, index|
          natives << if entry = by_key.delete(new_keys[index])
            patch_or_mount(entry[0], entry[1], child, summary)
          else
            insert_apple_child(child, summary)
          end
        end
      end

      private def insert_apple_child(child : View, summary : PatchSummary) : NativeView
        if (prepared = @prepared_child) && prepared[0].id == child.id && prepared[0].class == child.class
          native = patch_or_mount(prepared[0], prepared[1], child, summary)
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
      # view enabled.
      private def patch_accessibility(previous : View, native : NativeView, view : View, summary : PatchSummary) : Nil
        if binding = native.accessibility_action_binding
          binding.rebind(view.accessibility_actions)
        end
        {% if flag?(:macos) %}
          if @renderer.patch_accessibility_traits(native, previous, view)
            summary.count_patched_view
          end
        {% end %}
      end

      # The patch for each kind of view; surface inputs are left to
      # `patch_in_place`, and named actions and traits to `patch_accessibility`.
      private def patch_view(previous : View, native : NativeView, view : View, summary : PatchSummary) : Bool
        if view.is_a?(UI::VStack) && previous.is_a?(UI::VStack)
          patch_stack(previous, native, view, summary)
        elsif view.is_a?(UI::HStack) && previous.is_a?(UI::HStack)
          patch_stack(previous, native, view, summary)
        elsif view.is_a?(UI::ZStack) && previous.is_a?(UI::ZStack)
          patch_overlay(previous, native, view, summary)
        elsif view.is_a?(UI::ScrollView) && previous.is_a?(UI::ScrollView)
          patch_scroll_view(previous, native, view, summary)
        elsif view.is_a?(UI::Form) && previous.is_a?(UI::Form) && view.has_tabbed_sections? && previous.has_tabbed_sections?
          patch_tabbed_form(previous, native, view, summary)
        elsif view.is_a?(UI::Label) && previous.is_a?(UI::Label)
          patch_label(previous, native, view, summary)
        elsif view.is_a?(UI::Button) && previous.is_a?(UI::Button)
          patch_button(previous, native, view, summary)
        elsif view.is_a?(UI::IconButton) && previous.is_a?(UI::IconButton)
          patch_icon_button(previous, native, view)
        elsif view.is_a?(UI::Toggle) && previous.is_a?(UI::Toggle)
          patch_toggle(previous, native, view, summary)
        elsif view.is_a?(UI::TextField) && previous.is_a?(UI::TextField)
          patch_text_field(previous, native, view)
        elsif view.is_a?(UI::AsyncImage) && previous.is_a?(UI::AsyncImage)
          patch_async_image(previous, native, view, summary)
        elsif view.is_a?(UI::Slider) && previous.is_a?(UI::Slider) && view.style.expressive? && previous.style.expressive?
          # C6c row 62: expressive slider
          patch_slider(previous, native, view, summary)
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
      private def patch_tabbed_form(previous : UI::Form, native : NativeView, view : UI::Form, summary : PatchSummary) : Bool
        return false unless view.native_inputs_match?(previous, except: FORM_SECTIONS + SURFACE_INPUTS)
        patch_stack(previous.tabbed_sections_view, native, view.tabbed_sections_view, summary)
      end

      private def patch_stack(previous : UI::VStack | UI::HStack, native : NativeView, view : UI::VStack | UI::HStack, summary : PatchSummary) : Bool
        return false unless view.native_inputs_match?(previous, except: STACK_CHILDREN + SURFACE_INPUTS)
        # One native child per child view is what the stack patch relies on.
        return false unless native.children.size == previous.children.size
        # A container that cannot hold the new children (a list row laid
        # out by frame) is mounted again.
        return false unless @renderer.holds_children?(native, view)
        if row_mounter = native.row_mounter
          return patch_visible_rows(previous.children, native, view.children, row_mounter, summary)
        end
        patch_stack_children(previous.children, native, view.children, summary)
        true
      end

      # The rows of a scrolling stack that mounts only the rows on screen:
      # rows are matched by key as in `patch_stack_children`; a mounted row
      # is patched in place (or mounted again), a row not mounted keeps its
      # placeholder, and an added row gets a placeholder the mounter fills
      # when the row is in view. The mounter keeps the newest views.
      private def patch_visible_rows(list_of_previous : Array(View), container : NativeView, list_of_views : Array(View), row_mounter : RowMounter, summary : PatchSummary) : Bool
        if children_line_up?(list_of_previous, list_of_views)
          patch_visible_rows_in_order(list_of_previous, container, list_of_views, row_mounter, summary)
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
        list_of_previous_indexes = view_keys.map { |key| previous_by_key[key]? }
        list_of_added_on_screen = added_rows_on_screen(list_of_previous_indexes, row_mounter)
        list_of_natives = list_of_views.map_with_index do |view, index|
          previous_index = previous_by_key.delete(view_keys[index])
          if previous_index.nil?
            # A row added between mounted rows is on screen: mount it now,
            # so it never shows as an empty placeholder.
            if list_of_added_on_screen[index]
              list_of_mounted[index] = true
              summary.count_mounted_view
              @renderer.render_list_row(view)
            else
              row_mounter.placeholder_for_new_row
            end
          else
            previous_native = container.children[previous_index]
            if row_mounter.mounted?(previous_index)
              list_of_mounted[index] = true
              native = patch_or_mount(list_of_previous[previous_index], previous_native, view, summary)
              list_of_removed << previous_native unless native.same?(previous_native)
              native
            else
              previous_native
            end
          end
        end
        previous_by_key.each_value { |previous_index| list_of_removed << container.children[previous_index] }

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
      # patched.
      private def patch_visible_rows_in_order(list_of_previous : Array(View), container : NativeView, list_of_views : Array(View), row_mounter : RowMounter, summary : PatchSummary) : Nil
        list_of_natives = container.children.dup
        list_of_mounted = Array(Bool).new(list_of_views.size) { |index| row_mounter.mounted?(index) }
        list_of_views.each_with_index do |view, index|
          next unless list_of_mounted[index]
          previous_native = list_of_natives[index]
          native = patch_or_mount(list_of_previous[index], previous_native, view, summary)
          next if native.same?(previous_native)
          row_mounter.put_mounted_row(index, native)
          retire(previous_native)
          summary.count_removed_view
          list_of_natives[index] = native
        end
        container.replace_children(list_of_natives)
        row_mounter.update_rows(list_of_views, list_of_mounted)
      end

      # Matches the children by key, patches or mounts each, then puts the
      # native children in order with as few stack changes as it can.
      private def patch_stack_children(list_of_previous : Array(View), container : NativeView, list_of_views : Array(View), summary : PatchSummary) : Nil
        if children_line_up?(list_of_previous, list_of_views)
          patch_children_in_order(list_of_previous, container, list_of_views, summary)
          return
        end
        previous_keys = child_keys(list_of_previous)
        view_keys = child_keys(list_of_views)
        unless previous_keys && view_keys
          previous_keys = positional_keys(list_of_previous)
          view_keys = positional_keys(list_of_views)
        end

        previous_by_key = {} of String => {View, NativeView}
        list_of_previous.each_with_index do |previous, index|
          previous_by_key[previous_keys[index]] = {previous, container.children[index]}
        end

        list_of_removed = [] of NativeView
        list_of_natives = list_of_views.map_with_index do |view, index|
          if entry = previous_by_key.delete(view_keys[index])
            previous, previous_native = entry
            native = patch_or_mount(previous, previous_native, view, summary)
            list_of_removed << previous_native unless native.same?(previous_native)
            native
          else
            summary.count_mounted_view
            @renderer.render_child_of(container, view)
          end
        end
        previous_by_key.each_value { |entry| list_of_removed << entry[1] }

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
      private def patch_overlay(previous : UI::ZStack, native : NativeView, view : UI::ZStack, summary : PatchSummary) : Bool
        return false unless view.native_inputs_match?(previous, except: STACK_CHILDREN + SURFACE_INPUTS)
        return false unless view.children.size == previous.children.size && native.children.size == previous.children.size
        view.children.each_with_index.all? do |child, index|
          patch_in_place(previous.children[index], native.children[index], child, summary)
        end
      end

      private def patch_scroll_view(previous : UI::ScrollView, native : NativeView, view : UI::ScrollView, summary : PatchSummary) : Bool
        return false unless view.native_inputs_match?(previous, except: SCROLL_CONTENT + SURFACE_INPUTS)
        previous_content = previous.content
        content = view.content
        return previous_content.nil? if content.nil?
        return false unless previous_content && native.children.size == 1
        patch_in_place(previous_content, native.children[0], content, summary)
      end

      # A new URL loads into the mounted image view, which keeps showing the old
      # image until the new one is decoded (or empties if it fails); a load
      # still running for the old URL is canceled, so its image never lands
      # after the new one.
      private def patch_async_image(previous : UI::AsyncImage, native : NativeView, view : UI::AsyncImage, summary : PatchSummary) : Bool
        return false unless view.native_inputs_match?(previous, except: ASYNC_IMAGE_PATCHED_INPUTS + SURFACE_INPUTS)
        return keep_state(previous, view) if view.url == previous.url
        return false if view.url.empty? || previous.url.empty?
        view.adopt_native_state_from(previous)
        UI::Layout::LibSwiftKitLayout.apsk_layout_load_async_image(native.handle.ptr!, view.url, view.load_priority.url_session_priority)
        summary.count_patched_view
        true
      end

      private def patch_label(previous : UI::Label, native : NativeView, view : UI::Label, summary : PatchSummary) : Bool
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

      private def patch_button(previous : UI::Button, native : NativeView, view : UI::Button, summary : PatchSummary) : Bool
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

      private def patch_toggle(previous : UI::Toggle, native : NativeView, view : UI::Toggle, summary : PatchSummary) : Bool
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
        true
      end

      # C6c row 62: the expressive slider, patched as the toggle is. While
      # the previous view's action runs the native slider keeps the
      # person's release (busy, then the outcome and any revert); otherwise
      # the screen's value wins when it differs from the value shown.
      private def patch_slider(previous : UI::Slider, native : NativeView, view : UI::Slider, summary : PatchSummary) : Bool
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
        true
      end

      # A text field has no text setter. It is kept while the screen's text
      # is the text it shows (the person's last keystroke, or else the text
      # it was mounted with), and mounted again with the screen's text
      # otherwise, so clearing a field after a send clears it.
      private def patch_text_field(previous : UI::TextField, native : NativeView, view : UI::TextField) : Bool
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
        list_of_views.each_with_index.all? do |view, index|
          view.id == list_of_previous[index].id
        end
      end

      # Patches each child against the one at its own position; a child that
      # must be mounted again takes its predecessor's place in the stack.
      private def patch_children_in_order(list_of_previous : Array(View), container : NativeView, list_of_views : Array(View), summary : PatchSummary) : Nil
        list_of_previous_natives = container.children.dup
        list_of_natives = list_of_views.map_with_index do |view, index|
          previous_native = list_of_previous_natives[index]
          native = patch_or_mount(list_of_previous[index], previous_native, view, summary)
          unless native.same?(previous_native)
            @renderer.remove_arranged_child(container, previous_native)
            retire(previous_native)
            summary.count_removed_view
            @renderer.insert_arranged_child(container, native, index)
          end
          native
        end
        container.replace_children(list_of_natives)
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
