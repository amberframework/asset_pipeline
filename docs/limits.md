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
| cache/memory store | `MemoryCacheStore.new(maximum_bytes)`, one entry's charge (key + payload + 160) | charge ≤ `maximum_bytes` (stored at exactly the budget) | charge = budget + 1 → not stored, `exists?` false, `stored_bytes` 0 | src/components/cache/memory_cache_store.cr:244 | cache/bounded_memory_store_spec.cr `#maximum_bytes` › `at the boundary: an entry whose charge equals the whole budget`, `just past the boundary: an entry one byte larger than the whole budget` |
| cache/memory store | `maximum_bytes` lower edge | 160 stores the smallest entry (empty key, empty value; empty keys are accepted); 1 + 160 stores a 1-byte key with an empty value | 159 → the empty entry is not stored; 0 → stores nothing (`stores nothing when the budget is zero`); -1 → treated as zero, stores nothing | src/components/cache/memory_cache_store.cr:228, :238, :244 | cache/bounded_memory_store_spec.cr `#maximum_bytes` › `at the boundary: ...`, `just past the boundary: ...`; existing `the byte budget` › `stores nothing when the budget is zero` |
| cache/memory store | `MemoryCacheStore.new` default budget | 32 MiB (33,554,432 bytes) | n/a (a default) | src/components/cache/memory_cache_store.cr:11 | cache/bounded_memory_store_spec.cr `defaults to a 32 MiB budget` |
| cache/memory store | cleared keys remembered for the stale-write guard (`FORGOTTEN_KEY_LIMIT`) | 4096 clears since a render began: an unrelated write from that render is stored | 4097 clears → the oldest record drops, the render can no longer be checked, `write_unless_cleared` returns false | src/components/cache/memory_cache_store.cr:20, :323 | cache/bounded_memory_store_spec.cr `FORGOTTEN_KEY_LIMIT` › `at the boundary: 4096 cleared keys`, `just past the boundary: 4097 cleared keys` |
| cache/memory store | cleared key prefixes remembered (`FORGOTTEN_PREFIX_LIMIT`) | 256 prefix clears since a render began: an unrelated write is stored | 257 prefix clears → `write_unless_cleared` returns false | src/components/cache/memory_cache_store.cr:24, :334 | cache/bounded_memory_store_spec.cr `FORGOTTEN_PREFIX_LIMIT` › `at the boundary: 256 cleared prefixes`, `just past the boundary: 257 cleared prefixes` |

### Cache: page cache and stored pages

| Area | Input | Accepted range | Outside edge → result | Source (file:line) | Spec (file + `describe`/`it` name) |
|---|---|---|---|---|---|
| cache/page cache | cleared pages remembered for a fragment build (`CLEARED_MARK_LIMIT`) | 8192 cleared pages: the oldest still builds with fragments | 8193 → the oldest mark drops (no fragment build), the newest is kept | src/components/cache/page_cache.cr:33, :219 | cache/page_cache_spec.cr `CLEARED_MARK_LIMIT` › `at the boundary: 8192 cleared pages`, `just past the boundary: 8193 cleared pages` |
| cache/stored page | `StoredPage.from_bytes` payload length (all encoded bytes, header included) | ≥ `HEADER_BYTES` (30): a bare header with every field empty reads as a page | 29 bytes → nil | src/components/cache/stored_page.cr:82 | cache/page_cache_spec.cr `.from_bytes` › `at the boundary: a payload of exactly the header`, `just past the boundary: a payload one byte shorter than the header` |
| cache/stored page | format marker byte | `0xA7` | `0xA6` → nil | src/components/cache/stored_page.cr:82 | cache/page_cache_spec.cr `.from_bytes` › `returns nil for a payload without the format marker` |
| cache/stored page | declared field sizes vs payload length | `HEADER_BYTES` + sum of the seven sizes = payload length | one byte more or less → nil | src/components/cache/stored_page.cr:84-85 | cache/page_cache_spec.cr `.from_bytes` › `at the boundary: declared field sizes that sum to the payload after the header`, `just past the boundary: declared field sizes one byte off the payload after the header` |
| cache/page answer | `Accept-Encoding` quality: `PageAnswer.refuses_coding?` | `q=0`, `q=0.`, `q=0.000` refuse the coding | `q=0.001`, `q=00`, `q=1` keep it | src/components/cache/page_answer.cr:98 | cache/page_answer_spec.cr `.refuses_coding?` (existing: `refuses a coding whose last parameter is a zero quality`, `keeps a coding whose last parameter is not a zero quality`) |

