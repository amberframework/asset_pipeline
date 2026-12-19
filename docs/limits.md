# Limits

Every public input limit in asset_pipeline: each size, length, count, range and allowed set of values,
with the spec that proves it. Each limit is accepted at its edges, refused one step outside them, and
refused with the expected error (or the documented fallback). New limits add a row here in the same
pull request as their boundary spec.

## Core: FrontLoader, import maps, WebMCP, images and text scanning

Each row is one public input limit in the core slice (`src/asset_pipeline.cr`,
`src/asset_pipeline/**`, `src/import_map/**`, `src/generators/**`, `src/lsp_rules/**`), in the
pull request template's Boundaries columns: the valid range, where the limit lives, the smallest and
largest valid values, each value one step outside with the exact error asserted (or the fallback),
and the `path:line` of each `it` that proves an edge. "unbounded" in Largest valid names an input
with no upper edge, and the outside cell says why.

### Images (face crops)

| Input | Valid range | Source of the limit (code file:line, plus the standard and section where one applies, e.g. RFC and section) | Smallest valid | Largest valid | One step outside each, and the exact error asserted | Spec (path:line of each `it` that proves an edge) |
|---|---|---|---|---|---|---|
| `FaceCrop.new` image width and height | `Float64::MIN_POSITIVE` and up, with no upper edge | src/asset_pipeline/images/face_crop.cr:66 | `Float64::MIN_POSITIVE` | unbounded (`Float64::MAX` and `INFINITY` are accepted) | `0.0`, `-0.0`, `-MIN_POSITIVE`, `NaN` → `FaceCrop::InvalidCropError` (an `ArgumentError`), `/\Aan image to crop needs a positive size, got /`; above: unbounded, because an image size is only a ratio for the crop | spec/web/asset_pipeline/images/face_crop_limits_spec.cr:33, spec/web/asset_pipeline/images/face_crop_limits_spec.cr:41, spec/web/asset_pipeline/images/face_crop_limits_spec.cr:49, spec/web/asset_pipeline/images/face_crop_limits_spec.cr:57, spec/web/asset_pipeline/images/face_crop_limits_spec.cr:65, spec/web/asset_pipeline/images/face_crop_limits_spec.cr:71 |
| `FaceCrop.new` square width and height | `Float64::MIN_POSITIVE` and up, with no upper edge | src/asset_pipeline/images/face_crop.cr:69 | `Float64::MIN_POSITIVE` | unbounded (`Float64::MAX` and `INFINITY` are accepted) | `0.0`, `-MIN_POSITIVE`, `NaN` → `FaceCrop::InvalidCropError`, `/\Aa crop square needs a positive side, got /`; above: unbounded, because `.new` does not compare the square with the image | spec/web/asset_pipeline/images/face_crop_limits_spec.cr:78, spec/web/asset_pipeline/images/face_crop_limits_spec.cr:85, spec/web/asset_pipeline/images/face_crop_limits_spec.cr:91, spec/web/asset_pipeline/images/face_crop_limits_spec.cr:98 |
| `FaceCrop.around` square side | `FACE_SPAN` (2.2) × the face's longer side, up to the image's shortest side | src/asset_pipeline/images/face_crop.cr:90 | 2.2 × the face side | the image's shortest side (550.0 in the spec) | a face of 251.0 in a 550.0-high image → side clamped to 550.0, not 552.2 | spec/web/asset_pipeline/images/face_crop_limits_spec.cr:120, spec/web/asset_pipeline/images/face_crop_limits_spec.cr:128 |
| `FaceCrop.around` square position | `0.0` up to image size minus side, on each axis | src/asset_pipeline/images/face_crop.cr:92-93 | `0.0` | image size minus side (780.0 in the spec) | a face at the left/top edge → clamped to `0.0`; at the right/bottom edge → clamped to size minus side | spec/web/asset_pipeline/images/face_crop_limits_spec.cr:137, spec/web/asset_pipeline/images/face_crop_limits_spec.cr:145 |
| `FaceCrop.around_largest_face` face list | 1 or more faces → the crop around the largest | src/asset_pipeline/images/face_crop.cr:83 | 1 face | unbounded (any number of faces; the largest wins) | empty list → the center square, `from_face?` false (fallback, no error) | spec/web/asset_pipeline/images/face_crop_limits_spec.cr:161, spec/web/asset_pipeline/images/face_crop_limits_spec.cr:168 |
| `FaceCropManifest.read` path | an existing JSON manifest file | src/asset_pipeline/images/face_crop_manifest.cr:55 | a file holding one entry | unbounded (any number of entries) | a missing file → empty manifest, `crop_for` → `nil` (fallback, no error) | spec/web/asset_pipeline/images/face_crop_limits_spec.cr:193, spec/web/asset_pipeline/images/face_crop_limits_spec.cr:209 |
| `FaceCropManifest#crop_for` stored sizes | positive image width, height and square side | src/asset_pipeline/images/face_crop_manifest.cr:41 | `Float64::MIN_POSITIVE` for each size | unbounded (as `FaceCrop.new`) | a stored zero width or height → `FaceCrop::InvalidCropError`, `/\Aan image to crop needs a positive size, got /`; a stored zero side → `/\Aa crop square needs a positive side, got /` | spec/web/asset_pipeline/images/face_crop_limits_spec.cr:227, spec/web/asset_pipeline/images/face_crop_limits_spec.cr:237, spec/web/asset_pipeline/images/face_crop_limits_spec.cr:242, spec/web/asset_pipeline/images/face_crop_limits_spec.cr:247 |

### WebMCP (existing specs)

| Input | Valid range | Source of the limit (code file:line, plus the standard and section where one applies, e.g. RFC and section) | Smallest valid | Largest valid | One step outside each, and the exact error asserted | Spec (path:line of each `it` that proves an edge) |
|---|---|---|---|---|---|---|
| `Tool.new` tool name | 1 to 128 of `[a-zA-Z0-9_.-]` | src/asset_pipeline/web_mcp/tool.cr:22 | 1 character | 128 characters | `""`, 129 characters, a space, `é`, a trailing newline → `ArgumentError`, `/\AInvalid WebMCP tool name or description\z/` | spec/web/asset_pipeline/web_mcp_spec.cr:410, spec/web/asset_pipeline/web_mcp_spec.cr:423 |
| `Tool.new` description | 1 character or more | src/asset_pipeline/web_mcp/tool.cr:22 | 1 character | unbounded (free text) | `""` → `ArgumentError`, `/\AInvalid WebMCP tool name or description\z/` | spec/web/asset_pipeline/web_mcp_spec.cr:417, spec/web/asset_pipeline/web_mcp_spec.cr:423 |
| `Tool.new` endpoint | `/` followed by bytes other than `\`, `#`, `0x00-0x20`, `0x7f`, and not `//` | src/asset_pipeline/web_mcp/tool.cr:25 | `/` | unbounded (any root-relative path) | `""`, `//other`, `/\other`, control bytes, space, `0x7f`, absolute URL, relative path, fragment → `ArgumentError`, `/\AWebMCP requires a root-relative endpoint\z/` | spec/web/asset_pipeline/web_mcp_spec.cr:410, spec/web/asset_pipeline/web_mcp_spec.cr:465 |
| `Schema.new` integer bounds | `Int8`–`UInt32`: the type's own `MIN`/`MAX`; wider types: ±9007199254740991 (unsigned from 0) | src/asset_pipeline/web_mcp/schema.cr:66-70 | the type's `MIN`, or -9007199254740991 | the type's `MAX`, or 9007199254740991 | wider values are not advertised: the schema clamps to the safe range (no error) | spec/web/asset_pipeline/web_mcp_spec.cr:126, spec/web/asset_pipeline/web_mcp_spec.cr:243, spec/web/asset_pipeline/web_mcp_spec.cr:373 |
| `Schema.new` float bounds | ±9007199254740991 | src/asset_pipeline/web_mcp/schema.cr:60 | -9007199254740991 | 9007199254740991 | the same clamp (no error) | spec/web/asset_pipeline/web_mcp_spec.cr:133 |
| `Schema.new` reserved keys | any key except `_method`, `_csrf`, and a root `_json` | src/asset_pipeline/web_mcp/schema.cr:91-94 | a nested `_json` | n/a (a set of names) | `_method`, `_csrf`, a root `_json` → `ArgumentError`, `/\AReserved Amber request parameter: (_method\|_csrf\|_json)\z/` | spec/web/asset_pipeline/web_mcp_spec.cr:430, spec/web/asset_pipeline/web_mcp_spec.cr:436, spec/web/asset_pipeline/web_mcp_spec.cr:442, spec/web/asset_pipeline/web_mcp_spec.cr:454 |
| `Schema.new` key count per object | each JSON key once | src/asset_pipeline/web_mcp/schema.cr:97 | 1 use | 1 use | a second use → `ArgumentError`, `/\ADuplicate WebMCP input key: storyId\z/` | spec/web/asset_pipeline/web_mcp_spec.cr:459 |
| `Schema.new` recursion depth | a type once per ancestor chain | src/asset_pipeline/web_mcp/schema.cr:81 | the type on separate branches | once per chain | the type inside itself → `ArgumentError`, `/Recursive WebMCP input/` | spec/web/asset_pipeline/web_mcp_spec.cr:238, spec/web/asset_pipeline/web_mcp_spec.cr:140 |
| `FrontLoader#render_web_mcp` tool count | 0 tools → `""`; 1 or more unique names | src/asset_pipeline/web_mcp/front_loader.cr:19 | 0 tools | unbounded (unique names) | a duplicate name → `ArgumentError`, `/Duplicate WebMCP tool name/` | spec/web/asset_pipeline/web_mcp_spec.cr:496, spec/web/asset_pipeline/web_mcp_spec.cr:502 |
| `FrontLoader#render_web_mcp` JSON nesting | up to 99 nested containers | src/asset_pipeline/web_mcp/front_loader.cr:9 | 1 level | 99 levels | level 100 → `JSON::Error` | spec/web/asset_pipeline/web_mcp_spec.cr:517, spec/web/asset_pipeline/web_mcp_spec.cr:526 |

