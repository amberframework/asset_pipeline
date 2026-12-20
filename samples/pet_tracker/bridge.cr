require "./screens"

module PetTracker::Bridge
  @@store = Store.new
  @@output = ""

  def self.render(event : String, value : String, w : Float64, h : Float64, top : Float64, bottom : Float64, flags : UInt8) : UInt8*
    if event == "validate"
      @@output = @@store.valid_submission?(value) ? "valid" : "invalid"
      return @@output.to_unsafe
    end
    if event.starts_with?("start")
      @@store = Store.new(event[5..], value)
    else
      @@store.dispatch(event, value)
    end
    view = Screens.new(@@store, flags.bit(0) == 1, flags.bit(1) == 1, top, bottom).build(w, h)
    @@output = {root: view, page: @@store.page, revision: @@store.revision, archive: @@store.archive,
                error: @@store.error, palette: UI::DesignTokens::Amber.new.native_palette(flags.bit(2) == 1),
                motion: UI::Motion.default.native_seconds}.to_json
    @@output.to_unsafe
  rescue ex
    @@output = {failure: ex.message}.to_json
    @@output.to_unsafe
  end
end

fun paper_start : Void
  GC.init
  Crystal.init_runtime
  Crystal.main_user_code(0, Pointer(Pointer(UInt8)).null)
end

fun paper_event(action : UInt8*, value : UInt8*, width : Float64, height : Float64, top : Float64, bottom : Float64, flags : UInt8) : UInt8*
  PetTracker::Bridge.render(String.new(action), String.new(value), width, height, top, bottom, flags)
end
