require "spec"
require "../../src/ui"

# A view's surface style on AppKit: each fill, gradient and shadow is one
# layer under the view's content. Nothing here opens a window. How the
# layers look is held by the reference images and the SwiftKit pixel tests.
{% if flag?(:macos) %}
  lib LibSurfaceStyleSpecRuntime
    fun object_getClassName(object : Void*) : UInt8*
  end

  module SurfaceStyleSpec
    alias Bridge = UI::AppKit::LibObjCBridge

    def self.class_name(native : UI::NativeView) : String
      String.new(LibSurfaceStyleSpecRuntime.object_getClassName(native.handle.ptr!))
    end

    # A ZStack with a fill and a drop shadow over one label.
    def self.overlay(fill : UI::SurfaceColor) : UI::ZStack
      overlay = UI::ZStack.new
      overlay.corner_radius = 8.0
      overlay.background_fill_color = fill
      overlay.list_of_drop_shadows = [UI::DropShadow.new(UI::Color.new(r: 0.0, g: 0.0, b: 0.0, a: 0.4), offset_y: 2.0, blur_radius: 6.0)]
      overlay << UI::Label.new("Badge")
      overlay
    end

    def self.drawn_layer_count(view : UI::View) : Int32
      native = UI::AppKit::Renderer.new.full_remount(view)
      layer = Bridge.objc_send(native.handle.ptr!, Bridge.sel_registerName("layer"))
      return 0 if layer.null?
      UI::Effects::LibSwiftKitSurface.apsk_surface_drawn_layer_count(layer)
    end

    def self.drawn_layer_count(native : UI::NativeView) : Int32
      layer = Bridge.objc_send(native.handle.ptr!, Bridge.sel_registerName("layer"))
      return 0 if layer.null?
      UI::Effects::LibSwiftKitSurface.apsk_surface_drawn_layer_count(layer)
    end

    def self.panel(fill : UI::SurfaceColor, with_gradient : Bool = false) : UI::VStack
      panel = UI::VStack.new
      panel.corner_radius = 8.0
      panel.background_fill_color = fill
      if with_gradient
        panel.linear_gradient = UI::LinearGradient.new([
          UI::GradientStop.new(UI::Color.new(r: 1.0, g: 1.0, b: 1.0, a: 0.2), 0.0),
          UI::GradientStop.new(UI::Color.new(r: 1.0, g: 1.0, b: 1.0, a: 0.0), 1.0),
        ], gradient_angle: 180.0)
      end
      panel << UI::Label.new("Inbox")
      panel
    end

    def self.filled_label(fill : UI::SurfaceColor?) : UI::Label
      label = UI::Label.new("Saved")
      label.background_fill_color = fill
      label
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

    it "draws a label's surface on a backing view that holds the label, under the label's text" do
      plain = UI::AppKit::Renderer.new.full_remount(UI::Label.new("Saved"))
      LibSwiftKitAppKitLeaves.apsk_view_is_appkit_leaf(plain.handle.ptr!).should eq(1)

      filled = UI::AppKit::Renderer.new.full_remount(SurfaceStyleSpec.filled_label(UI::ColorRole::SurfacePanel))
      # The handle is the backing view, not the text field that draws the text.
      LibSwiftKitAppKitLeaves.apsk_view_is_appkit_leaf(filled.handle.ptr!).should eq(0)
      UI::Effects::LibSwiftKitSurface.apsk_surface_can_host(filled.handle.ptr!).should eq(1)
      SurfaceStyleSpec.drawn_layer_count(filled).should eq(1)
    end

    it "draws no surface over a text field, which draws its own content" do
      field = UI::TextField.new("Name")
      field.background_fill_color = UI::ColorRole::SurfacePanel
      SurfaceStyleSpec.drawn_layer_count(field).should eq(0)
    end

    it "draws no surface over a progress bar, which draws its own content" do
      bar = UI::ProgressView.new(0.5)
      bar.background_fill_color = UI::ColorRole::SurfacePanel
      SurfaceStyleSpec.drawn_layer_count(bar).should eq(0)
    end

    it "draws a picker's surface on a backing view that holds the picker" do
      picker = UI::Picker.new(["Blue", "Brass"], 0)
      picker.background_fill_color = UI::ColorRole::SurfacePanel
      native = UI::AppKit::Renderer.new.full_remount(picker)
      UI::Effects::LibSwiftKitSurface.apsk_surface_can_host(native.handle.ptr!).should eq(1)
      SurfaceStyleSpec.drawn_layer_count(native).should eq(1)
    end

    it "lays out a list row with a filled label as a stack, not a row line" do
      plain_row = UI::HStack.new
      plain_row << UI::Label.new("Inbox") << UI::Label.new("12")
      UI::AppKit::Renderer.new.render_list_row(plain_row).handle.label.should eq(UI::AppKit::Renderer::ROW_LINE_LABEL)

      filled_row = UI::HStack.new
      filled_row << SurfaceStyleSpec.filled_label(UI::ColorRole::SurfacePanel) << UI::Label.new("12")
      native = UI::AppKit::Renderer.new.render_list_row(filled_row)
      native.handle.label.should_not eq(UI::AppKit::Renderer::ROW_LINE_LABEL)
      SurfaceStyleSpec.drawn_layer_count(native.children[0]).should eq(1)
    end

    it "draws a surface on a shape, a plain view that draws nothing itself" do
      knob = UI::Circle.new
      knob.list_of_inner_shadows = [UI::InnerShadow.new(UI::Color.new(r: 1.0, g: 1.0, b: 1.0, a: 0.4), offset_y: 1.0, blur_radius: 2.0)]
      SurfaceStyleSpec.drawn_layer_count(knob).should eq(1)
    end

    it "sets a shape's new surface in place" do
      knob = UI::Circle.new
      knob.background_fill_color = UI::ColorRole::SurfacePanel
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, knob)
      pressed = UI::Circle.new
      pressed.background_fill_color = UI::ColorRole::SurfaceSunken
      pressed.list_of_inner_shadows = [UI::InnerShadow.new(UI::Color.new(r: 0.0, g: 0.0, b: 0.0, a: 0.3), offset_y: 1.0)]
      mounted.update(pressed).mounted_view_count.should eq(0)
      SurfaceStyleSpec.drawn_layer_count(mounted.native_view).should eq(2)
    end

    it "draws a ZStack's fill and drop shadow on its overlay stack, with no backing view" do
      native = UI::AppKit::Renderer.new.full_remount(SurfaceStyleSpec.overlay(UI::ColorRole::SurfacePanel))
      SurfaceStyleSpec.class_name(native).should eq("APSKOverlayStackView")
      SurfaceStyleSpec.drawn_layer_count(native).should eq(2)
    end

    it "draws a stack's surface under a text field inside it" do
      row = UI::HStack.new
      row.background_fill_color = UI::ColorRole::SurfacePanel
      row << UI::TextField.new("Name")
      SurfaceStyleSpec.drawn_layer_count(row).should eq(1)
    end
  end

  describe UI::MountedScreen, "surface style" do
    it "sets a stack's new fill on the mounted stack, mounting nothing" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, SurfaceStyleSpec.panel(UI::ColorRole::SurfacePanel))
      before = mounted.native_view
      summary = mounted.update(SurfaceStyleSpec.panel(UI::ColorRole::SurfaceElevated))
      summary.mounted_view_count.should eq(0)
      summary.patched_view_count.should eq(1)
      mounted.native_view.should be(before)
      SurfaceStyleSpec.drawn_layer_count(mounted.native_view).should eq(1)
    end

    it "sets a ZStack's new fill on the mounted overlay stack, mounting nothing" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, SurfaceStyleSpec.overlay(UI::ColorRole::SurfacePanel))
      before = mounted.native_view
      summary = mounted.update(SurfaceStyleSpec.overlay(UI::ColorRole::SurfaceElevated))
      summary.mounted_view_count.should eq(0)
      summary.patched_view_count.should eq(1)
      mounted.native_view.should be(before)
      SurfaceStyleSpec.drawn_layer_count(mounted.native_view).should eq(2)
    end

    it "adds and takes off a gradient on the mounted stack" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, SurfaceStyleSpec.panel(UI::ColorRole::SurfacePanel))
      mounted.update(SurfaceStyleSpec.panel(UI::ColorRole::SurfacePanel, with_gradient: true)).mounted_view_count.should eq(0)
      SurfaceStyleSpec.drawn_layer_count(mounted.native_view).should eq(2)
      mounted.update(SurfaceStyleSpec.panel(UI::ColorRole::SurfacePanel)).mounted_view_count.should eq(0)
      SurfaceStyleSpec.drawn_layer_count(mounted.native_view).should eq(1)
    end

    it "keeps a stack whose surface did not change" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, SurfaceStyleSpec.panel(UI::ColorRole::SurfacePanel))
      summary = mounted.update(SurfaceStyleSpec.panel(UI::ColorRole::SurfacePanel))
      summary.mounted_view_count.should eq(0)
      summary.patched_view_count.should eq(0)
    end

    it "sets a filled label's new fill on its backing view" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, SurfaceStyleSpec.filled_label(UI::ColorRole::SurfacePanel))
      before = mounted.native_view
      summary = mounted.update(SurfaceStyleSpec.filled_label(UI::ColorRole::Warning))
      summary.mounted_view_count.should eq(0)
      mounted.native_view.should be(before)
    end

    it "mounts a label again when it gains its first fill, so it gets a backing view" do
      mounted = UI::MountedScreen.new(UI::AppKit::Renderer.new, SurfaceStyleSpec.filled_label(nil))
      summary = mounted.update(SurfaceStyleSpec.filled_label(UI::ColorRole::SurfacePanel))
      summary.mounted_view_count.should eq(1)
      SurfaceStyleSpec.drawn_layer_count(mounted.native_view).should eq(1)
    end
  end
{% end %}