### Elements: table spans and form controls

| Area | Input | Accepted range | Outside edge → result | Source (file:line) | Spec (file + `describe`/`it` name) |
|---|---|---|---|---|---|
| elements/tables | `Td`/`Th` `colspan`, `rowspan` | "1" to "2147483647" (Int32::MAX) | "0" → `ArgumentError` /must be at least 1/; "-1", "" → `ArgumentError` /must be a positive integer/; "2147483648" → `ArgumentError` /Invalid Int32/ | src/components/elements/tables/table_elements.cr:57-63, :79-85 | elements/tables/table_elements_limits_spec.cr `table cell spans` › `#colspan`, `#rowspan` › `at the boundary: 1 and Int32::MAX`, `just past the boundary: 0, -1, Int32::MAX + 1 and empty` |
| elements/tables | `Th` `scope` | row, col, rowgroup, colgroup (case-sensitive) | "Row", "cell", "" → `ArgumentError` /Invalid scope value: …/ | src/components/elements/tables/table_elements.cr:52 | elements/tables/table_elements_limits_spec.cr `Th` › `#scope` › `at the boundary: …`, `just past the boundary: …` |
| elements/tables | `Colgroup`/`Col` `span` | "1" to "2147483647" | "0" → `ArgumentError` /span must be at least 1/; "-1", "" → `ArgumentError` /must be a positive integer/; "2147483648" → `ArgumentError` /Invalid Int32/ | src/components/elements/tables/table_elements.cr:108, :130 | elements/tables/table_elements_limits_spec.cr `column spans` › `#span` › `at the boundary: 1 and Int32::MAX`, `just past the boundary: 0, -1, Int32::MAX + 1 and empty` |
| elements/forms | `Textarea` `rows`, `cols` | "1" to "2147483647" | "0" → `ArgumentError` /must be at least 1/; "-1", "" → `ArgumentError` /must be a positive integer/; "2147483648" → `ArgumentError` /Invalid Int32/ | src/components/elements/forms/form_controls.cr:24 | elements/forms/form_controls_limits_spec.cr `Textarea` › `#rows`, `#cols` |
| elements/forms | `Textarea` `wrap` | soft, hard | "off", "" → `ArgumentError` /Invalid wrap value: …/ | src/components/elements/forms/form_controls.cr:31 | elements/forms/form_controls_limits_spec.cr `Textarea` › `#wrap` |
| elements/forms | `Select` `size` | "0" and up on this branch ("0" is accepted until #171 is fixed later in this stack, PR #179); no upper bound (never parsed, "99999999999" kept) | "-1", "" → `ArgumentError` /size must be a positive integer/ | src/components/elements/forms/form_controls.cr:53 | elements/forms/form_controls_limits_spec.cr `Select` › `#size` |
| elements/forms | `Progress` `value`, `max` | "0", ".5", any unsigned decimal up to `Float64::MAX` ("1" + 308 zeros kept) | "-1" → `ArgumentError` /must be a number/ (the "must be non-negative" check at :233 is unreachable); "1.", "" → `ArgumentError` /must be a number/; "2" + 308 zeros → `ArgumentError` /Invalid Float64/ (from `String#to_f` at :233) | src/components/elements/forms/form_controls.cr:228-235 | elements/forms/form_controls_limits_spec.cr `Progress` |
| elements/forms | `Meter` `value`, `min`, `max`, `low`, `high`, `optimum` | signed decimals such as "-1.5"; no lower or upper bound ("9" × 400 and "-" + "9" × 400 kept as text) | "-", "1.", "--1", "" → `ArgumentError` /must be a number/ | src/components/elements/forms/form_controls.cr:251 | elements/forms/form_controls_limits_spec.cr `Meter` |
| elements/forms | `Optgroup` `label` | one character and up; no upper bound (display text) | "" → `ArgumentError` /optgroup requires a label attribute/ | src/components/elements/forms/form_controls.cr:98 | elements/forms/form_controls_limits_spec.cr `Optgroup` › `#label` |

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
| elements/forms | `Form` `method` | GET, POST in any case | "PUT" → /Invalid form method/ | src/components/elements/forms/form.cr:26 | elements/attribute_value_sets_limits_spec.cr `Form` › `keeps method to GET and POST in any case` |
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
