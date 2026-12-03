# The value motion capture tool (BUILD_PLAN 3, wave C3): renders
# `UI::ValidationScenes::ValueMotionScene` through the real AppKit renderer
# into a key window and writes PNGs of each section as the window server
# composites it, so each roll and stroke is caught mid-motion and settled,
# in light and in dark, plus the Reduce Motion forms. Needs a logged-in GUI
# session.
#
#   clang -c scripts/effects_capture/capture_helper.m -o build/effects_capture_helper.o -fobjc-arc
#   clang -c scripts/effects_capture/value_motion_helper.m -o build/value_motion_helper.o -fobjc-arc
#   crystal-alpha build scripts/effects_capture/capture_value_motion_scene.cr -Dmacos -o build/capture_value_motion_scene \
#     --link-flags="$PWD/build/effects_capture_helper.o $PWD/build/value_motion_helper.o $(cat build/native/macos/link_flags)"
#   build/capture_value_motion_scene OUT_DIR [--allow-1x]
#
# Captures are 2x (a Retina screen). On a 1x screen the tool stops unless
# --allow-1x is given; each file name carries its scale (`..._mid@1x.png`).
{% unless flag?(:macos) %}
  {% raise "capture_value_motion_scene.cr drives the AppKit renderer: build it with -Dmacos" %}
{% end %}

require "../../src/ui"
require "../../src/ui/validation_scenes/value_motion_scene"

@[Link(framework: "AppKit")]
lib LibEffectsCapture
  fun capture_screen_scale : Float64
  fun capture_create_window(width : Float64, height : Float64) : Void
  fun capture_set_appearance(dark : Int32) : Void
  fun capture_set_content(view : Void*) : Void
  fun capture_pump(seconds : Float64) : Void
  fun capture_png(identifier : UInt8*, path : UInt8*) : Int32
end

lib LibValueMotionCapture
  fun value_motion_click(identifier : UInt8*, fx : Float64, fy : Float64) : Int32
  fun apsk_value_motion_override_reduce_motion(setting : Int32) : Void
end

