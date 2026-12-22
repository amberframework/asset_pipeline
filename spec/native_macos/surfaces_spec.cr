require "spec"
require "../../src/ui"

# The surfaces wave on AppKit (BUILD_PLAN C5): the frosted material sits
# behind its view's content, rounded corners follow the corner shape token,
# the background pattern tiles behind the content, and the avatar finds its
# face crop off the main thread. The layer details (material kinds, tile
# geometry, the fade timing) are covered by the Swift package's
# SurfacesTests.
{% if flag?(:macos) %}
  module SurfacesSpec
    alias Bridge = UI::AppKit::LibObjCBridge
    alias Surfaces = UI::Native::LibSwiftKitSurfaces

    PORTRAIT = File.expand_path("../fixtures/images/avatar_portrait.jpg", __DIR__)

    lib LibObjCClass
      fun object_getClassName(object : Void*) : UInt8*
    end

    def self.sel(name : String) : Void*
      Bridge.sel_registerName(name)
    end

    def self.layer_of(native : UI::NativeView) : Void*
      Bridge.objc_send(native.handle.ptr!, sel("layer"))
    end

    def self.class_name(object : Void*) : String
      String.new(LibObjCClass.object_getClassName(object))
    end

    def self.corner_curve(native : UI::NativeView) : String
      curve = Bridge.objc_send(layer_of(native), sel("cornerCurve"))
      String.new(Bridge.objc_send(curve, sel("UTF8String")).as(UInt8*))
    end

    def self.attached?(native : UI::NativeView, effect_name : String) : Bool
      layer = layer_of(native)
      !layer.null? && UI::Effect::LibSwiftKitEffects.apsk_effect_is_attached(layer, effect_name) == 1
    end

    # The class of the bottom subview of *native*'s view.
    def self.bottom_subview_class(native : UI::NativeView) : String
      subviews = Bridge.objc_send(native.handle.ptr!, sel("subviews"))
      first = Bridge.objc_send(subviews, sel("firstObject"))
      first.null? ? "" : class_name(first)
    end

    # Runs the main queue until *done* is true or *timeout* passes.
    def self.drain_until(timeout : Time::Span = 10.seconds, & : -> Bool) : Bool
      deadline = Time.instant + timeout
      until yield
        return false if Time.instant > deadline
        UI::MainQueue.drain
        UI::MainQueue.give_ready_fibers_a_turn
        sleep 5.milliseconds
      end
      true
    end

    def self.panel(radius : Float64 = 16.0) : UI::VStack
      panel = UI::VStack.new(spacing: 8.0)
      panel.corner_radius = radius
      panel << UI::Label.new("Now playing").as(UI::View)
      panel
    end
  end

  class RoundCornerSpecBrand < UI::DesignTokens::Brand
    protected def override_corner_shape(shape : UI::CornerShape) : UI::CornerShape
      UI::CornerShape::Round
    end
  end

  describe "surfaces on AppKit" do
    describe "UI::Effects::FrostedMaterial" do
      it "puts a system material view behind the panel's content" do
        native = UI::AppKit::Renderer.new.full_remount(SurfacesSpec.panel.with_effect(UI::Effects::FrostedMaterial.new))
        SurfacesSpec.attached?(native, "frosted-material").should be_true
        SurfacesSpec.bottom_subview_class(native).should match(/NSGlassEffectView|NSVisualEffectView|APSKFrostedMaterialEffectView/)
      end

      it "draws the frosted material, not Liquid Glass, when asked for Frosted" do
        effect = UI::Effects::FrostedMaterial.new(thickness: :thin, native_material: :frosted)
        native = UI::AppKit::Renderer.new.full_remount(SurfacesSpec.panel.with_effect(effect))
        SurfacesSpec.bottom_subview_class(native).should contain("APSKFrostedMaterialEffectView")
      end
    end

    describe "UI::CornerShape" do
      it "rounds a view with the continuous (squircle) curve by default" do
        native = UI::AppKit::Renderer.new.full_remount(SurfacesSpec.panel(12.0))
        SurfacesSpec.corner_curve(native).should eq("continuous")
        SurfacesSpec::Surfaces.apsk_corner_shape.should eq(UI::CornerShape::Squircle.value)
      end

      it "keeps a quarter-circle corner on a view that asks for Round" do
        panel = SurfacesSpec.panel(12.0)
        panel.corner_shape = UI::CornerShape::Round
        SurfacesSpec.corner_curve(UI::AppKit::Renderer.new.full_remount(panel)).should eq("circular")
      end

      it "follows a brand that sets Round app-wide, for layers and the SwiftUI facades" do
        renderer = UI::AppKit::Renderer.new
        renderer.design_tokens = UI::DesignTokens::Tokens.default.with_brand(RoundCornerSpecBrand.new)
        SurfacesSpec.corner_curve(renderer.full_remount(SurfacesSpec.panel(12.0))).should eq("circular")
        SurfacesSpec::Surfaces.apsk_corner_shape.should eq(UI::CornerShape::Round.value)
        UI::AppKit::Renderer.new.full_remount(SurfacesSpec.panel(12.0))
        SurfacesSpec::Surfaces.apsk_corner_shape.should eq(UI::CornerShape::Squircle.value)
      end
    end

    describe "UI::Effects::BackgroundPattern" do
      it "tiles a pattern layer behind the content" do
        canvas = UI::ZStack.new
        canvas.minimum_width = 200.0
        canvas.minimum_height = 120.0
        canvas.with_effect(UI::Effects::BackgroundPattern.new(:dots))
        native = UI::AppKit::Renderer.new.full_remount(canvas)
        SurfacesSpec.attached?(native, "background-pattern").should be_true
        sublayers = SurfacesSpec::Bridge.objc_send(SurfacesSpec.layer_of(native), SurfacesSpec.sel("sublayers"))
        # The first sublayer is the clip; the pattern layer sits inside it.
        clip_layer = SurfacesSpec::Bridge.objc_send(sublayers, SurfacesSpec.sel("firstObject"))
        (SurfacesSpec::Bridge.objc_send(clip_layer, SurfacesSpec.sel("masksToBounds")).address & 0xff).should eq(1)
        clip_sublayers = SurfacesSpec::Bridge.objc_send(clip_layer, SurfacesSpec.sel("sublayers"))
        pattern_layer = SurfacesSpec::Bridge.objc_send(clip_sublayers, SurfacesSpec.sel("firstObject"))
        SurfacesSpec::Bridge.objc_send(pattern_layer, SurfacesSpec.sel("backgroundColor")).null?.should be_false
      end
    end

    describe "UI::Avatar" do
      it "shows the photo cut around the face, found off the main thread" do
        UI::Native::AvatarPhoto.clear_crops
        detections_before = SurfacesSpec::Surfaces.apsk_avatar_detection_count
        refused_before = SurfacesSpec::Surfaces.apsk_avatar_refused_on_main_count
        native = UI::AppKit::Renderer.new.full_remount(UI::Avatar.new(SurfacesSpec::PORTRAIT, diameter: 64.0, initials: "MR"))
        SurfacesSpec.drain_until { SurfacesSpec::Surfaces.apsk_avatar_shows_photo(native.handle.ptr!) == 1 }.should be_true
        SurfacesSpec::Surfaces.apsk_avatar_detection_count.should eq(detections_before + 1)
        SurfacesSpec::Surfaces.apsk_avatar_refused_on_main_count.should eq(refused_before)
        crop = UI::Native::AvatarPhoto.cached_crop(SurfacesSpec::PORTRAIT) || fail "no crop was kept"
        crop.from_face?.should be_true
        # The face is in the right third of the portrait: the square sits
        # right of center, where a center crop would cut the face in half.
        (crop.square.center_x / crop.image_size.width).should be > 0.6
      end

      it "detects once per photo: a second avatar reuses the crop" do
        UI::Native::AvatarPhoto.clear_crops
        first = UI::AppKit::Renderer.new.full_remount(UI::Avatar.new(SurfacesSpec::PORTRAIT, diameter: 40.0))
        SurfacesSpec.drain_until { SurfacesSpec::Surfaces.apsk_avatar_shows_photo(first.handle.ptr!) == 1 }.should be_true
        detections_after_first = SurfacesSpec::Surfaces.apsk_avatar_detection_count
        second = UI::AppKit::Renderer.new.full_remount(UI::Avatar.new(SurfacesSpec::PORTRAIT, diameter: 40.0))
        SurfacesSpec.drain_until { SurfacesSpec::Surfaces.apsk_avatar_shows_photo(second.handle.ptr!) == 1 }.should be_true
        SurfacesSpec::Surfaces.apsk_avatar_detection_count.should eq(detections_after_first)
      end

      it "keeps a center avatar of the same photo from hiding the face from a face-aware one" do
        UI::Native::AvatarPhoto.clear_crops
        centered = UI::AppKit::Renderer.new.full_remount(UI::Avatar.new(SurfacesSpec::PORTRAIT, diameter: 40.0, crop_mode: :center))
        SurfacesSpec.drain_until { SurfacesSpec::Surfaces.apsk_avatar_shows_photo(centered.handle.ptr!) == 1 }.should be_true
        UI::Native::AvatarPhoto.cached_crop(SurfacesSpec::PORTRAIT).should be_nil
        face_aware = UI::AppKit::Renderer.new.full_remount(UI::Avatar.new(SurfacesSpec::PORTRAIT, diameter: 40.0))
        SurfacesSpec.drain_until { SurfacesSpec::Surfaces.apsk_avatar_shows_photo(face_aware.handle.ptr!) == 1 }.should be_true
        (UI::Native::AvatarPhoto.cached_crop(SurfacesSpec::PORTRAIT) || fail "no crop was kept").from_face?.should be_true
      end

      it "refuses to decode or detect on the main thread" do
        UI::MainThread.on_main_thread?.should be_true
        refused_before = SurfacesSpec::Surfaces.apsk_avatar_refused_on_main_count
        numbers = StaticArray(Float64, 6).new(0.0)
        image = Pointer(Void).null
        SurfacesSpec::Surfaces.apsk_avatar_load(SurfacesSpec::PORTRAIT, 512.0, 1, numbers.to_unsafe, pointerof(image)).should eq(-2)
        image.null?.should be_true
        SurfacesSpec::Surfaces.apsk_avatar_refused_on_main_count.should eq(refused_before + 1)
      end

      it "keeps the initials when there is no photo" do
        native = UI::AppKit::Renderer.new.full_remount(UI::Avatar.new(initials: "AL"))
        SurfacesSpec::Surfaces.apsk_avatar_shows_photo(native.handle.ptr!).should eq(0)
      end
    end
  end
{% end %}
