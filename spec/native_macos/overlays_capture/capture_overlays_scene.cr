# Wave C6a's overlays capture tool: renders `UI::ValidationScenes::OverlaysScene`
# through the real AppKit renderer into a key window on a 2x screen, poses
# each item's states through the Swift entry points, and writes one PNG per
# item, state and appearance as the window server composites it. Needs a
# logged-in GUI session.
#
#   clang -c spec/native_macos/overlays_capture/overlays_capture_helper.m -o build/overlays_capture_helper.o -fobjc-arc
#   MACOSX_DEPLOYMENT_TARGET=26.0 crystal-alpha build spec/native_macos/overlays_capture/capture_overlays_scene.cr -Dmacos \
#     -o build/capture_overlays_scene --link-flags="$PWD/build/overlays_capture_helper.o $(cat build/native/macos/link_flags)"
#   build/capture_overlays_scene OUT_DIR [--allow-1x]
#
# On a 1x screen the tool stops unless --allow-1x is given; each file name
# carries its scale (`toast_close-hover_light@2x.png`).
{% unless flag?(:macos) %}
  {% raise "capture_overlays_scene.cr drives the AppKit renderer: build it with -Dmacos" %}
{% end %}

require "../../../src/ui"
require "../../../src/ui/validation_scenes/overlays_scene"

@[Link(framework: "AppKit")]
lib LibOverlaysCapture
  fun capture_screen_scale : Float64
  fun capture_create_window(width : Float64, height : Float64) : Void
  fun capture_set_appearance(dark : Int32) : Void
  fun capture_set_content(view : Void*) : Void
  fun capture_pump(seconds : Float64) : Void
  fun capture_png(identifier : UInt8*, path : UInt8*) : Int32
  fun capture_find_view_of_class(identifier : UInt8*, class_name : UInt8*) : Void*
  fun capture_png_with_popovers(path : UInt8*) : Int32
end

module OverlaysSceneCapture
  # The toast's exit runs `duration-fast` (150 ms); this catches it midway.
  LEAVING_MOMENT = 0.07

  class_property scale_suffix = "@2x"

  def self.file_path(out_dir : String, item_name : String, state : String, theme : String) : String
    File.join(out_dir, "#{item_name}_#{state}_#{theme}#{scale_suffix}.png")
  end

  def self.capture(out_dir : String, section : String, item_name : String, state : String, theme : String) : Nil
    path = file_path(out_dir, item_name, state, theme)
    code = LibOverlaysCapture.capture_png(section, path)
    raise "capture of #{item_name} #{state} failed (#{code})" unless code == 0
  end

  # The Swift view of class `class_name` inside the section `section_id`.
  def self.native_view(section_id : String, class_name : String) : Void*
    view = LibOverlaysCapture.capture_find_view_of_class(section_id, class_name)
    raise "no #{class_name} inside #{section_id}" if view.null?
    view
  end

  def self.run(out_dir : String, allow_1x : Bool) : Nil
    Dir.mkdir_p(out_dir)
    scale = LibOverlaysCapture.capture_screen_scale
    raise "no screen: run this in a logged-in GUI session" unless scale > 0.0
    if scale < 2.0 && !allow_1x
      raise "the main screen is #{scale}x; catalog captures are 2x (pass --allow-1x for a diagnostic set)"
    end
    self.scale_suffix = "@#{scale.round.to_i}x"
    LibOverlaysCapture.capture_create_window(720.0, 290.0)
    renderer = UI::AppKit::Renderer.new
    renderer.renders_for_a_live_window = true
    {"light" => 0, "dark" => 1}.each do |theme, dark|
      LibOverlaysCapture.capture_set_appearance(dark)
      native = renderer.full_remount(UI::ValidationScenes::OverlaysScene.new.build)
      LibOverlaysCapture.capture_set_content(native.handle.ptr!)
      LibOverlaysCapture.capture_pump(0.8)
      capture_each_item(out_dir, theme)
    end
    STDOUT.puts "wrote #{Dir.children(out_dir).count(&.ends_with?(".png"))} captures to #{out_dir}"
  end

  def self.capture_each_item(out_dir : String, theme : String) : Nil
    capture(out_dir, "section-accordion", "accordion", "one-open", theme)
    capture(out_dir, "section-share", "share-button", "rest", theme)
    capture(out_dir, "section-state-cursor", "state-cursor", "disabled", theme)
    capture(out_dir, "section-toast", "toast", "rest", theme)

    toast = native_view("section-toast", "APSKAppKitToastView")
    LibSwiftKitOverlaysAppKit.apsk_toast_show_close_hover(toast)
    LibOverlaysCapture.capture_pump(0.2)
    capture(out_dir, "section-toast", "toast", "close-hover", theme)
    LibSwiftKitOverlays.apsk_toast_leave(toast, 0)
    LibOverlaysCapture.capture_pump(LEAVING_MOMENT)
    capture(out_dir, "section-toast", "toast", "leaving", theme)
    LibOverlaysCapture.capture_pump(0.3)

    LibSwiftKitOverlays.apsk_share_button_show_shared(native_view("section-share", "APSKAppKitShareButton"))
    LibOverlaysCapture.capture_pump(0.3)
    capture(out_dir, "section-share", "share-button", "shared", theme)

    trigger = native_view("section-popover", "APSKAppKitPopoverTrigger")
    LibSwiftKitOverlaysAppKit.apsk_popover_trigger_show(trigger)
    LibOverlaysCapture.capture_pump(0.5)
    list_of_frames = Array(Float64).new(8, 0.0)
    unless LibSwiftKitOverlaysAppKit.apsk_popover_trigger_frames(trigger, list_of_frames.to_unsafe) == 1
      raise "the popover did not show"
    end
    STDOUT.puts "#{theme}: popover window #{list_of_frames[0, 4]} in the visible frame #{list_of_frames[4, 4]}"
    path = file_path(out_dir, "popover", "open-near-edge", theme)
    code = LibOverlaysCapture.capture_png_with_popovers(path)
    raise "capture of the open popover failed (#{code})" unless code == 0
    LibSwiftKitOverlaysAppKit.apsk_popover_trigger_close(trigger)
    LibOverlaysCapture.capture_pump(0.3)
  end
end

list_of_arguments = ARGV.reject(&.==("--allow-1x"))
OverlaysSceneCapture.run(list_of_arguments[0]? || "build/overlays-capture", allow_1x: ARGV.includes?("--allow-1x"))
