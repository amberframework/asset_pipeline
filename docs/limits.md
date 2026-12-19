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

### Design tokens

| Input | Valid range | Source of the limit (code file:line, plus the standard and section where one applies, e.g. HTML Living Standard §4.9.11) | Smallest valid | Largest valid | One step outside each, and the exact error asserted | Spec (path:line of each `it` that proves an edge) |
|---|---|---|---|---|---|---|
| `UI::DesignTokens::Color.hex` digits | 6 or 8 hex digits (`0-9`, `a-f`, `A-F`), `#` optional | src/ui/design_tokens.cr:199 | 6 digits (`#a0b1c2`, `a0b1c2`); each digit range from its first to its last character (`0`, `9`, `a`, `f`, `A`, `F`) | 8 digits (`#a0b1c280`, `a0b1c280`, `#ffffff9A`) | `""`, `#`, 5, 7 and 9 digits, and the character one step outside each digit range (`/`, `:`, `@`, `G`, `` ` ``, `g`) in a color pair or the alpha pair, or a sign or space (#182) → `ArgumentError` "Invalid hex color: <value>" | spec/web/ui/design_tokens_spec.cr:194, spec/web/ui/design_tokens_spec.cr:203, spec/web/ui/design_tokens_spec.cr:214, spec/web/ui/design_tokens_spec.cr:222, spec/web/ui/design_tokens_spec.cr:228 |
| `UI::DesignTokens::Color.parse_oklch` component count | 3 components, plus an optional `/ alpha` | src/ui/design_tokens.cr:223 | 3 components | 3 components and an alpha | `""`, `oklch()`, 2 and 4 components, and a component or alpha that is not a number (`x`) → `ArgumentError` "Invalid oklch() literal: <css>" (#198; `String#to_f`'s own error escaped before) | spec/web/ui/design_tokens_spec.cr:242, spec/web/ui/design_tokens_spec.cr:249 |
| `UI::DesignTokens::Color#to_hex` channels | 0.0 to 1.0 → `00` to `ff` | src/ui/design_tokens.cr:253 | 0.0 → `00` | 1.0 → `ff` | one 1/255 step past either end → clamped to `00` / `ff` (no error) | spec/web/ui/design_tokens_spec.cr:263, spec/web/ui/design_tokens_spec.cr:276 |
| `UI::DesignTokens::Color#to_hex` alpha | below 1.0 → an `aa` pair | src/ui/design_tokens.cr:256 | 0.0 → `00` | `1.0.prev_float` → `ff`; 254 / 255 → `fe` | 1.0, `1.0.next_float` and 1.5 → no pair; -1 / 255 → `00` (clamp, no error) | spec/web/ui/design_tokens_spec.cr:267, spec/web/ui/design_tokens_spec.cr:281 |
| `UI::DesignTokens::Color#to_rgba_css` channels | 0 to 255 | src/ui/design_tokens.cr:251 | 0 | 255 | one 1/255 step past either end → clamped to 0 / 255 (no error) | spec/web/ui/design_tokens_spec.cr:298, spec/web/ui/design_tokens_spec.cr:304 |
| `UI::DesignTokens::Color#to_rgb_triple_css` channels | 0 to 255 | src/ui/design_tokens.cr:268 | 0 | 255 | one 1/255 step past either end → clamped to 0 / 255 (no error) | spec/web/ui/design_tokens_spec.cr:318, spec/web/ui/design_tokens_spec.cr:324 |
| `UI::DesignTokens::Color#to_android_argb` channels and alpha (packed Int32, as the API declares it) | 0 to 255 each | src/ui/design_tokens.cr:296 | 0 (alpha 0.0 packs to 0) | 255 (`0xffff00ff`) | one 1/255 step past either end → clamped to 0 / 255 (no error) | spec/web/ui/design_tokens_spec.cr:339, spec/web/ui/design_tokens_spec.cr:346 |
| `UI::DesignTokens::ColorMath.mix` fraction | 0.0 to 1.0 | src/ui/design_tokens/theme_colors.cr:58 | 0.0 (the first color) | 1.0 (the second color) | `0.0.prev_float`, `1.0.next_float`, -5 and 5 → clamped to the nearer end (no error) | spec/web/ui/design_tokens/theme_colors_spec.cr:250, spec/web/ui/design_tokens/theme_colors_spec.cr:257 |
| `UI::DesignTokens::StateTint` fractions (hover, pressed, disabled, selection), checked by `ThemeColors.new` | 0.0 to 1.0 each | src/ui/design_tokens/theme_colors.cr:130 | 0.0 | 1.0 | `0.0.prev_float`, `1.0.next_float`, NaN, ±Infinity → `ArgumentError` /\AStateTint fractions are shares of a mix, from 0\.0 to 1\.0; got / | spec/web/ui/design_tokens/theme_colors_spec.cr:278, spec/web/ui/design_tokens/theme_colors_spec.cr:285 |
| `UI::DesignTokens::WebGenerator.generate` material intensity | 0 to 2 | src/ui/design_tokens/generators/web_generator.cr:95 | 0 | 2 | -0.000001 → 0 and 2.000001 → 2, the smallest step the generator writes (`%.6f`) (clamp, no error) | spec/web/ui/design_tokens/theme_colors_spec.cr:310, spec/web/ui/design_tokens/theme_colors_spec.cr:317 |
| `UI::DesignTokens::Material#thickness_for_brand` buckets | ≤ 0.3, ≤ 0.7, ≤ 1.3, ≥ 1.8 | src/ui/design_tokens/material.cr:201 | 0.3 → UltraThin | 0.7 → Thin | 0.30001 and 0.70001 move up a bucket (no error) | spec/web/ui/design_tokens/material_spec.cr:131, spec/web/ui/design_tokens/material_spec.cr:140 |

### Views

| Input | Valid range | Source of the limit (code file:line, plus the standard and section where one applies, e.g. HTML Living Standard §4.9.11) | Smallest valid | Largest valid | One step outside each, and the exact error asserted | Spec (path:line of each `it` that proves an edge) |
|---|---|---|---|---|---|---|
| `UI::Avatar` `diameter` (constructor and `#diameter=`, Float64) | 16.0 to 512.0 points | src/ui/views/avatar.cr:37, src/ui/views/avatar.cr:62 | 16.0 | 512.0 | `16.0.prev_float`, `512.0.next_float`, NaN, ±Infinity → `ArgumentError` /\AUI::Avatar diameter must be 16\.0 to 512\.0 points, got /; the setter keeps the last good diameter | spec/web/ui/effects/surfaces_spec.cr:404, spec/web/ui/effects/surfaces_spec.cr:411, spec/web/ui/effects/surfaces_spec.cr:427, spec/web/ui/effects/surfaces_spec.cr:437 |
| `UI::Label#tracking=` (Float64) | -1000.0 to 1000.0 points, finite | src/ui/views/label.cr:117 | -1000.0 | 1000.0 | -1000.5, 1000.5, NaN, ±Infinity → `UI::TypographyError` | spec/web/ui/label_text_craft_spec.cr:50 |
| `UI::Label#line_height=` (Float64?) | nil, or above 0 to 10000.0 points | src/ui/views/label.cr:114 | the smallest float above 0 | 10000.0 | 0, negative, 10000.5, NaN, +Infinity → `UI::TypographyError` | spec/web/ui/label_text_craft_spec.cr:62, spec/web/ui/label_text_craft_spec.cr:71 |
| `UI::LinearGradient` stop count | 2 stops and up | src/ui/view.cr:368 | 2 | unbounded | 0 and 1 stops → `UI::SurfaceCraftError` /\AA linear gradient requires at least two stops\z/. No upper edge: each stop is a small value the caller lists by hand | spec/web/ui/surface_style_spec.cr:117, spec/web/ui/surface_style_spec.cr:138 |
| `UI::LinearGradient` stop position (Float64) | 0.0 to 1.0 | src/ui/view.cr:371 | 0.0 | 1.0 | `0.0.prev_float`, `1.0.next_float`, NaN, ±Infinity → `UI::SurfaceCraftError` /\AGradient stop positions must be between 0 and 1\z/ | spec/web/ui/surface_style_spec.cr:117, spec/web/ui/surface_style_spec.cr:124 |
| `UI::LinearGradient` stop order | each position at or after the one before | src/ui/view.cr:374 | equal neighboring positions (0.5, 0.5) | ascending positions | a stop one float step before the stop ahead of it → `UI::SurfaceCraftError` /\AGradient stop positions must be in ascending order\z/ | spec/web/ui/surface_style_spec.cr:117, spec/web/ui/surface_style_spec.cr:132 |
| `UI::Accordion#open_index=` (Int32?, as the API declares it) | nil, or 0 to sections - 1 | src/ui/views/accordion.cr:82 | 0 (and nil) | sections - 1 (2 of 3) | -1 and the section count (3), and 0 on an accordion with no sections → `UI::Accordion::SectionOutOfRangeError` /\Aopen_index N is outside the accordion's M sections/ | spec/web/ui/overlays/overlays_spec.cr:356, spec/web/ui/overlays/overlays_spec.cr:364, spec/web/ui/overlays/overlays_spec.cr:372, spec/web/ui/overlays/overlays_spec.cr:384 |
| `UI::ColorSwatchPicker` palette size | 1 swatch and up | src/ui/views/color_swatch_picker.cr:60 | 1 swatch | unbounded | 0 swatches → `UI::SurfaceCraftError` "at least one swatch". No upper edge: the caller lists the palette by hand | spec/web/ui/control_looks_spec.cr:215 |
| `UI::ColorSwatchPicker#selected_swatch` index (Int32, as the API declares it) | 0 to size - 1 | src/ui/views/color_swatch_picker.cr:65 | 0 | size - 1 (2 of 3) | -1 and the size (3) → nil (no error) | spec/web/ui/control_looks_spec.cr:231 |
| `UI::Gauge` value (Float64) | minimum to maximum | src/ui/views/gauge.cr:166, src/ui/views/gauge.cr:56 | the minimum (0.0) → fraction 0 | the maximum (100.0) → fraction 1 | `0.0.prev_float` → 0 and `100.0.next_float` → 100 (held at that end); a maximum at or below the minimum → fraction 0, value = minimum (no error) | spec/web/ui/views_spec.cr:3346, spec/web/ui/views_spec.cr:3353, spec/web/ui/views_spec.cr:3359, spec/web/ui/views_spec.cr:3375, spec/web/ui/views_spec.cr:3382 |
| `UI::ActivityRing` value (Float64) | minimum to maximum | src/ui/views/activity_ring.cr:165, src/ui/views/activity_ring.cr:55 | the minimum (0.0) → fraction 0 | the maximum (100.0) → fraction 1 | `0.0.prev_float` → 0 and `100.0.next_float` → 100 (held at that end); a maximum at or below the minimum → fraction 0, value = minimum (no error) | spec/web/ui/views_spec.cr:3398, spec/web/ui/views_spec.cr:3405, spec/web/ui/views_spec.cr:3411, spec/web/ui/views_spec.cr:3427, spec/web/ui/views_spec.cr:3434 |
| `UI::Theme#to_css_custom_properties` channels | 0 to 255 | src/ui/theme.cr:265 | 0 | 255 | one 1/255 step past either end → clamped to 0 / 255 (no error) | spec/web/ui/views_spec.cr:3452, spec/web/ui/views_spec.cr:3460 |

### Layout, windows and actions

| Input | Valid range | Source of the limit (code file:line, plus the standard and section where one applies, e.g. HTML Living Standard §4.9.11) | Smallest valid | Largest valid | One step outside each, and the exact error asserted | Spec (path:line of each `it` that proves an edge) |
|---|---|---|---|---|---|---|
| `UI::AspectRatio` width and height terms (Float64) | above 0 to `Float64::MAX`, finite | src/ui/layout/aspect_ratio.cr:28 | `0.0.next_float` | `Float64::MAX` | 0 as either term, +Infinity, NaN → `ArgumentError` /terms must be finite and greater than 0/ | spec/web/ui/layout/layout_utilities_spec.cr:368, spec/web/ui/layout/layout_utilities_spec.cr:377 |
| `UI::CounterStyle#representation` value, Chinese styles | -9999 to 9999 | src/ui/layout/counter_style.cr:11 | -9999 | 9999 | -10000 and 10000 → cjk-decimal digits (fallback, no error) | spec/web/ui/layout/layout_utilities_spec.cr:393, spec/web/ui/layout/layout_utilities_spec.cr:401 |
| `UI::WindowSize#clamp` width and height (Float64) | the minimum to the maximum, per side | src/ui/windows.cr:18 | the minimum (400 × 300) | the maximum (1600 × 1000) | one float step under the minimum → the minimum, one over the maximum → the maximum; crossed bounds → the maximum wins; a side with no bound → unchanged (no error) | spec/web/ui/windows_spec.cr:89, spec/web/ui/windows_spec.cr:94, spec/web/ui/windows_spec.cr:100, spec/web/ui/windows_spec.cr:106 |
| `UI::Windows.configure` width and height pairs | both or neither | src/ui/windows.cr:158 | neither | both | a width or a height alone → `ArgumentError` /window width and height must be provided together/ | spec/web/ui/windows_spec.cr:120, spec/web/ui/windows_spec.cr:127 |
| `UI::Action#report_progress` fraction (Float64) | 0.0 to 1.0 | src/ui/action.cr:58 | 0.0 | 1.0 | `0.0.prev_float`, -3 → 0.0 and `1.0.next_float`, 7 → 1.0 (clamp, no error) | spec/web/ui/action_contract_spec.cr:495, spec/web/ui/action_contract_spec.cr:505 |

### Web renderer, icons and platform services

| Input | Valid range | Source of the limit (code file:line, plus the standard and section where one applies, e.g. HTML Living Standard §4.9.11) | Smallest valid | Largest valid | One step outside each, and the exact error asserted | Spec (path:line of each `it` that proves an edge) |
|---|---|---|---|---|---|---|
| `UI::PageControl` `current` on the web (Int32, as the API declares it) | 0 to total - 1 | src/ui/renderers/web_renderer.cr:2325 | 0 ("Page 1 of 4") | total - 1 ("Page 4 of 4") | -1 → page 1 and total → page 4 (held at the nearer end, no error) | spec/web/ui/renderers/web_renderer_spec.cr:1002 |
| `UI::PageControl` `total` on the web (Int32, as the API declares it) | 1 and up | src/ui/renderers/web_renderer.cr:2324 | 1 | unbounded | 0 and -3 → one page (no error). No upper edge: the renderer draws one dot per page the caller asks for | spec/web/ui/renderers/web_renderer_spec.cr:1009 |
| `UI::RatingIndicator` `value` on the web (Float64) | 0 to `max` | src/ui/renderers/web_renderer.cr:2426 | 0.0 ("0 out of 5 stars") | `max` ("5 out of 5 stars") | `0.0.prev_float` → 0 and `5.0.next_float` → 5 (held at that end); `max` 0 → no stars (no error) | spec/web/ui/renderers/web_renderer_spec.cr:1017, spec/web/ui/renderers/web_renderer_spec.cr:1024 |
| expressive `UI::Slider` handle position on the web (Float64) | the minimum to the maximum → 0% to 100% | src/ui/renderers/web/expressive_slider.cr:62 | the minimum → 0% | the maximum → 100% | -1 and 101 on 0..100 → 0% and 100%; a maximum equal to or below the minimum → 0% (no error) | spec/web/ui/effects/expressive_slider_spec.cr:192, spec/web/ui/effects/expressive_slider_spec.cr:199, spec/web/ui/effects/expressive_slider_spec.cr:205 |
| `UI::Icons::PathData.parse` arc flags | `0` or `1` (SVG 2 path data, §9.3.8) | src/ui/icons/path_data.cr:167 | `0` | `1` | `2` and `-` → `UI::Icons::PathDataError` /arc flag must be 0 or 1/ | spec/web/ui/icons/path_data_spec.cr:134, spec/web/ui/icons/path_data_spec.cr:141 |
| `UI::QuickAction` type and title | 1 or more non-whitespace characters | src/ui/quick_actions.cr:19, src/ui/quick_actions.cr:20 | 1 character | unbounded | `""` and `" \t\n"` → `ArgumentError` /quick action type cannot be blank/, /quick action title cannot be blank/. No upper edge: the platform shortens long titles itself | spec/web/ui/quick_actions_spec.cr:59, spec/web/ui/quick_actions_spec.cr:66 |
| `UI::LiveActivityUpdateIntent` identifier | 1 or more non-whitespace characters | src/ui/live_activities.cr:27 | 1 character | unbounded | `""` and `" \t\n"` → `ArgumentError` /update intent identifier cannot be blank/. No upper edge: an identifier the app names | spec/web/ui/live_activities_spec.cr:104, spec/web/ui/live_activities_spec.cr:110 |
| `UI::LiveActivity` attributes type | 1 or more non-whitespace characters | src/ui/live_activities.cr:64 | 1 character | unbounded | `""` and `" \t\n"` → `ArgumentError` /attributes type cannot be blank/. No upper edge: a Swift type name the app declares | spec/web/ui/live_activities_spec.cr:126, spec/web/ui/live_activities_spec.cr:132 |
| `UI::NotificationAction` identifier and title | 1 or more non-whitespace characters | src/ui/notifications.cr:67, src/ui/notifications.cr:68 | 1 character | unbounded | `""` and `" \t\n"` → `ArgumentError` /notification action identifier cannot be blank/, /notification action title cannot be blank/. No upper edge: the platform shortens long titles itself | spec/web/ui/notifications_spec.cr:122, spec/web/ui/notifications_spec.cr:133 |
| `UI::NotificationAction` kind | `[a-z0-9_]` after normalizing to snake case | src/ui/notifications.cr:118 | 1 character (`x`) | unbounded | `--` and `""` (no letters or digits) → `"default"` (fallback, no error). No upper edge: the kind is matched against a short list | spec/web/ui/notifications_spec.cr:122, spec/web/ui/notifications_spec.cr:127, spec/web/ui/notifications_spec.cr:140 |
| `UI::NotificationCategory` identifier | 1 or more non-whitespace characters | src/ui/notifications.cr:180 | 1 character | unbounded | `""` and `" \t\n"` → `ArgumentError` /notification category identifier cannot be blank/. No upper edge: an identifier the app names | spec/web/ui/notifications_spec.cr:156, spec/web/ui/notifications_spec.cr:162 |
| `UI::NotificationRequest#effective_delay_seconds` (Float64) | above 0 (one-shot); 60 and up (repeating) | src/ui/notifications.cr:43 | `0.0.next_float` (one-shot); 60.0 (repeating) | unbounded | 0 and -1 → 0.25 (one-shot); `60.0.prev_float` and 0 → 60 (repeating) (fallback, no error). No upper edge: the platform schedules any later time | spec/web/ui/notifications_spec.cr:178, spec/web/ui/notifications_spec.cr:182, spec/web/ui/notifications_spec.cr:188, spec/web/ui/notifications_spec.cr:194 |

### Needs a platform lane

These limits live in AppKit, UIKit or Android (JNI) code, or only compile for
an Apple target, so no web spec proves them.

| Area | Input | Accepted range | Outside edge → result | Source (file:line) |
|---|---|---|---|---|
| App | `UI::App.run` `width`, `height` | finite, above 0 | 0, negative, NaN, infinity → `ArgumentError` /must be a finite number of points greater than zero/ (compiles only for -Dmacos / iOS) | src/ui/app.cr:113 |
| Actions | `ActionWorkers.worker_count` | performance cores, or CPU count - 1, at least 1 | (machine-dependent) | src/ui/action.cr:163 |
| Fonts | `FontRegistry.register_bundled_font_file` | a .ttf/.otf path on macOS and iOS | other platforms → false | src/ui/font_registry.cr:10 |
| AppKit | `PageControl` `current` | 0 to total - 1 | held at the nearer end | src/ui/renderers/appkit_renderer.cr:4115 |
| AppKit | chart bar and column width | 8 to 60 points | clamped | src/ui/renderers/appkit_renderer.cr:3420, :3496 |
| AppKit | visible-rows spare row pool | 16 rows | further rows are not kept | src/ui/renderers/appkit/visible_rows.cr:130 |
| AppKit | visible-rows idle measuring budget | 4 ms per pass | measuring stops for the pass | src/ui/renderers/appkit/visible_rows.cr:112 |
| UIKit | `PageControl` `current` | 0 to total - 1 | held at the nearer end | src/ui/renderers/uikit_renderer.cr:3674 |
| UIKit | `RatingIndicator` `value` | 0 to max | held at that end | src/ui/renderers/uikit_renderer.cr:3852 |
| UIKit | chart bar and column width | 8 to 56 points | clamped | src/ui/renderers/uikit_renderer.cr:2977, :3048 |
| UIKit | map zoom level | 1 to 18 | clamped | src/ui/renderers/uikit_renderer.cr:4209 |
| Android | slider step count | 1 to 10000 | clamped | src/ui/renderers/android_renderer.cr:886 |
| Android | progress value | 0 to 10000 | clamped | src/ui/renderers/android_renderer.cr:1013 |
| Android | `Picker` `selected_index` | 0 to options - 1 | held at the nearer end | src/ui/renderers/android_renderer.cr:1198 |
| Android | `PageControl` `current` | 0 to total - 1 | held at the nearer end | src/ui/renderers/android_renderer.cr:1536 |
| Android | `RatingIndicator` `value` | 0 to max | held at that end | src/ui/renderers/android_renderer.cr:1628 |
| Android | color channels and alpha | 0 to 255 | clamped | src/ui/renderers/android_renderer.cr:3187 |
