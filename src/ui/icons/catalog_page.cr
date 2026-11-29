# The icon catalog page (output/icons.html), generated from the sprite so it
# always shows every icon the sprite ships.

require "html"
require "./sprite"

module UI
  module Icons
    # Renders the catalog: every icon at 16, 24 and 32 pt plus its filled
    # variant, once on a light panel and once on a dark panel.
    struct CatalogPage
      # Where the page finds the shipped files, relative to output/.
      SPRITE_URL     = "../public/icons/ap-icons.svg"
      STYLESHEET_URL = "../public/icons/ap-icons.css"

      LIST_OF_SIZES = {16, 24, 32}

      def initialize(@sprite : Sprite)
      end

      def to_s(io : IO) : Nil
        list_of_action_symbols, list_of_object_symbols = @sprite.list_of_symbols.partition do |symbol|
          symbol.list_of_elements.none? { |element| element.drawing_role.dot? || element.drawing_role.ring? || element.drawing_role.inner_dot? }
        end
        io << <<-HTML
        <!DOCTYPE html>
        <html lang="en">
        <head>
          <meta charset="utf-8">
          <meta name="viewport" content="width=device-width, initial-scale=1">
          <title>Icon Set</title>
          <link rel="preconnect" href="https://fonts.googleapis.com" crossorigin>
          <link rel="stylesheet" href="https://fonts.googleapis.com/css2?family=Lexend:wght@400;600&amp;display=swap">
          <link rel="stylesheet" href="#{STYLESHEET_URL}">
          <style>
          :root{color-scheme:light dark;--page:#f7f4ee;--page-text:#0b1219;--page-muted:#5e6b77}
          @media (prefers-color-scheme:dark){:root{--page:#060b16;--page-text:#f3f1ec;--page-muted:#9aa6b2}}
          *{box-sizing:border-box}
          body{margin:0;background:var(--page);color:var(--page-text);font:16px/1.5 Lexend,ui-sans-serif,system-ui,-apple-system,sans-serif}
          main{width:min(100%,75vw);margin:0 auto;padding:32px 0 64px}
          @media (max-width:700px){main{width:100%;padding:24px 16px 48px}.panel{padding:16px}figure{padding:12px 10px 8px}.sizes{gap:10px}}
          h1{font-size:1.75rem;font-weight:600;margin:0 0 8px}
          h2{font-size:1.25rem;font-weight:600;margin:0}
          h3{font-size:1rem;font-weight:600;margin:24px 0 12px;color:inherit}
          .summary{display:flex;flex-wrap:wrap;gap:12px 28px;margin:16px 0 28px;padding:0;list-style:none}
          .summary li{display:flex;align-items:center;gap:10px;color:var(--page-muted)}
          .summary strong{color:var(--page-text);font-size:1.25rem}
          .summary .ap-icon{--ap-icon-size:28px;color:var(--page-text)}
          .lead{max-width:70ch;color:var(--page-muted);margin:0}
          .panel{border-radius:16px;padding:24px;margin-top:24px}
          .panel.light{background:#ffffff;color:#0b1219;--muted:#5e6b77;--line:#e6e1d7;--ap-color-brand-accent:oklch(0.730 0.150 190);--ap-color-surface-panel:#ffffff;border:1px solid #e6e1d7}
          .panel.dark{background:#0f1621;color:#f3f1ec;--muted:#9aa6b2;--line:#263040;--ap-color-brand-accent:oklch(0.800 0.140 190);--ap-color-surface-panel:#0f1621;border:1px solid #263040}
          .panel-head{display:flex;align-items:center;gap:10px}
          .panel-head .ap-icon{--ap-icon-size:22px}
          .grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(min(152px,100%),1fr));gap:12px}
          figure{margin:0;border:1px solid var(--line);border-radius:12px;padding:14px 14px 10px}
          .sizes{display:flex;align-items:flex-end;gap:14px;min-height:36px}
          .sizes .filled{margin-left:auto}
          figcaption{margin-top:10px;font-size:.8125rem;color:var(--muted);font-family:ui-monospace,SFMono-Regular,Menlo,monospace}
          .s16{--ap-icon-size:16px}.s24{--ap-icon-size:24px}.s32{--ap-icon-size:32px}
          .legend{display:flex;flex-wrap:wrap;gap:8px 20px;margin:12px 0 0;color:var(--muted);font-size:.875rem}
          </style>
        </head>
        <body>
        <main>
          <h1>The asset_pipeline icon set</h1>
          <p class="lead">One sprite, drawn with the text color. Object and state icons carry one accent dot. Each icon shows at 16, 24 and 32 pt, then filled at 24 pt.</p>
          <ul class="summary">
            <li>#{icon("components", "")}<strong>#{@sprite.list_of_symbols.size}</strong> icons</li>
            <li>#{icon("sliders", "")}<strong>24</strong> unit grid</li>
            <li>#{icon("edit", "")}<strong>1.75</strong> stroke</li>
            <li>#{icon("sparkle", "")}<strong>#{list_of_object_symbols.size}</strong> with an accent dot</li>
          </ul>

        HTML
        {"light", "dark"}.each do |theme|
          emit_panel(io, theme, list_of_action_symbols, list_of_object_symbols)
        end
        io << "</main>\n</body>\n</html>\n"
      end

      private def emit_panel(io : IO, theme : String, list_of_action_symbols : Array(SpriteSymbol), list_of_object_symbols : Array(SpriteSymbol)) : Nil
        heading = theme == "light" ? "Light" : "Dark"
        io << "  <section class=\"panel " << theme << "\" aria-label=\"" << heading << " appearance\">\n"
        io << "    <div class=\"panel-head\">" << icon(theme == "light" ? "eye" : "globe", "") << "<h2>" << heading << "</h2></div>\n"
        io << "    <p class=\"legend\"><span>16 pt</span><span>24 pt</span><span>32 pt</span><span>filled, 24 pt</span></p>\n"
        emit_group(io, "Actions", list_of_action_symbols)
        emit_group(io, "Objects and states", list_of_object_symbols)
        io << "  </section>\n"
      end

      private def emit_group(io : IO, title : String, list_of_symbols : Array(SpriteSymbol)) : Nil
        io << "    <h3>" << title << " (" << list_of_symbols.size << ")</h3>\n"
        io << "    <div class=\"grid\">\n"
        list_of_symbols.each do |symbol|
          io << "      <figure data-icon=\"" << HTML.escape(symbol.icon_name) << "\"><div class=\"sizes\">"
          LIST_OF_SIZES.each { |size| io << icon(symbol.icon_name, "s#{size}") }
          io << icon(symbol.icon_name, "s24 filled", filled: true)
          io << "</div><figcaption>" << HTML.escape(symbol.icon_name) << "</figcaption></figure>\n"
        end
        io << "    </div>\n"
      end

      private def icon(icon_name : String, extra_class : String, filled : Bool = false) : String
        classes = extra_class.empty? ? "ap-icon" : "ap-icon #{extra_class}"
        filled_attribute = filled ? " data-ap-icon-filled" : ""
        %(<svg class="#{classes}"#{filled_attribute} aria-hidden="true"><use href="#{SPRITE_URL}##{Sprite::ID_PREFIX}#{HTML.escape(icon_name)}"/></svg>)
      end
    end
  end
end