### Gzip coding

| Input | Valid range | Source of the limit (code file:line, plus the standard and section where one applies, e.g. RFC and section) | Smallest valid | Largest valid | One step outside each, and the exact error asserted | Spec (path:line of each `it` that proves an edge) |
|---|---|---|---|---|---|---|
| `GzipCoding.encode` input size | 0 bytes and up | src/asset_pipeline/gzip_coding.cr:29 | 0 bytes | unbounded (70,000 incompressible bytes in the spec) | no refusal: every size round-trips | spec/web/asset_pipeline/gzip_coding_spec.cr:27 |
| `GzipCoding.decode` stream | one complete gzip member | src/asset_pipeline/gzip_coding.cr:47 | the stream of empty input | a whole stream | cut short by 9 bytes, one damaged byte, not gzip → `InvalidStreamError` | spec/web/asset_pipeline/gzip_coding_spec.cr:39 |

### Text scanning

| Input | Valid range | Source of the limit (code file:line, plus the standard and section where one applies, e.g. RFC and section) | Smallest valid | Largest valid | One step outside each, and the exact error asserted | Spec (path:line of each `it` that proves an edge) |
|---|---|---|---|---|---|---|
| `TextScanning.sha256_hex_digest?` length | exactly 64 bytes | src/asset_pipeline/text_scanning.cr:219 | 64 | 64 | 63 and 65 → `false` | spec/web/asset_pipeline/text_scanning_spec.cr:658, spec/web/asset_pipeline/text_scanning_spec.cr:663, spec/web/asset_pipeline/text_scanning_spec.cr:669 |
| `TextScanning.sha256_hex_digest?` digits | `0`–`9`, `a`–`f` | src/asset_pipeline/text_scanning.cr:220 | `0` and `a` | `9` and `f` | `/`, `:`, `` ` ``, `g`, `A` → `false` | spec/web/asset_pipeline/text_scanning_spec.cr:676, spec/web/asset_pipeline/text_scanning_spec.cr:684 |
| `TextScanning.ensure_valid_utf8!` bytes, on both sides of the 8-byte ASCII stride | `0x00`–`0x7f` at byte 7 and byte 8; any valid UTF-8 | src/asset_pipeline/text_scanning.cr:40-42 | `0x00` | `0x7f` | a lone `0x80` at byte 7 or byte 8 → `ArgumentError`, `/\AText scan error: subject is not valid UTF-8\z/` | spec/web/asset_pipeline/text_scanning_spec.cr:693, spec/web/asset_pipeline/text_scanning_spec.cr:698, spec/web/asset_pipeline/text_scanning_spec.cr:703, spec/web/asset_pipeline/text_scanning_spec.cr:710 |
| `TextScanning.literal_at?` position | `0` up to `bytesize - literal.bytesize` | src/asset_pipeline/text_scanning.cr:187 | 0 | `bytesize - literal.bytesize` (3 in the spec) | `-1` and one past the last fit → `false` | spec/web/asset_pipeline/text_scanning_spec.cr:726, spec/web/asset_pipeline/text_scanning_spec.cr:733 |
| `TextScanning.byte_at` position | `-bytesize` up to `bytesize - 1`; a negative position counts back from the end, as `Slice#[]?` does | src/asset_pipeline/text_scanning.cr:150 | `-bytesize` (the first byte) | `bytesize - 1` (the last byte) | `bytesize` and `-bytesize - 1` → `nil`; empty text → `nil` for `0` and `-1` | spec/web/asset_pipeline/text_scanning_spec.cr:746, spec/web/asset_pipeline/text_scanning_spec.cr:751, spec/web/asset_pipeline/text_scanning_spec.cr:758, spec/web/asset_pipeline/text_scanning_spec.cr:763 |
| `TextScanning.literal_index` offset | `-bytesize` up to `bytesize - literal.bytesize`; a negative offset counts back from the end, as `String#byte_index` does | src/asset_pipeline/text_scanning.cr:162-166 | `-bytesize` (0 after counting back) | `bytesize - literal.bytesize` (2 in the spec), or `-literal.bytesize` counted back | one past the last fit (`3`, `-1`) → `nil`; below `-bytesize` and `Int32::MIN` → `nil`; empty text with `-1` → `nil` | spec/web/asset_pipeline/text_scanning_spec.cr:776, spec/web/asset_pipeline/text_scanning_spec.cr:780, spec/web/asset_pipeline/text_scanning_spec.cr:786, spec/web/asset_pipeline/text_scanning_spec.cr:790, spec/web/asset_pipeline/text_scanning_spec.cr:797, spec/web/asset_pipeline/text_scanning_spec.cr:801, spec/web/asset_pipeline/text_scanning_spec.cr:807, spec/web/asset_pipeline/text_scanning_spec.cr:817, spec/web/asset_pipeline/text_scanning_spec.cr:821 |
| `TextScanning.stimulus_controller_class_name?` | `[A-Z][a-zA-Z0-9_]*Controller`, one final `\n` allowed | src/asset_pipeline/text_scanning.cr:205 | `AController` | unbounded (any identifier length) | `Controller`, `aController`, two final newlines → `false` | spec/web/asset_pipeline/text_scanning_spec.cr:828, spec/web/asset_pipeline/text_scanning_spec.cr:833, spec/web/asset_pipeline/text_scanning_spec.cr:840 |
| `TextScanning.ascii_class_name?` first byte | `A`–`Z`, one byte or more | src/asset_pipeline/text_scanning.cr:306 | `A` | `Z` | `""`, `@`, `[` → `false`; invalid UTF-8 → `ArgumentError`, `/\AText scan error: subject is not valid UTF-8\z/` | spec/web/asset_pipeline/text_scanning_spec.cr:850, spec/web/asset_pipeline/text_scanning_spec.cr:857, spec/web/asset_pipeline/text_scanning_spec.cr:865 |

### Static assets

