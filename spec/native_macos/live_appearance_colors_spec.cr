require "spec"
require "../../src/ui"

# Colors the AppKit renderer gives a view it draws into a live window follow
# the view's effective appearance, including a change while the app runs
# (amberframework/asset_pipeline#43); an offscreen render keeps the
# HIG_APPEARANCE value the capture harness sets. Nothing here opens a window:
# setting a view's own appearance changes its effective appearance the way
# moving it into a dark window does.
{% if flag?(:macos) %}
  module LiveAppearanceColorsSpec
    alias Bridge = UI::AppKit::LibObjCBridge

    @[Link(framework: "CoreGraphics")]
    lib LibCGColor
      fun CGColorGetNumberOfComponents(color : Void*) : LibC::SizeT
      fun CGColorGetComponents(color : Void*) : Float64*
    end

    def self.sel(name : String) : Void*
      Bridge.sel_registerName(name)
    end

    # Gives *view* the named appearance ("NSAppearanceNameAqua" or
    # "NSAppearanceNameDarkAqua"), or none (nil) so it inherits again.
    def self.set_appearance(view : Void*, name : String?) : Nil
      appearance = if name
                     klass = Bridge.objc_getClass("NSAppearance")
                     Bridge.objc_send_id(klass, sel("appearanceNamed:"), Bridge.nsstring_from_cstr(name))
                   else
                     Pointer(Void).null
                   end
      Bridge.objc_send_id(view, sel("setAppearance:"), appearance)
    end

    # The red, green, blue and alpha of *view*'s layer background.
    def self.layer_rgba(view : Void*) : Array(Float64)
      layer = Bridge.objc_send(view, sel("layer"))
      raise "the view has no layer" if layer.null?
      color = Bridge.objc_send(layer, sel("backgroundColor"))
      raise "the layer has no background color" if color.null?
      count = LibCGColor.CGColorGetNumberOfComponents(color)
      components = LibCGColor.CGColorGetComponents(color).to_slice(count).to_a
      # A gray color space gives white and alpha.
      count == 2 ? [components[0], components[0], components[0], components[1]] : components
    end

    def self.red_of(view : Void*) : Float64
      layer_rgba(view)[0]
    end

    def self.new_view : Void*
      Bridge.objc_send(Bridge.objc_send(Bridge.objc_getClass("NSView"), sel("alloc")), sel("init"))
    end

    # A bar chart without a title, so its plot area is its first arranged
    # subview.
    def self.chart : UI::ChartView
      chart = UI::ChartView.new
      chart.data_points = [UI::ChartDataPoint.new("Mon", 3.0), UI::ChartDataPoint.new("Tue", 5.0)]
      chart
    end

    def self.plot_area(chart_pointer : Void*) : Void*
      Bridge.objc_send(Bridge.objc_send(chart_pointer, sel("arrangedSubviews")), sel("firstObject"))
    end

    # Sets the appearance AppKit resolves dynamic colors against while this
    # thread draws (NSAppearance.currentAppearance), or clears it (nil).
    def self.with_drawing_appearance(name : String, &)
      klass = Bridge.objc_getClass("NSAppearance")
      appearance = Bridge.objc_send_id(klass, sel("appearanceNamed:"), Bridge.nsstring_from_cstr(name))
      Bridge.objc_send_id(klass, sel("setCurrentAppearance:"), appearance)
      begin
        yield
      ensure
        Bridge.objc_send_id(klass, sel("setCurrentAppearance:"), Pointer(Void).null)
      end
    end

    # The surface style's fill: the first visible layer with a background
    # color under *view*'s layer (the style puts a surface layer at the
    # bottom of the view's layer, and the fill inside it).
    def self.fill_layer(view : Void*) : Void*
      layer = Bridge.objc_send(view, sel("layer"))
      raise "the view has no layer" if layer.null?
      filled_sublayer(layer) || raise "no filled sublayer"
    end

    def self.filled_sublayer(layer : Void*) : Void*?
      sublayers = Bridge.objc_send(layer, sel("sublayers"))
      return nil if sublayers.null?
      enumerator = Bridge.objc_send(sublayers, sel("objectEnumerator"))
      until (sublayer = Bridge.objc_send(enumerator, sel("nextObject"))).null?
        next if Bridge.objc_send_ret_bool(sublayer, sel("isHidden")) != 0
        return sublayer unless Bridge.objc_send(sublayer, sel("backgroundColor")).null?
        if found = filled_sublayer(sublayer)
          return found
        end
      end
      nil
    end

    def self.cg_rgba(color : Void*) : Array(Float64)
      count = LibCGColor.CGColorGetNumberOfComponents(color)
      components = LibCGColor.CGColorGetComponents(color).to_slice(count).to_a
      count == 2 ? [components[0], components[0], components[0], components[1]] : components
    end

    # The red, green, blue and alpha of the surface fill a live renderer
    # draws for a label whose background is *role*.
    def self.live_surface_fill(role : UI::ColorRole) : Array(Float64)
      renderer = UI::AppKit::Renderer.new
      renderer.renders_for_a_live_window = true
      label = UI::Label.new("Inbox")
      label.background_fill_color = role
      native = renderer.full_remount(label)
      cg_rgba(Bridge.objc_send(fill_layer(native.handle.ptr!), sel("backgroundColor")))
    end

    def self.token_rgba(palette : UI::DesignTokens::ColorPalette, role : UI::ColorRole) : Array(Float64)
      color = palette.lookup(role.token_name) || raise "no token for #{role}"
      [color.r, color.g, color.b, color.alpha]
    end

    def self.should_match(got : Array(Float64), want : Array(Float64)) : Nil
      got.zip(want).each { |(value, expected)| value.should be_close(expected, 0.005) }
    end
  end

  describe UI::AppKit::Renderer do
    describe "#visit(UI::ChartView)" do
      it "fills a live window's chart for the view's appearance, and again when it changes" do
        renderer = UI::AppKit::Renderer.new
        renderer.renders_for_a_live_window = true
        native = renderer.full_remount(LiveAppearanceColorsSpec.chart)
        chart = native.handle.ptr!
        plot = LiveAppearanceColorsSpec.plot_area(chart)

        LiveAppearanceColorsSpec.set_appearance(chart, "NSAppearanceNameDarkAqua")
        LiveAppearanceColorsSpec.red_of(chart).should be_close(0.12, 0.005)
        LiveAppearanceColorsSpec.red_of(plot).should be_close(0.16, 0.005)

        LiveAppearanceColorsSpec.set_appearance(chart, "NSAppearanceNameAqua")
        LiveAppearanceColorsSpec.red_of(chart).should be_close(1.0, 0.005)
        LiveAppearanceColorsSpec.red_of(plot).should be_close(0.97, 0.005)

        LiveAppearanceColorsSpec.set_appearance(chart, "NSAppearanceNameDarkAqua")
        LiveAppearanceColorsSpec.red_of(chart).should be_close(0.12, 0.005)
      end

      it "keeps the HIG_APPEARANCE value offscreen, whatever the view's appearance" do
        previous = ENV["HIG_APPEARANCE"]?
        ENV["HIG_APPEARANCE"] = "dark"
        begin
          native = UI::AppKit::Renderer.new.full_remount(LiveAppearanceColorsSpec.chart)
          chart = native.handle.ptr!
          LiveAppearanceColorsSpec.set_appearance(chart, "NSAppearanceNameAqua")
          LiveAppearanceColorsSpec.red_of(chart).should be_close(0.12, 0.005)
        ensure
          if value = previous
            ENV["HIG_APPEARANCE"] = value
          else
            ENV.delete("HIG_APPEARANCE")
          end
        end
      end
    end

    describe "design-token colors in a live window" do
      it "fills a surface with the token's light or dark value, for the appearance it renders in" do
        tokens = UI::DesignTokens::Tokens.default
        LiveAppearanceColorsSpec.with_drawing_appearance("NSAppearanceNameDarkAqua") do
          LiveAppearanceColorsSpec.should_match(LiveAppearanceColorsSpec.live_surface_fill(UI::ColorRole::SurfacePanel),
            LiveAppearanceColorsSpec.token_rgba(tokens.colors_dark, UI::ColorRole::SurfacePanel))
        end
        LiveAppearanceColorsSpec.with_drawing_appearance("NSAppearanceNameAqua") do
          LiveAppearanceColorsSpec.should_match(LiveAppearanceColorsSpec.live_surface_fill(UI::ColorRole::SurfacePanel),
            LiveAppearanceColorsSpec.token_rgba(tokens.colors_light, UI::ColorRole::SurfacePanel))
        end
      end

      it "fills a system-accent token with the person's accent color" do
        UI::DesignTokens::Tokens.default.colors_light.lookup(:brand_primary).not_nil!.system_accent?.should be_true
        LiveAppearanceColorsSpec.with_drawing_appearance("NSAppearanceNameDarkAqua") do
          accent = LiveAppearanceColorsSpec::Bridge.objc_send(LiveAppearanceColorsSpec::Bridge.nscolor_control_accent, LiveAppearanceColorsSpec.sel("CGColor"))
          LiveAppearanceColorsSpec.should_match(LiveAppearanceColorsSpec.live_surface_fill(UI::ColorRole::BrandPrimary),
            LiveAppearanceColorsSpec.cg_rgba(accent))
        end
      end
    end
  end

  describe "ap_view_layer_background_follows_appearance" do
    it "resolves a light and dark color for the view's appearance" do
      view = LiveAppearanceColorsSpec.new_view
      color = UI::AppKit::LibObjCBridge.ap_nscolor_for_appearances(0.9, 0.8, 0.7, 1.0, 0.1, 0.2, 0.3, 0.5)
      LiveAppearanceColorsSpec.set_appearance(view, "NSAppearanceNameDarkAqua")
      UI::AppKit::LibObjCBridge.ap_view_layer_background_follows_appearance(view, color)
      LiveAppearanceColorsSpec.layer_rgba(view).zip([0.1, 0.2, 0.3, 0.5]).each { |(got, want)| got.should be_close(want, 0.005) }
      LiveAppearanceColorsSpec.set_appearance(view, "NSAppearanceNameAqua")
      LiveAppearanceColorsSpec.layer_rgba(view).zip([0.9, 0.8, 0.7, 1.0]).each { |(got, want)| got.should be_close(want, 0.005) }
      UI::AppKit::LibObjCBridge.objc_send(view, LiveAppearanceColorsSpec.sel("release"))
    end

    it "replaces an earlier fill on the same view, so only the newest color follows a change" do
      view = LiveAppearanceColorsSpec.new_view
      first = UI::AppKit::LibObjCBridge.ap_nscolor_for_appearances(0.9, 0.9, 0.9, 1.0, 0.1, 0.1, 0.1, 1.0)
      second = UI::AppKit::LibObjCBridge.ap_nscolor_for_appearances(0.6, 0.6, 0.6, 1.0, 0.4, 0.4, 0.4, 1.0)
      LiveAppearanceColorsSpec.set_appearance(view, "NSAppearanceNameAqua")
      UI::AppKit::LibObjCBridge.ap_view_layer_background_follows_appearance(view, first)
      UI::AppKit::LibObjCBridge.ap_view_layer_background_follows_appearance(view, second)
      LiveAppearanceColorsSpec.red_of(view).should be_close(0.6, 0.005)
      LiveAppearanceColorsSpec.set_appearance(view, "NSAppearanceNameDarkAqua")
      LiveAppearanceColorsSpec.red_of(view).should be_close(0.4, 0.005)
      UI::AppKit::LibObjCBridge.objc_send(view, LiveAppearanceColorsSpec.sel("release"))
    end

    it "lets a view with a fill be deallocated" do
      color = UI::AppKit::LibObjCBridge.ap_nscolor_for_appearances(0.9, 0.9, 0.9, 1.0, 0.1, 0.1, 0.1, 1.0)
      3.times do
        view = LiveAppearanceColorsSpec.new_view
        UI::AppKit::LibObjCBridge.ap_view_layer_background_follows_appearance(view, color)
        UI::AppKit::LibObjCBridge.objc_send(view, LiveAppearanceColorsSpec.sel("release"))
      end
      survivor = LiveAppearanceColorsSpec.new_view
      UI::AppKit::LibObjCBridge.ap_view_layer_background_follows_appearance(survivor, color)
      LiveAppearanceColorsSpec.set_appearance(survivor, "NSAppearanceNameDarkAqua")
      LiveAppearanceColorsSpec.red_of(survivor).should be_close(0.1, 0.005)
      UI::AppKit::LibObjCBridge.objc_send(survivor, LiveAppearanceColorsSpec.sel("release"))
    end
  end
{% end %}
