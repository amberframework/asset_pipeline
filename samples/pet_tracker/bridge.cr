require "./screens"

# The host mounts the public view and retains it until the next event. The
# Swift window owns the returned platform view for the duration of a transition.
module PetTracker::Bridge
  {% if flag?(:ios) %}
    @@renderer = UI::UIKit::Renderer.new
  {% else %}
    @@renderer = UI::AppKit::Renderer.new
  {% end %}

  @@store = Store.new
  @@mounted = false
  @@output = ""
  @@listener : Proc(UInt8*, UInt8*, Nil)? = nil

  def self.connect(listener : Proc(UInt8*, UInt8*, Nil)) : Nil
    @@renderer.design_tokens = UI::DesignTokens::Tokens.default.with_brand(UI::DesignTokens::Amber.new)
    @@listener = listener
  end

  def self.update(event : String, value : String) : UInt8*
    if event.starts_with?("start")
      @@store = Store.new(event[5..], value)
    elsif event == "validate"
      @@output = @@store.valid_submission?(value) ? "valid" : "invalid"
      return @@output.to_unsafe
    else
      @@store.dispatch(event, value)
    end
    @@output = {page: @@store.page, revision: @@store.revision, archive: @@store.archive, error: @@store.error}.to_json
    @@output.to_unsafe
  end

  def self.mount(compact : Bool, measure : Float64) : Void*
    notify = ->(action : String, value : String) do
      @@listener.try(&.call(action.to_unsafe, value.to_unsafe))
      nil
    end
    view = Screens.new(@@store, compact, notify, narrow: measure < @@renderer.design_tokens.breakpoints.lg).build
    @@renderer.result.teardown! if @@mounted
    native = @@renderer.render(view)
    @@mounted = true
    native.handle.ptr!
  end
end

fun pet_start(listener : (UInt8*, UInt8* ->)) : Void
  GC.init
  Crystal.init_runtime
  Crystal.main_user_code(0, Pointer(Pointer(UInt8)).null)
  PetTracker::Bridge.connect(listener)
end

fun pet_event(action : UInt8*, value : UInt8*) : UInt8*
  PetTracker::Bridge.update(String.new(action), String.new(value))
end

fun pet_mount(compact : Bool, measure : Float64) : Void*
  PetTracker::Bridge.mount(compact, measure)
end