module ValueMotionSceneCapture
  alias Scene = UI::ValidationScenes::ValueMotionScene

  # The moment a roll or stroke is caught mid-motion: past its first frames,
  # before spring-snappy reaches 90 % (153 ms).
  MID_MOTION = 0.07
  SETTLED    =  0.9
  # An NSStepper's up arrow is its top half, the down arrow its bottom half.
  UP_ARROW   = 0.25
  DOWN_ARROW = 0.75
  # The failure the capture tool reports for the "Share" checkbox's action.
  FAILURE_KIND = 1

  class_property scale_suffix = "@2x"

  def self.capture(out_dir : String, section : String, name : String) : Nil
    path = File.join(out_dir, "#{section}_#{name}#{scale_suffix}.png")
    code = LibEffectsCapture.capture_png(section, path)
    raise "capture of #{section} failed (#{code})" unless code == 0
  end

  def self.click(identifier : String, fy : Float64 = 0.5, fx : Float64 = 0.5) : Nil
    code = LibValueMotionCapture.value_motion_click(identifier, fx, fy)
    raise "no control #{identifier} in the window" unless code == 0
  end

  # The view in *tree* with *test_id*.
  def self.find(tree : UI::View, test_id : String) : UI::View?
    return tree if tree.test_id == test_id
    if tree.is_a?(UI::VStack) || tree.is_a?(UI::HStack)
      tree.children.each do |child|
        found = find(child, test_id)
        return found if found
      end
    end
    nil
  end

  def self.run_theme(out_dir : String, renderer : UI::AppKit::Renderer, theme : String, reduce_motion : Bool) : Nil
    scene = Scene.new
    tree = scene.build
    native = renderer.render(tree)
    LibEffectsCapture.capture_set_content(native.handle.ptr!)
    LibEffectsCapture.capture_pump(0.6)
    prefix = reduce_motion ? "#{theme}_reduce_motion" : theme
    Scene::LIST_OF_SECTION_IDS.each { |section| capture(out_dir, section, "#{prefix}_rest") } unless reduce_motion

    click(Scene::STEPPER_ID, UP_ARROW)
    LibEffectsCapture.capture_pump(MID_MOTION)
    capture(out_dir, "value-stepper", "#{prefix}_plus_mid")
    LibEffectsCapture.capture_pump(SETTLED)
    capture(out_dir, "value-stepper", "#{prefix}_plus_done")
    click(Scene::STEPPER_ID, DOWN_ARROW)
    LibEffectsCapture.capture_pump(MID_MOTION)
    capture(out_dir, "value-stepper", "#{prefix}_minus_mid")
    LibEffectsCapture.capture_pump(SETTLED)
    click(Scene::HELD_STEPPER_ID, UP_ARROW)
    LibEffectsCapture.capture_pump(MID_MOTION)
    capture(out_dir, "value-stepper", "#{prefix}_held_down_on_plus_mid")
    LibEffectsCapture.capture_pump(SETTLED)

    click(Scene::EMAIL_CHECK_ID, fx: 0.05)
    LibEffectsCapture.capture_pump(0.1)
    capture(out_dir, "value-check", "#{prefix}_draw_in_mid")
    LibEffectsCapture.capture_pump(0.5)
    capture(out_dir, "value-check", "#{prefix}_checked")
    click(Scene::SHARE_CHECK_ID, fx: 0.05)
    LibEffectsCapture.capture_pump(0.3)
    capture(out_dir, "value-check", "#{prefix}_busy")
    if share = find(tree, Scene::SHARE_CHECK_ID)
      if handle = share.swiftkit_state_handle
        LibSwiftKitBridge.apsk_action_finish(handle, FAILURE_KIND, "Could not reach the server")
        LibSwiftKitBridge.apsk_toggle_set_value(handle, 0)
      end
    end
    LibEffectsCapture.capture_pump(0.15)
    capture(out_dir, "value-check", "#{prefix}_revert_mid")
    LibEffectsCapture.capture_pump(0.6)
    capture(out_dir, "value-check", "#{prefix}_reverted")

    price = find(tree, Scene::PRICE_ID)
    raise "the scene has no label #{Scene::PRICE_ID}" unless price.is_a?(UI::Label)
    price.text = "$36"
    LibEffectsCapture.capture_pump(MID_MOTION)
    capture(out_dir, "value-price", "#{prefix}_roll_mid")
    LibEffectsCapture.capture_pump(SETTLED)
    capture(out_dir, "value-price", "#{prefix}_rolled")
    scene.capture_finished.close
  end

  def self.run(out_dir : String, allow_1x : Bool) : Nil
    Dir.mkdir_p(out_dir)
    scale = LibEffectsCapture.capture_screen_scale
    raise "no screen: run this in a logged-in GUI session" unless scale > 0.0
    if scale < 2.0 && !allow_1x
      raise "the main screen is #{scale}x; catalog captures are 2x (pass --allow-1x for a diagnostic set)"
    end
    self.scale_suffix = "@#{scale.round.to_i}x"
    LibEffectsCapture.capture_create_window(560.0, 520.0)
    renderer = UI::AppKit::Renderer.new
    renderer.renders_for_a_live_window = true
    {"light" => 0, "dark" => 1}.each do |theme, dark|
      LibEffectsCapture.capture_set_appearance(dark)
      LibValueMotionCapture.apsk_value_motion_override_reduce_motion(0)
      run_theme(out_dir, renderer, theme, reduce_motion: false)
      LibValueMotionCapture.apsk_value_motion_override_reduce_motion(1)
      run_theme(out_dir, renderer, theme, reduce_motion: true)
    end
    LibValueMotionCapture.apsk_value_motion_override_reduce_motion(-1)
    STDOUT.puts "wrote #{Dir.children(out_dir).count(&.ends_with?(".png"))} captures to #{out_dir}"
  end
end

list_of_arguments = ARGV.reject(&.==("--allow-1x"))
ValueMotionSceneCapture.run(list_of_arguments[0]? || "build/value-motion-capture", allow_1x: ARGV.includes?("--allow-1x"))
