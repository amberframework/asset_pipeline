require "../app"
require "../../../src/ui/renderers/appkit_renderer"

lib LayoutHost
  fun check_cascade_layout(raw : Void*, width : Float64, height : Float64, title : UInt8*) : Bool
end

# AppKit has no iPhone content-size category. Exercise explicit labels at
# the equivalent 23/17 body scale without changing layout measurements.
private def enlarge_labels(view : UI::View) : Nil
  case view
  when UI::Label
    view.font = view.font.copy_with(size: view.font.size * 23 / 17)
  when UI::HStack, UI::VStack
    view.children.each { |child| enlarge_labels(child) }
  when UI::Card
    view.content.try { |child| enlarge_labels(child) }
  when UI::TabView
    view.tabs.each { |tab| enlarge_labels(tab.content) }
  end
end

passed = true
[{900, 640}, {1440, 900}].each do |(width, height)|
  {"default", "largest"}.each do |size|
    InitiativeDemo::SLUGS.each do |slug|
      renderer = UI::AppKit::Renderer.new
      renderer.design_tokens = InitiativeDemo.brand_tokens
      view = InitiativeDemo.build_screen(slug)
      enlarge_labels(view) if size == "largest"
      screen = renderer.mount(view)
      title = "#{width}x#{height} #{size} #{slug}"
      passed = false unless LayoutHost.check_cascade_layout(screen.native_view.handle.ptr!, width.to_f64, height.to_f64, title.to_unsafe)
    end
  end
end
exit 1 unless passed
