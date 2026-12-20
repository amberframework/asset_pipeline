require "../app"
require "../../../src/ui/renderers/appkit_renderer"

module Recording
  @@current : UI::NativeView? = nil

  def self.mount(slug : String) : Void*
    raise ArgumentError.new("Unknown recording scene") unless InitiativeDemo::SLUGS.includes?(slug)
    renderer = UI::AppKit::Renderer.new
    renderer.design_tokens = InitiativeDemo.brand_tokens
    native = renderer.render(InitiativeDemo.build_screen(slug))
    @@current = native
    native.handle.ptr!
  end
end

lib Movie
  fun record_demo(epoch : Float64, path : UInt8*, render : UInt8* -> Void*) : Bool
end

render = ->(slug : UInt8*) { Recording.mount(String.new(slug)) }
exit 1 unless Movie.record_demo(ARGV[0].to_f64, ARGV[1].to_unsafe, render)
