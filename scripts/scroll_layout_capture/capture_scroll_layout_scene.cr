# The scroll and grid layout wave's capture tool (BUILD_PLAN C7): renders
# each section of `UI::ValidationScenes::ScrollLayoutScene` through the real
# AppKit renderer into a key window and writes PNGs of it as the window
# server composites it, at the screen's scale (2x for the catalog), in light
# and in dark. Two sections are also captured after they move: the
# collapsing header scrolled half way and fully collapsed, and the snap
# carousel after a live scroll ends and it settles 10 pt in from the
# leading edge. Needs a logged-in GUI session.
#
# It links the surfaces capture helper (window, appearance, PNG of a view
# by accessibility identifier):
#
#   clang -c scripts/surfaces_capture/capture_helper.m -o build/surfaces_capture_helper.o -fobjc-arc
#   MACOSX_DEPLOYMENT_TARGET=26.0 crystal-alpha build scripts/scroll_layout_capture/capture_scroll_layout_scene.cr -Dmacos \
#     -o build/capture_scroll_layout_scene --link-flags="$PWD/build/surfaces_capture_helper.o $(cat build/native/macos/link_flags)"
#   build/capture_scroll_layout_scene OUT_DIR [--allow-1x]
{% unless flag?(:macos) %}
  {% raise "capture_scroll_layout_scene.cr drives the AppKit renderer: build it with -Dmacos" %}
{% end %}

require "../../src/ui"
require "../../src/ui/validation_scenes/scroll_layout_scene"

@[Link(framework: "AppKit")]
lib LibScrollLayoutCapture
  fun capture_screen_scale : Float64
  fun capture_create_window(width : Float64, height : Float64) : Void
  fun capture_set_appearance(dark : Int32) : Void
  fun capture_set_content(view : Void*) : Void
  fun capture_pump(seconds : Float64) : Void
  fun capture_png(identifier : UInt8*, path : UInt8*) : Int32
end

module ScrollLayoutSceneCapture
  class_property scale_suffix = "@2x"

  def self.capture(out_dir : String, section : String, name : String) : Nil
    path = File.join(out_dir, "#{section}_#{name}#{scale_suffix}.png")
    code = LibScrollLayoutCapture.capture_png(section, path)
    raise "capture of #{section} failed (#{code})" unless code == 0
  end

  def self.pump(seconds : Float64) : Nil
    deadline = Time.instant + seconds.seconds
    while Time.instant < deadline
      LibScrollLayoutCapture.capture_pump(0.01)
      UI::MainQueue.drain
      UI::MainQueue.give_ready_fibers_a_turn
    end
  end

  # The section's demo view: the section column is its heading, then its demo.
  def self.demo_of(section_native : UI::NativeView) : Void*
    demo = section_native.children[1]? || raise "the section has no demo view"
    demo.handle.ptr!
  end

  def self.run(out_dir : String, allow_1x : Bool) : Nil
    Dir.mkdir_p(out_dir)
    scale = LibScrollLayoutCapture.capture_screen_scale
    raise "no screen: run this in a logged-in GUI session" unless scale > 0.0
    if scale < 2.0 && !allow_1x
      raise "the main screen is #{scale}x; catalog captures are 2x (pass --allow-1x for a diagnostic set)"
    end
    self.scale_suffix = "@#{scale.round.to_i}x"
    LibScrollLayoutCapture.capture_create_window(900.0, 620.0)
    renderer = UI::AppKit::Renderer.new
    renderer.renders_for_a_live_window = true
    scene = UI::ValidationScenes::ScrollLayoutScene.new
    {"light" => 0, "dark" => 1}.each do |theme, dark|
      LibScrollLayoutCapture.capture_set_appearance(dark)
      UI::ValidationScenes::ScrollLayoutScene::LIST_OF_SECTION_IDS.each do |section|
        page = UI::VStack.new(spacing: 0.0, alignment: UI::Alignment::Leading)
        page.padding = UI::EdgeInsets.new(top: 32.0, trailing: 32.0, bottom: 32.0, leading: 32.0)
        page << scene.section(section)
        native = renderer.render(page)
        LibScrollLayoutCapture.capture_set_content(native.handle.ptr!)
        pump(0.8)
        capture(out_dir, section, "#{theme}_settled")
        section_native = native.children[0]
        case section
        when "effect-25-collapsing-header"
          {44.0 => "half_collapsed", 120.0 => "collapsed"}.each do |offset, name|
            LibSwiftKitScrollLayoutAppKit.apsk_scroll_view_scroll_to(demo_of(section_native), offset, 0)
            pump(0.3)
            capture(out_dir, section, "#{theme}_#{name}")
          end
        when "effect-69-scroll-padding"
          LibSwiftKitScrollLayoutAppKit.apsk_scroll_view_live_scroll_to(demo_of(section_native), 300.0, 1)
          pump(0.8)
          capture(out_dir, section, "#{theme}_snapped")
        end
      end
    end
    STDOUT.puts "wrote #{Dir.children(out_dir).count(&.ends_with?(".png"))} captures to #{out_dir}"
  end
end

list_of_arguments = ARGV.reject(&.starts_with?("--"))
ScrollLayoutSceneCapture.run(list_of_arguments[0]? || "build/scroll-layout-capture", allow_1x: ARGV.includes?("--allow-1x"))
