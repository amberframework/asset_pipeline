# The effect catalog's capture tool (BUILD_PLAN 3): renders
# `UI::ValidationScenes::EffectsScene` through the real AppKit renderer into
# a key window on a 2x screen and writes PNGs of each section as the window
# server composites it, so each loop is caught mid-motion: three moments in
# light and in dark, the Reduce Motion form, and a busy-trigger loop at rest
# and busy. Needs a logged-in GUI session (run it on the mini).
#
#   clang -c scripts/effects_capture/capture_helper.m -o build/effects_capture_helper.o -fobjc-arc
#   crystal-alpha build scripts/effects_capture/capture_effects_scene.cr -Dmacos -o build/capture_effects_scene \
#     --link-flags="$PWD/build/effects_capture_helper.o $(cat build/native/macos/link_flags)"
#   build/capture_effects_scene OUT_DIR [--allow-1x]
#
# Captures are 2x (a Retina screen). On a 1x screen the tool stops unless
# --allow-1x is given; each file name carries its scale (`..._t0@1x.png`).
{% unless flag?(:macos) %}
  {% raise "capture_effects_scene.cr drives the AppKit renderer: build it with -Dmacos" %}
{% end %}

require "../../src/ui"
require "../../src/ui/validation_scenes/effects_scene"

@[Link(framework: "AppKit")]
lib LibEffectsCapture
  fun capture_screen_scale : Float64
  fun capture_create_window(width : Float64, height : Float64) : Void
  fun capture_set_appearance(dark : Int32) : Void
  fun capture_set_content(view : Void*) : Void
  fun capture_pump(seconds : Float64) : Void
  fun capture_png(identifier : UInt8*, path : UInt8*) : Int32
end

module EffectsSceneCapture
  # The moments each loop is caught at, after the window settles.
  LIST_OF_MOMENTS = [0.0, 0.3, 0.6]
  BUSY_STATE      = 6
  REST_STATE      = 0

  class_property scale_suffix = "@2x"

  def self.capture(out_dir : String, section : String, name : String) : Nil
    path = File.join(out_dir, "#{section}_#{name}#{scale_suffix}.png")
    code = LibEffectsCapture.capture_png(section, path)
    raise "capture of #{section} failed (#{code})" unless code == 0
  end

  def self.mount(renderer : UI::AppKit::Renderer) : UI::NativeView
    native = renderer.full_remount(UI::ValidationScenes::EffectsScene.new.build)
    LibEffectsCapture.capture_set_content(native.handle.ptr!)
    native
  end

  def self.run(out_dir : String, allow_1x : Bool) : Nil
    Dir.mkdir_p(out_dir)
    scale = LibEffectsCapture.capture_screen_scale
    raise "no screen: run this in a logged-in GUI session" unless scale > 0.0
    if scale < 2.0 && !allow_1x
      raise "the main screen is #{scale}x; catalog captures are 2x (pass --allow-1x for a diagnostic set)"
    end
    self.scale_suffix = "@#{scale.round.to_i}x"
    LibEffectsCapture.capture_create_window(1040.0, 860.0)
    renderer = UI::AppKit::Renderer.new
    renderer.renders_for_a_live_window = true
    sections = UI::ValidationScenes::EffectsScene::LIST_OF_SECTION_IDS
    {"light" => 0, "dark" => 1}.each do |theme, dark|
      LibEffectsCapture.capture_set_appearance(dark)
      UI::Effects::LibSwiftKitBusyIndicators.apsk_effect_override_reduce_motion(0)
      native = mount(renderer)
      # The staggered entrance plays once, as the scene appears: catch it.
      LibEffectsCapture.capture_pump(0.09)
      capture(out_dir, "effect-49-stagger", "#{theme}_entering")
      LibEffectsCapture.capture_pump(1.0)
      LIST_OF_MOMENTS.each_with_index do |pause, index|
        LibEffectsCapture.capture_pump(pause) if pause > 0
        sections.each { |section| capture(out_dir, section, "#{theme}_t#{index}") }
      end
      capture(out_dir, "effect-18-busy-button", "#{theme}_rest")
      layer = first_effect_layer(native)
      UI::Effect::LibSwiftKitEffects.apsk_effect_apply_state(layer, BUSY_STATE) unless layer.null?
      LibEffectsCapture.capture_pump(0.35)
      capture(out_dir, "effect-18-busy-button", "#{theme}_busy")
      UI::Effect::LibSwiftKitEffects.apsk_effect_apply_state(layer, REST_STATE) unless layer.null?
      LibEffectsCapture.capture_pump(0.1)

      UI::Effects::LibSwiftKitBusyIndicators.apsk_effect_override_reduce_motion(1)
      LibEffectsCapture.capture_pump(0.4)
      sections.each { |section| capture(out_dir, section, "#{theme}_reduce_motion") }
    end
    UI::Effects::LibSwiftKitBusyIndicators.apsk_effect_override_reduce_motion(-1)
    STDOUT.puts "wrote #{Dir.children(out_dir).count(&.ends_with?(".png"))} captures to #{out_dir}"
  end

  # The layer of the busy-trigger button: the one native view whose shimmer
  # is still (a busy-trigger loop at rest).
  def self.first_effect_layer(native : UI::NativeView) : Void*
    layer = UI::AppKit::LibObjCBridge.objc_send(native.handle.ptr!, UI::AppKit::LibObjCBridge.sel_registerName("layer"))
    if !layer.null? && UI::Effects::LibSwiftKitBusyIndicators.apsk_effect_busy_loop_state(layer, "sweeping-shimmer") == 0
      return layer
    end
    native.children.each do |child|
      found = first_effect_layer(child)
      return found unless found.null?
    end
    Pointer(Void).null
  end
end

list_of_arguments = ARGV.reject(&.==("--allow-1x"))
EffectsSceneCapture.run(list_of_arguments[0]? || "build/effects-capture", allow_1x: ARGV.includes?("--allow-1x"))
