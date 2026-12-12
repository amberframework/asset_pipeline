#!/usr/bin/ruby
# Draws asset_pipeline's README art into docs/brand/: the hero, the materials
# chart, the feature tiles, the badge row and source/social.svg (link preview).
#
# The material numbers are the real ones: UI::DesignTokens::Material steps in
# src/ui/design_tokens.cr (blur 10/20/30/40/50, opacity .20/.40/.60/.73/.87) and
# the AppleSemantic values in src/ui/design_tokens/material.cr. Words are vector
# outlines from the AgentC fonts, because GitHub's image proxy blocks fonts
# inside SVGs.
#
#   /usr/bin/ruby docs/brand/source/art.rb TEXTPATH_BINARY FONTS_DIR
require_relative "art_kit"
ArtKit.setup(ARGV[0], ARGV[1], File.expand_path("..", __dir__))
K = ArtKit

STEPS = [["ultra thin", 10, 0.20], ["thin", 20, 0.40], ["regular", 30, 0.60], ["thick", 40, 0.73], ["chrome", 50, 0.87]].freeze
ROLES = [["Menu", 5], ["Popover", 6], ["Sidebar", 7], ["Sheet", 11], ["HeaderView", 10], ["WindowBackground", 12], ["HUDWindow", 13], ["Titlebar", 3]].freeze