| Input | Valid range | Source of the limit (code file:line, plus the standard and section where one applies, e.g. RFC and section) | Smallest valid | Largest valid | One step outside each, and the exact error asserted | Spec (path:line of each `it` that proves an edge) |
|---|---|---|---|---|---|---|
| `Manifest.load` `schema_version` | exactly `1` (`MANIFEST_SCHEMA_VERSION`) | src/asset_pipeline/static_assets.cr:89 | 1 | 1 | `0`, `2` → `ConfigurationError`, `/\AUnsupported static asset manifest schema N; expected 1\z/` | spec/web/asset_pipeline/static_assets_limits_spec.cr:55, spec/web/asset_pipeline/static_assets_limits_spec.cr:63 |
| `Manifest#verify` entry digest | exactly 64 lowercase hex digits; the path carries the first 32 (`FINGERPRINT_LENGTH`) | src/asset_pipeline/static_assets.cr:21-123 | 64 digits | 64 digits | 63 and 65 digits → `VerificationError`, `/\AStatic asset 'logo.bin' has an invalid SHA-256 digest\z/` | spec/web/asset_pipeline/static_assets_limits_spec.cr:83, spec/web/asset_pipeline/static_assets_limits_spec.cr:94 |
| logical path (`Manifest#entry`, `#path`, `#integrity`, `Compiler#entry`) | one segment or more, no empty, `.` or `..` segment; a leading `./` is stripped | src/asset_pipeline/static_assets.cr:251-256 | a one-character path (`a`, `./a`) | unbounded (any number of segments) | `""`, `./`, `/a`, `a\0` → `ConfigurationError`, `/\AInvalid static asset logical path: /`; `a//b`, `a/./b`, `a/../b`, `a/` → `ConfigurationError`, `/\AStatic asset logical path must not traverse directories: /` | spec/web/asset_pipeline/static_assets_limits_spec.cr:113, spec/web/asset_pipeline/static_assets_limits_spec.cr:121, spec/web/asset_pipeline/static_assets_limits_spec.cr:129 |

### Dependency analysis and script rendering

