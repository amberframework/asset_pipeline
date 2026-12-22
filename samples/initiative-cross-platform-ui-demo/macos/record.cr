require "../app"
require "../../../src/ui/renderers/appkit_renderer"

module Recording
  @@scenes = [] of UI::MountedScreen

  def self.mount(slug : String) : Void*
    raise ArgumentError.new("Unknown recording scene") unless InitiativeDemo::SLUGS.includes?(slug)
    renderer = UI::AppKit::Renderer.new
    # The recorder changes the window appearance halfway through. Static
    # snapshot fills would leave white stacks under light text in dark mode.
    renderer.renders_for_a_live_window = true
    renderer.design_tokens = InitiativeDemo.brand_tokens
    screen = renderer.mount(InitiativeDemo.build_screen(slug))
    @@scenes << screen
    screen.native_view.handle.ptr!
  rescue JSON::ParseException | ArgumentError
    Pointer(Void).null
  end
end

lib Movie
  fun record_demo(directory : UInt8*, path : UInt8*, render : UInt8* -> Void*) : Bool
end

render = ->(slug : UInt8*) { Recording.mount(String.new(slug)) }
exit 1 unless Movie.record_demo(ARGV[0].to_unsafe, ARGV[1].to_unsafe, render)
