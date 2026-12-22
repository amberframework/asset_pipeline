# The control-shape catalog's capture tool (BUILD_PLAN C6b): renders
# `UI::ValidationScenes::ControlShapesScene` through the real AppKit renderer
# into a key window and writes PNGs of each section as the window server
# composites it, in light and dark:
#
#   rest      every control at rest
#   pressed   held down (a real mouse-down on the drawn controls; the
#             pressed state sent to the effects on the AppKit buttons)
#   moving    60 ms after the release, so the glide and morph are mid-way
#   after     settled: the new selection, the flipped switch
#   reduce_motion_pressed   held down again with Reduce Motion on
#
#   clang -c scripts/effects_capture/capture_helper.m -o build/effects_capture_helper.o -fobjc-arc
#   clang -c scripts/effects_capture/capture_input_helper.m -o build/effects_capture_input_helper.o -fobjc-arc
#   crystal-alpha build scripts/effects_capture/capture_control_shapes.cr -Dmacos -o build/capture_control_shapes \
#     --link-flags="$PWD/build/effects_capture_helper.o $PWD/build/effects_capture_input_helper.o $(cat build/native/macos/link_flags)"
#   build/capture_control_shapes OUT_DIR [--allow-1x]
#
# Needs a logged-in GUI session. Captures are 2x unless --allow-1x is given.
{% unless flag?(:macos) %}
  {% raise "capture_control_shapes.cr drives the AppKit renderer: build it with -Dmacos" %}
{% end %}

require "../../src/ui"
require "../../src/ui/validation_scenes/control_shapes_scene"

@[Link(framework: "AppKit")]
lib LibControlShapesCapture
  fun capture_screen_scale : Float64
  fun capture_create_window(width : Float64, height : Float64) : Void
  fun capture_set_appearance(dark : Int32) : Void
  fun capture_set_content(view : Void*) : Void
  fun capture_pump(seconds : Float64) : Void
  fun capture_png(identifier : UInt8*, path : UInt8*) : Int32
  fun capture_mouse(identifier : UInt8*, fraction_x : Float64, fraction_y : Float64, down : Int32) : Int32
end

