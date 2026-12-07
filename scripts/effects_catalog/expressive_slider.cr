# The C6c row 62 catalog page (BUILD_PLAN C6c): the expressive slider. Each
# demo is rendered by `UI::Web::Renderer` from the same views a native app
# builds; the failing one's input posts to the lane server's failure action.

module EffectsCatalog
  def self.expressive_slider(label : String, value : Float64, element_id : String? = nil, step : Float64 = 0.0, disabled : Bool = false) : UI::Slider
    slider = UI::Slider.new(0.0, 100.0, value)
    slider.style = UI::SliderStyle::Expressive
    slider.label = label
    slider.step = step
    slider.disabled = disabled
    slider.id = element_id
    slider
  end

  # A slider whose save fails on purpose, 600 ms after each release, so
  # the revert can be tried: ap-controls.js posts the value to the lane
  # server's `../actions/failure`.
  def self.failing_slider(label : String, value : Float64, element_id : String) : String
    render(expressive_slider(label, value, element_id)).sub(%(<input type="range"),
      %(<input data-ap-control="slider" data-ap-action="../actions/failure?delay=600&amp;message=Could%20not%20save%20the%20volume" type="range"))
  end

  def self.list_of_expressive_slider_entries : Array(Entry)
    rest = UI::VStack.new(spacing: 8.0, alignment: UI::Alignment::Leading)
    rest << expressive_slider("Volume", 60.0, "slider-60").as(UI::View)
    rest << expressive_slider("Brightness", 40.0, "slider-steps", step: 10.0).as(UI::View)
    disabled = expressive_slider("Balance (disabled)", 50.0, "slider-disabled", disabled: true)
    side_by_side = UI::VStack.new(spacing: 8.0, alignment: UI::Alignment::Leading)
    default_slider = UI::Slider.new(0.0, 100.0, 60.0)
    default_slider.label = "Default"
    side_by_side << default_slider.as(UI::View)
    side_by_side << expressive_slider("Expressive", 60.0).as(UI::View)

    smooth_90 = (motion.spring_smooth.seconds_to_reach(0.9) * 1000).round.to_i
    [
      Entry.new(
        slug: "62-expressive-slider", survey_row: "62", title: "Expressive slider",
        lede: "The Material 3 Expressive slider: a chunky 16-point track cut in two by a tall, thin handle with a 6-point gap on each side, and a stop dot near the far end. It is an extra style, slider style :expressive; the default slider stays the platform's own.",
        list_of_demos: [
          Demo.new("At 60, and with steps of 10", "Press: the handle narrows from 4 to 2 points. Drag: the handle and both tracks follow the pointer exactly. The second slider snaps onto each step.", render(rest)),
          Demo.new("A save that fails", "Let go anywhere: the save fails after 600 ms, the slider springs back to where it was, the active track turns the error color and the message shows underneath.", failing_slider("Volume (save fails)", 60.0, "slider-failing")),
          Demo.new("Disabled", "Half opacity; it takes no press.", render(disabled)),
          Demo.new("Beside the default slider", "The default stays SwiftUI's slider on Apple platforms and the browser's range input on the web.", render(side_by_side)),
        ],
        list_of_timing_rows: [
          TimingRow.new("Press: handle 4 to 2 points", "spring-interactive", "#{ms(motion.spring_interactive.settle_duration)} to settle, 90 % in #{(motion.spring_interactive.seconds_to_reach(0.9) * 1000).round.to_i} ms"),
          TimingRow.new("Release: handle back to 4", "duration-fast", "#{ms(motion.duration_fast)}, ease-out"),
          TimingRow.new("Drag", "none", "the handle and both tracks follow the pointer one to one, with no curve"),
          TimingRow.new("Release onto a step, keyboard step", "spring-snappy", "#{ms(motion.spring_snappy.settle_duration)} to settle"),
          TimingRow.new("Revert after a failure", "spring-smooth, duration-slow", "held to #{ms(motion.duration_slow)} (90 % in #{smooth_90} ms), so at least 300 ms of motion and settled by 500 ms; the error color over duration-fast"),
        ],
        states: "Rest, pressed (handle 2 points wide), dragging (one to one), focus (a ring around the handle), disabled (0.5 opacity), busy (spinner in the slot beside it on macOS), error (springs back to the value from before the drag, active track in the error color, message underneath until the next change). The action runs once, on release.",
        reduced_motion: "macOS: the press narrow, the snap and the revert become their end state with a 100 ms cross-fade; the drag still follows the pointer. Web: the motion tokens collapse each spring to a 100 ms move with no overshoot. The error color still shows.",
        native: "macOS: APSKExpressiveSlider, an NSControl drawn with CALayers: two CAShapeLayer tracks with per-corner paths (8 outside, 2 inside) and a handle layer. Mouse down and drag set the layer geometry with implicit animations off; mouse up sends the action once. The press narrow, snap and revert are CASpringAnimations from the motion tokens Crystal passes. It runs the native action phases (busy, error, revert) like the toggle. iOS and the SwiftUI facade keep the system slider.",
        where_it_runs: "macOS: Core Animation on the render server; the drag sets layer geometry on the main thread once per mouse event. Web: the tracks' and handle's left and width take one layout and paint pass per frame on the main thread while they move; the web lane measures that time on this page.",
        effect: nil,
        web_only: "None. A real range input at opacity 0 over the drawn slider gives the browser's own keyboard, pointer and screen reader support; one listener in ap-controls.js copies its value into --ap-slider-value.",
        modern_replacement: nil,
        view_linux_fallback: UI::Effect::LinuxFallback.new(
          static_look: "the system GtkScale",
          gtk_technique: "a custom widget drawn in GtkSnapshot (two rounded tracks, the handle and the stop dot), its handle width and place moved with AdwSpringAnimation")),
    ]
  end
end