# Colorful shapes the glass sits on. mode picks warmer or deeper tones.
def backdrop(id, w, h, dark, shift = nil)
  c = dark ? %w[#E0A066 #D2744A #6FA5C8 #8F7BD0 #6FA58C] : %w[#F0B070 #E58A5C #7DB4D8 #A08CE0 #7DBB9C]
  <<-B
<g id="#{id}"#{shift ? %( transform="translate(#{shift})") : ""}>
  <rect x="-80" y="-80" width="#{w + 160}" height="#{h + 160}" fill="#{dark ? '#2A2F45' : '#F6E9D6'}"/>
  <g class="drift-a"><circle cx="#{w * 0.18}" cy="#{h * 0.30}" r="#{h * 0.34}" fill="#{c[0]}"/><rect x="#{w * 0.40}" y="#{h * 0.55}" width="#{w * 0.30}" height="#{h * 0.18}" rx="#{h * 0.09}" fill="#{c[4]}"/></g>
  <g class="drift-b"><circle cx="#{w * 0.62}" cy="#{h * 0.28}" r="#{h * 0.26}" fill="#{c[2]}"/><circle cx="#{w * 0.90}" cy="#{h * 0.72}" r="#{h * 0.30}" fill="#{c[1]}"/></g>
  <g class="drift-c"><rect x="#{w * 0.05}" y="#{h * 0.68}" width="#{w * 0.34}" height="#{h * 0.14}" rx="#{h * 0.07}" fill="#{c[3]}"/><circle cx="#{w * 0.50}" cy="#{h * 0.50}" r="#{h * 0.10}" fill="#{dark ? '#ECE7DD' : '#FFFFFF'}"/></g>
</g>
  B
end

# One frosted tile at (x, y, w, h): the backdrop blurred by `blur`, a fill at `opacity`, a rim.
def glass(id, bd_id, x, y, w, h, r, blur, opacity, dark, extra = "")
  tint = dark ? "#FFFFFF" : "#FFFFFF"
  <<-G
<defs>
  <clipPath id="c#{id}"><rect x="#{x}" y="#{y}" width="#{w}" height="#{h}" rx="#{r}"/></clipPath>
  <filter id="b#{id}" filterUnits="userSpaceOnUse" x="-400" y="-400" width="2400" height="1600" color-interpolation-filters="sRGB"><feGaussianBlur stdDeviation="#{blur}"/></filter>
</defs>
<g clip-path="url(#c#{id})"><g filter="url(#b#{id})"><use href="##{bd_id}"/></g>
  <rect x="#{x}" y="#{y}" width="#{w}" height="#{h}" fill="#{tint}" opacity="#{(opacity * (dark ? 0.32 : 0.55)).round(3)}"/></g>
<rect x="#{x + 0.75}" y="#{y + 0.75}" width="#{w - 1.5}" height="#{h - 1.5}" rx="#{r}" fill="none" stroke="#FFFFFF" stroke-opacity="#{dark ? 0.35 : 0.8}" stroke-width="1.5"/>
#{extra}
  G
end

DRIFT = <<-CSS
  .drift-a { animation: da 9s ease-in-out infinite alternate; }
  .drift-b { animation: db 11s ease-in-out infinite alternate; }
  .drift-c { animation: dc 13s ease-in-out infinite alternate; }
  .float { animation: fl 6s ease-in-out infinite alternate; }
  @keyframes da { from { transform: translate(0, 0); } to { transform: translate(70px, 24px); } }
  @keyframes db { from { transform: translate(0, 0); } to { transform: translate(-60px, 30px); } }
  @keyframes dc { from { transform: translate(0, 0); } to { transform: translate(50px, -26px); } }
  @keyframes fl { from { transform: translateY(0); } to { transform: translateY(-10px); } }
CSS

def traffic_lights(x, y)
  %(<circle cx="#{x}" cy="#{y}" r="5" fill="#E5675A"/><circle cx="#{x + 17}" cy="#{y}" r="5" fill="#E8B84B"/><circle cx="#{x + 34}" cy="#{y}" r="5" fill="#5FB16A"/>)
end

def hero_motif(p, dark)
  w = 520
  h = 340
  glass_a = glass("a", "bd", 30, 20, 300, 190, 18, 10, 0.20, dark, traffic_lights(52, 42))
  glass_b = glass("b", "bd", 150, 110, 330, 200, 20, 30, 0.60, dark,
    traffic_lights(172, 132) + K.text_at("FiraSans-SemiBold", 17, "Regular material", left: 172, baseline: 178, fill: dark ? "#FFFFFF" : "#23293A") +
    K.text_at("FiraMono-Medium", 12, "BLUR 30  OPACITY .60", left: 172, baseline: 200, fill: dark ? "#E8E2D6" : "#4A4333", tracking: 0.08))
  <<-M
<defs>#{backdrop("bd", w, h, dark)}</defs>
<clipPath id="frame"><rect width="#{w}" height="#{h}" rx="22"/></clipPath>
<g clip-path="url(#frame)">
  <use href="#bd"/>
  #{glass_a}
  <g class="float">#{glass_b}</g>
</g>
<rect x="1" y="1" width="#{w - 2}" height="#{h - 2}" rx="22" fill="none" stroke="#{p[:edge]}" stroke-width="2"/>
  M
end

def hero(p, mode)
  dark = mode == "dark"
  body = K.ground(p, 1280, 440) +
    K.hero_text(p, name: "Asset Pipeline", kicker: "Crystal shard  /  web assets and native UI", headline: ["Materials you can feel.", "Native UI in Crystal."],
                subline: ["Frosted glass, hashed assets and a design system,", "from one shard."]) +
    %(<g transform="translate(700 50)">#{hero_motif(p, dark)}</g>)
  K.write("hero-#{mode}.svg", K.svg(1280, 440, "Asset Pipeline",
    "A macOS-style window of thin frosted glass and a second window of regular frosted glass float over drifting colored shapes; the shapes blur differently behind each material.", DRIFT, body))
end

def materials(p, mode)
  dark = mode == "dark"
  w = 1100
  h = 520
  tiles = STEPS.each_with_index.map do |(name, blur, opacity), i|
    x = 40 + i * 204
    glass("t#{i}", "bd2", x, 96, 188, 200, 18, blur, opacity, dark,
      K.text_at("FiraSans-SemiBold", 17, name.capitalize, left: x + 18, baseline: 250, fill: dark ? "#FFFFFF" : "#23293A") +
      K.text_at("FiraMono-Medium", 12, "BLUR #{blur}", left: x + 18, baseline: 272, fill: dark ? "#E8E2D6" : "#4A4333", tracking: 0.08) +
      K.text_at("FiraMono-Medium", 12, "OPACITY #{format('%.2f', opacity).sub(/^0/, '')}", left: x + 18, baseline: 290, fill: dark ? "#E8E2D6" : "#4A4333", tracking: 0.08))
  end.join
  chips = ROLES.each_with_index.map do |(name, value), i|
    col = i % 4
    row = i / 4
    x = 40 + col * 262
    y = 372 + row * 52
    %(<g><rect x="#{x}" y="#{y}" width="246" height="40" rx="10" fill="#{p[:panel]}" stroke="#{p[:edge]}" stroke-width="1.5"/>) +
      K.text_at("FiraSans-Medium", 15, name, left: x + 14, baseline: y + 26, fill: p[:text]) +
      K.text_at("FiraMono-Medium", 13, value.to_s, left: x + 232, baseline: y + 26, fill: p[:accent], anchor: :end) + "</g>"
  end.join
  body = %(<rect width="#{w}" height="#{h}" rx="20" fill="#{p[:ground]}"/>) +
    K.text_at("FiraSans-SemiBold", 22, "Thickness: five steps for web and Android", left: 40, baseline: 52, fill: p[:text]) +
    K.text_at("FiraMono-Medium", 13, "UI::DesignTokens::ThicknessStep", left: 40, baseline: 74, fill: p[:muted], tracking: 0.08) +
    %(<clipPath id="strip"><rect x="20" y="88" width="1060" height="224" rx="16"/></clipPath><defs>#{backdrop("bd2", 1100, 224, dark, "0 88")}</defs><g clip-path="url(#strip)"><use href="#bd2"/></g>) +
    tiles +
    K.text_at("FiraSans-SemiBold", 22, "Role: eight materials on macOS", left: 40, baseline: 352, fill: p[:text]) +
    K.text_at("FiraMono-Medium", 13, "UI::DesignTokens::AppleSemantic  ->  NSVisualEffectMaterial", left: 1060, baseline: 352, fill: p[:muted], tracking: 0.04, anchor: :end) +
    chips
  K.write("materials-#{mode}.svg", K.svg(w, h, "The material model",
    "Five frosted tiles, ultra thin to chrome, blur the same colored shapes more as the step grows: blur 10 to 50 and opacity .20 to .87. Below, eight Apple roles with their NSVisualEffectMaterial numbers.", DRIFT, body))
end

FEATURES = [
  ["Static assets", "Files named by their SHA-256, gzip siblings, a manifest written last.", :files],
  ["Import maps", "FrontLoader pins your JavaScript and writes the import map.", :map],
  ["Native Apple UI", "One view tree, drawn by AppKit and UIKit renderers.", :window],
  ["Materials", "Liquid Glass on macOS 26 and iOS 26, five thicknesses elsewhere.", :glass],
  ["Design system", "Tokens, light and dark, motion and components as Crystal strings.", :swatches],
  ["Validation", "Screenshot studies against the HIG, axe-core and IBM Equal Access.", :check],
].freeze

def icon(kind, p, x, y)
  a = p[:accent]
  e = p[:edge]
  g = case kind
      when :files then %(<rect x="0" y="6" width="26" height="30" rx="4" fill="none" stroke="#{a}" stroke-width="2.5"/><rect x="12" y="0" width="26" height="30" rx="4" fill="#{p[:panel]}" stroke="#{a}" stroke-width="2.5"/><path d="M19 12h12M19 19h8" stroke="#{a}" stroke-width="2.5" stroke-linecap="round"/>)
      when :map then %(<path d="M2 8l12-5 12 5 12-5v28l-12 5-12-5-12 5z" fill="none" stroke="#{a}" stroke-width="2.5" stroke-linejoin="round"/><path d="M14 3v28M26 8v28" stroke="#{a}" stroke-width="2.5"/>)
      when :window then %(<rect x="0" y="2" width="38" height="30" rx="6" fill="none" stroke="#{a}" stroke-width="2.5"/><path d="M0 11h38" stroke="#{a}" stroke-width="2.5"/><circle cx="7" cy="6.5" r="1.8" fill="#{a}"/><circle cx="13" cy="6.5" r="1.8" fill="#{a}"/>)
      when :glass then %(<rect x="0" y="4" width="26" height="26" rx="7" fill="#{a}" opacity=".35"/><rect x="12" y="10" width="26" height="26" rx="7" fill="#{p[:panel]}" fill-opacity=".7" stroke="#{a}" stroke-width="2.5"/>)
      when :swatches then %(<circle cx="10" cy="12" r="9" fill="#{a}"/><circle cx="26" cy="12" r="9" fill="#{p[:line]}" opacity=".9"/><circle cx="18" cy="26" r="9" fill="#{p[:good]}" opacity=".9"/>)
      when :check then %(<circle cx="19" cy="19" r="17" fill="none" stroke="#{a}" stroke-width="2.5"/><path d="M10 20l6 6 12-14" fill="none" stroke="#{a}" stroke-width="3" stroke-linecap="round" stroke-linejoin="round"/>)
      end
  %(<g transform="translate(#{x} #{y})">#{g}</g>)
end

def wrap(font, size, words, max)
  lines = [""]
  words.split(" ").each do |word|
    trial = lines.last.empty? ? word : "#{lines.last} #{word}"
    if K.width_of(font, size, trial) > max && !lines.last.empty?
      lines << word
    else
      lines[-1] = trial
    end
  end
  lines
end

def features(p, mode)
  tile_w = 350
  tile_h = 170
  tiles = FEATURES.each_with_index.map do |(title, text, kind), i|
    x = (i % 3) * (tile_w + 25)
    y = (i / 3) * (tile_h + 25)
    lines = wrap("FiraSans-Regular", 16, text, tile_w - 48)
    %(<g class="tile" style="animation-delay:#{(i * 0.12).round(2)}s"><rect x="#{x}" y="#{y}" width="#{tile_w}" height="#{tile_h}" rx="16" fill="#{p[:panel]}" stroke="#{p[:edge]}" stroke-width="1.5"/>) +
      icon(kind, p, x + 24, y + 24) +
      K.text_at("FiraSans-SemiBold", 21, title, left: x + 24, baseline: y + 98, fill: p[:text]) +
      lines.each_with_index.map { |l, j| K.text_at("FiraSans-Regular", 16, l, left: x + 24, baseline: y + 126 + j * 22, fill: p[:muted]) }.join + "</g>"
  end.join
  css = "  .tile { animation: up .6s ease-out both; }\n  @keyframes up { from { opacity: 0; transform: translateY(12px); } to { opacity: 1; transform: none; } }"
  K.write("features-#{mode}.svg", K.svg(1150, 365, "What is in the shard",
    "Six tiles: static assets, import maps, native Apple UI, materials, the design system and validation.", css, %(<g transform="translate(25 0)">#{tiles}</g>)))
end

ArtKit::PALETTES.each do |mode, p|
  hero(p, mode)
  materials(p, mode)
  features(p, mode)
  K.write("badges-#{mode}.svg", K.badge_row(p, [["language", "Crystal"], ["web", "assets + design system"], ["apple", "AppKit + UIKit"], ["license", "MIT"]],
    "Asset Pipeline facts", "Crystal shard for web assets and a design system, with AppKit and UIKit renderers, MIT license."))
end
dp = ArtKit::PALETTES["dark"]
K.write("social.svg", K.social(dp, name: "Asset Pipeline", line1: "Materials you can feel.", line2: "Native UI in Crystal.", motif: hero_motif(dp, true)))
