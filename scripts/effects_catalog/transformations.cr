# The C6c row 79 catalog page (BUILD_PLAN 1.2, Transformations, approved
# with gate): one button turns into a round busy pill, pops into a check on
# success or takes the error color on failure, and grows back at rest. Each
# demo button is rendered by `UI::Web::Renderer` from the same view a native
# app builds, and runs its action through ap-controls.js against the lane
# server's `../actions/success` and `../actions/failure` endpoints.

require "uri"

module EffectsCatalog
  # How long each demo action works before it answers, so busy shows.
  TRANSFORMATION_DELAY_MS = 1200

  # A button with the transformation whose action answers *outcome* after
  # the demo delay.
  def self.transformation_button(label : String, element_id : String, outcome : String, message : String = "") : String
    button = UI::Button.new(label)
    button.id = element_id
    query = message.empty? ? "" : "&message=#{URI.encode_www_form(message)}"
    action = "../actions/#{outcome}?delay=#{TRANSFORMATION_DELAY_MS}#{query}"
    render(button.with_effect(UI::Effects::ShapeTransformation.new)).sub("<button ", %(<button data-ap-control="button" data-ap-action="#{HTML.escape(action)}" ))
  end

  # The phase strip and the two controls that pick the next run's outcome:
  # the strip lights the phase the button shows as ap-controls.js reports it.
  TRANSFORMATION_CHOICE_HTML = <<-HTML
    <div class="morph-choice">
      <fieldset class="morph-outcome"><legend>Next run</legend>
        <label><input type="radio" name="morph-outcome" value="success" checked> Succeeds</label>
        <label><input type="radio" name="morph-outcome" value="failure"> Fails</label>
      </fieldset>
      <ol class="morph-phases" id="morph-phases" aria-label="Phase">
        <li data-phase="rest" data-current>Rest</li><li data-phase="busy">Busy</li><li data-phase="success">Success</li><li data-phase="error">Error</li>
      </ol>
    </div>
    <style>
      .morph-choice { display: flex; flex-direction: column; gap: var(--ap-space-3); }
      .morph-outcome { display: flex; gap: var(--ap-space-4); border: 0; padding: 0; margin: 0; }
      .morph-outcome legend { float: left; margin-right: var(--ap-space-3); color: var(--ap-color-text-secondary); }
      .morph-phases { display: flex; gap: var(--ap-space-2); list-style: none; padding: 0; margin: 0; }
      .morph-phases li { padding: 2px 10px; border-radius: 999px; border: 1px solid var(--ap-color-border-subtle); color: var(--ap-color-text-secondary); transition: background-color var(--ap-motion-duration-fast) var(--ap-motion-ease-out), color var(--ap-motion-duration-fast) var(--ap-motion-ease-out); }
      .morph-phases li[data-current] { background: var(--ap-color-brand-primary); border-color: transparent; color: var(--ap-color-text-inverse); }
    </style>
    <script type="module">
      // The next run's outcome: the button's action URL follows the choice.
      const button = document.getElementById("morph-choice");
      for (const input of document.querySelectorAll('input[name="morph-outcome"]')) {
        input.addEventListener("change", () => {
          button.dataset.apAction = `../actions/${input.value}?delay=#{TRANSFORMATION_DELAY_MS}&message=The+save+failed.`;
        });
      }
      // The phase strip: ap-controls.js reports each transition as an ap:* event.
      const strip = document.getElementById("morph-phases");
      for (const phase of ["busy", "success", "error", "rest"]) {
        button.addEventListener(`ap:${phase}`, () => {
          for (const item of strip.children) item.toggleAttribute("data-current", item.dataset.phase === phase);
        });
      }
    </script>
    HTML

  def self.list_of_transformation_entries : Array(Entry)
    snappy = motion.spring_snappy
    snappy_settle = ms(snappy.settle_duration)
    snappy_ninety = "90 % in #{(snappy.seconds_to_reach(0.9) * 1000).round.to_i} ms"

    [
      Entry.new(
        slug: "79-transformations", survey_row: "none; catalog item 79", title: "Transformations",
        lede: "One button turns into a round busy pill while its action runs, pops into a check mark on success or takes the error color on a failure, and grows back to the full button after the success hold. The button keeps its size in every state: only its shape, color and contents move.",
        list_of_demos: [
          Demo.new("Succeeds after about 1.2 s", "Press Save: after 80 ms the button closes to the busy pill, then pops into the check, holds it for 1 s and opens back.",
            transformation_button("Save changes", "morph-save", "success")),
          Demo.new("Fails after about 1.2 s", "Press Publish: the pill takes the error color and mark, and the message shows under the button. The next press opens it again.",
            transformation_button("Publish", "morph-fail", "failure", "Could not publish.")),
          Demo.new("Pick the next run", "Choose whether the next run succeeds or fails, then press Send; the strip names each phase as it happens.",
            transformation_button("Send", "morph-choice", "success") + TRANSFORMATION_CHOICE_HTML),
        ],
        list_of_timing_rows: [
          TimingRow.new("Busy shows", "delay-busy, hold-busy-min", "#{ms(motion.delay_busy)} after the press, then held at least #{ms(motion.hold_busy_min)}"),
          TimingRow.new("Shape closes to the pill", "spring-snappy", "#{snappy_ninety}, #{snappy_settle} to settle; a circle as tall as the button, centered"),
          TimingRow.new("Label out, spinner in", "duration-fast, ease-standard", "#{ms(motion.duration_fast)} cross-fade"),
          TimingRow.new("Success color", "duration-fast, ease-out", "#{ms(motion.duration_fast)}, inside the 240 ms success window"),
          TimingRow.new("Check draws itself in", "spring-smooth", "90 % in #{(motion.spring_smooth.seconds_to_reach(0.9) * 1000).round.to_i} ms; a stroke draw natively, a fill sweeping a stroked mask on the web"),
          TimingRow.new("Success pop, 0.92 to 1", "spring-snappy", snappy_ninety),
          TimingRow.new("Error color and mark", "duration-fast, ease-out", "#{ms(motion.duration_fast)}; the message shows under the button"),
          TimingRow.new("Success hold", "hold-success", ms(motion.hold_success)),
          TimingRow.new("Success to rest: shape opens", "spring-snappy", "#{snappy_settle} to settle"),
          TimingRow.new("Success to rest: label and fill", "duration-base, ease-standard", ms(motion.duration_base)),
          TimingRow.new("Error to rest (next press): shape, label and fill", "duration-fast, ease-standard", "#{ms(motion.duration_fast)}, inside the timing table's 200 ms maximum"),
        ],
        states: "Rest (the full button), pending (unchanged for the 80 ms before busy), busy (the pill with the spinner), success (the pill in the success color with the check), error (the pill in the error color with the error mark, the message under it), and back to rest after the success hold or on the next press after an error.",
        reduced_motion: "Web: each shape change takes the 100 ms fade with no overshoot, and the success pop is off; the spinner keeps turning. macOS: the full and pill looks swap through a 100 ms cross-fade, with no spring and no pop.",
        native: "macOS and iOS: a mask CAShapeLayer on the button's layer whose path morphs between APSKShapeMorph's full rounded rectangle and a circle on a CASpringAnimation; the AppKit button hands its surface to the effect, which paints the fill under the title; a cap layer in the success or error color (the design tokens' success and danger, light or dark by the app's appearance) pops on a transform.scale spring and draws its check with strokeEnd on spring-smooth. The view's frame never animates.",
        where_it_runs: "macOS and iOS: Core Animation on the render server (a path morph and a scale). Web: the clip-path closes with one paint pass per frame on the main thread; the pop and the spinner run on the compositor; the web lane measures this page.",
        effect: UI::Effects::ShapeTransformation.new,
        web_only: "None. The phase strip and the outcome choice on this page are page script for the demo only.",
        modern_replacement: nil),
    ]
  end
end
