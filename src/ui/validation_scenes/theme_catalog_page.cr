# The web catalog pages of the theme and color utilities wave (BUILD_PLAN
# C1): one page per build, each a live demo on the generated web tokens and
# the catalog entry (timing, Reduce Motion, web-only part, how each platform
# draws it, the Linux look and the gates). `scripts/regenerate_theme_catalog.cr`
# writes them to `docs/web-design-system/catalog/effects/`.

require "html"
require "../design_tokens"
require "../design_tokens/generators/theme_rules"

module UI
  module ValidationScenes
    # Builds the theme wave's catalog pages.
    module ThemeCatalogPage
      OUTPUT_DIRECTORY = "docs/web-design-system/catalog/effects"
      # The generated tokens, relative to a page in OUTPUT_DIRECTORY.
      TOKENS_URL = "../../../../src/ui/design_tokens/dist/web_tokens.css"

      # One catalog entry: the facts the page prints beside the demo.
      record Entry,
        file_name : String,
        effect_name : String,
        lane_row : String,
        title : String,
        summary : String,
        timing : String,
        reduced_motion : String,
        web_only : String,
        apple : String,
        linux : String

      LIST_OF_ENTRIES = [
        Entry.new(
          "10-has-state-selectors.html", "has-state", "effect_10_has_state_binding",
          ":has() state selectors",
          "A field row turns red while its input is invalid, gets the focus ring while its input has focus, and an option card highlights while its checkbox is checked. CSS reads the state from the child with `:has()`; `ap-controls.js` already writes `aria-invalid`.",
          "Border and fill ease over duration-fast (150 ms) on ease-out. The error border shows within the result window (50 ms) of `aria-invalid`.",
          "Unchanged: a color change is already a cross-fade.",
          "`:has()` itself. Native toolkits have no selectors.",
          "macOS and iOS: state is bound in code. The renderer already sets the field's error look and a checkbox's on state from the view's own state.",
          "GTK binds the same state in code (`g_object_bind_property`)."),
        Entry.new(
          "21-73-caret-color.html", "caret-color", "effect_21_caret_color",
          "Caret color",
          "Rows 21 and 73 are one build. The text caret takes the brand color (`--ap-color-caret`, the brand primary); in a field marked invalid it takes the danger color.",
          "The caret blinks on the toolkit's own timer. The color is set once; no motion of ours.",
          "Unchanged.",
          "None: every platform colors the caret.",
          "macOS: `insertionPointColor` on the field editor. iOS: `tintColor`.",
          "GTK CSS `caret-color` on `GtkEntry` and `GtkTextView`."),
        Entry.new(
          "40-color-mix-state-tints.html", "color-mix", "effect_40_color_mix_tints",
          "color-mix() state tints",
          "Every fill role gets hover, pressed and disabled tints mixed from its own color in OKLab. Hover and pressed move away from the label color, so contrast only grows; disabled moves toward the canvas.",
          "Hover in: ease-out over duration-fast (150 ms). Press in: instant (0 ms). Release: ease-out over duration-fast.",
          "Unchanged: a tint change is a cross-fade.",
          "The live `color-mix()`, which lets a brand's CSS overrides carry their tints. Native bakes the same mixes.",
          "macOS and iOS: the same mixes are computed when tokens are built and written to `APSKThemeColors` (`dangerHovered`, `dangerPressed`, ...). A system-accent fill uses the system's own rollover and pressed effects; a brand tint the app installs at runtime is mixed in OKLab at the same shares, away from its label.",
          "GTK CSS `mix()` with the same fractions."),
        Entry.new(
          "42-brand-selection.html", "brand-selection", "effect_42_brand_selection",
          "Brand text selection",
          "Selected text sits on the brand mixed into the canvas (28 %) and keeps the primary text color, so the pair stays at 4.5:1 or better.",
          "Static: drawn with the selection.",
          "Unchanged.",
          "Full foreground control on iOS, which only takes the tint.",
          "macOS: `selectedTextAttributes` when the app has a brand; with the system accent it keeps the person's own highlight color. iOS: the tint colors the highlight and handles.",
          "GTK CSS `selection { background-color; color }`."),
        Entry.new(
          "72-accent-color.html", "accent-color", "effect_72_accent_color",
          "accent-color on form controls",
          "Checkboxes, radio buttons, range sliders and progress bars take the control accent (`--ap-color-control-accent`) and keep their native keyboard, accessibility and form behavior.",
          "The browser's own control motion; we add none.",
          "Unchanged.",
          "None.",
          "macOS and iOS: the system accent by default; a brand sets the tint (`contentTintColor`, `onTintColor`, `minimumTrackTintColor`). A view's own `tint_color` still wins.",
          "libadwaita's `@accent_bg_color`, or `check:checked` and `scale highlight` in GTK CSS."),
        Entry.new(
          "74-contrast-color.html", "contrast-color", "effect_74_contrast_label",
          "Readable labels with contrast-color()",
          "Text on a fill is black or white, whichever reaches the higher WCAG contrast. The token build picks it for every palette fill; `contrast-color()` picks it in the browser for fills only known at runtime.",
          "Static: the label color follows the fill.",
          "Unchanged.",
          "`contrast-color()`, used where the browser has it; the build-time pick covers every other browser and platform.",
          "macOS and iOS: the pick is baked into `APSKThemeColors.<role>Label`. A system-accent fill takes Apple's own label color (white).",
          "libadwaita pairs `accent_bg_color` with `accent_fg_color`; the build-time pick covers the rest."),
        Entry.new(
          "76-light-dark.html", "light-dark", "effect_76_light_dark",
          "light-dark() themes",
          "Every color token is one `light-dark()` pair, so it follows the `color-scheme` of the element that uses it: the system appearance by default, `data-ap-theme` for a part of the page.",
          "Static: the page repaints on an appearance change.",
          "Unchanged.",
          "None.",
          "macOS: `NSColor(name:dynamicProvider:)`. iOS: `UIColor { traits in ... }`. Both re-resolve when the appearance changes.",
          "libadwaita's `AdwStyleManager` follows the system scheme."),
      ]

      def self.pages : Hash(String, String)
        tokens = DesignTokens::Tokens.default
        pages = {} of String => String
        LIST_OF_ENTRIES.each do |entry|
          pages[entry.file_name] = page(entry, demo_for(entry, tokens))
        end
        pages
      end

      private def self.page(entry : Entry, demo : String) : String
        String.build do |io|
          io << "<!doctype html>\n<html lang=\"en\">\n<head>\n<meta charset=\"utf-8\">\n"
          io << "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">\n"
          io << "<title>" << HTML.escape(entry.title) << "</title>\n"
          io << "<link rel=\"stylesheet\" href=\"" << TOKENS_URL << "\">\n"
          io << "<style>\n" << PAGE_CSS << "</style>\n</head>\n<body>\n<main>\n"
          io << "<h1>" << HTML.escape(entry.title) << "</h1>\n"
          io << "<p class=\"summary\">" << code_spans(entry.summary) << "</p>\n"
          io << "<section class=\"schemes\" data-ap-effect=\"" << entry.effect_name << "\">\n"
          {"light", "dark"}.each do |scheme|
            io << "<div class=\"scheme\" data-ap-theme=\"" << scheme << "\"><h2>" << scheme.capitalize << "</h2>\n" << demo << "</div>\n"
          end
          io << "</section>\n"
          io << "<dl class=\"entry\">\n"
          {
            "Timing"        => entry.timing,
            "Reduce Motion" => entry.reduced_motion,
            "Web only"      => entry.web_only,
            "macOS and iOS" => entry.apple,
            "Linux"         => entry.linux,
            "Gates"         => "Static: nothing runs per frame on any platform. Tap-latency row `#{entry.lane_row}` proves no regression on the press screen.",
          }.each do |term, text|
            io << "<dt>" << term << "</dt><dd>" << code_spans(text) << "</dd>\n"
          end
          io << "</dl>\n</main>\n</body>\n</html>\n"
        end
      end

      private def self.demo_for(entry : Entry, tokens : DesignTokens::Tokens) : String
        case entry.effect_name
        when "has-state"
          %(<label class="ap-field demo-field"><span>Email</span><input type="email" value="not-an-email" aria-invalid="true"><small class="ap-field__message">Enter an email address.</small></label>\n) +
            %(<label class="ap-field demo-field"><span>Name</span><input type="text" value="Mara Ruiz"></label>\n) +
            %(<div class="demo-row"><label class="ap-option-card demo-option"><input type="checkbox" checked> Weekly digest</label><label class="ap-option-card demo-option"><input type="checkbox"> Product news</label></div>\n)
        when "caret-color"
          %(<label class="demo-stack">Search <input type="search" value="Caret in the brand color" autofocus></label>\n) +
            %(<label class="demo-stack">Invalid field <input type="text" value="Caret in the danger color" aria-invalid="true"></label>\n) +
            %(<div class="demo-text" contenteditable="true">An editable area also takes the caret color.</div>\n)
        when "color-mix"
          String.build do |io|
            io << %(<div class="demo-grid">)
            DesignTokens::ThemeColors::FILL_ROLES.each do |role|
              io << %(<div class="demo-fill-row"><button type="button" class="ap-fill-#{role} demo-button">#{role}</button>)
              {"hovered", "pressed", "disabled"}.each do |state|
                io << %(<span class="demo-swatch" style="background: var(--ap-color-#{role}-#{state}); color: var(--ap-color-#{role}-label)">#{state}</span>)
              end
              io << %(</div>)
            end
            io << %(</div>\n)
          end
        when "brand-selection"
          %(<p class="demo-text">Select this sentence to see the selection in the brand color, with the primary text color kept for reading.</p>\n)
        when "accent-color"
          %(<div class="demo-row"><label><input type="checkbox" checked> Checkbox</label><label><input type="radio" name="r" checked> Radio</label></div>\n) +
            %(<label class="demo-stack">Range <input type="range" value="60"></label>\n) +
            %(<label class="demo-stack">Progress <progress max="100" value="45"></progress></label>\n)
        when "contrast-color"
          String.build do |io|
            io << %(<div class="demo-row">)
            {"#6b21a8" => "Violet", "#f5e050" => "Lemon", "#0f766e" => "Teal", "#fb7185" => "Coral", "#475569" => "Slate"}.each do |hex, name|
              fill = DesignTokens::Color.hex(hex)
              label = DesignTokens::ColorMath.label_color_for(fill)
              ratio = DesignTokens::ColorMath.contrast_ratio(fill, label)
              io << %(<button type="button" class="ap-fill-custom demo-chip" style="#{DesignTokens::ThemeRules.custom_fill_style(fill)}">#{name} #{ratio.round(2)}:1</button>)
            end
            io << %(</div>\n)
          end
        else
          %(<div class="demo-swatches">) +
            {"surface-canvas", "surface-panel", "text-primary", "brand-secondary", "success", "danger"}.join { |role| %(<span class="demo-swatch" style="background: var(--ap-color-#{role}); color: var(--ap-color-#{role == "text-primary" ? "surface-canvas" : "text-primary"})">#{role}</span>) } +
            %(</div>\n)
        end
      end

      private def self.code_spans(text : String) : String
        HTML.escape(text).gsub(/`([^`]+)`/) { "<code>#{$1}</code>" }
      end

      PAGE_CSS = <<-CSS
        body { margin: 0; background: var(--ap-color-surface-canvas); color: var(--ap-color-text-primary); font-family: var(--ap-font-sans); }
        main { width: min(100% - 32px, 75vw); margin: 0 auto; padding: 32px 0 64px; }
        .summary { max-width: 70ch; line-height: 1.5; }
        .schemes { display: grid; grid-template-columns: repeat(auto-fit, minmax(320px, 1fr)); gap: 16px; }
        .scheme { background: var(--ap-color-surface-canvas); color: var(--ap-color-text-primary); border: 1px solid var(--ap-color-border-subtle); border-radius: 12px; padding: 16px 20px 24px; display: grid; gap: 14px; align-content: start; }
        .scheme h2 { margin: 0; font-size: 0.875rem; color: var(--ap-color-text-secondary); }
        .demo-field { display: grid; gap: 4px; padding: 8px 10px; }
        .demo-field input { border: 0; background: transparent; color: inherit; font: inherit; outline: none; }
        .demo-row { display: flex; flex-wrap: wrap; gap: 10px; align-items: center; }
        .demo-option { padding: 10px 12px; }
        .demo-stack { display: grid; gap: 4px; }
        .demo-stack input, .demo-text { font: inherit; color: inherit; background: var(--ap-color-surface-panel); border: 1px solid var(--ap-color-border-default); border-radius: 8px; padding: 8px 10px; }
        .demo-grid { display: grid; gap: 8px; }
        .demo-fill-row { display: grid; grid-template-columns: 9rem repeat(3, 1fr); gap: 6px; }
        .demo-button, .demo-chip { border: 0; border-radius: 8px; padding: 8px 12px; font: inherit; cursor: pointer; }
        .demo-swatch { border-radius: 6px; padding: 8px; font-size: 0.8125rem; text-align: center; }
        .demo-swatches { display: grid; grid-template-columns: repeat(auto-fit, minmax(7rem, 1fr)); gap: 8px; }
        .entry { display: grid; grid-template-columns: 10rem 1fr; gap: 8px 16px; margin-top: 24px; }
        .entry dt { font-weight: 600; }
        .entry dd { margin: 0; max-width: 70ch; line-height: 1.5; }
        @media (max-width: 640px) { main { width: calc(100% - 32px); } .entry { grid-template-columns: 1fr; } }

        CSS
    end
  end
end
