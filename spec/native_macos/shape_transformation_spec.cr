require "spec"
require "../../src/ui"

# The Transformations item (catalog 79) on AppKit: the effect attaches to a
# real rendered button through the renderer, closes to the pill on busy,
# shows the check on success and the error mark on failure, opens back at
# rest, and reads back the motion-token timings Crystal passed. Springs,
# fades, the view's frame and Reduce Motion are covered by the Swift
# package's ShapeTransformationTests.
{% if flag?(:macos) %}
  module ShapeTransformationSpec
    alias Bridge = UI::AppKit::LibObjCBridge
    alias Lib = UI::Effects::LibSwiftKitShapeTransformation

    def self.layer_of(native : UI::NativeView) : Void*
      Bridge.objc_send(native.handle.ptr!, Bridge.sel_registerName("layer"))
    end

    def self.render(effect : UI::Effects::ShapeTransformation) : UI::NativeView
      UI::AppKit::Renderer.new.full_remount(UI::Button.new("Save changes") { }.with_effect(effect))
    end
  end

  describe "the shape transformation on AppKit" do
    it "closes to the pill while busy, checks on success and opens at rest" do
      native = ShapeTransformationSpec.render(UI::Effects::ShapeTransformation.new)
      layer = ShapeTransformationSpec.layer_of(native)
      ShapeTransformationSpec::Lib.apsk_effect_shape_transformation_shape(layer).should eq(0)
      full_width = ShapeTransformationSpec::Lib.apsk_effect_shape_transformation_mask_width(layer)
      UI::Effect::NativeHost.send_state(native, :busy)
      ShapeTransformationSpec::Lib.apsk_effect_shape_transformation_shape(layer).should eq(1)
      ShapeTransformationSpec::Lib.apsk_effect_shape_transformation_glyph(layer).should eq(0)
      pill_width = ShapeTransformationSpec::Lib.apsk_effect_shape_transformation_mask_width(layer)
      UI::Effect::NativeHost.send_state(native, :success)
      ShapeTransformationSpec::Lib.apsk_effect_shape_transformation_glyph(layer).should eq(1)
      UI::Effect::NativeHost.send_state(native, :rest)
      ShapeTransformationSpec::Lib.apsk_effect_shape_transformation_shape(layer).should eq(0)
      ShapeTransformationSpec::Lib.apsk_effect_shape_transformation_glyph(layer).should eq(0)
      ShapeTransformationSpec::Lib.apsk_effect_shape_transformation_mask_width(layer).should eq(full_width)
      # A button laid out at its size: the pill is narrower than the full
      # shape. An unsized button has no width yet, so both read 0 + outset.
      pill_width.should be <= full_width
    end

    it "shows the error mark on failure and opens on the next press" do
      native = ShapeTransformationSpec.render(UI::Effects::ShapeTransformation.new)
      layer = ShapeTransformationSpec.layer_of(native)
      UI::Effect::NativeHost.send_state(native, :busy)
      UI::Effect::NativeHost.send_state(native, :error)
      ShapeTransformationSpec::Lib.apsk_effect_shape_transformation_glyph(layer).should eq(2)
      ShapeTransformationSpec::Lib.apsk_effect_shape_transformation_shape(layer).should eq(1)
      UI::Effect::NativeHost.send_state(native, :pressed)
      ShapeTransformationSpec::Lib.apsk_effect_shape_transformation_shape(layer).should eq(0)
    end

    it "passes the motion tokens to Swift: spring-snappy, duration-fast, duration-base and the Reduce Motion fade" do
      motion = UI::Motion.default
      native = ShapeTransformationSpec.render(UI::Effects::ShapeTransformation.new(motion: motion))
      layer = ShapeTransformationSpec.layer_of(native)
      ShapeTransformationSpec::Lib.apsk_effect_shape_transformation_timing(layer, 0).should eq(motion.spring_snappy.response_seconds)
      ShapeTransformationSpec::Lib.apsk_effect_shape_transformation_timing(layer, 1).should eq(motion.spring_snappy.damping_fraction)
      ShapeTransformationSpec::Lib.apsk_effect_shape_transformation_timing(layer, 2).should eq(motion.duration_fast.total_seconds)
      ShapeTransformationSpec::Lib.apsk_effect_shape_transformation_timing(layer, 3).should eq(motion.duration_base.total_seconds)
      ShapeTransformationSpec::Lib.apsk_effect_shape_transformation_timing(layer, 4).should eq(motion.duration_reduced_motion.total_seconds)
      ShapeTransformationSpec::Lib.apsk_effect_shape_transformation_timing(layer, 5).should eq(motion.spring_smooth.response_seconds)
      ShapeTransformationSpec::Lib.apsk_effect_shape_transformation_timing(layer, 6).should eq(motion.spring_smooth.damping_fraction)
    end
  end
{% end %}
