require "spec"
require "../../src/ui"

# A view's surface style on AppKit: each fill, gradient and shadow is one
# layer under the view's content. Nothing here opens a window. How the
# layers look is held by the reference images and the SwiftKit pixel tests.
{% if flag?(:macos) %}
  module SurfaceStyleSpec
    alias Bridge = UI::AppKit::LibObjCBridge

    def self.drawn_layer_count(view : UI::View) : Int32
      native = UI::AppKit::Renderer.new.render(view)
      layer = Bridge.objc_send(native.handle.ptr!, Bridge.sel_registerName("layer"))
      return 0 if layer.null?
      UI::Effects::LibSwiftKitSurface.apsk_surface_drawn_layer_count(layer)
    end
  end

  describe UI::AppKit::Renderer, "surface style" do
    it "adds no layer to a view with no surface style" do
      SurfaceStyleSpec.drawn_layer_count(UI::VStack.new).should eq(0)
    end

    it "draws a fill with one layer" do
      panel = UI::VStack.new
      panel.background_fill_color = UI::ColorRole::SurfacePanel
      SurfaceStyleSpec.drawn_layer_count(panel).should eq(1)
    end

    it "draws a fill, a gradient and each shadow with one layer each" do
      panel = UI::VStack.new
      panel.corner_radius = 12.0
      panel.surface_style = UI::SurfaceStyle.new(
        background_fill_color: UI::ColorRole::SurfacePanel,
        linear_gradient: UI::LinearGradient.new([
          UI::GradientStop.new(UI::ColorRole::SurfaceElevated, 0.0),
          UI::GradientStop.new(UI::ColorRole::SurfacePanel, 1.0),
        ], gradient_angle: 180.0),
        list_of_inner_shadows: [
          UI::InnerShadow.new(UI::Color.new(r: 1.0, g: 1.0, b: 1.0, a: 0.2), offset_y: 1.0),
          UI::InnerShadow.new(UI::Color.new(r: 0.0, g: 0.0, b: 0.0, a: 0.3), offset_y: -1.0),
        ],
        list_of_drop_shadows: [UI::DropShadow.new(UI::Color.new(r: 0.0, g: 0.0, b: 0.0, a: 0.4), offset_y: 2.0, blur_radius: 6.0)],
      )
      SurfaceStyleSpec.drawn_layer_count(panel).should eq(5)
    end

    it "draws a surface on a facade-built button" do
      button = UI::Button.new("Save") { }
      button.background_fill_color = UI::ColorRole::BrandPrimary
      SurfaceStyleSpec.drawn_layer_count(button).should eq(1)
    end
  end
{% end %}