module ControlShapesCapture
  PRESSED_STATE = UI::Effect::ControlState::Pressed.value
  REST_STATE    = UI::Effect::ControlState::Rest.value

  # The drawn controls the tool clicks: the identifier, and where inside it.
  record Click, identifier : String, fraction_x : Float64

  LIST_OF_CLICKS = [
    Click.new("control-connected", 0.84), # Month
    Click.new("control-gliding", 0.5),    # Yearly
    Click.new("control-switch-bluetooth", 0.5),
    Click.new("control-split", 0.3), # the primary half
  ]

  class_property scale_suffix = "@2x"

  def self.capture_all(out_dir : String, name : String) : Nil
    UI::ValidationScenes::ControlShapesScene::LIST_OF_SECTION_IDS.each do |section|
      path = File.join(out_dir, "#{section}_#{name}#{scale_suffix}.png")
      code = LibControlShapesCapture.capture_png(section, path)
      raise "capture of #{section} failed (#{code})" unless code == 0
    end
  end

  # The layers of the native views that carry an effect named *effect_name*.
  def self.effect_layers(native : UI::NativeView, effect_name : String, found = [] of Void*) : Array(Void*)
    layer = UI::AppKit::LibObjCBridge.objc_send(native.handle.ptr!, UI::AppKit::LibObjCBridge.sel_registerName("layer"))
    if !layer.null? && UI::Effect::LibSwiftKitEffects.apsk_effect_is_attached(layer, effect_name) == 1
      found << layer
    end
    native.children.each { |child| effect_layers(child, effect_name, found) }
    found
  end

  # The section each click's control sits in.
  SECTION_OF = {
    "control-connected"        => "effect-17-connected",
    "control-gliding"          => "effect-55-gliding",
    "control-switch-bluetooth" => "effect-47-expressive-switch",
    "control-split"            => "effect-16-split-button",
  }

  def self.capture_section(out_dir : String, section : String, name : String) : Nil
    path = File.join(out_dir, "#{section}_#{name}#{scale_suffix}.png")
    code = LibControlShapesCapture.capture_png(section, path)
    raise "capture of #{section} failed (#{code})" unless code == 0
  end

  def self.send_effect_state(native : UI::NativeView, state : Int32) : Nil
    {"lit-button", "press-squeeze"}.each do |effect_name|
      effect_layers(native, effect_name).each { |layer| UI::Effect::LibSwiftKitEffects.apsk_effect_apply_state(layer, state) }
    end
  end

  def self.mouse(click : Click, down : Bool) : Nil
    code = LibControlShapesCapture.capture_mouse(click.identifier, click.fraction_x, 0.5, down ? 1 : 0)
    raise "no #{click.identifier} to click (#{code})" unless code == 0
  end

  # Presses, holds and lets go of each control in turn (a window tracks one
  # mouse-down at a time), capturing its section pressed, mid-motion and
  # settled. The effects on the AppKit buttons are sent the pressed state.
  def self.walk_states(native : UI::NativeView, out_dir : String, prefix : String) : Nil
    send_effect_state(native, PRESSED_STATE)
    LibControlShapesCapture.capture_pump(0.3)
    capture_section(out_dir, "effect-36-lit-button", "#{prefix}pressed")
    capture_section(out_dir, "effect-56-press-squeeze", "#{prefix}pressed")
    send_effect_state(native, REST_STATE)
    LibControlShapesCapture.capture_pump(0.06)
    capture_section(out_dir, "effect-36-lit-button", "#{prefix}moving")
    capture_section(out_dir, "effect-56-press-squeeze", "#{prefix}moving")
    LibControlShapesCapture.capture_pump(0.6)
    capture_section(out_dir, "effect-36-lit-button", "#{prefix}after")
    capture_section(out_dir, "effect-56-press-squeeze", "#{prefix}after")
    LIST_OF_CLICKS.each do |click|
      section = SECTION_OF[click.identifier]
      mouse(click, down: true)
      LibControlShapesCapture.capture_pump(0.3)
      capture_section(out_dir, section, "#{prefix}pressed")
      mouse(click, down: false)
      LibControlShapesCapture.capture_pump(0.06)
      capture_section(out_dir, section, "#{prefix}moving")
      LibControlShapesCapture.capture_pump(0.7)
      capture_section(out_dir, section, "#{prefix}after")
    end
  end

  def self.run(out_dir : String, allow_1x : Bool) : Nil
    Dir.mkdir_p(out_dir)
    scale = LibControlShapesCapture.capture_screen_scale
    raise "no screen: run this in a logged-in GUI session" unless scale > 0.0
    if scale < 2.0 && !allow_1x
      raise "the main screen is #{scale}x; catalog captures are 2x (pass --allow-1x for a diagnostic set)"
    end
    self.scale_suffix = "@#{scale.round.to_i}x"
    LibControlShapesCapture.capture_create_window(760.0, 520.0)
    renderer = UI::AppKit::Renderer.new
    renderer.renders_for_a_live_window = true
    {"light" => 0, "dark" => 1}.each do |theme, dark|
      LibControlShapesCapture.capture_set_appearance(dark)
      UI::Effects::LibSwiftKitBusyIndicators.apsk_effect_override_reduce_motion(0)
      native = renderer.full_remount(UI::ValidationScenes::ControlShapesScene.new.build)
      LibControlShapesCapture.capture_set_content(native.handle.ptr!)
      LibControlShapesCapture.capture_pump(0.6)
      capture_all(out_dir, "#{theme}_rest")
      walk_states(native, out_dir, "#{theme}_")

      UI::Effects::LibSwiftKitBusyIndicators.apsk_effect_override_reduce_motion(1)
      LibControlShapesCapture.capture_pump(0.2)
      walk_states(native, out_dir, "#{theme}_reduce_motion_")
    end
    UI::Effects::LibSwiftKitBusyIndicators.apsk_effect_override_reduce_motion(-1)
    STDOUT.puts "wrote #{Dir.children(out_dir).count(&.ends_with?(".png"))} captures to #{out_dir}"
  end
end

list_of_arguments = ARGV.reject(&.==("--allow-1x"))
ControlShapesCapture.run(list_of_arguments[0]? || "build/control-shapes-capture", allow_1x: ARGV.includes?("--allow-1x"))
