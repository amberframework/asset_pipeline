# Builds the effect catalog pages (BUILD_PLAN 3, "every wave's done-test"):
# one page per effect under docs/web-design-system/catalog/effects/, each
# with live demos rendered by `UI::Web::Renderer`, the effect's timing
# tokens, its Reduce Motion form, its native and Linux forms, and the gate
# numbers the lanes measured (measured.json beside the pages).
#
# Regenerate with `crystal-alpha run scripts/regenerate_effects_catalog.cr`;
# spec/web/ui/effects/catalog_spec.cr fails when a committed page drifts.

require "html"
require "json"
require "../src/ui"
require "./effects_catalog/control_shapes"
# C6c row 79: transformations
require "./effects_catalog/transformations"
# C6c row 11: floating label field
require "./effects_catalog/floating_label_field"
# C6c row 62: expressive slider
require "./effects_catalog/expressive_slider"

module EffectsCatalog
  OUTPUT_DIRECTORY = File.expand_path("../docs/web-design-system/catalog/effects", __DIR__)
  MEASURED_PATH    = File.join(OUTPUT_DIRECTORY, "measured.json")

  # One measured gate, as the lanes reported it.
  struct MeasuredGate
    include JSON::Serializable

    getter gate : String = ""
    getter limit : String = ""
    getter web : String = ""
    getter macos : String = ""
  end

  # The gate numbers of one effect page, keyed by page slug in measured.json.
  struct MeasuredEffect
    include JSON::Serializable

    getter measured_on : String = ""
    getter list_of_gates : Array(MeasuredGate) = [] of MeasuredGate
  end

  # measured.json: where and when the numbers were taken, and each page's gates.
  struct MeasuredFile
    include JSON::Serializable

    getter source : String = ""
    getter pages : Hash(String, MeasuredEffect) = {} of String => MeasuredEffect

    def self.load : MeasuredFile
      return from_json(%({})) unless File.exists?(MEASURED_PATH)
      from_json(File.read(MEASURED_PATH))
    end
  end

  # One live demo on a page.
  record Demo, title : String, note : String, html : String

  # One row of a page's timing table.
  record TimingRow, what : String, token : String, value : String

  # Everything one effect page shows.
  record Entry,
    slug : String,
    survey_row : String,
    title : String,
    lede : String,
    list_of_demos : Array(Demo),
    list_of_timing_rows : Array(TimingRow),
    states : String,
    reduced_motion : String,
    native : String,
    effect : UI::Effect?,
    web_only : String,
    modern_replacement : String?,
    # For a page about a view or a style rather than an effect (the C6b
    # controls): its Linux form, which an effect would carry itself.
    view_linux_fallback : UI::Effect::LinuxFallback? = nil,
    # Where the page's motion runs on each platform, when it differs from
    # the render-server and compositor default (the C6b pages).
    where_it_runs : String? = nil do
    # The Linux form the page prints: the effect's, else the view's.
    def linux_fallback : UI::Effect::LinuxFallback
      if shown_effect = effect
        shown_effect.linux_fallback
      else
        view_linux_fallback || raise ArgumentError.new("catalog entry #{slug} needs an effect or a view_linux_fallback")
      end
    end

    # Where the page's motion runs: every C6b view moves on the render
    # server, as the effects declare for themselves.
    def runs_on_render_server? : Bool
      shown_effect = effect
      shown_effect.nil? || shown_effect.runs_on.render_server?
    end
  end

  def self.render(view : UI::View) : String
    UI::Web::Renderer.new.render(view)
  end

  # A button whose action runs through ap-controls.js, so a busy-trigger
  # loop on it can be tried: the lane server answers `../actions/...`.
  def self.busy_button(label : String, element_id : String, effect : UI::Effect, delay_ms : Int32) : String
    button = UI::Button.new(label)
    button.id = element_id
    render(button.with_effect(effect)).sub("<button ", %(<button data-ap-control="button" data-ap-action="../actions/success?delay=#{delay_ms}" ))
  end

  def self.motion : UI::Motion
    UI::Motion.default
  end

  def self.ms(span : Time::Span) : String
    "#{span.total_milliseconds.round.to_i} ms"
  end

  def self.list_of_entries : Array(Entry)
    skeleton_card = UI::HStack.new(spacing: 16.0, alignment: UI::Alignment::Top)
    skeleton_card << UI::Skeleton.new(shape: :circle, width: 44.0).as(UI::View)
    skeleton_card << UI::Skeleton.text_block(line_count: 3, width: 260.0).as(UI::View)
    media_block = UI::Skeleton.new(shape: :block, width: 320.0, height: 160.0)
    media_block.id = "skeleton-media"

    dots = UI::VStack.new(spacing: 14.0, alignment: UI::Alignment::Leading)
    dots << UI::StatusDot.new("Online now").tap(&.id=("dot-online")).as(UI::View)
    dots << UI::StatusDot.new("Deploying…", tone: :busy).as(UI::View)
    dots << UI::StatusDot.new("REC Recording", tone: :live).as(UI::View)
    dots << UI::StatusDot.new("Offline", tone: :offline).as(UI::View)

    loaders = UI::HStack.new(spacing: 32.0, alignment: UI::Alignment::Center)
    loaders << UI::DotRingLoader.new(diameter: 20.0).as(UI::View)
    loaders << UI::DotRingLoader.new(diameter: 28.0).tap(&.id=("dot-ring-28")).as(UI::View)
    loaders << UI::DotRingLoader.new(diameter: 44.0, dot_count: 12).as(UI::View)

    staggered = UI::VStack.new(spacing: 10.0, alignment: UI::Alignment::Leading).with_effect(UI::Effects::StaggeredEntrance.new)
    staggered.id = "staggered-list"
    ["Invoice #2041 paid", "Invoice #2042 sent", "Invoice #2043 drafted", "Invoice #2044 overdue", "Invoice #2045 paid"].each do |text|
      staggered << UI::Label.new(text).as(UI::View)
    end

    thinking = UI::VStack.new(spacing: 16.0, alignment: UI::Alignment::Leading)
    thinking << UI::ThinkingBar.new(width: 360.0).tap(&.id=("thinking-bar")).as(UI::View)
    thinking << UI::Skeleton.text_block(line_count: 3, width: 360.0).as(UI::View)

    marquee = UI::Marquee.new(["Nimbus", "Hexlab", "Quartz", "Lumen", "Arcadia", "Northwind", "Tessellate"], width: 520.0)
    marquee.id = "marquee"
    ticker = UI::Marquee.new(["BTC 64,210 ▲1.2%", "ETH 3,402 ▼0.4%", "SOL 151 ▲3.1%", "ADA 0.61 ▲0.8%"], width: 520.0)

    ([
      Entry.new(
        slug: "05-scrolling-marquee", survey_row: "05", title: "Scrolling marquee",
        lede: "A strip of logos or prices that scrolls sideways forever with no visible jump. It holds its items in copies that cover the window across the whole loop and slides left by one copy, so the last frame matches the first.",
        list_of_demos: [
          Demo.new("Logo strip", "Pauses while the pointer is over it.", render(marquee)),
          Demo.new("Ticker", "The same strip with longer items; the speed stays 100 points per marquee-pace.", render(ticker)),
        ],
        list_of_timing_rows: [TimingRow.new("Speed", "marquee-pace", "#{ms(motion.marquee_pace)} per 100 points, linear")],
        states: "Decoration only: it scrolls while shown. On the web it pauses on hover.",
        reduced_motion: "Stops; the first items stand still.",
        native: "macOS and iOS: the strip holds enough copies to cover its window across the loop, counted from the first copy's measured width, and its layer gets one repeating transform.translation.x animation by one copy and its gap, restarted only when the strip's width changes. The window is a plain view that clips. On the web each of the two copies repeats the items until it covers the window.",
        effect: UI::Effects::MarqueeScroll.new,
        web_only: "Pause on hover (the pointer has no native equivalent on iOS; on macOS it is not built).",
        modern_replacement: "Logo walls have read as dated since about 2021. The same seamless technique, paused on hover and stopped under Reduce Motion, is current; or show a still logo grid with a slow cross-fade."),
      Entry.new(
        slug: "18-skeleton-shimmer", survey_row: "18", title: "Skeleton shimmer",
        lede: "Gray placeholder blocks that hold content's place while it loads, with a light band sweeping across. The blocks reserve the content's size, so nothing jumps when it arrives.",
        list_of_demos: [
          Demo.new("Card", "An avatar and three lines; the last line is shorter.", render(skeleton_card)),
          Demo.new("Media block", "8 point corners.", render(media_block)),
          Demo.new("While busy", "On a control, trigger: :while_busy runs the shimmer only while the control is busy, and at least hold-busy-min. Tap it: the work takes 200 ms, and the shimmer stays at least 300 ms.", busy_button("Sync", "shimmer-busy-button", UI::Effects::SweepingShimmer.new(trigger: :while_busy), 200)),
        ],
        list_of_timing_rows: [
          TimingRow.new("One sweep", "loop-shimmer", "#{ms(motion.loop_shimmer)}, linear"),
          TimingRow.new("Show after", "delay-busy", ms(motion.delay_busy)),
          TimingRow.new("Stay at least", "hold-busy-min", ms(motion.hold_busy_min)),
        ],
        states: "Shown: sweeps while on screen. While busy: sweeps from busy until at least hold-busy-min after it began.",
        reduced_motion: "The band stops; the gray block stays.",
        native: "macOS and iOS: a clip layer with the host's corners holds a three-stop CAGradientLayer whose startPoint and endPoint move from one width left of the block to one width past it, so the sweep does not depend on the block's size.",
        effect: UI::Effects::SweepingShimmer.new,
        web_only: "None.",
        modern_replacement: nil),
      Entry.new(
        slug: "30-pulsating-dot", survey_row: "30", title: "Pulsating status dot",
        lede: "A small status dot that sends out a fading ring on a loop: online, deploying, recording. The ring takes the dot's own color and shape.",
        list_of_demos: [Demo.new("Tones", "Online, busy and live pulse; offline does not.", render(dots))],
        list_of_timing_rows: [TimingRow.new("One ring", "loop-pulse", "#{ms(motion.loop_pulse)}, ease-out, scale 1 to 2.4, opacity 0.7 to 0")],
        states: "Shown: pulses while on screen. While busy: pulses from busy until at least hold-busy-min after it began.",
        reduced_motion: "The ring stops; the dot stays.",
        native: "macOS and iOS: a copy of the dot's layer grows and fades in one repeating CAAnimationGroup (transform.scale and opacity) on the ease-out curve.",
        effect: UI::Effects::PulseRing.new,
        web_only: "None. The web draws the ring with transform and opacity, not a growing box-shadow, so the compositor runs it.",
        modern_replacement: nil),
      Entry.new(
        slug: "49-stagger-and-dot-ring", survey_row: "49", title: "Staggered entrance and dot ring",
        lede: "Items that arrive one after another, each a stagger-step after the one before, and a spinner drawn as a ring of dots that light up in turn.",
        list_of_demos: [
          Demo.new("Dot ring loader", "20, 28 and 44 points; 8, 8 and 12 dots.", render(loaders)),
          Demo.new("Staggered list", %(Results arriving after a busy state. <button type="button" class="replay" data-replay="staggered-list">Replay</button>), render(staggered)),
        ],
        list_of_timing_rows: [
          TimingRow.new("Between children", "stagger-step", ms(motion.stagger_step)),
          TimingRow.new("Each child", "duration-base", "#{ms(motion.duration_base)}, ease-out, rising 8 points"),
          TimingRow.new("One turn of the ring", "loop-spin", "#{ms(motion.loop_spin)}, linear; each dot starts loop-spin ÷ dots later"),
        ],
        states: "The entrance plays once, when the stack appears. The ring turns while shown.",
        reduced_motion: "The entrance becomes one 100 ms cross-fade of every child at once. The ring keeps turning: a spinner carries meaning (design guide 1.6).",
        native: "macOS and iOS: each child layer gets a fade-and-rise group whose beginTime is one stagger-step later than the last. The ring is one dot inside a CAReplicatorLayer; instanceDelay staggers the copies and instanceTransform turns each one.",
        effect: UI::Effects::DotRing.new,
        web_only: "None. The web uses sibling-index() where the browser has it, and an index ap-controls.js writes once where it does not.",
        modern_replacement: nil),
      Entry.new(
        slug: "66-thinking-bar", survey_row: "66", title: "Thinking bar",
        lede: "A thin bar with a multicolor gradient flowing along it and feathered ends: the busy look for a page, a panel or an assistant's reply, when the work runs longer than an in-control spinner.",
        list_of_demos: [Demo.new("Above a loading card", "As in the survey video, over a skeleton.", render(thinking))],
        list_of_timing_rows: [TimingRow.new("One pass", "loop-flow", "#{ms(motion.loop_flow)}, linear")],
        states: "Shown: flows while on screen. While busy: flows from busy until at least hold-busy-min after it began.",
        reduced_motion: "The flow stops; the gradient bar stays, still.",
        native: "macOS and iOS: a CAGradientLayer holding the colors twice over six bar widths slides three widths per pass by its end points, inside a clip layer whose mask is a clear-black-black-clear gradient for the feathered ends.",
        effect: UI::Effects::FlowingGradient.new,
        web_only: "None.",
        modern_replacement: nil),
    ] + list_of_control_shape_entries +
      # C6c row 79: transformations
      list_of_transformation_entries +
      # C6c row 11: floating label field
      list_of_floating_label_field_entries +
      # C6c row 62: expressive slider
      list_of_expressive_slider_entries).sort_by(&.slug)
  end

  STYLE = <<-CSS
    :root { font-family: var(--ap-font-sans); color: var(--ap-color-text-primary); background: var(--ap-color-surface-canvas); }
    body { margin: 0; background: var(--ap-color-surface-canvas); }
    main { width: min(100%, 75vw); margin: 0 auto; padding: var(--ap-space-8) 0 var(--ap-space-16); }
    @media (max-width: 720px) { main { width: auto; padding: var(--ap-space-6) var(--ap-space-4); } }
    h1 { font-size: var(--ap-type-headline-size); margin: 0 0 var(--ap-space-2); }
    h2 { font-size: var(--ap-type-title-size); margin: 0; }
    .lede, .prose { color: var(--ap-color-text-secondary); max-width: 70ch; }
    .lede { margin: 0 0 var(--ap-space-8); }
    nav.effects { display: flex; flex-wrap: wrap; gap: var(--ap-space-2) var(--ap-space-4); margin: 0 0 var(--ap-space-6); font-size: var(--ap-type-caption-size); }
    .demos { display: grid; grid-template-columns: repeat(auto-fill, minmax(min(100%, 30rem), 1fr)); gap: var(--ap-space-6); margin-bottom: var(--ap-space-8); }
    .demo { background: var(--ap-color-surface-panel); border: 1px solid var(--ap-color-border-subtle); border-radius: var(--ap-radius-card); padding: var(--ap-space-6); display: flex; flex-direction: column; gap: var(--ap-space-4); min-height: 12rem; }
    .demo > p { margin: 0; color: var(--ap-color-text-secondary); }
    .stage { flex: 1; display: flex; align-items: center; justify-content: flex-start; padding: var(--ap-space-6) var(--ap-space-2); overflow: hidden; }
    table { border-collapse: collapse; width: 100%; margin: 0 0 var(--ap-space-8); }
    th, td { text-align: left; padding: var(--ap-space-2) var(--ap-space-3); border-bottom: 1px solid var(--ap-color-border-subtle); vertical-align: top; }
    th { font-weight: 600; color: var(--ap-color-text-secondary); width: 14rem; }
    code { font-family: var(--ap-font-mono); font-size: 0.92em; }
    .replay { font: inherit; margin-left: var(--ap-space-2); }
  CSS

  REPLAY_SCRIPT = <<-JS
    <script type="module">
      // Replay a staggered entrance: put a fresh copy of the list in place.
      for (const button of document.querySelectorAll("[data-replay]")) {
        button.addEventListener("click", () => {
          const list = document.getElementById(button.dataset.replay);
          list.replaceWith(list.cloneNode(true));
        });
      }
    </script>
  JS

  def self.escape(text : String) : String
    HTML.escape(text)
  end

  def self.page(entry : Entry, entries : Array(Entry), measured : MeasuredFile) : String
    String.build do |io|
      io << "<!doctype html>\n<html lang=\"en\">\n<head>\n<meta charset=\"utf-8\">\n"
      io << "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">\n"
      io << "<title>" << escape(entry.title) << "</title>\n"
      io << "<!-- GENERATED by scripts/regenerate_effects_catalog.cr. Do not edit by hand. -->\n"
      io << "<link rel=\"stylesheet\" href=\"../../../../src/ui/design_tokens/dist/web_tokens.css\">\n"
      io << "<link rel=\"stylesheet\" href=\"../../../../public/css/ap-effects.css\">\n"
      io << "<style>\n" << STYLE << "\n</style>\n</head>\n<body>\n<main>\n"
      io << "<nav class=\"effects\" aria-label=\"Effects\">"
      entries.each do |other|
        if other.slug == entry.slug
          io << "<strong>" << escape(other.title) << "</strong>"
        else
          io << "<a href=\"" << other.slug << ".html\">" << escape(other.title) << "</a>"
        end
      end
      io << "</nav>\n"
      io << "<h1>" << escape(entry.title) << "</h1>\n"
      io << "<p class=\"lede\">" << escape(entry.lede) << " Survey row " << entry.survey_row << ".</p>\n"
      io << "<div class=\"demos\">\n"
      entry.list_of_demos.each do |demo|
        io << "<section class=\"demo\"><h2>" << escape(demo.title) << "</h2><p>" << demo.note << "</p>"
        io << "<div class=\"stage\">" << demo.html << "</div></section>\n"
      end
      io << "</div>\n"
      io << "<h2>Timing</h2>\n<table><tbody>\n"
      entry.list_of_timing_rows.each do |row|
        io << "<tr><th>" << escape(row.what) << "</th><td><code>" << row.token << "</code></td><td>" << escape(row.value) << "</td></tr>\n"
      end
      io << "</tbody></table>\n"
      fallback = entry.linux_fallback
      io << "<h2>Behavior</h2>\n<table><tbody>\n"
      rows = [
        {"States", entry.states},
        {"Reduce Motion", entry.reduced_motion},
        {"Where it runs", entry.where_it_runs || (entry.runs_on_render_server? ? "Render server (Core Animation) and the compositor: no main-thread work per frame." : "Main thread.")},
        {"macOS and iOS", entry.native},
        {"Linux (native)", "Static look: #{fallback.static_look}. Once a GTK renderer exists: #{fallback.gtk_technique}."},
        {"Android and watchOS", "The static look."},
        {"Web only", entry.web_only},
      ]
      if replacement = entry.modern_replacement
        rows << {"Modern replacement", replacement}
      end
      rows.each { |label, text| io << "<tr><th>" << escape(label) << "</th><td>" << escape(text) << "</td></tr>\n" }
      io << "</tbody></table>\n"
      io << "<h2>Gate numbers</h2>\n"
      if measured_effect = measured.pages[entry.slug]?
        io << "<p class=\"prose\">Measured " << escape(measured_effect.measured_on) << ".</p>\n"
        io << "<table><thead><tr><th>Gate</th><th>Limit</th><th>Web</th><th>macOS</th></tr></thead><tbody>\n"
        measured_effect.list_of_gates.each do |gate|
          io << "<tr><td>" << escape(gate.gate) << "</td><td>" << escape(gate.limit) << "</td><td>" << escape(gate.web) << "</td><td>" << escape(gate.macos) << "</td></tr>\n"
        end
        io << "</tbody></table>\n"
      else
        io << "<p class=\"prose\">Not measured yet.</p>\n"
      end
      io << "</main>\n"
      io << REPLAY_SCRIPT << "\n" if entry.list_of_demos.any?(&.note.includes?("data-replay"))
      io << "<script type=\"module\" src=\"../../../../public/js/ap-controls.js\"></script>\n</body>\n</html>\n"
    end
  end

  # Every page, by file name.
  def self.pages : Hash(String, String)
    entries = list_of_entries
    measured = MeasuredFile.load
    entries.to_h { |entry| {"#{entry.slug}.html", page(entry, entries, measured)} }
  end
end
