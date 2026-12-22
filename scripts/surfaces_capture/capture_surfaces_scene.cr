# The surfaces wave's capture tool (BUILD_PLAN C5): renders
# `UI::ValidationScenes::SurfacesScene` through the real AppKit renderer into
# a key window and writes PNGs of each section as the window server
# composites it: mid-fade (the appear motion) and settled, in light and in
# dark. The avatar's photo arrives from a `ui-work` worker, so the settled
# capture waits for it. Needs a logged-in GUI session. On a fresh checkout,
# the first line installs Mica and Beryl and builds the native bridge's
# link flags; `--allow-1x` is needed on a 1x display (the catalog is 2x).
#
#   make dependencies build/native/macos/link_flags
#   clang -c scripts/surfaces_capture/capture_helper.m -o build/surfaces_capture_helper.o -fobjc-arc
#   MACOSX_DEPLOYMENT_TARGET=26.0 crystal-alpha build scripts/surfaces_capture/capture_surfaces_scene.cr -Dmacos \
#     -o build/capture_surfaces_scene --link-flags="$PWD/build/surfaces_capture_helper.o $(cat build/native/macos/link_flags)"
#   build/capture_surfaces_scene OUT_DIR [--allow-1x] [--hold SECONDS]
#
# `--hold` keeps the window open after the captures (for a screen recording).
{% unless flag?(:macos) %}
  {% raise "capture_surfaces_scene.cr drives the AppKit renderer: build it with -Dmacos" %}
{% end %}

require "../../src/ui"
require "../../src/ui/validation_scenes/surfaces_scene"

@[Link(framework: "AppKit")]
lib LibSurfacesCapture
  fun capture_screen_scale : Float64
  fun capture_create_window(width : Float64, height : Float64) : Void
  fun capture_set_appearance(dark : Int32) : Void
  fun capture_set_content(view : Void*) : Void
  fun capture_pump(seconds : Float64) : Void
  fun capture_png(identifier : UInt8*, path : UInt8*) : Int32
end

module SurfacesSceneCapture
  PORTRAIT = File.expand_path("../../spec/fixtures/images/avatar_portrait.jpg", __DIR__)

  class_property scale_suffix = "@2x"

  def self.capture(out_dir : String, section : String, name : String) : Nil
    path = File.join(out_dir, "#{section}_#{name}#{scale_suffix}.png")
    code = LibSurfacesCapture.capture_png(section, path)
    raise "capture of #{section} failed (#{code})" unless code == 0
  end

  # Pumps the run loop and the main queue (the avatar's photo comes back
  # through it) for *seconds*.
  def self.pump(seconds : Float64) : Nil
    deadline = Time.instant + seconds.seconds
    while Time.instant < deadline
      LibSurfacesCapture.capture_pump(0.01)
      UI::MainQueue.drain
      UI::MainQueue.give_ready_fibers_a_turn
    end
  end

  def self.run(out_dir : String, allow_1x : Bool, hold_seconds : Float64) : Nil
    Dir.mkdir_p(out_dir)
    scale = LibSurfacesCapture.capture_screen_scale
    raise "no screen: run this in a logged-in GUI session" unless scale > 0.0
    if scale < 2.0 && !allow_1x
      raise "the main screen is #{scale}x; catalog captures are 2x (pass --allow-1x for a diagnostic set)"
    end
    self.scale_suffix = "@#{scale.round.to_i}x"
    LibSurfacesCapture.capture_create_window(1080.0, 720.0)
    renderer = UI::AppKit::Renderer.new
    renderer.renders_for_a_live_window = true
    scene = UI::ValidationScenes::SurfacesScene.new(PORTRAIT)
    sections = UI::ValidationScenes::SurfacesScene::LIST_OF_SECTION_IDS
    {"light" => 0, "dark" => 1}.each do |theme, dark|
      LibSurfacesCapture.capture_set_appearance(dark)
      UI::Native::AvatarPhoto.clear_crops
      native = renderer.full_remount(scene.build)
      LibSurfacesCapture.capture_set_content(native.handle.ptr!)
      # Mid-fade: the material is half way through its 150 ms appear.
      pump(0.06)
      capture(out_dir, sections[0], "#{theme}_appearing")
      pump(1.5)
      sections.each { |section| capture(out_dir, section, "#{theme}_settled") }
      capture_window(out_dir, "#{theme}_window")
    end
    STDOUT.puts "wrote #{Dir.children(out_dir).count(&.ends_with?(".png"))} captures to #{out_dir}"
    pump(hold_seconds) if hold_seconds > 0
  end

  def self.capture_window(out_dir : String, name : String) : Nil
    path = File.join(out_dir, "surfaces_#{name}#{scale_suffix}.png")
    code = LibSurfacesCapture.capture_png(Pointer(UInt8).null, path)
    raise "window capture failed (#{code})" unless code == 0
  end
end

hold_index = ARGV.index("--hold")
hold_seconds = hold_index ? (ARGV[hold_index + 1]? || "0").to_f : 0.0
list_of_arguments = [] of String
ARGV.each_with_index do |argument, index|
  list_of_arguments << argument unless argument.starts_with?("--") || (hold_index && index == hold_index + 1)
end
SurfacesSceneCapture.run(list_of_arguments[0]? || "build/surfaces-capture", allow_1x: ARGV.includes?("--allow-1x"), hold_seconds: hold_seconds)
