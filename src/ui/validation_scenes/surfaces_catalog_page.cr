# The web catalog pages of the surfaces wave (BUILD_PLAN C5): one page per
# effect, each the `SurfacesScene` section rendered by the web renderer, the
# web-only extras, and the catalog entry (timing, Reduce Motion, web-only
# part, how each platform draws it, the Linux look and the gate numbers).
# `scripts/regenerate_surfaces_catalog.cr` writes them to
# `docs/web-design-system/catalog/effects/`.

require "json"
require "html"
require "./surfaces_scene"
require "../../asset_pipeline/images/face_crop_manifest"
require "../../components"

module UI
  module ValidationScenes
    # Builds the surfaces wave's catalog pages.
    module SurfacesCatalogPage
      OUTPUT_DIRECTORY = "docs/web-design-system/catalog/effects"
      # The portrait, relative to a page in OUTPUT_DIRECTORY.
      PORTRAIT_URL = "../../../../spec/fixtures/images/avatar_portrait.jpg"
      # The face crops a Mac found for the fixtures (scripts/find_face_crops.cr).
      FACE_CROPS_PATH = "spec/fixtures/images/face_crops.json"
      # The gate numbers from one tap-latency lane run, when one is recorded.
      # `scripts/write_surfaces_measured.rb` writes it from the lane log and
      # documents its format.
      MEASURED_PATH = "docs/web-design-system/catalog/effects/surfaces-measured.json"

      # A gate's status in the lane log's Status column.
      enum GateStatus
        Pass         # "PASS"
        KnownFailure # "KNOWN FAIL": on the known-failures list, within its allowance
        NowPasses    # "NOW PASSES": on the known-failures list, passed this run
        Pardoned     # "PARDONED": one event over, passed on the re-run
        Fail         # "FAIL"
      end

      # One measured gate, as `surfaces-measured.json` stores it.
      struct MeasuredGate
        include JSON::Serializable

        getter gate : String
        getter value : String
        getter limit : String
        # The known-failure baseline, nil when the gate has none.
        getter baseline : String?
        # The ceiling a known failure may reach, nil when the gate has none.
        getter allowed : String?
        getter status : GateStatus

        def initialize(@gate, @value, @limit, @status, @baseline = nil, @allowed = nil)
        end

        def passed? : Bool
          status.pass? || status.now_passes? || status.pardoned?
        end
      end

      # The measured gates of one effect: its row on the 40-row screen and
      # its `_120` row on the 120-row screen.
      struct MeasuredRow
        include JSON::Serializable

        getter list_of_gates : Array(MeasuredGate)
        getter list_of_gates_120 : Array(MeasuredGate)

        def initialize(@list_of_gates, @list_of_gates_120)
        end
      end

      # A gate the lane run crossed.
      struct CrossedGate
        include JSON::Serializable

        getter row : String
        getter gate : String
        getter detail : String

        def initialize(@row, @gate, @detail)
        end
      end

      # The row the effect rows are measured beside: the plain press row of
      # the same 40-row screen, with its known failures.
      struct PlainRow
        include JSON::Serializable

        getter row : String
        getter list_of_gates : Array(MeasuredGate)

        def initialize(@row, @list_of_gates)
        end
      end

      # One lane run, as `surfaces-measured.json` stores it.
      struct MeasuredRun
        include JSON::Serializable

        getter commit : String
        getter runner : String
        getter lane_result : String
        # The log excerpt committed beside the JSON, relative to it.
        getter excerpt : String
        getter list_of_crossed_gates : Array(CrossedGate)
        getter plain_row : PlainRow
        getter rows : Hash(String, MeasuredRow)

        def initialize(@commit, @runner, @lane_result, @excerpt, @list_of_crossed_gates, @plain_row, @rows)
        end
      end

      # One catalog entry: the facts the page prints beside the demo.
      record Entry,
        file_name : String,
        section_id : String,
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
          "08-61-frosted-material.html", "effect-08-frosted-material", "effect_08_frosted_material",
          "Frosted material",
          "Rows 08 (Android 17 blur) and 61 (Apple-like glass) share one material layer: `UI::Effects::FrostedMaterial`, which `UI::GlassBackground` also draws with.",
          "Fades in with its view over duration-fast (150 ms) on ease-out. No other motion; it changes with no control state.",
          "The 100 ms cross-fade. Reduced transparency: a solid panel fill with no blur.",
          "The blur radius, saturation and brightness numbers (design guide, section 5). Apple platforms draw their fixed system materials.",
          "macOS: NSGlassEffectView (Liquid Glass) on macOS 26, NSVisualEffectView before or with native_material: :frosted. iOS: UIVisualEffectView with UIGlassEffect on iOS 26, UIBlurEffect before. The window server composites it.",
          "A translucent solid fill in the panel color with the same 1 px edge; GTK CSS has no backdrop-filter.",
          %(<section class="extras"><h2>Web: over a photo</h2><div class="photo-stage" style="background-image: url('#{PORTRAIT_URL}')"><div class="ap-glass-demo" data-ap-effect="frosted-material" style="--ap-frost-blur: var(--ap-material-blur-ultra-thin); --ap-frost-saturate: var(--ap-material-saturation-ultra-thin); --ap-frost-brightness: var(--ap-material-brightness-ultra-thin); --ap-frost-fill: var(--ap-material-opacity-ultra-thin); --ap-frost-edge-width: 1px">Ultra thin, the row 61 recipe</div></div></section>)),
        Entry.new(
          "14-57-squircle-corners.html", "effect-14-squircle-corners", "effect_14_squircle_corners",
          "Squircle corners",
          "Rows 14 (superellipse) and 57 (squircle) are one shape token: `UI::DesignTokens::Tokens#corner_shape`, squircle by default, overridden per view with `UI::View#corner_shape`.",
          "Static: the shape has no motion. A corner radius that animates keeps its curve.",
          "Nothing changes: there is no motion to reduce.",
          "The superellipse(n), scoop, bevel and notch keywords of corner-shape. Browsers without corner-shape draw the plain border-radius.",
          "CALayer.cornerCurve = .continuous on every layer a view rounds; SwiftUI RoundedRectangle(style: .continuous) in the facades. Circles and capsules stay circular.",
          "Circular border-radius; a continuous corner needs a custom GskPath in a GTK snapshot.",
          %(<section class="extras"><h2>Web only: other corner-shape keywords</h2><div class="corner-row">) +
          %w[round squircle superellipse(4) bevel scoop notch].map { |keyword| %(<figure><div class="corner-demo" style="corner-shape: #{keyword}"></div><figcaption>#{keyword}</figcaption></figure>) }.join +
          %(</div></section>)),
        Entry.new(
          "43-background-patterns.html", "effect-43-background-patterns", "effect_43_background_patterns",
          "Background patterns",
          "`UI::Effects::BackgroundPattern` draws graph paper, dots, stripes or a checkerboard behind a view's content; the same looks ship as the ap-bg-grid, ap-bg-dots, ap-bg-stripes and ap-bg-checkerboard utility classes.",
          "Static: no motion, so nothing runs per frame once the tile is drawn.",
          "Nothing changes: the pattern is its own static look.",
          "None: every pattern has a native tile.",
          "One tile described once with Core Graphics and repeated by a pattern color on a layer behind the content.",
          "GTK CSS repeating gradients with background-size; the checkerboard as two linear gradients, since GTK CSS has no conic gradient.",
          %(<section class="extras"><h2>Utility classes</h2><div class="pattern-row">) +
          %w[grid dots stripes checkerboard].map { |name| %(<figure><div class="pattern-demo ap-bg-#{name}"></div><figcaption>ap-bg-#{name}</figcaption></figure>) }.join +
          %(</div></section>)),
        Entry.new(
          "45-face-crop-avatar.html", "effect-45-face-crop-avatar", "effect_45_face_crop_avatar",
          "Face-aware avatar",
          "`UI::Avatar` cuts a photo to a circle around the face in it. The square comes from `AssetPipeline::Images::FaceCrop`, the same math on every platform; no hosted image service.",
          "The initials show at once; once the photo has loaded it fades in over duration-fast (150 ms) on ease-out, already cropped, so the crop never jumps (on the web, ap-controls.js holds it until it loads).",
          "The 100 ms cross-fade.",
          "None. The web shows the crop a Mac found ahead of time (scripts/find_face_crops.cr writes face_crops.json).",
          "Apple Vision (VNDetectFaceRectanglesRequest) on a ui-work worker; decoding and detection refuse the main thread. The crop is kept per photo, so each photo is detected once.",
          "The center square: GTK has no face detector. AdwAvatar or border-radius: 50% draws the circle.",
          ""),
      ]

      # Every page, as {file name, HTML}.
      def self.pages(root : String) : Array(Tuple(String, String))
        manifest = AssetPipeline::Images::FaceCropManifest.read(File.join(root, FACE_CROPS_PATH))
        scene = SurfacesScene.new(PORTRAIT_URL, manifest.crop_for("avatar_portrait.jpg"))
        run = read_measured(File.join(root, MEASURED_PATH))
        LIST_OF_ENTRIES.map { |entry| {entry.file_name, page_html(entry, scene, run)} }
      end

      private def self.read_measured(path : String) : MeasuredRun?
        MeasuredRun.from_json(File.read(path)) if File.exists?(path)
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
        .gates-pending, .gates-note { font-size: 14px; color: var(--ap-color-text-secondary); max-width: 70ch; }
        .extras { margin-top: 32px; }
        .extras h2 { font-size: 15px; margin: 0 0 12px; }
        .photo-stage { height: 220px; border-radius: 16px; background-size: cover; background-position: center; display: grid; place-items: center; }
        .ap-glass-demo { padding: 18px 24px; border-radius: 18px; corner-shape: var(--ap-corner-shape); font-weight: 600; }
        .corner-row, .pattern-row { display: flex; flex-wrap: wrap; gap: 20px; }
        .corner-row figure, .pattern-row figure { margin: 0; text-align: center; font-size: 12px; }
        .corner-demo { width: 96px; height: 96px; border-radius: 30px; background: oklch(0.6 0.17 270); }
        .pattern-demo { width: 120px; height: 96px; border-radius: 12px; border: 1px solid color-mix(in oklch, currentColor 20%, transparent); }
        CSS

      private def self.page_html(entry : Entry, scene : SurfacesScene, run : MeasuredRun?) : String
        renderer = UI::Web::Renderer.new
        demo_html = renderer.render(scene.section(entry.section_id))
        String.build do |io|
          io << "<!doctype html>\n<html lang=\"en\">\n<head>\n"
          io << %(<meta charset="utf-8">\n<meta name="viewport" content="width=device-width, initial-scale=1">\n)
          io << "<title>" << HTML.escape(entry.title) << "</title>\n"
          io << renderer.inject_theme_css
          io << "<style>\n" << PAGE_CSS << "</style>\n"
          # The design-system runtime: it fades the avatar photo in on load.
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
          io << gate_tables(entry, run)
          io << "</div>\n</div>\n"
          io << entry.web_extras << "\n" unless entry.web_extras.empty?
          io << "</main>\n</body>\n</html>\n"
        end
      end

      # The effect's gate tables (40-row and 120-row screens) from *run*, or
      # a note that its lane row has not been recorded.
      def self.gate_tables(entry : Entry, run : MeasuredRun?) : String
        pending = %(<p class="gates-pending">Gate numbers: the <code>#{entry.lane_row}</code> lane row on m4-mini-01 has not been recorded yet.</p>\n)
        return pending unless run
        measured = run.rows[entry.lane_row]?
        return pending unless measured
        String.build do |io|
          gate_table(io, run, "40-row screen: #{run_source(entry, run)}", "40-row", measured.list_of_gates)
          gate_table(io, run, "120-row screen (#{entry.lane_row}_120), same run", "120-row", measured.list_of_gates_120)
        end
      end

      # Where the numbers come from: the run, its verdict and the excerpt.
      private def self.run_source(entry : Entry, run : MeasuredRun) : String
        lane_rows = LIST_OF_ENTRIES.flat_map { |each_entry| [each_entry.lane_row, "#{each_entry.lane_row}_120"] }
        crossed = run.list_of_crossed_gates
        source = "lane run of commit #{HTML.escape(run.commit)} on #{HTML.escape(run.runner)} (tap-latency lane)."
        if crossed.empty?
          source += " The run passed overall."
        else
          outside = crossed.none? { |gate| lane_rows.includes?(gate.row) } ? " outside C5" : ""
          count = crossed.size == 1 ? "one gate" : "#{crossed.size} gates"
          names = crossed.map { |gate| "#{HTML.escape(gate.row)} / #{HTML.escape(gate.gate)}, #{HTML.escape(gate.detail)}" }.join("; ")
          source += " The run failed overall on #{count}#{outside}: #{names}."
        end
        excerpt = HTML.escape(run.excerpt)
        source + %( Log excerpt: <a href="#{excerpt}">#{excerpt}</a>.)
      end

      private def self.gate_table(io : IO, run : MeasuredRun, caption : String, screen : String, list_of_gates : Array(MeasuredGate)) : Nil
        io << %(<table class="gates"><caption>#{caption}</caption>\n<tr><th>Gate</th><th>Measured</th><th>Limit</th><th>Result</th></tr>\n)
        list_of_gates.each do |gate|
          io << "<tr><td>" << HTML.escape(gate_label(gate.gate, screen)) << "</td><td>" << HTML.escape(gate.value)
          io << "</td><td>" << HTML.escape(gate.limit) << "</td><td>" << HTML.escape(gate_result(gate)) << "</td></tr>\n"
        end
        io << "</table>\n"
        known_failures = list_of_gates.select(&.status.known_failure?)
        if known_failures.empty?
          failed = list_of_gates.count { |gate| !gate.passed? }
          io << %(<p class="gates-note">) << (failed.zero? ? "Every gate passed." : "#{failed} of #{list_of_gates.size} gates failed.") << "</p>\n"
        end
        known_failures.each { |gate| io << %(<p class="gates-note">) << HTML.escape(known_failure_note(gate, screen, run.plain_row)) << "</p>\n" }
      end

      # The gate's name in words; the lane prints a few as their keys.
      private def self.gate_label(gate : String, screen : String) : String
        gate == "first_mount_ms" ? "first mount of the #{screen} screen (ms)" : gate
      end

      private def self.gate_result(gate : MeasuredGate) : String
        case gate.status
        when .known_failure? then "known failure (baseline #{gate.baseline || "none"}, allowed #{gate.allowed || "none"})"
        when .now_passes?    then "pass (on the known-failures list)"
        when .pardoned?      then "pardoned (one event over, passed on the re-run)"
        when .fail?          then "fail"
        else                      "pass"
        end
      end

      # Why a known failure is the screen's, not the effect's: the plain row
      # of the same screen fails the same gate.
      private def self.known_failure_note(gate : MeasuredGate, screen : String, plain_row : PlainRow) : String
        subject = gate.gate == "first_mount_ms" ? "First mount" : gate.gate
        unit = gate.gate.ends_with?("_ms") ? " ms" : ""
        held = "the effect is held at its baseline of #{gate.baseline}#{unit} (allowed #{gate.allowed})."
        if plain_gate = plain_row.list_of_gates.find { |each_gate| each_gate.gate == gate.gate }
          "#{subject} is a known failure of the #{screen} screen itself (the plain #{plain_row.row} row measures #{plain_gate.value}#{unit}); #{held}"
        else
          "#{subject} is on the lane's known-failures list; #{held}"
        end
      end

      # Escapes *text* and turns `backticked` runs into code spans.
      private def self.code_spans(text : String) : String
        HTML.escape(text).gsub(/`([^`]+)`/) { "<code>#{$1}</code>" }
      end
    end
  end
end
