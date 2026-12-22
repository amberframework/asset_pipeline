{% if flag?(:android) %}
  require "../android_renderer"
  require "../../patch_diff"

  class UI::Android::Renderer
    # Mounts a tree for this Android activity. Each update takes the
    # current JNI call's renderer so no local reference escapes its frame.
    def mount(view : UI::View) : UI::MountedScreen
      UI::MountedScreen.new(self, view)
    end

    # :nodoc:
    def patch(previous : View, native : NativeView, view : View) : NativeView
      return render(view) unless previous.class == view.class && previous.id == view.id
      if previous.is_a?(Label) && view.is_a?(Label) && view.native_inputs_match?(previous, except: {"text"})
        if previous.text != view.text
          text = view.displayed_text
          LibAndroidBridge.android_textview_set_text(@env, native.handle.ptr!, text.to_unsafe, text.bytesize)
        end
        return native
      end
      if (previous.is_a?(VStack) || previous.is_a?(HStack)) && (view.is_a?(VStack) || view.is_a?(HStack))
        if view.native_inputs_match?(previous, except: {"children"}) && previous.children.size == native.children.size
          patch_stack(previous.children, native, view.children)
          return native
        end
      end
      view.native_inputs_match?(previous) ? native : render(view)
    end

    private def patch_stack(before : Array(View), parent : NativeView, after : Array(View)) : Nil
      old_keys = PatchDiff.keys(before)
      keys = PatchDiff.keys(after)
      if keys.uniq.size != after.size || old_keys.uniq.size != before.size
        keys = PatchDiff.positions(after)
        old_keys = PatchDiff.positions(before)
      end
      by_key = {} of String => UInt32
      old_keys.each_with_index { |key, i| by_key[key] = i.to_u32 }
      children = after.map_with_index do |child, index|
        if old = by_key[keys[index]]?
          patch(before[old], parent.children[old], child)
        else
          render(child)
        end
      end
      return if children == parent.children
      ptr = parent.handle.ptr!
      LibAndroidBridge.android_viewgroup_remove_all(@env, ptr)
      children.each { |child| LibAndroidBridge.android_viewgroup_add_view(@env, ptr, child.handle.ptr!) }
      parent.children.each { |child| release_tree(child) unless children.includes?(child) }
      parent.replace_children(children)
    end

    # :nodoc:
    def release_tree(native : NativeView) : Nil
      native.children.each { |child| release_tree(child) }
      handle = native.handle
      if handle.valid? && handle.strategy.jni_global_ref?
        LibAndroidBridge.android_delete_global_ref(@env, handle.ptr!)
      end
      native.teardown!
    end
  end

  # Android stores only global references between calls from the activity.
  class UI::MountedScreen
    include PatchSource
    getter native_view : NativeView
    getter view : View

    # :nodoc:
    def initialize(renderer : Android::Renderer, @view : View)
      @native_view = renderer.render(@view)
    end

    # Uses the current call's environment and context to patch this activity.
    def update(view : View, renderer : Android::Renderer) : Array(PatchEvent)
      events = PatchDiff.new(@view, view).events
      next_root = renderer.patch(@view, @native_view, view)
      renderer.release_tree(@native_view) unless next_root.same?(@native_view)
      @native_view = next_root
      @view = view
      events.each { |event| dispatch_patch(event) }
      events
    end
  end
{% end %}
