# The web catalog pages of the scroll and grid layout wave (BUILD_PLAN C7):
# one page per row, each the `ScrollLayoutScene` section rendered by the web
# renderer, the web-only extras, and the catalog entry (timing, Reduce
# Motion, web-only part, how each platform does it, the Linux look and the
# gate numbers). `scripts/regenerate_scroll_layout_catalog.cr` writes them
# to `docs/web-design-system/catalog/effects/`.

require "json"
require "html"
require "./scroll_layout_scene"
require "../../components"

module UI
  module ValidationScenes
    # Builds the scroll and grid layout wave's catalog pages.
    module ScrollLayoutCatalogPage
      OUTPUT_DIRECTORY = "docs/web-design-system/catalog/effects"
      # The gate numbers recorded for the wave: the web lane's result and
      # the macOS lane rows (`scripts/write_scroll_layout_measured.rb`).
      MEASURED_PATH = "docs/web-design-system/catalog/effects/scroll-layout-measured.json"

      # One recorded gate: its name, measured value, limit and verdict.
      struct MeasuredGate
        include JSON::Serializable

        getter gate : String
        getter value : String
        getter limit : String
        getter? passed : Bool

        def initialize(@gate, @value, @limit, @passed)
        end
      end

      # The gates recorded for one row, from one named run.
      struct MeasuredRow
        include JSON::Serializable

        # Where the numbers come from (lane, commit, machine).
        getter source : String
        getter list_of_gates : Array(MeasuredGate)

        def initialize(@source, @list_of_gates)
        end
      end

      # The recorded numbers, by section id, for the web lane and the
      # macOS tap-latency lane.
      struct MeasuredFile
        include JSON::Serializable

        getter web : Hash(String, MeasuredRow) = {} of String => MeasuredRow
        getter macos : Hash(String, Array(MeasuredRow)) = {} of String => Array(MeasuredRow)

        def initialize(@web, @macos)
        end
      end

      # One catalog entry: the facts the page prints beside the demo.
      record Entry,
        file_name : String,
        section_id : String,
        # The tap-latency lane row, or "" when the row has none.
        lane_row : String,
        title : String,
        summary : String,
        timing : String,
        reduced_motion : String,
        web_only : String,
        apple : String,
        linux : String,
        web_extras : String

      LIST_OF_ENTRIES = [
        Entry.new(
          "03-masonry-grid.html", "effect-03-masonry", "effect_03_masonry",
          "Masonry grid",
          "`UI::Grid#packing = UI::GridPacking::Masonry` flows the cells in order into the shortest column, so cards of different heights pack upward with no gaps.",
          "Static: the layout has no motion. Placement runs when the cells or the width change, never per frame.",
          "Nothing changes: there is no motion to reduce.",
          "The `grid-template-rows: masonry` keyword (and `display: grid-lanes`, the newer proposal) is still settling; browsers without it get multi-column flow, which packs the same cards top to bottom in each column.",
          "A SwiftUI `Layout` in the grid facade that places each cell in the shortest column (`UI::MasonryPlacement`, the same rule in Crystal). Core Animation moves cells when the layout changes.",
          "A custom GtkLayoutManager with the same shortest-column rule; until a GTK renderer exists, a GtkFlowBox with rows lined up to the tallest cell.",
          ""),
        Entry.new(
          "25-collapsing-header.html", "effect-25-collapsing-header", "effect_25_collapsing_header",
          "Collapsing header",
          "`UI::ScrollView#collapsing_header = UI::CollapsingHeader.new(\"Inbox\")` puts a large title above the content that shrinks to a compact bar as it scrolls, tied to the scroll position.",
          "Follows the scroll directly: scrolled 88 pt (the height it loses), the bar is compact; scrolling back grows it. No timed motion, so no token applies; the title shrinks by a scale transform (32 to 22 pt) and the tint fades in by opacity.",
          "Unchanged: the header moves only while the person scrolls, which Reduce Motion leaves alone.",
          "`animation-timeline: scroll()` runs the title scale and tint on the compositor (Chrome 115+, Safari 26). Elsewhere ap-controls.js writes the progress once per frame from a passive scroll listener.",
          "macOS: one bounds-changed observer on the clip view sets the bar's height, the title's layer scale and the tint's opacity in one transaction, on the main thread, so the row ships behind the per-frame gate. iOS: the same header from scrollViewDidScroll.",
          "libadwaita AdwHeaderBar in an AdwToolbarView; a custom collapse reads the GtkAdjustment value-changed signal. Until a GTK renderer exists: the compact bar, static.",
          ""),
        Entry.new(
          "39-scroll-snap.html", "effect-39-scroll-snap", "effect_39_scroll_snap",
          "Scroll snap",
          "`UI::ScrollView#snap` makes each child of the content a resting point: `Mandatory` always rests on one, `Proximity` only when the scroll stops near one.",
          "The browser runs the snap on the web. Natively the settle is an additive spring-snappy spring (response 0.3 s, damping 0.85, settled in about 418 ms) on the render server; the deceleration before it is the system's own.",
          "Natively the settle lands in one step; the web follows the browser's own reduced-motion scrolling.",
          "The web's proximity distance is the browser's choice; natively it is 30 % of the viewport (`UI::SCROLL_SNAP_PROXIMITY_FRACTION`).",
          "macOS: when a live scroll ends (after any momentum), the scroll position moves at once to the target from `UI::ScrollSnapTarget`, and an additive Core Animation spring on the document view's layer (spring-snappy) carries the content there on the render server; under Reduce Motion it lands in one step. iOS: scrollViewWillEndDragging sets the target offset, and the system decelerates to it.",
          "AdwCarousel for paged (mandatory) snapping; custom snapping animates the GtkAdjustment to the nearest point at the end of a scroll. Until a GTK renderer exists: free scrolling.",
          ""),
        Entry.new(
          "54-css-math.html", "effect-54-css-math", "",
          "Palette cycle and snapped fluid padding",
          "CSS `mod()` cycles twelve tiles through six hues and `round()` snaps fluid padding to 2 px. The fluid steps are tokens (`--ap-space-fluid-sm` to `-xl`, `UI::DesignTokens::Tokens#fluid_spacing`); `UI::LayoutMath` does the same math in Crystal.",
          "Static: no motion.",
          "Nothing changes: there is no motion to reduce.",
          "`round()` and `mod()` themselves; browsers without them keep the unrounded padding, and the hue angle wraps on its own.",
          "Computed at layout time in compiled code (`UI::LayoutMath.round_to_step`, `cycle_index`, `hsl_color`, `FluidStep#points`); Core Animation already snaps layer edges to device pixels.",
          "The same math in the generated code: GTK CSS has `calc()` only.",
          %(<section class="extras"><h2>Web: the utility classes</h2><div class="cycle-row">) +
          (0...12).map { |index| %(<div class="ap-cycle-hue ap-p-fluid-sm cycle-tile" style="--i: #{index}">#{index + 1}</div>) }.join +
          %(</div><p class="extras-note"><code>.ap-cycle-hue</code> with <code>--i</code>, padded by <code>.ap-p-fluid-sm</code>. Resize the window: the padding steps in 2 px increments.</p>) +
          %(<div class="ap-p-fluid-lg fluid-demo" data-fluid-demo>Padding: <code>--ap-space-fluid-lg</code>, <code>round(calc(1rem + 3vw), 0.125rem)</code></div></section>)),
        Entry.new(
          "69-scroll-padding.html", "effect-69-scroll-padding", "effect_69_scroll_padding",
          "Scroll padding",
          "`UI::ScrollView#scroll_padding` moves the snap point in from the viewport's edge: each panel of this carousel rests 10 pt from the leading edge, so a sliver of the one before stays visible.",
          "As scroll snap: the browser on the web, spring-snappy natively.",
          "As scroll snap.",
          "None: the padding is part of the native snap rule.",
          "The padding enters `UI::ScrollSnapTarget`, which picks the resting offset; the content's own layout does not move.",
          "AdwCarousel with margins on its pages; until a GTK renderer exists, free scrolling.",
          ""),
      ]

      # Every page, as {file name, HTML}.
      def self.pages(root : String) : Array(Tuple(String, String))
        scene = ScrollLayoutScene.new
        measured = read_measured(File.join(root, MEASURED_PATH))
        LIST_OF_ENTRIES.map { |entry| {entry.file_name, page_html(entry, scene, measured)} }
      end

      private def self.read_measured(path : String) : MeasuredFile?
        MeasuredFile.from_json(File.read(path)) if File.exists?(path)
      end

      # The design-system runtime, from the pages' folder.
      RUNTIME_URL = "../../../../public/js/ap-controls.js"

      PAGE_CSS = <<-CSS
        body { margin: 0; font-family: var(--ap-font-sans); background: var(--ap-color-surface-canvas); color: var(--ap-color-text-primary); }
        .catalog { width: min(100%, 75vw); margin: 0 auto; padding: 24px 0 48px; }
        @media (max-width: 720px) { .catalog { width: auto; padding: 16px; } }
        .catalog h1 { font-size: 22px; margin: 0 0 4px; }
        .catalog .summary { margin: 0 0 20px; color: var(--ap-color-text-secondary); max-width: 70ch; }
        .layout { display: grid; grid-template-columns: minmax(0, 1fr) minmax(280px, 0.8fr); gap: 32px; align-items: start; }
        @media (max-width: 960px) { .layout { grid-template-columns: 1fr; } }
        .demo { padding: 24px; border: 1px solid color-mix(in oklch, currentColor 18%, transparent); border-radius: 16px; corner-shape: var(--ap-corner-shape); overflow-x: auto; }
        .facts { margin: 0; display: grid; grid-template-columns: max-content 1fr; gap: 8px 16px; font-size: 14px; }
        .facts dt { font-weight: 600; }
        .facts dd { margin: 0; max-width: 70ch; color: var(--ap-color-text-secondary); }
        .gates { width: 100%; border-collapse: collapse; font-size: 13px; margin-top: 16px; }
        .gates th, .gates td { text-align: left; padding: 4px 8px; border-bottom: 1px solid color-mix(in oklch, currentColor 14%, transparent); }
        .gates caption { text-align: left; font-weight: 600; padding: 4px 8px; }
        .gates-pending { font-size: 14px; color: var(--ap-color-text-secondary); max-width: 70ch; }
        .extras { margin-top: 32px; }
        .extras h2 { font-size: 15px; margin: 0 0 12px; }
        .extras-note { font-size: 14px; color: var(--ap-color-text-secondary); max-width: 70ch; }
        .cycle-row { display: flex; flex-wrap: wrap; gap: 8px; }
        .cycle-tile { color: #fff; font-weight: 600; font-size: 13px; border-radius: 8px; }
        .fluid-demo { margin-top: 16px; border: 1px dashed color-mix(in oklch, currentColor 30%, transparent); border-radius: 12px; }
        CSS

      private def self.page_html(entry : Entry, scene : ScrollLayoutScene, measured : MeasuredFile?) : String
        renderer = UI::Web::Renderer.new
        demo_html = renderer.render(scene.section(entry.section_id))
        String.build do |io|
          io << "<!doctype html>\n<html lang=\"en\">\n<head>\n"
          io << %(<meta charset="utf-8">\n<meta name="viewport" content="width=device-width, initial-scale=1">\n)
          io << "<title>" << HTML.escape(entry.title) << "</title>\n"
          io << renderer.inject_theme_css
          io << "<style>\n" << PAGE_CSS << "</style>\n"
          # The design-system runtime: the collapsing header's fallback.
          io << %(<script type="module" src="#{RUNTIME_URL}"></script>\n)
          io << "</head>\n<body>\n<main class=\"catalog\" id=\"" << entry.section_id << "\">\n"
          io << "<h1>" << HTML.escape(entry.title) << "</h1>\n"
          io << "<p class=\"summary\">" << code_spans(entry.summary) << "</p>\n"
          io << "<div class=\"layout\">\n<div class=\"demo\">\n" << demo_html << "\n</div>\n"
          io << "<div>\n<dl class=\"facts\">\n"
          {"Timing" => entry.timing, "Reduce Motion" => entry.reduced_motion, "Web only" => entry.web_only,
           "macOS and iOS" => entry.apple, "Linux" => entry.linux}.each do |term, text|
            io << "<dt>" << term << "</dt><dd>" << code_spans(text) << "</dd>\n"
          end
          io << "</dl>\n"
          io << gate_tables(entry, measured)
          io << "</div>\n</div>\n"
          io << entry.web_extras << "\n" unless entry.web_extras.empty?
          io << "</main>\n</body>\n</html>\n"
        end
      end

      # The entry's gate tables: the web lane, then each macOS lane row.
      def self.gate_tables(entry : Entry, measured : MeasuredFile?) : String
        String.build do |io|
          io << "<h2 class=\"gates-pending\">Gate numbers</h2>\n"
          web = measured.try(&.web[entry.section_id]?)
          list_of_rows = measured.try(&.macos[entry.section_id]?) || [] of MeasuredRow
          if web
            gate_table(io, "Web: #{web.source}", web.list_of_gates)
          else
            io << %(<p class="gates-pending">Web: the scroll layout web lane has not been recorded yet.</p>\n)
          end
          if entry.lane_row.empty?
            io << %(<p class="gates-pending">macOS: layout-time math with no motion and no per-frame work, so this row has no tap-latency lane row.</p>\n)
          elsif list_of_rows.empty?
            io << %(<p class="gates-pending">macOS: the <code>#{entry.lane_row}</code> lane row has not been recorded yet.</p>\n)
          end
          list_of_rows.each { |row| gate_table(io, "macOS: #{row.source}", row.list_of_gates) }
        end
      end

      private def self.gate_table(io : IO, caption : String, list_of_gates : Array(MeasuredGate)) : Nil
        io << %(<table class="gates"><caption>#{HTML.escape(caption)}</caption>\n<tr><th>Gate</th><th>Measured</th><th>Limit</th><th>Result</th></tr>\n)
        list_of_gates.each do |gate|
          io << "<tr><td>" << HTML.escape(gate.gate) << "</td><td>" << HTML.escape(gate.value)
          io << "</td><td>" << HTML.escape(gate.limit) << "</td><td>" << (gate.passed? ? "pass" : "fail") << "</td></tr>\n"
        end
        io << "</table>\n"
      end

      # Escapes *text* and turns `backticked` runs into code spans.
      private def self.code_spans(text : String) : String
        HTML.escape(text).gsub(/`([^`]+)`/) { "<code>#{$1}</code>" }
      end
    end
  end
end