| Input | Valid range | Source of the limit (code file:line, plus the standard and section where one applies, e.g. RFC and section) | Smallest valid | Largest valid | One step outside each, and the exact error asserted | Spec (path:line of each `it` that proves an edge) |
|---|---|---|---|---|---|---|
| shared dependency cache (`analyze_dependencies`) | up to 100 entries | src/asset_pipeline/dependency_analyzer.cr:64, src/asset_pipeline/dependency_analyzer.cr:271 | 0 entries | 100 entries | the 101st entry → FIFO eviction of the oldest entry, back to 100 (was 99 before #188) | spec/web/asset_pipeline/dependency_analyzer_limits_spec.cr:30, spec/web/asset_pipeline/dependency_analyzer_limits_spec.cr:72 |
| shared external-dependency cache | up to 200 entries | src/asset_pipeline/dependency_analyzer.cr:80, src/asset_pipeline/dependency_analyzer.cr:271 | 0 entries | 200 entries | the 201st entry → FIFO eviction of the oldest entry, back to 200 (was 199 before #188) | spec/web/asset_pipeline/dependency_analyzer_limits_spec.cr:34, spec/web/asset_pipeline/dependency_analyzer_limits_spec.cr:78 |
| shared local-dependency cache | up to 200 entries | src/asset_pipeline/dependency_analyzer.cr:102, src/asset_pipeline/dependency_analyzer.cr:271 | 0 entries | 200 entries | the 201st entry → FIFO eviction of the oldest entry, back to 200 (was 199 before #188) | spec/web/asset_pipeline/dependency_analyzer_limits_spec.cr:38, spec/web/asset_pipeline/dependency_analyzer_limits_spec.cr:84 |
| shared existing-import cache | up to 200 entries | src/asset_pipeline/dependency_analyzer.cr:189, src/asset_pipeline/dependency_analyzer.cr:271 | 0 entries | 200 entries | the 201st entry → FIFO eviction of the oldest entry, back to 200 (was 199 before #188) | spec/web/asset_pipeline/dependency_analyzer_limits_spec.cr:42, spec/web/asset_pipeline/dependency_analyzer_limits_spec.cr:90 |
| shared complexity cache | up to 100 entries | src/asset_pipeline/dependency_analyzer.cr:243, src/asset_pipeline/dependency_analyzer.cr:271 | 0 entries | 100 entries | the 101st entry → FIFO eviction of the oldest entry, back to 100 (was 99 before #188) | spec/web/asset_pipeline/dependency_analyzer_limits_spec.cr:46, spec/web/asset_pipeline/dependency_analyzer_limits_spec.cr:96 |
| shared dependency cache, across the 100 → 101 transition | the oldest entry leaves; the rest and the new entry stay | src/asset_pipeline/dependency_analyzer.cr:271 | entry 1 kept | the 101st entry kept | entry 0 (the oldest) → a cache miss after the 101st insertion | spec/web/asset_pipeline/dependency_analyzer_limits_spec.cr:52 |
| `analyze_code_complexity` nonblank lines | up to 50 → no module suggestion | src/asset_pipeline/dependency_analyzer.cr:221 | 0 lines | 50 lines | 51 → "Consider splitting large JavaScript blocks into separate modules" | spec/web/asset_pipeline/dependency_analyzer_limits_spec.cr:110, spec/web/asset_pipeline/dependency_analyzer_limits_spec.cr:116 |
| `analyze_code_complexity` functions | up to 5 | src/asset_pipeline/dependency_analyzer.cr:225 | 0 functions | 5 functions | 6 → "Consider organizing functions into classes or modules" | spec/web/asset_pipeline/dependency_analyzer_limits_spec.cr:123, spec/web/asset_pipeline/dependency_analyzer_limits_spec.cr:130 |
| `analyze_code_complexity` event listeners | up to 3 | src/asset_pipeline/dependency_analyzer.cr:229 | 0 listeners | 3 listeners | 4 → "Consider using a framework like Stimulus for event handling" | spec/web/asset_pipeline/dependency_analyzer_limits_spec.cr:138, spec/web/asset_pipeline/dependency_analyzer_limits_spec.cr:144 |
| `ScriptRenderer#validate_configuration` custom JavaScript size | up to 5000 characters (not bytes) | src/asset_pipeline/script_renderer.cr:297 | 0 characters | 5000 characters | 5001 → issue "Large JavaScript block detected (5001 characters)" and suggestion "Consider splitting large JavaScript blocks into separate modules" | spec/web/asset_pipeline/script_renderer_limits_spec.cr:24, spec/web/asset_pipeline/script_renderer_limits_spec.cr:30, spec/web/asset_pipeline/script_renderer_limits_spec.cr:36 |
| `ScriptRenderer#validate_configuration` import count | up to 20 | src/asset_pipeline/script_renderer.cr:302 | 0 imports | 20 imports | 21 → "Large number of imports detected - consider bundling for production" | spec/web/asset_pipeline/script_renderer_limits_spec.cr:45, spec/web/asset_pipeline/script_renderer_limits_spec.cr:51 |
| `ScriptRenderer#validate_configuration` analyzed lines | up to 100 | src/asset_pipeline/script_renderer.cr:309 | 0 lines | 100 lines | 101 → "Consider splitting complex JavaScript into multiple files" | spec/web/asset_pipeline/script_renderer_limits_spec.cr:58, spec/web/asset_pipeline/script_renderer_limits_spec.cr:65 |

### Import maps, CLI, navigation

| Input | Valid range | Source of the limit (code file:line, plus the standard and section where one applies, e.g. RFC and section) | Smallest valid | Largest valid | One step outside each, and the exact error asserted | Spec (path:line of each `it` that proves an edge) |
|---|---|---|---|---|---|---|
| `ImportMap#add_scope` scope key | starts with `/`, `./` or `../` | src/import_map/import_map.cr:100-101 | `/`, `./`, `../` | unbounded (any path after the prefix) | `""`, `.`, `..` → `Exception`, `/\AScope key must start with /` (the message names `/`, `./` and `../`); invalid UTF-8 → `ArgumentError`, `/\AText scan error: subject is not valid UTF-8\z/` | spec/web/import_map/import_map_spec.cr:68, spec/web/import_map/import_map_spec.cr:79, spec/web/import_map/import_map_spec.cr:87 |
| `AmberGenerator.run` argument count | 1 or more | src/asset_pipeline/cli/amber_generator.cr:30-32 | 1 argument | unbounded (the command checks its own) | 0 → usage on stderr, exit 1 | spec/web/asset_pipeline/cli/amber_generator_spec.cr:100 |
| `generate` argument count | exactly 2 | src/asset_pipeline/cli/amber_generator.cr:46 | 2 | 2 | 1 and 3 → exit 1, `/\Agenerate requires exactly 2 args: <controller> <action>\n/` | spec/web/asset_pipeline/cli/amber_generator_spec.cr:109, spec/web/asset_pipeline/cli/amber_generator_spec.cr:115 |
| `generate` controller and action names | `/\A[a-z][a-z0-9_]*\z/` | src/asset_pipeline/cli/amber_generator.cr:55-81 | one letter (`a`) | unbounded (any identifier length) | `""`, `A`, `9a`, `_a`, `a-b`, `a{` as controller or as action → exit 1, `/\Acontroller and action must be snake_case identifiers \(a-z 0-9 _\)\n\z/` | spec/web/asset_pipeline/cli/amber_generator_spec.cr:126, spec/web/asset_pipeline/cli/amber_generator_spec.cr:134, spec/web/asset_pipeline/cli/amber_generator_spec.cr:143 |
| `ActionDispatcher` `Pop` at stack depth | depth 2 or more → pops | src/asset_pipeline/action_dispatcher.cr:221 | depth 2 | unbounded (any depth) | depth 1 → no-op (clamp at root, no error) | spec/web/asset_pipeline/action_dispatcher_spec.cr:250, spec/web/asset_pipeline/action_dispatcher_spec.cr:281 |

### Convention rules (lsp_rules)

| Input | Valid range | Source of the limit (code file:line, plus the standard and section where one applies, e.g. RFC and section) | Smallest valid | Largest valid | One step outside each, and the exact error asserted | Spec (path:line of each `it` that proves an edge) |
|---|---|---|---|---|---|---|
| `ControllerClassNamingRule` class name | ends in `Controller` | src/lsp_rules/family_1_naming/controller_class_naming_rule.cr:22 | `Controller` | unbounded (any prefix) | `Controlle`, `Controllers` → one diagnostic on line 1, `/\AClass 'X' inherits UI::Controller but does not end in 'Controller'\z/` | spec/web/lint_conventions/convention_rule_limits_spec.cr:23, spec/web/lint_conventions/convention_rule_limits_spec.cr:29 |
| `ScreenClassNamingRule` class name | ends in `Screen` | src/lsp_rules/family_1_naming/screen_class_naming_rule.cr:22 | `Screen` | unbounded (any prefix) | `Scree`, `Screens` → one diagnostic on line 1, `/\AClass 'X' inherits UI::Screen but does not end in 'Screen'\z/` | spec/web/lint_conventions/convention_rule_limits_spec.cr:42, spec/web/lint_conventions/convention_rule_limits_spec.cr:48 |
| `SpecPlatformDirectoryRule` spec path | `spec/web/`, `spec/native_macos/`, `spec/native_ios/`, `spec/native_android/`, or `spec/spec_helper.cr` | src/lsp_rules/family_5_partial/spec_platform_directory_rule.cr:45-48 | `spec/web/a.cr` | n/a (a set of directories) | `spec/webx/a.cr`, `spec/web.cr`, `spec/other_helper.cr` → one diagnostic on line 1, `/\ASpec file '...' lives outside the platform-aware tree\./`; outside `spec/` or not `.cr` → ignored | spec/web/lint_conventions/convention_rule_limits_spec.cr:61, spec/web/lint_conventions/convention_rule_limits_spec.cr:70, spec/web/lint_conventions/convention_rule_limits_spec.cr:81 |
| `ConventionConfig.load` approved roots | a nonempty list | src/lsp_rules/convention_rule.cr:57-60 | 1 root (`custom/`) | unbounded (any number of roots) | a missing file or an empty list → the defaults (`src/ui/views/`, `samples/`), no error | spec/web/lint_conventions/convention_rule_limits_spec.cr:90, spec/web/lint_conventions/convention_rule_limits_spec.cr:102, spec/web/lint_conventions/convention_rule_limits_spec.cr:107 |

### Not proven by a spec

| Area | Input | Accepted range | Outside edge → result | Source (file:line) | Why |
|---|---|---|---|---|---|
| Gzip | `GzipCoding.decode` expanded size | up to 1 GiB (doc comment) | with `-Dwithout_zlib`, Mica's `TRUSTED_ASSET` limit refuses more; on the default libz path nothing refuses it | src/asset_pipeline/gzip_coding.cr:47-57 | A spec at the edge needs a 1 GiB expansion, over the 6 GB job's budget for a safe margin; the libz path has no cap to prove. The doc says "may expand to 1 GiB", which reads as a trust note, not a promise to refuse, so no issue was filed. |
| Script rendering | `ScriptRenderer` instance caches (100 / 50 / 100) | — | — | src/asset_pipeline/script_renderer.cr:91, src/asset_pipeline/script_renderer.cr:184 | Each instance computes fixed keys in `initialize`, so each cache holds at most one entry; the eviction branch is unreachable through public API. |
| Stimulus | `StimulusRenderer` instance caches (100 / 50) | — | — | src/asset_pipeline/stimulus/stimulus_renderer.cr:100,147 | Same as above: fixed per-instance keys, eviction unreachable. |

### Needs a platform lane

None in this slice: `src/asset_pipeline/**`, `src/import_map/**`, `src/generators/**` and `src/lsp_rules/**` hold no AppKit, UIKit or JNI limits. (`src/generators/brand_kit.cr` takes no input and has no limits.)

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

| Input | Valid range | Source of the limit (code file:line, plus the standard and section where one applies, e.g. RFC and section) | Smallest valid | Largest valid | One step outside each, and the exact error asserted | Spec (path:line of each `it` that proves an edge) |
|---|---|---|---|---|---|---|
| `line-clamp-N` | Positive digits without a leading zero | src/components/css/engine/css_parser.cr:481 | 1 | No cap (text) | 0 or 01 or a trailing newline → nil | spec/web/components/css/engine/css_parser_limits_spec.cr:14, spec/web/components/css/engine/css_parser_limits_spec.cr:18, spec/web/components/css/engine/css_parser_limits_spec.cr:24, spec/web/components/css/engine/css_anchors_spec.cr:38 |
| `aspect-[W/H]` | Unsigned whole or decimal sides | src/components/css/engine/css_parser.cr:502 | 0 | No cap (text) | Signed, empty or dot-led side or a trailing newline → nil | spec/web/components/css/engine/css_parser_limits_spec.cr:30, spec/web/components/css/engine/css_parser_limits_spec.cr:35, spec/web/components/css/engine/css_anchors_spec.cr:38 |
| `z-N` | auto or steps of 10 | src/components/css/engine/css_parser.cr:212, src/components/css/config/css_config.cr:314 | 0 | 50 | −10, 5 or 60 or a trailing newline → nil | spec/web/components/css/engine/css_parser_limits_spec.cr:41, spec/web/components/css/engine/css_parser_limits_spec.cr:45, spec/web/components/css/engine/css_anchors_spec.cr:38 |
| `opacity-N` | Configured steps | src/components/css/engine/css_parser.cr:207, src/components/css/config/css_config.cr:327 | 0 | 100 | 15 or 101 or a trailing newline → nil | spec/web/components/css/engine/css_parser_limits_spec.cr:51, spec/web/components/css/engine/css_parser_limits_spec.cr:56, spec/web/components/css/engine/css_anchors_spec.cr:38 |
| `scale-N` | Unsigned digits | src/components/css/engine/css_parser.cr:261 | 0 | No digit count in the pattern | −1 or a trailing newline → nil | spec/web/components/css/engine/css_parser_limits_spec.cr:74, spec/web/components/css/engine/css_anchors_spec.cr:38 |
| `rotate-N` | Signed whole degrees | src/components/css/engine/css_parser.cr:263 | No lower cap (text) | No upper cap (text) | 1.5 or a trailing newline → nil | spec/web/components/css/engine/css_parser_limits_spec.cr:79, spec/web/components/css/engine/css_anchors_spec.cr:38 |
| `border-N` width | Unsigned digits before color lookup | src/components/css/engine/css_parser.cr:184 | 0 | No cap (text) | −1 or a trailing newline → nil | spec/web/components/css/engine/css_parser_limits_spec.cr:63, spec/web/components/css/engine/css_parser_limits_spec.cr:68, spec/web/components/css/engine/css_anchors_spec.cr:38 |
| `ComponentCSSRegistry.scoped` scope selector | nil or nonblank text without braces | src/components/css/component_css_registry.cr:24 | One character | No cap | Empty, blank or brace-bearing selector → `ArgumentError` matching `/component_css scope must be a CSS selector/` | spec/web/components/css/engine/css_parser_limits_spec.cr:88, spec/web/components/css/engine/css_parser_limits_spec.cr:92, spec/web/components/css/engine/css_parser_limits_spec.cr:96 |
| Utility after modifiers | One complete base class | src/components/css/engine/css_parser.cr:9, src/components/css/engine/css_parser.cr:184 | One token | One token | Empty input, missing base or trailing newline → nil | spec/web/components/css/engine/css_anchors_spec.cr:13 |
| Margin and padding utilities | Whole token | src/components/css/engine/css_parser.cr:39, src/components/css/engine/css_parser.cr:41, src/components/css/engine/css_parser.cr:43, src/components/css/engine/css_parser.cr:45, src/components/css/engine/css_parser.cr:47, src/components/css/engine/css_parser.cr:49, src/components/css/engine/css_parser.cr:51, src/components/css/engine/css_parser.cr:53, src/components/css/engine/css_parser.cr:568, src/components/css/engine/css_parser.cr:572, src/components/css/engine/css_parser.cr:576, src/components/css/engine/css_parser.cr:580, src/components/css/engine/css_parser.cr:614, src/components/css/engine/css_parser.cr:618, src/components/css/engine/css_parser.cr:622, src/components/css/engine/css_parser.cr:626 | 0 leading newlines | 0 trailing newlines | One leading or trailing newline → nil | spec/web/components/css/engine/css_anchors_spec.cr:38 |
| Gap and dimensions utilities | Whole token | src/components/css/engine/css_parser.cr:116, src/components/css/engine/css_parser.cr:129, src/components/css/engine/css_parser.cr:137, src/components/css/engine/css_parser.cr:353, src/components/css/engine/css_parser.cr:359 | 0 leading newlines | 0 trailing newlines | One leading or trailing newline → nil | spec/web/components/css/engine/css_anchors_spec.cr:38 |
| Typography utilities | Whole token | src/components/css/engine/css_parser.cr:150, src/components/css/engine/css_parser.cr:152, src/components/css/engine/css_parser.cr:156, src/components/css/engine/css_parser.cr:174 | 0 leading newlines | 0 trailing newlines | One leading or trailing newline → nil | spec/web/components/css/engine/css_anchors_spec.cr:38 |
| Colors utilities | Whole token | src/components/css/engine/css_parser.cr:170, src/components/css/engine/css_parser.cr:174, src/components/css/engine/css_parser.cr:186, src/components/css/engine/css_parser.cr:335, src/components/css/engine/css_parser.cr:459, src/components/css/engine/css_parser.cr:464 | 0 leading newlines | 0 trailing newlines | One leading or trailing newline → nil | spec/web/components/css/engine/css_anchors_spec.cr:38 |
| Outline width and offset utilities | Whole token | src/components/css/engine/css_parser.cr:344, src/components/css/engine/css_parser.cr:348 | 0 leading newlines | 0 trailing newlines | One leading or trailing newline → nil | spec/web/components/css/engine/css_anchors_spec.cr:38 |
| Radius, shadow and transition utilities | Whole token | src/components/css/engine/css_parser.cr:190, src/components/css/engine/css_parser.cr:197, src/components/css/engine/css_parser.cr:217 | 0 leading newlines | 0 trailing newlines | One leading or trailing newline → nil | spec/web/components/css/engine/css_anchors_spec.cr:38 |
| Duration, easing and translation utilities | Whole token | src/components/css/engine/css_parser.cr:227, src/components/css/engine/css_parser.cr:237, src/components/css/engine/css_parser.cr:253, src/components/css/engine/css_parser.cr:257 | 0 leading newlines | 0 trailing newlines | One leading or trailing newline → nil | spec/web/components/css/engine/css_anchors_spec.cr:38 |
| Logical spacing utilities | Whole token | src/components/css/engine/css_parser.cr:368, src/components/css/engine/css_parser.cr:372, src/components/css/engine/css_parser.cr:376, src/components/css/engine/css_parser.cr:380 | 0 leading newlines | 0 trailing newlines | One leading or trailing newline → nil | spec/web/components/css/engine/css_anchors_spec.cr:38 |
| Scroll spacing utilities | Whole token | src/components/css/engine/css_parser.cr:392, src/components/css/engine/css_parser.cr:396, src/components/css/engine/css_parser.cr:400, src/components/css/engine/css_parser.cr:409, src/components/css/engine/css_parser.cr:413, src/components/css/engine/css_parser.cr:417 | 0 leading newlines | 0 trailing newlines | One leading or trailing newline → nil | spec/web/components/css/engine/css_anchors_spec.cr:38 |
| Placement utilities | Whole token | src/components/css/engine/css_parser.cr:474, src/components/css/engine/css_parser.cr:476, src/components/css/engine/css_parser.cr:478 | 0 leading newlines | 0 trailing newlines | One leading or trailing newline → nil | spec/web/components/css/engine/css_anchors_spec.cr:38 |
| Whitespace and list style utilities | Whole token | src/components/css/engine/css_parser.cr:521, src/components/css/engine/css_parser.cr:523, src/components/css/engine/css_parser.cr:526 | 0 leading newlines | 0 trailing newlines | One leading or trailing newline → nil | spec/web/components/css/engine/css_anchors_spec.cr:38 |
| `Rule#matches_class?` | Exact class or class with a selector suffix | src/components/css/engine/css_rule.cr:104 | Exact match | No length cap | Empty selector, partial class or bare trailing newline → false | spec/web/components/css/engine/css_anchors_spec.cr:62, spec/web/components/css/engine/css_anchors_spec.cr:70 |

### Reactive handler

| Input | Valid range | Source of the limit (code file:line, plus the standard and section where one applies, e.g. RFC and section) | Smallest valid | Largest valid | One step outside each, and the exact error asserted | Spec (path:line of each `it` that proves an edge) |
|---|---|---|---|---|---|---|
| `max_message_bytes` and `max_body_bytes` | UInt32 up to the largest IO::Memory payload | src/components/reactive/reactive_handler.cr:89, src/components/reactive/reactive_handler.cr:140, src/components/reactive/reactive_handler.cr:141, src/components/reactive/reactive_handler.cr:148 | 0 (only empty payloads fit) | 2,147,483,646 (configuration only) | Negative values excluded by type. 2,147,483,647 or UInt32::MAX → `ArgumentError` matching `\Amax_(?:message|body)_bytes must be at most 2147483646 bytes, got <value>\z` with exact option and value | spec/web/components/reactive/reactive_handler_limits_spec.cr:78, spec/web/components/reactive/reactive_handler_limits_spec.cr:89 |
| WebSocket message | Text or binary data across all fragments up to `max_message_bytes` | src/components/reactive/reactive_handler.cr:86, src/components/reactive/reactive_handler.cr:103, src/components/reactive/reactive_handler.cr:107, src/components/reactive/reactive_handler.cr:186, [RFC 6455 §§5.4, 7.4.1](https://www.rfc-editor.org/rfc/rfc6455#section-7.4.1) | 15-byte JSON ping, 1-byte binary frame ignored | 65,536 bytes by default, 15-byte split ping at a custom limit | Empty text → error reply. 65,537 bytes, 16 at 15, 2 at 1 or an unfinished message over budget → close 1009 | spec/web/components/reactive/reactive_handler_limits_spec.cr:163, spec/web/components/reactive/reactive_handler_limits_spec.cr:175, spec/web/components/reactive/reactive_handler_limits_spec.cr:186, spec/web/components/reactive/reactive_handler_limits_spec.cr:200, spec/web/components/reactive/reactive_handler_limits_spec.cr:210, spec/web/components/reactive/reactive_handler_limits_spec.cr:215 |
| WebSocket control frame | One final frame, 0–125 bytes, separate from the message budget | src/components/reactive/reactive_handler.cr:108, src/components/reactive/reactive_handler.cr:109, [RFC 6455 §§5.5, 7.4.1](https://www.rfc-editor.org/rfc/rfc6455#section-5.5) | Empty ping | 125 bytes | Negative lengths excluded by framing. 126 bytes or a nonfinal ping → close 1002 | spec/web/components/reactive/reactive_handler_limits_spec.cr:150, spec/web/components/reactive/reactive_handler_limits_spec.cr:191 |
| HTTP action body | JSON action up to `max_body_bytes`, with or without Content-Length | src/components/reactive/reactive_handler.cr:87, src/components/reactive/reactive_handler.cr:248, src/components/reactive/reactive_handler.cr:253, src/components/reactive/reactive_handler.cr:254, src/components/reactive/reactive_handler.cr:271, [RFC 9110 §15.5.14](https://www.rfc-editor.org/rfc/rfc9110#section-15.5.14) | 32-byte action with one-character ID and method reaches lookup | 65,536 bytes by default, 32 at a custom limit | Empty or missing → HTTP 400. 65,537 bytes, 33 at 32, 2 at 1 or excessive declared length → HTTP 413. Reads at most one extra byte | spec/web/components/reactive/reactive_handler_limits_spec.cr:105, spec/web/components/reactive/reactive_handler_limits_spec.cr:112, spec/web/components/reactive/reactive_handler_limits_spec.cr:124, spec/web/components/reactive/reactive_handler_limits_spec.cr:129, spec/web/components/reactive/reactive_handler_limits_spec.cr:135, spec/web/components/reactive/reactive_handler_limits_spec.cr:141 |

### Needs a platform lane

None. Every limit in this slice is reachable from the web build; nothing here needs AppKit, UIKit or JNI.

### Inputs with no limit today

These are public inputs that take any size. They are listed so a reviewer can decide whether each needs one;
none is documented as limited, so none is filed as a defect.

| Area | Input | What happens | Source (file:line) |
|---|---|---|---|
| reactive | number of sessions and registered components | grow without a cap until the session closes | src/components/reactive/reactive_handler.cr:26-33 |
| design_system | `Skeleton` `count` upper edge | renders exactly as many items as asked, up to Int32::MAX | src/components/design_system/primitives.cr:1490 |
| css/parser | `duration-X` | any text X becomes `Xms` | src/components/css/engine/css_parser.cr:227 |

## UI: the cross-platform view system

Each row is one public input limit, the result at and past its edges, and the
spec that proves it. "Next float" means `Float64#next_float` / `#prev_float`,
the smallest step past an edge. Specs live under spec/web/ui/.

### Effects: busy indicators

| Area | Input | Accepted range | Outside edge → result | Source (file:line) | Spec (file + `describe`/`it` name) |
|---|---|---|---|---|---|
| Effects | `SweepingShimmer` `band_width_fraction` | 0.05 to 0.9 | next float below 0.05 or above 0.9 → `UI::Effects::InvalidOptionError` /band_width_fraction must be 0.05 to 0.9/ | src/ui/effects/sweeping_shimmer.cr:25 | effects/busy_indicators_spec.cr `UI::Effects::SweepingShimmer` `#initialize` "accepts a band_width_fraction of 0.05 …" and "… of 0.9 …" |
| Effects | `FlowingGradient` color count | 2 to 6 colors | 1 or 7 → `InvalidOptionError` /takes 2 to 6 colors, got N/ | src/ui/effects/flowing_gradient.cr:31 | effects/busy_indicators_spec.cr `UI::Effects::FlowingGradient` "accepts two colors and refuses one", "accepts six colors and refuses seven" |
| Effects | `PulseRing` `ring_scale` | 1.5 to 4.0 | next float outside → `InvalidOptionError` /ring_scale must be 1.5 to 4/ | src/ui/effects/pulse_ring.cr:28 | effects/busy_indicators_spec.cr `UI::Effects::PulseRing` "accepts a ring_scale of 1.5 …", "… of 4.0 …" |
| Effects | `DotRing` `dot_count` | 6 to 16 | 5 or 17 → `InvalidOptionError` /dot_count must be 6 to 16, got N/ | src/ui/effects/dot_ring.cr:26 | effects/busy_indicators_spec.cr `UI::Effects::DotRing` "accepts 6 and 16 dots and refuses 5 and 17" |
| Effects | `DotRing` `dot_diameter` | 1.0 to 12.0 points | next float outside → `InvalidOptionError` /dot_diameter must be 1 to 12 points/ | src/ui/effects/dot_ring.cr:29 | effects/busy_indicators_spec.cr `UI::Effects::DotRing` "accepts 1 and 12 points …" |
| Effects | `StaggeredEntrance` `offset_points` | 4.0 to 16.0 | next float outside → `InvalidOptionError` /offset_points must be 4 to 16/ | src/ui/effects/staggered_entrance.cr:23 | effects/busy_indicators_spec.cr `UI::Effects::StaggeredEntrance` "accepts offset_points of 4 and 16 …" |
| Effects | `MarqueeScroll` `copy_count` | 2 to Int32::MAX (no upper limit) | 1 → `ArgumentError` /holds at least two copies, not 1/ | src/ui/effects/marquee_scroll.cr:21 | effects/busy_indicators_spec.cr `UI::Effects::MarqueeScroll` "accepts two copies and refuses one …", "has no upper limit …" |
| Views | `Marquee#copy_count_to_cover(period)` | result ≥ 2 | period ≤ 0 → 2 (fallback); a period as wide as the window → 2 | src/ui/views/marquee.cr:42 | effects/busy_indicators_spec.cr `UI::Marquee` `#copy_count_to_cover` |
| Views | `Marquee#item_rounds_per_copy` | result ≥ 1 | zero spacing → 1 (fallback) | src/ui/views/marquee.cr:53 | effects/busy_indicators_spec.cr `UI::Marquee` `#item_rounds_per_copy` |
| Views | `DotRingLoader#dot_diameter` (15% of `diameter`) | 1.0 to 12.0 | diameter past 80 → 12.0; diameter 0 or below → 1.0 (clamp) | src/ui/views/dot_ring_loader.cr:26 | effects/busy_indicators_spec.cr `UI::DotRingLoader` `#dot_diameter` |
| Views | `DotRingLoader#dot_ring` `dot_count` | 6 to 16 | 5 or 17 → `InvalidOptionError` from `DotRing` | src/ui/effects/dot_ring.cr:26 | effects/busy_indicators_spec.cr `UI::DotRingLoader` `#dot_ring` |

### Effects: surfaces, control shapes and web attributes

| Area | Input | Accepted range | Outside edge → result | Source (file:line) | Spec (file + `describe`/`it` name) |
|---|---|---|---|---|---|
| Effects | `FrostedMaterial` `brightness` | nil, or 0.8 to 1.4 | next float outside → `InvalidOptionError` /brightness must be 0.8 to 1.4/ | src/ui/effects/frosted_material.cr:67 | effects/surfaces_spec.cr `UI::Effects::FrostedMaterial` "accepts a brightness of 0.8 and 1.4 …", "takes no brightness (nil) …" |
| Effects | `BackgroundPattern` `cell_size` | 4.0 to 128.0 points | next float outside → `InvalidOptionError` /cell_size must be 4.0 to 128.0 points/ | src/ui/effects/background_pattern.cr:58 | effects/surfaces_spec.cr `UI::Effects::BackgroundPattern` context "cell_size" |
| Effects | `BackgroundPattern` `mark_width` | 0.5 to 64.0 points and below `cell_size` | next float outside, or equal to `cell_size` → `InvalidOptionError` /mark_width must be 0.5 to 64.0 points and less than cell_size/ | src/ui/effects/background_pattern.cr:59 | effects/surfaces_spec.cr `UI::Effects::BackgroundPattern` context "mark_width" (both `it`s) |
| Effects | `ShapeTransformation` `pill_diameter` | nil, or 16.0 to 96.0 points | next float outside → `InvalidOptionError` /pill_diameter must be 16.0 to 96.0 points/ | src/ui/effects/shape_transformation.cr:81 | effects/shape_transformation_spec.cr `UI::Effects::ShapeTransformation` context "pill_diameter" |
| Effects | `ShapeTransformation` `rest_corner_radius` | 0.0 to 48.0 points | next float outside → `InvalidOptionError` /rest_corner_radius must be 0.0 to 48.0 points/ | src/ui/effects/shape_transformation.cr:82 | effects/shape_transformation_spec.cr `UI::Effects::ShapeTransformation` context "rest_corner_radius" |
| Effects | `PressSqueeze` `scale` | 0.85 to 0.99 | next float outside → `InvalidOptionError` /scale must be 0.85 to 0.99/ | src/ui/effects/press_squeeze.cr:28 | effects/control_shapes_spec.cr `UI::Effects::PressSqueeze` "accepts a scale of 0.85 and 0.99 …" |
| Effects | `LitButton` `corner_radius` | 0.0 to 32.0 | next float outside → `InvalidOptionError` /corner_radius must be 0.0 to 32.0/ | src/ui/effects/lit_button.cr:32 | effects/control_shapes_spec.cr `UI::Effects::LitButton` "accepts a corner_radius of 0 and 32 …" |
| Effects | `Effect::CustomProperty` name | `--ap-` + kebab segments of `[a-z0-9]` | empty segment, trailing hyphen, uppercase, trailing newline → `InvalidWebAttributeError` /must look like --ap-name-in-kebab-case/ | src/ui/effect.cr:117 | effects/effect_spec.cr `UI::Effect::CustomProperty` context "the property name" |
| Effects | `Effect::CustomProperty` CSS value | 1+ characters of `A-Za-z0-9 .,%()/#+-_*` | empty, `;` `:` `"` `'` `{` `<` newline → `InvalidWebAttributeError` /characters CSS values do not need/ | src/ui/effect.cr:118 | effects/effect_spec.cr `UI::Effect::CustomProperty` context "the CSS value" |
| Effects | `Effect::DataAttribute` name | `data-ap-` + kebab segments | empty segment, trailing hyphen, uppercase, trailing newline → `InvalidWebAttributeError` /must look like data-ap-name-in-kebab-case/ | src/ui/effect.cr:144 | effects/effect_spec.cr `UI::Effect::DataAttribute` "accepts the shortest name …", "refuses an empty segment …" |
| Effects | `Effect::DataAttribute` reserved names | not one of the 4 reserved names | each reserved name → `InvalidWebAttributeError` /belongs to the web renderer and runtime/ | src/ui/effect.cr:148 | effects/effect_spec.cr `UI::Effect::DataAttribute` "refuses each of the four names …" |
| Effects | `Effect::DataAttribute` value | kebab segments of `[a-z0-9]` | empty, trailing hyphen, uppercase, space → `InvalidWebAttributeError` /needs a kebab-case value/ | src/ui/effect.cr:145 | effects/effect_spec.cr `UI::Effect::DataAttribute` context "the attribute value" |
| Effects | `Effect::WebAttributes` effect name | a letter, then `[a-z0-9]`, kebab segments | empty, leading digit, trailing hyphen, trailing newline → `InvalidWebAttributeError` /must be kebab-case/ | src/ui/effect.cr:186 | effects/effect_spec.cr `UI::Effect::WebAttributes` `#initialize` |

### Design tokens

| Area | Input | Accepted range | Outside edge → result | Source (file:line) | Spec (file + `describe`/`it` name) |
|---|---|---|---|---|---|
| Design tokens | `Color.hex` digit count | 6 or 8 hex digits, `#` optional | 5, 7 or 9 → `ArgumentError` /Invalid hex color: …/ | src/ui/design_tokens.cr:200 | design_tokens_spec.cr `UI::DesignTokens::Color` `.hex` "accepts six and eight digits …", "refuses five, seven and nine digits" |
| Design tokens | `Color.hex` digit characters | `0-9a-fA-F` only | a sign, whitespace or `g` → `ArgumentError` /Invalid hex color/ (fixed in #182; before the fix a sign or space was accepted) | src/ui/design_tokens.cr:200 | design_tokens_spec.cr `UI::DesignTokens::Color` `.hex` "refuses a sign, whitespace or any other non-hex character in a digit pair (#182)" |
| Design tokens | `Color.parse_oklch` component count | 3 (plus optional `/ alpha`) | 2 or 4 → `ArgumentError` /Invalid oklch\(\) literal/ | src/ui/design_tokens.cr:220 | design_tokens_spec.cr `UI::DesignTokens::Color` `.parse_oklch` |
| Design tokens | `Color#to_hex` channels | 0.0 to 1.0 → 00 to ff | one 1/255 step past either end → clamped to 00 / ff | src/ui/design_tokens.cr:279 | design_tokens_spec.cr `UI::DesignTokens::Color` `#to_hex` context "at the channel edges" |
| Design tokens | `Color#to_hex` alpha | below 1.0 → `aa` suffix | 1.0 and above → no suffix; below 0 → `00` (clamp) | src/ui/design_tokens.cr:291 | design_tokens_spec.cr `UI::DesignTokens::Color` `#to_hex` context "at the alpha edges" |
| Design tokens | `Color#to_rgba_css` channels | 0 to 255 | past either end → clamped | src/ui/design_tokens.cr:246 | design_tokens_spec.cr `UI::DesignTokens::Color` `#to_rgba_css` |
| Design tokens | `Color#to_rgb_triple_css` channels | 0 to 255 | past either end → clamped | src/ui/design_tokens.cr:263 | design_tokens_spec.cr `UI::DesignTokens::Color` `#to_rgb_triple_css` |
| Design tokens | `Color#to_android_argb` channels and alpha | 0 to 255 | past either end → clamped | src/ui/design_tokens.cr:312 | design_tokens_spec.cr `UI::DesignTokens::Color` `#to_android_argb` |
| Design tokens | `ColorMath.mix` fraction | 0.0 to 1.0 | next float outside, -5, 5 → clamped to the nearer end | src/ui/design_tokens/theme_colors.cr:58 | design_tokens/theme_colors_spec.cr `UI::DesignTokens::ColorMath` `.mix` |
| Design tokens | `StateTint` fractions (hover, pressed, disabled, selection) via `ThemeColors.new` | 0.0 to 1.0 each | next float outside → `ArgumentError` /StateTint fractions are shares of a mix, from 0.0 to 1.0/ | src/ui/design_tokens/theme_colors.cr:130 | design_tokens/theme_colors_spec.cr `UI::DesignTokens::ThemeColors` `#initialize` (both `it`s) |
| Design tokens | `WebGenerator` material intensity | 0 to 2 | -0.5 → 0, 2.5 → 2 (clamp) | src/ui/design_tokens/generators/web_generator.cr:95 | design_tokens/theme_colors_spec.cr `UI::DesignTokens::WebGenerator` `.generate` |
| Design tokens | `Material#thickness_for_brand` buckets | ≤0.3, ≤0.7, ≤1.3, ≥1.8 | 0.30001 / 0.70001 move up a bucket | src/ui/design_tokens/material.cr:198 | design_tokens/material_spec.cr `#thickness_for_brand quantizer` (existing) |

### Views

| Area | Input | Accepted range | Outside edge → result | Source (file:line) | Spec (file + `describe`/`it` name) |
|---|---|---|---|---|---|
| Views | `Avatar` `diameter` (constructor and setter) | 16.0 to 512.0 points | next float outside → `ArgumentError` /diameter must be 16.0 to 512.0 points/ | src/ui/views/avatar.cr:37 | effects/surfaces_spec.cr `UI::Avatar` `#initialize`, `#diameter=` |
| Views | `Label#tracking=` | -1000.0 to 1000.0, finite | 1000.5, -1000.5, NaN, ±infinity → `UI::TypographyError` | src/ui/views/label.cr:111 | label_text_craft_spec.cr `UI::Label` "takes tracking out to the limit either way …" (existing) |
| Views | `Label#line_height=` | nil, or above 0 to 10000.0 | 0, negative, 10000.5, NaN, infinity → `UI::TypographyError` | src/ui/views/label.cr:114 | label_text_craft_spec.cr `UI::Label` "takes a line height up to the limit …", "takes a line height just above zero …" (existing) |
| Views | `LinearGradient` stop count | 2 or more | 0 or 1 → `UI::SurfaceCraftError` /at least two stops/ | src/ui/view.cr:368 | surface_style_spec.cr `UI::LinearGradient` "requires at least two stops" (existing), "refuses a stop one float step before …" |
| Views | `LinearGradient` stop position | 0.0 to 1.0 | next float outside → `SurfaceCraftError` /must be between 0 and 1/ | src/ui/view.cr:371 | surface_style_spec.cr `UI::LinearGradient` `#initialize` "refuses a position one float step below 0 or above 1" |
| Views | `LinearGradient` stop order | each ≥ the one before (equal allowed) | one float step lower → `SurfaceCraftError` /must be in ascending order/ | src/ui/view.cr:374 | surface_style_spec.cr `UI::LinearGradient` `#initialize` "accepts two stops …", "refuses a stop one float step before …" |
| Views | `Accordion#open_index=` | nil, or 0 to sections - 1 | -1 or the section count → `UI::Accordion::SectionOutOfRangeError` /open_index N is outside the accordion's M sections/ | src/ui/views/accordion.cr:81 | overlays/overlays_spec.cr `UI::Accordion` `#open_index=` (three `it`s) |
| Views | `ColorSwatchPicker.names_of` palette size | 1 or more | 0 → `SurfaceCraftError` /needs at least one swatch/ | src/ui/views/color_swatch_picker.cr:60 | control_looks_spec.cr `UI::ColorSwatchPicker` `.names_of` |
| Views | `ColorSwatchPicker#selected_swatch` index | 0 to size - 1 | -1 or size → nil | src/ui/views/color_swatch_picker.cr:65 | control_looks_spec.cr `UI::ColorSwatchPicker` `#selected_swatch` |
| Views | `Gauge` value | minimum to maximum | past either end → held at that end; maximum ≤ minimum → fraction 0, value = minimum | src/ui/views/gauge.cr:56, :166 | views_spec.cr `UI::Gauge` `#progress_fraction`, `#normalized_value` |
| Views | `ActivityRing` value | minimum to maximum | past either end → held at that end; maximum ≤ minimum → fraction 0, value = minimum | src/ui/views/activity_ring.cr:55, :165 | views_spec.cr `UI::ActivityRing` `#progress_fraction` |
| Theme | `Theme#to_css_custom_properties` channels | 0 to 255 | past either end → clamped | src/ui/theme.cr:265 | views_spec.cr `UI::Theme` `#to_css_custom_properties` |

### Layout, windows and actions

| Area | Input | Accepted range | Outside edge → result | Source (file:line) | Spec (file + `describe`/`it` name) |
|---|---|---|---|---|---|
| Layout | `AspectRatio` terms | above 0 to Float64::MAX, finite | 0, NaN, infinity → `ArgumentError` /terms must be finite and greater than 0/ | src/ui/layout/aspect_ratio.cr:28 | layout/layout_utilities_spec.cr `UI::AspectRatio` `.new` contexts "at the lower edge", "at the upper edge" |
| Layout | `CounterStyle#representation` Chinese styles | -9999 to 9999 | -10000 or 10000 → cjk-decimal fallback | src/ui/layout/counter_style.cr:11 | layout/layout_utilities_spec.cr `UI::CounterStyle` `#representation` "writes Chinese numerals at -9999 and 9999 …" |
| Windows | `WindowSize#clamp` | minimum to maximum per side | next float outside → held at the bound; crossed bounds → maximum wins; nil bound → unchanged | src/ui/windows.cr:18 | windows_spec.cr `UI::WindowSize` `#clamp` (three `it`s) |
| Windows | `Windows#configure` width/height pairs | both or neither | one alone → `ArgumentError` /window width and height must be provided together/ | src/ui/windows.cr:158 | windows_spec.cr `UI::Windows` `#configure` |
| Actions | `Action#report_progress` fraction | 0.0 to 1.0 | next float outside, -3, 7 → clamped | src/ui/action.cr:58 | action_contract_spec.cr `UI::Action` `#report_progress` |

### Web renderer, icons and platform services

| Area | Input | Accepted range | Outside edge → result | Source (file:line) | Spec (file + `describe`/`it` name) |
|---|---|---|---|---|---|
| Web renderer | `PageControl` `current` | 0 to total - 1 | -1 or total → held at the nearer end | src/ui/renderers/web_renderer.cr:2325 | renderers/web_renderer_spec.cr "UI::Web::Renderer PageControl limits" "names the first and last page …" |
| Web renderer | `PageControl` `total` | 1 or more | 0 or below → 1 | src/ui/renderers/web_renderer.cr:2324 | renderers/web_renderer_spec.cr "UI::Web::Renderer PageControl limits" "draws one page for a total of 1 …" |
| Web renderer | `RatingIndicator` `value` | 0 to max | next float outside → held at that end; max 0 → no stars | src/ui/renderers/web_renderer.cr:2426 | renderers/web_renderer_spec.cr "UI::Web::Renderer RatingIndicator limits" (both `it`s) |
| Web renderer | expressive `Slider` position | minimum to maximum → 0% to 100% | one unit outside (-1, 101 on 0..100) → 0% / 100%; maximum ≤ minimum → 0% | src/ui/renderers/web/expressive_slider.cr:62 | effects/expressive_slider_spec.cr "UI::Web::Renderer expressive slider position" (both `it`s) |
| Icons | `PathData.parse` arc flags | `0` or `1` | `2`, `-` → `UI::Icons::PathDataError` /arc flag must be 0 or 1/ | src/ui/icons/path_data.cr:167 | icons/path_data_spec.cr `UI::Icons::PathData` `.parse` "accepts the arc flags 0 and 1 …" |
| Quick actions | `QuickAction` type and title | 1+ non-whitespace characters | empty or whitespace only → `ArgumentError` /quick action (type\|title) cannot be blank/ | src/ui/quick_actions.cr:19, :20 | quick_actions_spec.cr `UI::QuickAction` `#initialize` |
| Live activities | `LiveActivityUpdateIntent` identifier | 1+ non-whitespace characters | empty or whitespace only → `ArgumentError` /update intent identifier cannot be blank/ | src/ui/live_activities.cr:27 | live_activities_spec.cr `UI::LiveActivityUpdateIntent` `#initialize` |
| Live activities | `LiveActivity` attributes type | 1+ non-whitespace characters | empty or whitespace only → `ArgumentError` /attributes type cannot be blank/ | src/ui/live_activities.cr:64 | live_activities_spec.cr `UI::LiveActivity` `#initialize` |
| Notifications | `NotificationAction` identifier and title | 1+ non-whitespace characters | empty or whitespace only → `ArgumentError` /notification action (identifier\|title) cannot be blank/ | src/ui/notifications.cr:67, :68 | notifications_spec.cr `UI::NotificationAction` `#initialize` "accepts a one-character identifier …" |
| Notifications | `NotificationAction` kind | `[a-z0-9_]` after normalizing | no letters or digits → "default" (fallback) | src/ui/notifications.cr:118 | notifications_spec.cr `UI::NotificationAction` `#initialize` "keeps a kind of letters …" |
| Notifications | `NotificationCategory` identifier | 1+ non-whitespace characters | empty or whitespace only → `ArgumentError` /notification category identifier cannot be blank/ | src/ui/notifications.cr:180 | notifications_spec.cr `UI::NotificationCategory` `#initialize` |
| Notifications | `NotificationRequest#effective_delay_seconds` | above 0 (one-shot); 60 and up (repeating) | 0 or below → 0.25; repeating under 60 → 60 | src/ui/notifications.cr:43 | notifications_spec.cr `UI::NotificationRequest` `#effective_delay_seconds` (both `it`s) |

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
