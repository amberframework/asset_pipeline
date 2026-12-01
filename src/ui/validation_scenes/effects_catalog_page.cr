# The web catalog page for the effect library's layout utilities (BUILD_PLAN
# wave C2): `UI::ValidationScenes::EffectsScene.layout_utilities` rendered by
# the web renderer, plus the utility classes that have no `UI::View` form.
# `scripts/regenerate_effects_catalog.cr` writes it to
# `docs/web-design-system/catalog/layout-utilities.html`.

require "./effects_scene"
require "../../components"

module UI
  module ValidationScenes
    # Builds the layout utilities catalog page.
    module EffectsCatalogPage
      # Where the committed page lives, relative to the repository root.
      LAYOUT_UTILITIES_PATH = "docs/web-design-system/catalog/layout-utilities.html"

      # The utility classes the page's web-only demos use.
      LIST_OF_DEMO_UTILITY_CLASSES = %w[
        grid place-items-center line-clamp-2 aspect-video scrollbar-gutter-stable
        pointer-events-none select-none whitespace-pre-wrap whitespace-collapse-preserve
        list-simp-chinese-formal
      ]

      # The page's own layout: cards side by side with room to breathe.
      PAGE_CSS = <<-CSS
        body { margin: 0; font-family: var(--ap-font-sans); background: var(--ap-color-surface-canvas); color: var(--ap-color-text-primary); }
        .catalog { width: min(100%, 75vw); margin: 0 auto; padding: 24px 0 48px; }
        @media (max-width: 720px) { .catalog { width: auto; padding: 16px; } }
        .catalog h1 { font-size: 22px; margin: 0 0 4px; }
        .catalog > p { margin: 0 0 16px; color: var(--ap-color-text-secondary); max-width: 70ch; }
        .catalog-web-only { display: grid; grid-template-columns: repeat(auto-fit, minmax(280px, 1fr)); gap: 16px; margin-top: 24px; }
        .catalog-web-only section { border: 1px solid color-mix(in oklch, currentColor 25%, transparent); border-radius: 12px; padding: 16px; }
        .catalog-web-only h2 { font-size: 15px; margin: 0 0 8px; }
        .catalog-demo-box { background: color-mix(in oklch, var(--ap-color-brand-primary) 18%, transparent); border-radius: 8px; min-height: 96px; }
        .catalog-scroll { height: 96px; overflow-y: auto; }
        CSS

      # The complete HTML document.
      def self.layout_utilities_html : String
        renderer = UI::Web::Renderer.new
        scene_html = renderer.render(EffectsScene.layout_utilities)
        utility_css = demo_utility_css

        String.build do |io|
          io << "<!doctype html>\n<html lang=\"en\">\n<head>\n"
          io << %(<meta charset="utf-8">\n<meta name="viewport" content="width=device-width, initial-scale=1">\n)
          io << "<title>Layout utilities</title>\n"
          io << renderer.inject_theme_css
          io << "<style>\n" << utility_css << "\n" << PAGE_CSS << "</style>\n"
          io << "</head>\n<body>\n<main class=\"catalog\">\n"
          io << "<h1>Layout utilities</h1>\n"
          io << "<p>Effect library wave C2. Each card below is the same Crystal view tree the macOS capture renders. "
          io << "None of these utilities moves, so none has a timing or a Reduce Motion form.</p>\n"
          io << scene_html << "\n"
          io << web_only_sections
          io << "</main>\n</body>\n</html>\n"
        end
      end

      # The `@layer utilities` block for the demo classes alone, so the page
      # does not depend on which components happen to be loaded.
      private def self.demo_utility_css : String
        stylesheet = Components::CSS::Engine::Generator.new(Components::CSS::Config.new).generate_for_classes(LIST_OF_DEMO_UTILITY_CLASSES)
        start = stylesheet.index("@layer utilities") || raise "the generator wrote no utilities layer"
        stylesheet[start..]
      end

      private def self.web_only_sections : String
        <<-HTML
          <div class="catalog-web-only" id="web-utility-classes">
          <section id="67-center-two-lines"><h2>67 · grid place-items-center</h2><div class="catalog-demo-box grid place-items-center"><span>Centered</span></div></section>
          <section id="35-line-clamp"><h2>35 · line-clamp-2</h2><p class="line-clamp-2">Field notes from the grain: every board remembers the tree it came from, the season it was cut and the hands that planed it smooth, long after the shop has closed for the night.</p></section>
          <section id="13-stop-loading-jumps"><h2>13 · aspect-video</h2><div class="catalog-demo-box aspect-video"></div></section>
          <section id="20-scrollbar-layout-shift"><h2>20 · scrollbar-gutter-stable</h2><div class="catalog-scroll scrollbar-gutter-stable"><p>The gutter is reserved, so this text does not move when the list grows long enough to scroll.</p></div></section>
          <section id="46-pointer-events-none"><h2>46 · pointer-events-none</h2><div style="position: relative; display: inline-block; margin-top: 16px"><button type="button" class="am-button">Buy now</button><span class="pointer-events-none" style="position: absolute; top: -12px; right: -40px; font-size: 10px; font-weight: bold; padding: 2px 6px; border-radius: 4px; background: rgb(242 140 38 / 0.9)">Special offer</span></div></section>
          <section id="07-no-copy-text"><h2>07 · select-none</h2><div class="select-none" data-ap-drag-handle>Drag handle: this text does not select</div></section>
          <section id="44-white-space-collapse"><h2>44 · whitespace-collapse-preserve</h2><div class="whitespace-pre-wrap whitespace-collapse-preserve">Name:     Ada
          Role:     Admin</div></section>
          <section id="52-chinese-formal-numerals"><h2>52 · list-simp-chinese-formal</h2><ol class="list-simp-chinese-formal" style="padding-left: 3em"><li>Rice</li><li>Tea</li><li>Soy sauce</li><li>Ginger</li></ol></section>
          <section id="38-css-scope"><h2>38 · component_css scope:</h2><p>A component registered with <code>scope: ".user-card"</code> ships its rules as <code>@scope (.user-card) { … }</code>.</p></section>
          <section id="28-main-image-load-priority"><h2>28 · load_priority High</h2><p>The hero renders as <code>&lt;img fetchpriority="high" loading="eager"&gt;</code>; other images keep the browser's default.</p></section>
          </div>

          HTML
      end
    end
  end
end
