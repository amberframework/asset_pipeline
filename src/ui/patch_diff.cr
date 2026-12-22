require "./patch_event"
require "./view"

module UI
  # Logical children in display order. Wrapper views and grid rows created
  # by a renderer never become event targets.
  class PatchDiff
    getter events = [] of PatchEvent
    @path = [] of UInt32
    @old_path = [] of UInt32
    @ancestors = [] of String

    # Returns visible content without synthetic platform wrappers.
    def self.children(view : View) : Array(View)
      case view
      when VStack, HStack, ZStack  then view.children
      when Grid                    then view.children.flatten
      when Card, ScrollView, Sheet then single(view.content)
      when NavigationStack         then [view.current_view] of View
      when NavigationSplitView     then single(view.shows_sidebar ? view.sidebar : nil) + single(view.content) + single(view.detail)
      when TabView                 then single(view.current_content)
      when ListView                then view.sections.flat_map(&.items)
      when Form                    then view.children + view.sections.flat_map(&.fields.compact_map(&.content))
      else                              EMPTY
      end
    end

    private def self.single(view : View?) : Array(View)
      view ? [view] of View : EMPTY
    end

    private EMPTY = [] of View

    # Matches two successive view trees. A new root has a single event.
    def initialize(previous : View, view : View)
      if previous.class != view.class || previous.id != view.id
        emit(:root_replaced, view)
      else
        compare(previous, view)
      end
    end

    # :nodoc:
    # Appends logical events for a matched same-class subtree into *events*,
    # starting at *path*, *old_path*, and *ancestors*.
    def self.append_subtree(previous : View, view : View, path : Array(UInt32), old_path : Array(UInt32),
                            ancestors : Array(String), events : Array(PatchEvent)) : Nil
      allocate_for(path, old_path, ancestors, events).compare_subtree(previous, view)
    end

    # :nodoc:
    # Appends logical child events for a matched container into *events*,
    # starting after its own property check.
    def self.append_children(previous : View, view : View, path : Array(UInt32), old_path : Array(UInt32),
                             ancestors : Array(String), events : Array(PatchEvent)) : Nil
      allocate_for(path, old_path, ancestors, events).compare_children_of(previous, view)
    end

    private def self.allocate_for(path : Array(UInt32), old_path : Array(UInt32),
                                  ancestors : Array(String), events : Array(PatchEvent)) : self
      diff = allocate
      diff.setup_context(path, old_path, ancestors, events)
      diff
    end

    protected def setup_context(@path : Array(UInt32), @old_path : Array(UInt32),
                                @ancestors : Array(String), @events : Array(PatchEvent)) : Nil
    end

    protected def compare_subtree(previous : View, view : View) : Nil
      compare(previous, view)
    end

    protected def compare_children_of(previous : View, view : View) : Nil
      compare_children(previous, view)
    end

    private def identity(view : View, path : Array(UInt32)) : String
      view.id.presence || "root/#{path.join('/')}"
    end

    private def emit(kind : PatchEvent::Kind, view : View, changes = [] of PatchEvent::Change) : Nil
      path = kind.removed? ? @old_path : @path
      before = @old_path.dup if kind.moved? || kind.property_changed?
      @events << PatchEvent.new(kind, identity(view, path), path.dup, changes, before, @ancestors.dup)
    end

    private def compare(previous : View, view : View) : Nil
      changes = view.patch_changes(previous)
      emit(:property_changed, view, changes) if changes
      compare_children(previous, view)
    end

    private def compare_children(previous : View, view : View) : Nil
      before = PatchDiff.children(previous)
      after = PatchDiff.children(view)
      return if before.empty? && after.empty?
      raise ArgumentError.new("Patch depth exceeds 255") if @path.size == UInt8::MAX
      @ancestors << identity(view, @path)
      if aligned_ids?(before, after)
        index = 0
        while index < after.size
          child_index = index.to_u32
          compare_at(before[index], after[index], child_index, child_index)
          index += 1
        end
      else
        compare_keys(before, after)
      end
      @ancestors.pop
    end

    private def aligned_ids?(before : Array(View), after : Array(View)) : Bool
      return false unless before.size == after.size
      index = 0
      while index < after.size
        return false unless after[index].id == before[index].id
        index += 1
      end
      true
    end

    private def compare_keys(before : Array(View), after : Array(View)) : Nil
      old_keys = PatchDiff.keys(before)
      new_keys = PatchDiff.keys(after)
      if old_keys.uniq.size != before.size || new_keys.uniq.size != after.size
        old_keys = PatchDiff.positions(before)
        new_keys = PatchDiff.positions(after)
      end
      by_key = {} of String => UInt32
      old_keys.each_with_index { |key, i| by_key[key] = i.to_u32 }
      indices = new_keys.map { |key| by_key.delete(key) }
      by_key.each_value do |i|
        @old_path << i
        emit(:removed, before[i])
        @old_path.pop
      end
      after.each_with_index do |child, i|
        old = indices[i]
        compare_at(old ? before[old] : nil, child, old, i.to_u32)
      end
    end

    # Distinguishes an explicit ID from a positional key.
    def self.keys(children : Array(View)) : Array(String)
      children.map_with_index { |child, i| child.id ? "id:#{child.id}" : "at:#{i}" }
    end

    # :nodoc:
    def self.positions(children : Array(View)) : Array(String)
      Array.new(children.size) { |i| "at:#{i}" }
    end

    private def compare_at(previous : View?, child : View, old_index : UInt32?, index : UInt32) : Nil
      @path << index
      if previous && old_index
        @old_path << old_index
        if previous.class == child.class
          emit(:moved, child) if index != old_index
          compare(previous, child)
        else
          emit(:removed, previous)
          emit(:inserted, child)
        end
        @old_path.pop
      else
        emit(:inserted, child)
      end
      @path.pop
    end
  end
end
