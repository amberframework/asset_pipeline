# Limits

Every public input limit in asset_pipeline: each size, length, count, range and allowed set of values,
with the spec that proves it. Each limit is accepted at its edges, refused one step outside them, and
refused with the expected error (or the documented fallback). New limits add a row here in the same
pull request as their boundary spec.

## Components: caches, elements, CSS, reactive and safe values

Every public input limit in `src/components.cr` and `src/components/**`, with the spec that proves
each edge. Specs live under `spec/web/components/`. A row's "Outside edge → result" names the
exact error class and message pattern, or the documented fallback.

### Cache: memory store

| Area | Input | Accepted range | Outside edge → result | Source (file:line) | Spec (file + `describe`/`it` name) |
|---|---|---|---|---|---|
| cache/memory store | `MemoryCacheStore.new(maximum_bytes)`, one entry's charge (key + payload + 160) | charge ≤ `maximum_bytes` (stored at exactly the budget) | charge = budget + 1 → not stored, `exists?` false, `stored_bytes` 0 | src/components/cache/memory_cache_store.cr:244 | cache/bounded_memory_store_spec.cr `#maximum_bytes at its edges` › `at the upper edge` (both `it`s) |
| cache/memory store | `maximum_bytes` lower edge | 1 + 160 stores the smallest entry (1-byte key, empty value) | 0 → stores nothing (`stores nothing when the budget is zero`); -1 → treated as zero, stores nothing | src/components/cache/memory_cache_store.cr:228, :238, :244 | cache/bounded_memory_store_spec.cr `#maximum_bytes at its edges` › `at the lower edge`; existing `the byte budget` › `stores nothing when the budget is zero` |
| cache/memory store | `MemoryCacheStore.new` default budget | 32 MiB (33,554,432 bytes) | n/a (a default) | src/components/cache/memory_cache_store.cr:11 | cache/bounded_memory_store_spec.cr `defaults to a 32 MiB budget` |
| cache/memory store | cleared keys remembered for the stale-write guard (`FORGOTTEN_KEY_LIMIT`) | 4096 clears since a render began: an unrelated write from that render is stored | 4097 clears → the oldest record drops, the render can no longer be checked, `write_unless_cleared` returns false | src/components/cache/memory_cache_store.cr:20, :323 | cache/bounded_memory_store_spec.cr `FORGOTTEN_KEY_LIMIT` (3 `it`s) |
| cache/memory store | cleared key prefixes remembered (`FORGOTTEN_PREFIX_LIMIT`) | 256 prefix clears since a render began: an unrelated write is stored | 257 prefix clears → `write_unless_cleared` returns false | src/components/cache/memory_cache_store.cr:24, :334 | cache/bounded_memory_store_spec.cr `FORGOTTEN_PREFIX_LIMIT` (3 `it`s) |

### Cache: page cache and stored pages

