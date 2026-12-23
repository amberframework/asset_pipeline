require "./screens"

# Main-thread host. The six routes and one shared shell each own their
# native tree and callback bindings, independent of the active transition.
module PetTracker::Bridge
  # Only the snapshot crosses into the host. Controls stay native.
  private struct Snapshot
    include JSON::Serializable
    getter page : String
    getter revision : UInt64
    getter archive : String
    getter error : String

    def initialize(store : Store, @error : String = store.error)
      @page = store.page
      @revision = store.revision
      @archive = store.archive
    end
  end

  {% if flag?(:ios) %}
    @@renderer = UI::UIKit::Renderer.new
  {% else %}
    @@renderer = UI::AppKit::Renderer.new
  {% end %}

  @@store = Store.new
  @@checkpoint : Store?
  @@list_of_screens = {} of String => UI::MountedScreen
  @@compact = false
  @@narrow = false
  @@output = ""
  @@listener : Proc(UInt8*, UInt8*, Nil)? = nil

  def self.connect(listener : Proc(UInt8*, UInt8*, Nil)) : Nil
    @@renderer.design_tokens = UI::DesignTokens::Tokens.default.with_brand(UI::DesignTokens::Amber.new)
    @@listener = listener
  end

  # Keeps the returned string alive until the next host call.
  def self.invalid_event : UInt8*
    @@output = Snapshot.new(@@store, "Invalid event").to_json
    @@output.to_unsafe
  end

  # Dispatches one event and retains its result through the next host call.
  def self.update(event : String, value : String) : UInt8*
    previous = @@checkpoint
    @@checkpoint = nil
    if event == "rollback"
      @@store = previous if previous
    elsif event.starts_with?("start")
      chapter = event[5..]
      begin
        @@store = Store.new(chapter, value)
      rescue JSON::ParseException | ArgumentError
        # Keep corrupt input and fixture records out of the saved archive.
        @@store = Store.new(chapter, "[]")
        @@output = Snapshot.new(@@store, "Invalid archive").to_json
        return @@output.to_unsafe
      end
    elsif event == "validate"
      @@output = @@store.valid_submission?(value) ? "valid" : "invalid"
      return @@output.to_unsafe
    elsif {"insert_card", "prepare_counts", "prepare_child"}.includes?(event)
      prepare_list(event)
      @@output = ""
      return @@output.to_unsafe
    else
      @@checkpoint = @@store.checkpoint if {"save", "toggle", "confirm"}.includes?(event)
      @@store.dispatch(event, value)
    end
    @@output = Snapshot.new(@@store).to_json
    @@output.to_unsafe
  end

  private def self.prepare_list(event : String) : Nil
    list = @@list_of_screens["list"]?
    return unless list
    if event == "insert_card"
      list.update(screens.pet_list(defer_actions_for: @@store.draft.id)) if @@store.page == "list"
    elsif @@store.page == "add" && @@store.valid_submission?("save")
      if event == "prepare_counts"
        list.update(screens.pet_list)
      else
        list.prepare_child(screens.draft_card)
      end
    end
  end

  private def self.screens : Screens
    notify = ->(action : String, value : String) do
      if listener = @@listener
        listener.call(action.to_unsafe, value.to_unsafe)
      end
      nil
    end
    Screens.new(@@store, @@compact, notify, narrow: @@narrow, separate_chrome: true)
  end

  def self.mount(compact : Bool, measure : Float64, chrome : Bool) : Void*
    @@compact = compact
    @@narrow = measure < @@renderer.design_tokens.breakpoints.lg
    chrome ? show("chrome", screens.chrome) : show(@@store.page, screens.build)
  end

  # A new text scale changes intrinsic metrics throughout the tree.
  def self.reset : Nil
    @@list_of_screens.each_value(&.teardown!)
    @@list_of_screens.clear
  end

  private def self.show(route : String, view : UI::View) : Void*
    if screen = @@list_of_screens[route]?
      screen.update(view)
    else
      screen = UI::MountedScreen.new(@@renderer, view)
      @@list_of_screens[route] = screen
    end
    screen.native_view.handle.ptr!
  end
end

fun pet_start(listener : (UInt8*, UInt8* ->))
  GC.init
  Crystal.init_runtime
  Crystal.main_user_code(0, Pointer(Pointer(UInt8)).null)
  PetTracker::Bridge.connect(listener) unless listener.pointer.null?
  rescue ex : Exception
    Log.error { "Pet Tracker startup failed (#{ex.class})" }
end

fun pet_event(action : UInt8*, value : UInt8*) : UInt8*
  return PetTracker::Bridge.invalid_event if action.null? || value.null?
  PetTracker::Bridge.update(String.new(action), String.new(value))
  rescue Exception
    PetTracker::Bridge.invalid_event
end

fun pet_reset
  PetTracker::Bridge.reset
  rescue ex : Exception
    Log.error { "Pet Tracker reset failed (#{ex.class})" }
end

fun pet_mount(compact : Bool, measure : Float64, chrome : Bool) : Void*
  PetTracker::Bridge.mount(compact, measure, chrome)
  rescue Exception
    Pointer(Void).null
end
