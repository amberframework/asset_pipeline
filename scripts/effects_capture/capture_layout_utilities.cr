# The C2 (layout utilities) catalog cards, captured one at a time through the
# real AppKit renderer in a key window, in light and in dark. Each card
# (`UI::ValidationScenes::EffectsScene.layout_utility_card`) is mounted alone,
# so every PNG is framed on one card. Needs a logged-in GUI session (run it on
# a mini, never on a laptop in use).
#
#   clang -c scripts/effects_capture/capture_helper.m -o build/effects_capture_helper.o -fobjc-arc
#   crystal-alpha build scripts/effects_capture/capture_layout_utilities.cr -Dmacos -o build/capture_layout_utilities \
#     --link-flags="$PWD/build/effects_capture_helper.o $(cat build/native/macos/link_flags)"
#   build/capture_layout_utilities OUT_DIR [--allow-1x]
#
# Writes `macos-<row>-<theme>@<scale>x.png` for each card. Captures are 2x; on
# a 1x screen the tool stops unless --allow-1x is given.
{% unless flag?(:macos) %}
  {% raise "capture_layout_utilities.cr drives the AppKit renderer: build it with -Dmacos" %}
{% end %}

require "../../src/ui"
require "../../src/ui/validation_scenes/effects_scene"

@[Link(framework: "AppKit")]
lib LibLayoutUtilitiesCapture
  fun capture_screen_scale : Float64
  fun capture_create_window(width : Float64, height : Float64) : Void
  fun capture_set_appearance(dark : Int32) : Void
  fun capture_set_content(view : Void*) : Void
  fun capture_pump(seconds : Float64) : Void
  fun capture_png(identifier : UInt8*, path : UInt8*) : Int32
end

module LayoutUtilitiesCapture
  WINDOW_WIDTH  = 680.0
  WINDOW_HEIGHT = 420.0
  # Time for the window server to composite the card after it mounts.
  SETTLE_SECONDS = 0.4

  # The card for *spec*, inset from the window's edges and marked so the
  # capture can crop to it.
  def self.framed_card(spec : UI::ValidationScenes::EffectsScene::CardSpec) : UI::View
    card = UI::ValidationScenes::EffectsScene.layout_utility_card(spec)
    card.test_id = "card-#{spec.row}"
    frame = UI::VStack.new(alignment: UI::Alignment::Leading)
    frame.padding = UI::EdgeInsets.new(top: 24.0, trailing: 24.0, bottom: 24.0, leading: 24.0)
    frame << card
    frame
  end

  def self.run(out_dir : String, allows_1x : Bool) : Nil
    Dir.mkdir_p(out_dir)
    scale = LibLayoutUtilitiesCapture.capture_screen_scale
    raise "no screen: run this in a logged-in GUI session" unless scale > 0.0
    if scale < 2.0 && !allows_1x
      raise "the main screen is #{scale}x; catalog captures are 2x (pass --allow-1x for a diagnostic set)"
    end
    scale_suffix = "@#{scale.round.to_i}x"
    LibLayoutUtilitiesCapture.capture_create_window(WINDOW_WIDTH, WINDOW_HEIGHT)
    renderer = UI::AppKit::Renderer.new
    renderer.renders_for_a_live_window = true
    {"light" => 0, "dark" => 1}.each do |theme, dark|
      LibLayoutUtilitiesCapture.capture_set_appearance(dark)
      UI::ValidationScenes::EffectsScene::LIST_OF_LAYOUT_UTILITY_CARDS.each do |spec|
        native = renderer.full_remount(framed_card(spec))
        LibLayoutUtilitiesCapture.capture_set_content(native.handle.ptr!)
        LibLayoutUtilitiesCapture.capture_pump(SETTLE_SECONDS)
        path = File.join(out_dir, "macos-#{spec.row}-#{theme}#{scale_suffix}.png")
        code = LibLayoutUtilitiesCapture.capture_png("card-#{spec.row}", path)
        raise "capture of card #{spec.row} (#{theme}) failed (#{code})" unless code == 0
      end
    end
    STDOUT.puts "wrote #{Dir.children(out_dir).count(&.ends_with?(".png"))} captures to #{out_dir}"
  end
end

list_of_arguments = ARGV.reject(&.==("--allow-1x"))
LayoutUtilitiesCapture.run(list_of_arguments[0]? || "build/layout-utilities-capture", allows_1x: ARGV.includes?("--allow-1x"))