| Area | Input | Accepted range | Outside edge → result | Source (file:line) | Spec (file + `describe`/`it` name) |
|---|---|---|---|---|---|
| cache/page cache | cleared pages remembered for a fragment build (`CLEARED_MARK_LIMIT`) | 8192 cleared pages: the oldest still builds with fragments | 8193 → the oldest mark drops (no fragment build), the newest is kept | src/components/cache/page_cache.cr:33, :219 | cache/page_cache_spec.cr `CLEARED_MARK_LIMIT` (3 `it`s) |
| cache/stored page | `StoredPage.from_bytes` payload length | ≥ `HEADER_BYTES` (30): a bare header with every field empty reads as a page | 29 bytes → nil | src/components/cache/stored_page.cr:82 | cache/page_cache_spec.cr `.from_bytes` › `at the lower edge` |
| cache/stored page | format marker byte | `0xA7` | `0xA6` → nil | src/components/cache/stored_page.cr:82 | cache/page_cache_spec.cr `.from_bytes` › `returns nil for a payload without the format marker` |
| cache/stored page | declared field sizes vs payload length | sum of the seven sizes = payload length | one byte more or less → nil | src/components/cache/stored_page.cr:85 | cache/page_cache_spec.cr `.from_bytes` › `at the declared field sizes` |
| cache/stored page | a declared field size past Int32 (#170) | sizes up to the payload length | a size of UInt32::MAX, or seven sizes of Int32::MAX → nil (raised `OverflowError` before #170) | src/components/cache/stored_page.cr:86-87, :103 | cache/page_cache_spec.cr `.from_bytes` › `past Int32 field sizes` |
| cache/page answer | `Accept-Encoding` quality: `PageAnswer.refuses_coding?` | `q=0`, `q=0.`, `q=0.000` refuse the coding | `q=0.001`, `q=00`, `q=1` keep it | src/components/cache/page_answer.cr:98 | cache/page_answer_spec.cr `.refuses_coding?` (existing: `refuses a coding whose last parameter is a zero quality`, `keeps a coding whose last parameter is not a zero quality`) |

### Elements: table spans and form controls

| Area | Input | Accepted range | Outside edge → result | Source (file:line) | Spec (file + `describe`/`it` name) |
|---|---|---|---|---|---|
| elements/tables | `Td`/`Th` `colspan`, `rowspan` | "1" to "2147483647" (Int32::MAX) | "0" → `ArgumentError` /must be at least 1/; "-1" → /must be a positive integer/; "2147483648" → `ArgumentError` /Invalid Int32/ | src/components/elements/tables/table_elements.cr:57-63, :79-85 | elements/tables/table_elements_limits_spec.cr `table cell spans` › `#colspan`, `#rowspan` |
| elements/tables | `Th` `scope` | row, col, rowgroup, colgroup (case-sensitive) | "Row", "cell" → `ArgumentError` /Invalid scope value/ | src/components/elements/tables/table_elements.cr:52 | elements/tables/table_elements_limits_spec.cr `Th` › `#scope` |
| elements/tables | `Colgroup`/`Col` `span` | "1" to "2147483647" | "0" → /span must be at least 1/; "-1" → /must be a positive integer/; "2147483648" → /Invalid Int32/ | src/components/elements/tables/table_elements.cr:108, :130 | elements/tables/table_elements_limits_spec.cr `column spans` › `#span` |
| elements/forms | `Textarea` `rows`, `cols` | "1" to "2147483647" | "0" → /must be at least 1/; "-1" → /must be a positive integer/; "2147483648" → /Invalid Int32/ | src/components/elements/forms/form_controls.cr:24 | elements/forms/form_controls_limits_spec.cr `Textarea` › `#rows`, `#cols` |
| elements/forms | `Textarea` `wrap` | soft, hard | "off" → /Invalid wrap value: off/ | src/components/elements/forms/form_controls.cr:31 | elements/forms/form_controls_limits_spec.cr `Textarea` › `#wrap` |
| elements/forms | `Select` `size` | "1" and up; no upper bound (never parsed, "99999999999" kept) | "-1" → /size must be a positive integer/; "0", "00" → /size must be at least 1/ (accepted before #171) | src/components/elements/forms/form_controls.cr:53-60 | elements/forms/form_controls_limits_spec.cr `Select` › `#size` |
| elements/forms | `Progress` `value`, `max` | "0", ".5", any unsigned decimal | "-1" → /must be a number/ (the "must be non-negative" check at :237 is unreachable); "1.", "" → /must be a number/ | src/components/elements/forms/form_controls.cr:232-239 | elements/forms/form_controls_limits_spec.cr `Progress` |
| elements/forms | `Meter` `value`, `min`, `max`, `low`, `high`, `optimum` | signed decimals such as "-1.5" | "-", "1.", "--1" → /must be a number/ | src/components/elements/forms/form_controls.cr:255 | elements/forms/form_controls_limits_spec.cr `Meter` |
| elements/forms | `Optgroup` `label` | one character and up | "" → /optgroup requires a label attribute/ | src/components/elements/forms/form_controls.cr:102 | elements/forms/form_controls_limits_spec.cr `Optgroup` › `#label` |

### Elements: global attributes, lists and document elements

| Area | Input | Accepted range | Outside edge → result | Source (file:line) | Spec (file + `describe`/`it` name) |
|---|---|---|---|---|---|
| elements/base | attribute name length | one character and up | "" → `ArgumentError` /attribute name cannot be empty/ | src/components/elements/base/html_element.cr:168 | elements/base/html_element_spec.cr `#set_attribute name grammar` › `refuses an empty name` |
| elements/base | attribute name characters, C0 and space edge | U+0021 and up | U+001F, U+0020 → `ArgumentError` /malformed attribute name/ | src/components/elements/base/html_element.cr:186-189 | elements/base/html_element_spec.cr `#set_attribute name grammar` › `at the C0 control and space edge` |
| elements/base | attribute name characters, DEL and C1 edge | U+007E and U+00A0 | U+007F to U+009F → /malformed attribute name/ | src/components/elements/base/html_element.cr:189 | elements/base/html_element_spec.cr `#set_attribute name grammar` › `at the DEL and C1 control edges` |
| elements/base | event-handler name ban (`on` + letter) | "on" (2 characters), "on1" | "onx", "ONCLICK" → /inline event-handler attribute .* is forbidden/ | src/components/elements/base/html_element.cr:237 | elements/base/html_element_spec.cr `#set_attribute event-handler ban` |
| elements/base | `tabindex` | optional "-" then digits: "-1", "0", "99999999999" (never parsed) | "+1", "1.0", "" → /tabindex must be an integer/ | src/components/elements/base/html_element.cr:223 | elements/base/html_element_spec.cr `#tabindex` |
| elements/base | `id` | one character and up; a tab is kept | "" → /ID cannot be empty/; "a b" → /ID cannot contain spaces/ | src/components/elements/base/html_element.cr:220 | elements/base/html_element_spec.cr `#id` |
| elements/lists | `Ol` `type` | 1, a, A, i, I | "b", "2" → /Invalid ol type/ | src/components/elements/grouping/lists.cr:16 | elements/grouping/lists_limits_spec.cr `Ol` › `#type` |
| elements/lists | `Ol` `start` | optional "-" then digits, no upper bound | "+1", "1.5", "" → /start attribute must be an integer/ | src/components/elements/grouping/lists.cr:21 | elements/grouping/lists_limits_spec.cr `Ol` › `#start` |
| elements/lists | `Li` `value` | optional "-" then digits, no upper bound | "+1", "1.5", "" → /value attribute must be an integer/ | src/components/elements/grouping/lists.cr:47 | elements/grouping/lists_limits_spec.cr `Li` › `#value` |
| elements/document | `Html` `lang` primary subtag | 2 to 3 letters | 1 letter ("e"), 4 letters ("engl") → /Invalid language tag format/ | src/components/elements/document/html.cr:21 | elements/document/document_elements_spec.cr `Html` › `#lang` › `at the primary subtag edges` |
| elements/document | `Html` `lang` trailing subtag | 1 to 8 letters or digits | empty ("en-"), 9 characters → /Invalid language tag format/ | src/components/elements/document/html.cr:21 | elements/document/document_elements_spec.cr `Html` › `#lang` › `at the trailing subtag edges` |
| elements/document | `Html` `xmlns` | exactly `http://www.w3.org/1999/xhtml` | trailing "/" → /Invalid xmlns value/ | src/components/elements/document/html.cr:26 | elements/document/document_elements_spec.cr `Html` › `#xmlns` |
| elements/document | `Meta.safe_refresh(seconds : Int32, …)` | 0 to Int32::MAX | -1, Int32::MIN → `ArgumentError` /seconds must be >= 0/ | src/components/elements/document/meta.cr:46-47 | safe/html_element_safe_setters_spec.cr `Meta.safe_refresh` › `at the edges of seconds`; existing `rejects a negative seconds value` |

### Elements: allowed attribute values

| Area | Input | Accepted range | Outside edge → result | Source (file:line) | Spec (file + `describe`/`it` name) |
|---|---|---|---|---|---|
| elements/embedded | `Img` `loading` | lazy, eager (case-sensitive) | "Lazy" → `ArgumentError` /Invalid loading value/ | src/components/elements/embedded/img.cr:26 | elements/attribute_value_sets_limits_spec.cr `Img` › `keeps loading to lazy and eager` |
| elements/embedded | `Img` `decoding` | sync, async, auto | "deferred" → /Invalid decoding value/ | src/components/elements/embedded/img.cr:31 | elements/attribute_value_sets_limits_spec.cr `Img` › `keeps decoding to sync, async and auto` |
| elements/embedded | `Img`, `Video`, `Audio` `crossorigin` | anonymous, use-credentials | "" (Img), "true" (Video, Audio) → /Invalid crossorigin value/ | src/components/elements/embedded/img.cr:36; media.cr:33, :67 | elements/attribute_value_sets_limits_spec.cr `Img`, `Video`, `Audio` › `keeps crossorigin to anonymous and use-credentials` |
| elements/embedded | `Video`, `Audio` `preload` | none, metadata, auto | "all" → /Invalid preload value/ | src/components/elements/embedded/media.cr:28, :62 | elements/attribute_value_sets_limits_spec.cr `Video`, `Audio` › `keeps preload to none, metadata and auto` |
| elements/embedded | `Track` `kind` | subtitles, captions, descriptions, chapters, metadata | "caption" → /Invalid track kind/ | src/components/elements/embedded/media.cr:124 | elements/attribute_value_sets_limits_spec.cr `Track` |
| elements/embedded | `Iframe` `loading` | lazy, eager | "auto" → /Invalid loading value/ | src/components/elements/embedded/media.cr:266 | elements/attribute_value_sets_limits_spec.cr `Iframe` |
| elements/forms | `Form` `enctype` | the three form encodings | "application/json" → /Invalid enctype/ | src/components/elements/forms/form.cr:31 | elements/attribute_value_sets_limits_spec.cr `Form` › `keeps enctype to the three form encodings` |
| elements/forms | `Form` `autocomplete` | on, off (case-sensitive) | "ON" → /Invalid autocomplete value/ | src/components/elements/forms/form.cr:36 | elements/attribute_value_sets_limits_spec.cr `Form` › `keeps autocomplete to on and off` |
| elements/forms | `Form` `method` | GET, POST, dialog in any case (dialog was refused before #172) | "PUT", "dialogue" → /Invalid form method/ | src/components/elements/forms/form.cr:26-30 | elements/attribute_value_sets_limits_spec.cr `Form` › `keeps method to GET and POST in any case`, `keeps method dialog in any case` |
| elements/forms | `Input` `type` | the 22 listed types (case-sensitive) | "datetime", "Text" → /Invalid input type/ | src/components/elements/forms/input.cr:121 | elements/attribute_value_sets_limits_spec.cr `Input` |
| elements/embedded, document | `Source`, `Embed`, `Object`, `Link` `type` (MIME) | `type/subtype`, one character each side and up | "/b", "a/", a `;` parameter → /Invalid MIME type format/ | src/components/elements/embedded/media.cr:94, :307, :353; document/link.cr:75 | elements/attribute_value_sets_limits_spec.cr `MIME type attributes` |
| elements/document | `Link` `as` on a preload | the twelve preload destinations | "iframe" → /Invalid 'as' value for preload/ | src/components/elements/document/link.cr:68 | elements/attribute_value_sets_limits_spec.cr `Link` |
| elements/embedded | `Param` `name`, `value` | one character and up | "" → /param element requires both name and value attributes/ | src/components/elements/embedded/media.cr:373 | elements/attribute_value_sets_limits_spec.cr `required non-empty values` › param |
| elements/text | `Data` `value` | one character and up | "" → /data element requires a value attribute/ | src/components/elements/text/text_semantics.cr:111 | elements/attribute_value_sets_limits_spec.cr `required non-empty values` › data |

### Safe values

| Area | Input | Accepted range | Outside edge → result | Source (file:line) | Spec (file + `describe`/`it` name) |
|---|---|---|---|---|---|
| safe/srcset | `SafeSrcSet.parse!` descriptor | digits, optional ".digits", then lowercase `w` or `x`: "0w", "1x", "1.5x", "1.5w" | ".5x", "1.x", "-1x", "1X", "1x 2x" → `SafeSrcSet::UnsafeSrcSetError` /invalid descriptor/ | src/components/safe/safe_srcset.cr:17, :41 | safe/safe_srcset_spec.cr `.parse! descriptor grammar` |
| safe/srcset | candidate count | one candidate and up | only separators (" , ,") or "" → `UnsafeSrcSetError` /empty srcset/ | src/components/safe/safe_srcset.cr:30 | safe/safe_srcset_spec.cr `.parse! candidate count`; existing `rejects an empty srcset` |
| safe/url | `SafeURL.parse!` scheme allowlist | http, https, mailto, tel in any case; no scheme (relative), including a digit-led "1a:x" | "a:", "ftp:", javascript:, data:, vbscript:, file: → `SafeURL::UnsafeURLError` /scheme ".*" is not allowed/ | src/components/safe/safe_url.cr:24, :51, :116 | safe/safe_url_spec.cr `.parse! scheme allowlist`; existing `adversarial: script-executing schemes must come out inert` |
| safe/url | control characters stripped before the scheme check | U+0020 and U+007E kept; U+0080 kept | U+0000 to U+001F and U+007F removed from the stored value | src/components/safe/safe_url.cr:93 | safe/safe_url_spec.cr `.parse! control-character stripping` |
| safe/url | URL length after stripping | one character and up | nothing left ("", or only controls and spaces) → `UnsafeURLError` /empty URL/ | src/components/safe/safe_url.cr:48 | safe/safe_url_spec.cr `.parse! control-character stripping` › `refuses a URL that is only control characters and spaces`; existing `empty URL raises` |
| safe/url | `SafeURL.unsafe` reason | one non-blank character and up | " " → `ArgumentError` /requires a non-empty `reason:`/ | src/components/safe/safe_url.cr:74 | safe/safe_url_spec.cr `.unsafe reason` |
| safe/html | `SafeHTML.unsafe` reason | non-blank | "" and whitespace-only → `ArgumentError` /requires a non-empty `reason:`/ | src/components/safe/safe_html.cr:64 | safe/safe_html_spec.cr existing `requires a non-empty reason`, `requires a non-blank (whitespace-only) reason` |
| elements/document | `Script.static`, `Style.css` reason | non-blank | blank → `ArgumentError` /requires a non-empty `reason:`/ | src/components/elements/document/script.cr:43; style.cr:37 | safe/script_element_safety_spec.cr existing `Script.static requires a non-empty reason`; safe/style_element_safety_spec.cr existing `Style.css requires a non-empty reason` |
| elements/embedded | `Iframe.srcdoc`, `Iframe#set_srcdoc` reason | non-blank | blank → `ArgumentError` /requires a non-empty `reason:`/ | src/components/elements/embedded/media.cr:187, :200 | safe/iframe_srcdoc_safety_spec.cr existing `Iframe.srcdoc requires a non-empty reason`, `#set_srcdoc requires a non-empty reason` |

### Variants and design system

| Area | Input | Accepted range | Outside edge → result | Source (file:line) | Spec (file + `describe`/`it` name) |
|---|---|---|---|---|---|
| variants | `ComponentVariant` `tone` | brand, neutral, success, warning, danger, info | "Brand" → `ArgumentError` /Invalid tone 'Brand'. Expected one of: …/ | src/components/variants/component_variant.cr:3, :18 | variants/component_variant_limits_spec.cr `#tone` |
| variants | `ComponentVariant` `emphasis` | solid, soft, outline, ghost | "filled" → /Invalid emphasis/ | src/components/variants/component_variant.cr:4, :19 | variants/component_variant_limits_spec.cr `#emphasis` |
| variants | `ComponentVariant` `size` | sm, md, lg | "xl" → /Invalid size/ | src/components/variants/component_variant.cr:5, :20 | variants/component_variant_limits_spec.cr `#size` |
| variants | `ComponentVariant` `state` | default, hover, active, selected, disabled, loading, invalid, empty | "focus" → /Invalid state/ | src/components/variants/component_variant.cr:6, :21 | variants/component_variant_limits_spec.cr `#state` |
| design_system | `Skeleton` `count` (clamp) | 1 and up; no upper bound | "0", "-1" → clamped to 1 item; not an integer, "" or past Int32::MAX → 3 items | src/components/design_system/primitives.cr:1490-1492 | design_system/primitives_spec.cr `Skeleton` › `#count` |
| design_system | `heading_level` (Section, Panel, EmptyState and others) | "1" to "6" → h1 to h6 | "0", "7", "one" → falls back to h2 | src/components/design_system/primitives.cr:20-30 | design_system/primitives_spec.cr `Components::DesignSystem heading levels` |
| design_system | `LayoutGrid` `kind` | grid, two, three, four, metric (case-sensitive) | "Grid", "carousel" → `ArgumentError` /Unknown layout grid kind/ | src/components/design_system/primitives.cr:971 | design_system/primitives_spec.cr `LayoutGrid` › `#kind`; existing `rejects unknown LayoutGrid kinds` |
| design_system | `LandingHero` `title` | one non-blank character and up | " " → `ArgumentError` /LandingHero requires a non-empty title/ | src/components/design_system/primitives.cr:215 | design_system/primitives_spec.cr `LandingHero` › `#title` |

### CSS engine

| Area | Input | Accepted range | Outside edge → result | Source (file:line) | Spec (file + `describe`/`it` name) |
|---|---|---|---|---|---|
| css/parser | `line-clamp-N` | N from 1, no leading zero, no upper bound (kept as text) | "line-clamp-0", "line-clamp-01" → nil (no rule) | src/components/css/engine/css_parser.cr:373 | css/engine/css_parser_limits_spec.cr `.parse_utility line-clamp-N` |
| css/parser | `aspect-[W/H]` | unsigned whole or decimal sides, 0 included | "-1", "", ".5" as a side → nil | src/components/css/engine/css_parser.cr:394 | css/engine/css_parser_limits_spec.cr `.parse_utility aspect-[W/H]` |
| css/parser | `z-N` (configured set) | auto, 0, 10, 20, 30, 40, 50 | "z-5", "z-60", "z--10" → nil | src/components/css/engine/css_parser.cr:154; config/css_config.cr:314 | css/engine/css_parser_limits_spec.cr `.parse_utility z-N` |
| css/parser | `opacity-N` (configured set) | 0 to 100 in the configured steps | "opacity-101", "opacity-15" → nil | src/components/css/engine/css_parser.cr:149; config/css_config.cr:327 | css/engine/css_parser_limits_spec.cr `.parse_utility opacity-N` |
| css/parser | `scale-N` | unsigned digits, 0 included | "scale--1" → nil | src/components/css/engine/css_parser.cr:193 | css/engine/css_parser_limits_spec.cr `.parse_utility scale-N and rotate-N` |
| css/parser | `rotate-N` | signed whole degrees | "rotate-1.5" → nil | src/components/css/engine/css_parser.cr:195 | css/engine/css_parser_limits_spec.cr `.parse_utility scale-N and rotate-N` |
| css/parser | `border-N` width (#173) | unsigned digits, 0 included → `Npx` (returned nil before #173) | "border--1" → nil (looked up as a color) | src/components/css/engine/css_parser.cr:129-134 | css/engine/css_parser_limits_spec.cr `.parse_utility border-N` |
| css/registry | `ComponentCSSRegistry.scoped` scope selector | nil (unscoped) or a non-blank selector without braces, one character and up | "", " ", ".a{", ".a}" → `ArgumentError` /component_css scope must be a CSS selector/ | src/components/css/component_css_registry.cr:24 | css/engine/css_parser_limits_spec.cr `ComponentCSSRegistry` › `.scoped` |

### Needs a platform lane

None. Every limit in this slice is reachable from the web build; nothing here needs AppKit, UIKit or JNI.

### Inputs with no limit today

These are public inputs that take any size. They are listed so a reviewer can decide whether each needs one;
none is documented as limited, so none is filed as a defect.

| Area | Input | What happens | Source (file:line) |
|---|---|---|---|
| reactive | WebSocket message and HTTP fallback body size | read whole (`gets_to_end`, `JSON.parse`) with no byte cap | src/components/reactive/reactive_handler.cr:91, :156 |
| reactive | number of sessions and registered components | grow without a cap until the session closes | src/components/reactive/reactive_handler.cr:26-33 |
| design_system | `Skeleton` `count` upper edge | renders exactly as many items as asked, up to Int32::MAX | src/components/design_system/primitives.cr:1490 |
| css/parser | `duration-X` | any text X becomes `Xms` | src/components/css/engine/css_parser.cr:164 |

## UI: the cross-platform view system

Each table uses the pull request template's Boundaries columns, so a pull
request body can copy its rows unchanged. A row is one public input: its valid
range, the code line that sets the limit, the smallest and largest valid
values, each value one step outside with the exact error (or the documented
fallback) the spec asserts, and the `path:line` of each `it` that proves an
edge. "Next float" means `Float64#next_float` / `#prev_float`, the smallest
step past a float edge.

### Effects: busy indicators

| Input | Valid range | Source of the limit (code file:line, plus the standard and section where one applies, e.g. HTML Living Standard §4.9.11) | Smallest valid | Largest valid | One step outside each, and the exact error asserted | Spec (path:line of each `it` that proves an edge) |
|---|---|---|---|---|---|---|
| `UI::Effects::SweepingShimmer` `band_width_fraction` (Float64) | 0.05 to 0.9 | src/ui/effects/sweeping_shimmer.cr:25 | 0.05 | 0.9 | `0.05.prev_float`, `0.9.next_float`, NaN, ±Infinity → `UI::Effects::InvalidOptionError` /\ASweepingShimmer band_width_fraction must be 0\.05 to 0\.9, got / | spec/web/ui/effects/busy_indicators_spec.cr:369, spec/web/ui/effects/busy_indicators_spec.cr:376 |
| `UI::Effects::FlowingGradient` `list_of_colors` size | 2 to 6 colors | src/ui/effects/flowing_gradient.cr:31 | 2 colors | 6 colors | 0 (empty list), 1 and 7 colors → `UI::Effects::InvalidOptionError` /\AFlowingGradient takes 2 to 6 colors, got N\z/ | spec/web/ui/effects/busy_indicators_spec.cr:394, spec/web/ui/effects/busy_indicators_spec.cr:401 |
| `UI::Effects::PulseRing` `ring_scale` (Float64) | 1.5 to 4.0 | src/ui/effects/pulse_ring.cr:28 | 1.5 | 4.0 | `1.5.prev_float`, `4.0.next_float`, NaN, ±Infinity → `UI::Effects::InvalidOptionError` /\APulseRing ring_scale must be 1\.5 to 4, got / | spec/web/ui/effects/busy_indicators_spec.cr:419, spec/web/ui/effects/busy_indicators_spec.cr:426 |
| `UI::Effects::DotRing` `dot_count` (Int32, as the API declares it) | 6 to 16 | src/ui/effects/dot_ring.cr:26 | 6 | 16 | 5 and 17 → `UI::Effects::InvalidOptionError` /\ADotRing dot_count must be 6 to 16, got N\z/ | spec/web/ui/effects/busy_indicators_spec.cr:447, spec/web/ui/effects/busy_indicators_spec.cr:456 |
| `UI::Effects::DotRing` `dot_diameter` (Float64) | 1.0 to 12.0 points | src/ui/effects/dot_ring.cr:29 | 1.0 | 12.0 | `1.0.prev_float`, `12.0.next_float`, NaN, ±Infinity → `UI::Effects::InvalidOptionError` /\ADotRing dot_diameter must be 1 to 12 points, got / | spec/web/ui/effects/busy_indicators_spec.cr:447, spec/web/ui/effects/busy_indicators_spec.cr:466 |
| `UI::Effects::StaggeredEntrance` `offset_points` (Float64) | 4.0 to 16.0 | src/ui/effects/staggered_entrance.cr:23 | 4.0 | 16.0 | `4.0.prev_float`, `16.0.next_float`, NaN, ±Infinity → `UI::Effects::InvalidOptionError` /\AStaggeredEntrance offset_points must be 4 to 16, got / | spec/web/ui/effects/busy_indicators_spec.cr:484, spec/web/ui/effects/busy_indicators_spec.cr:491 |
| `UI::Effects::MarqueeScroll` `copy_count` (Int32, as the API declares it) | 2 and up | src/ui/effects/marquee_scroll.cr:21 | 2 | unbounded | 1 → `ArgumentError` /holds at least two copies, not 1\z/. No upper edge: the count describes copies a renderer already built, so any Int32 up to `Int32::MAX` (asserted) is accepted | spec/web/ui/effects/busy_indicators_spec.cr:510, spec/web/ui/effects/busy_indicators_spec.cr:517 |
| `UI::Marquee#copy_count_to_cover(period)` (result, Int32) | 2 to `MAXIMUM_COPY_COUNT` (1,000) copies | src/ui/views/marquee.cr:38, src/ui/views/marquee.cr:48 | 2 (a period at least the window's width: 300.0 on a 300-point window) | 1,000 (width / period = 999) | `300.0.prev_float` → 3; width / period past 999 (`999.0.next_float`, a period of `0.0.next_float` or `1e-10`, an infinite width) → 1,000 (cap, #194; this raised `OverflowError` before); a period of 0, below 0, -Infinity, NaN or +Infinity, or a NaN width → 2 (fallback, no error) | spec/web/ui/effects/busy_indicators_spec.cr:533, spec/web/ui/effects/busy_indicators_spec.cr:542, spec/web/ui/effects/busy_indicators_spec.cr:549, spec/web/ui/effects/busy_indicators_spec.cr:556 |
| `UI::Marquee#item_rounds_per_copy` (result, Int32) | 1 to `MAXIMUM_ITEM_ROUNDS` (1,000) rounds | src/ui/views/marquee.cr:41, src/ui/views/marquee.cr:62 | 1 (spacing × items at least the window's width: 32.0 × 2 on a 64-point window) | 1,000 (width / (spacing × items) = 1,000) | spacing `32.0.prev_float` → 2; width / (spacing × items) past 1,000 (`1_000.0.next_float`, spacing `0.0.next_float`) → 1,000 (cap, #194; this raised `OverflowError` before); no items, or spacing of 0, `0.0.prev_float`, -1 or NaN → 1 (fallback, no error) | spec/web/ui/effects/busy_indicators_spec.cr:573, spec/web/ui/effects/busy_indicators_spec.cr:587, spec/web/ui/effects/busy_indicators_spec.cr:597, spec/web/ui/effects/busy_indicators_spec.cr:603 |
| `UI::DotRingLoader#dot_diameter` (15% of `diameter`, Float64) | result 1.0 to 12.0 points | src/ui/views/dot_ring_loader.cr:26 | 1.0 (diameter 1.0 / 0.15) | 12.0 (diameter 80.0) | diameter 6.6, 0 or -Infinity → 1.0 and 6.8 → 1.02 (clamp, no error); diameter `80.0.next_float` or +Infinity → 12.0 and 79.0 → 11.85; NaN diameter → NaN, which `#dot_ring` refuses with `UI::Effects::InvalidOptionError` /\ADotRing dot_diameter must be 1 to 12 points, got NaN\z/ | spec/web/ui/effects/busy_indicators_spec.cr:622, spec/web/ui/effects/busy_indicators_spec.cr:630, spec/web/ui/effects/busy_indicators_spec.cr:636, spec/web/ui/effects/busy_indicators_spec.cr:643 |
| `UI::DotRingLoader#dot_ring` `dot_count` (Int32, as the API declares it) | 6 to 16 | src/ui/effects/dot_ring.cr:26 | 6 | 16 | 5 and 17 → `UI::Effects::InvalidOptionError` /\ADotRing dot_count must be 6 to 16, got N\z/, passed through from `DotRing` | spec/web/ui/effects/busy_indicators_spec.cr:660, spec/web/ui/effects/busy_indicators_spec.cr:667 |

### Effects: surfaces, control shapes and web attributes

| Input | Valid range | Source of the limit (code file:line, plus the standard and section where one applies, e.g. HTML Living Standard §4.9.11) | Smallest valid | Largest valid | One step outside each, and the exact error asserted | Spec (path:line of each `it` that proves an edge) |
|---|---|---|---|---|---|---|
| `UI::Effects::FrostedMaterial` `brightness` (Float64?) | nil (the platform's own), or 0.8 to 1.4 | src/ui/effects/frosted_material.cr:67, src/ui/effects/frosted_material.cr:90 | 0.8 | 1.4 | `0.8.prev_float`, `1.4.next_float`, NaN, ±Infinity → `UI::Effects::InvalidOptionError` /\AFrostedMaterial brightness must be 0\.8 to 1\.4, got /; nil → the platform's own brightness | spec/web/ui/effects/surfaces_spec.cr:331, spec/web/ui/effects/surfaces_spec.cr:336, spec/web/ui/effects/surfaces_spec.cr:342 |
| `UI::Effects::BackgroundPattern` `cell_size` (Float64) | 4.0 to 128.0 points | src/ui/effects/background_pattern.cr:58, src/ui/effects/background_pattern.cr:77 | 4.0 | 128.0 | `4.0.prev_float`, `128.0.next_float`, NaN, ±Infinity → `UI::Effects::InvalidOptionError` /\ABackgroundPattern cell_size must be 4\.0 to 128\.0 points, got / | spec/web/ui/effects/surfaces_spec.cr:362, spec/web/ui/effects/surfaces_spec.cr:372 |
| `UI::Effects::BackgroundPattern` `mark_width` (Float64) | 0.5 to 64.0 points, and below `cell_size` | src/ui/effects/background_pattern.cr:59, src/ui/effects/background_pattern.cr:80 | 0.5 | 64.0, or `cell_size.prev_float` when the cell is smaller (`4.0.prev_float` in a 4-point cell) | `0.5.prev_float`, `64.0.next_float`, NaN, ±Infinity → `UI::Effects::InvalidOptionError` /\ABackgroundPattern mark_width must be 0\.5 to 64\.0 points and less than cell_size \(128\.0\), got /; a mark equal to `cell_size` → /less than cell_size \(4\.0\), got 4\.0\z/ | spec/web/ui/effects/surfaces_spec.cr:362, spec/web/ui/effects/surfaces_spec.cr:380, spec/web/ui/effects/surfaces_spec.cr:388 |
| `UI::Effects::ShapeTransformation` `pill_diameter` (Float64?) | nil (a full pill), or 16.0 to 96.0 points | src/ui/effects/shape_transformation.cr:81, src/ui/effects/shape_transformation.cr:112 | 16.0 | 96.0 | `16.0.prev_float`, `96.0.next_float`, NaN, ±Infinity → `UI::Effects::InvalidOptionError` /\AShapeTransformation pill_diameter must be 16\.0 to 96\.0 points, got /; nil → a full pill | spec/web/ui/effects/shape_transformation_spec.cr:178, spec/web/ui/effects/shape_transformation_spec.cr:182, spec/web/ui/effects/shape_transformation_spec.cr:191 |
| `UI::Effects::ShapeTransformation` `rest_corner_radius` (Float64) | 0.0 to 48.0 points | src/ui/effects/shape_transformation.cr:82, src/ui/effects/shape_transformation.cr:116 | 0.0 | 48.0 | `0.0.prev_float`, `48.0.next_float`, NaN, ±Infinity → `UI::Effects::InvalidOptionError` /\AShapeTransformation rest_corner_radius must be 0\.0 to 48\.0 points, got / | spec/web/ui/effects/shape_transformation_spec.cr:182, spec/web/ui/effects/shape_transformation_spec.cr:199 |
| `UI::Effects::PressSqueeze` `scale` (Float64) | 0.85 to 0.99 | src/ui/effects/press_squeeze.cr:28, src/ui/effects/press_squeeze.cr:36 | 0.85 | 0.99 | `0.85.prev_float`, `0.99.next_float`, NaN, ±Infinity → `UI::Effects::InvalidOptionError` /\APressSqueeze scale must be 0\.85 to 0\.99, got / | spec/web/ui/effects/control_shapes_spec.cr:301, spec/web/ui/effects/control_shapes_spec.cr:308 |
| `UI::Effects::LitButton` `corner_radius` (Float64) | 0.0 to 32.0 points | src/ui/effects/lit_button.cr:32, src/ui/effects/lit_button.cr:43 | 0.0 | 32.0 | `0.0.prev_float`, `32.0.next_float`, NaN, ±Infinity → `UI::Effects::InvalidOptionError` /\ALitButton corner_radius must be 0\.0 to 32\.0, got / | spec/web/ui/effects/control_shapes_spec.cr:326, spec/web/ui/effects/control_shapes_spec.cr:333 |
| `UI::Effect::CustomProperty` property name | `--ap-` then kebab segments of `[a-z0-9]` (`\A--ap-[a-z0-9]+(?:-[a-z0-9]+)*\z`) | src/ui/effect.cr:117 | `--ap-a` | unbounded | `--ap-`, `--ap-a-`, `--ap-a--b`, `--ap-Band`, `--ap-a\n` → `UI::Effect::InvalidWebAttributeError` /must look like --ap-name-in-kebab-case\z/. No upper edge: the name is checked by pattern, and each effect writes a fixed name | spec/web/ui/effects/effect_spec.cr:342, spec/web/ui/effects/effect_spec.cr:354 |
| `UI::Effect::CustomProperty` CSS value | 1 or more characters of `A-Za-z0-9 .,%()/#+-_*` (`\A…+\z`) | src/ui/effect.cr:118 | `"0"` (one character) | unbounded | `""`, `;`, `:`, `"`, `'`, `{`, `<`, `"\n"`, `"0\n"` → `UI::Effect::InvalidWebAttributeError` /has a value with characters CSS values do not need: /. No upper edge: each effect writes a short value it computes itself | spec/web/ui/effects/effect_spec.cr:347, spec/web/ui/effects/effect_spec.cr:362 |
| `UI::Effect::DataAttribute` attribute name | `data-ap-` then kebab segments (`\Adata-ap-[a-z0-9]+(?:-[a-z0-9]+)*\z`), and not one of the 4 reserved names | src/ui/effect.cr:144, src/ui/effect.cr:148 | `data-ap-a` | unbounded | `data-ap-`, `data-ap-a-`, `data-ap-A`, `data-ap-a\n` → `UI::Effect::InvalidWebAttributeError` /must look like data-ap-name-in-kebab-case\z/; each reserved name → /belongs to the web renderer and runtime, not to an effect\z/. No upper edge: checked by pattern | spec/web/ui/effects/effect_spec.cr:382, spec/web/ui/effects/effect_spec.cr:393, spec/web/ui/effects/effect_spec.cr:401 |
| `UI::Effect::DataAttribute` attribute value | kebab segments of `[a-z0-9]` (`\A[a-z0-9]+(?:-[a-z0-9]+)*\z`) | src/ui/effect.cr:145 | `"b"` (one character) | unbounded | `""`, `busy-`, `Busy`, `a b`, `"b\n"` → `UI::Effect::InvalidWebAttributeError` /needs a kebab-case value, got /. No upper edge: checked by pattern | spec/web/ui/effects/effect_spec.cr:386, spec/web/ui/effects/effect_spec.cr:410 |
| `UI::Effect::WebAttributes` effect name | a letter, then `[a-z0-9]`, in kebab segments (`\A[a-z][a-z0-9]*(?:-[a-z0-9]+)*\z`) | src/ui/effect.cr:186 | `"a"` (one letter) | unbounded | `""`, `2glow`, `glow-`, `"glow\n"` → `UI::Effect::InvalidWebAttributeError` /must be kebab-case, for example "sweeping-shimmer"\z/. No upper edge: checked by pattern | spec/web/ui/effects/effect_spec.cr:428, spec/web/ui/effects/effect_spec.cr:435 |
