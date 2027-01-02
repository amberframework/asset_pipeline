# Changelog

## Unreleased

- Before tagging, release maintainers check that the exact Asset Pipeline
  commit installs, builds and runs with the newest Amber and Grant releases.
  The [release checklist](docs/RELEASE_CHECKLIST.md) covers coordinated releases.
- On iOS, a button without a style is now a bordered system button, as
  `UI::ButtonStyle::Default` documents, and one with `role = :primary` is
  filled. Both were plain text. A style you set still wins over the role; set
  `UI::ButtonStyle::Borderless` to keep plain text, also for a button with a
  background color of its own, which now shows the gray bordered shape on top
  of that color (#303).
- On iOS, a button whose `minimum_height` and `maximum_height` are the same is
  now drawn at that height, background included. Before, only its touch target
  had that height. A filled and a bordered button can now stand in one row at
  one height. The smallest exact height is 34 points (#303).
- `UI::HStack#natural_widths = true` keeps every child of a row as wide as its
  own content on iOS, starting at the leading edge. Without it, buttons in a
  row wider than they need come out equally wide, as before. It is made for
  buttons and labels that stand directly in the row. When `UI::MountedScreen`
  changes a row of buttons, every button has the width and place it has in a
  freshly mounted row of the same buttons, in a row of any width. With labels
  in the row, the same holds while the row has room for its content. Once it is
  too narrow, a row with a label can end with other widths than a fresh row, by
  up to 14 points in the cases measured, and a wrapped label can have another
  height (#307). With views that hold other views in the row (a column, an
  overlay, a card, a scroll view or a plain inner row), a change in a narrow
  row can leave other widths than a fresh row (#307). A scroll view keeps its
  place through a change, and a text field its focus and selection. Leave the
  rows inside the row plain: an inner row that turns it on too shows all its
  content while the outer row has room, but its width is not settled yet, and
  it can squeeze the button before it (#307). In a row that is too narrow, the
  first child gives way first. Only the iOS renderer reads it (#303).

## 0.45.0 (2026-12-30)

Amber V2 pages can now offer typed tools to the browser, and reactive apps can bound requests, connections and component registrations. Native apps get live Mac colors, better fitting controls and fewer interruptions from garbage collection on screens that update in place.

### Upgrading

Asset Pipeline 0.45.0 requires **Beryl 0.2.14** and **Mica 0.10.6** (#297).
Asset Pipeline 0.44.3 used Beryl 0.2.10 and the same Mica version.

Keep the current `shard.yml` and `shard.lock` together in Git. Set
`asset_pipeline` to `0.45.0` in `shard.yml`. If you pin Beryl directly,
set it to `0.2.14` too. In the same update, change each library you use
from the middle column to the last one.

| Library | Requires Beryl 0.2.10 | Requires Beryl 0.2.14 |
|---|---|---|
| Amber | 2.0.0-beta.26 | 2.0.0-beta.26.1 |
| Grant | 0.32.5 | 0.32.6 |
| crystal-mysql | 0.22.0 or 0.22.1 | 0.22.2 |

Run one update with the names in your manifest. Omit libraries you
don't list. Use your own name for the MySQL driver if it differs.

```bash
minecart update asset_pipeline amber grant mysql beryl
minecart install --frozen
```

When requirements conflict, Minecart reports
`Unable to satisfy the following requirements:`, lists the conflicting
pins and stops with `Failed to resolve dependencies`. Check the Beryl
versions in that list. The WebMCP sample pins its own Amber revision.

To go back, restore both files from the same Git revision before the
update. Restore **every changed pin** in `shard.yml`, including your own
Beryl line, together with the matching `shard.lock`. Then run
`minecart install --frozen`.

The manifest now includes a description and repository URL (#159).
The tracked tree holds **2,044 files (about 29.5 MB)**, including development
files. The [limits table](docs/limits.md) links to the code and boundary tests.

#### Installed files and examples

- Minecart omits `examples/`, `fixtures/`, `samples/`, `spec/`, `spikes/`,
  `output/` and `.github/` from installed copies (#292). A path under one
  of these folders in `lib/asset_pipeline` will be absent. Run examples
  from the release checkout. Runtime code, native build scripts and guides
  stay installed. Check an install with `ruby scripts/check_package.rb DIR`
  from the matching commit. Restore a clean install for `development root installed: <path>`
  or `runtime file mismatch: <path> is <missing, extra or changed>`. Keep
  the seven entries in `.minecart-exclude` in order to avoid `package rule mismatch`.
- The retired Amber 1.x app `samples/phase-08-amber-spike/` is gone (#264),
  including its screen, `compute_screen_html` helper, controllers, templates,
  configuration and browser proof. Old requires and script paths no longer
  resolve. Use `samples/webmcp/` for a V2 controller and `samples/initiative-cross-platform-ui-demo/`
  for shared screens. The old helper was local to the spike.
  The removed paths under the sample root were

  ```text
  .gitignore
  browser_post_proof.py
  config/application.cr
  config/routes.cr
  findings-browser-after-routes-for.png
  findings-browser-get.png
  findings-browser-network.json
  findings-browser-submit.png
  findings.md
  shard.lock
  shard.yml
  src/controllers/application_controller.cr
  src/controllers/sign_in_controller.cr
  src/lib/asset_pipeline_amber_helpers.cr
  src/screens/sign_in_screen.cr
  src/spike_app.cr
  src/views/layouts/application.ecr
  src/views/sign_in/index.ecr
  ```

- Pages builds the API reference from the release tag (#158). The generated
  `docs/` files are gone from Git. These were `404.html`, `index.html`,
  `index.json`, `search-index.js`, `css/style.css`, `js/doc.js`,
  `AssetPipeline.html`, `ImportMap.html` and `AssetPipeline/{AssetPipeline,FrontLoader,ImportMap}.html`.
  Update local links to the output of `crystal-alpha docs -o _site`.

#### Reactive components

Generated IDs now end in a hexadecimal random UInt64 after the millisecond
timestamp (#190). Treat the whole ID as a string. Decimal suffix parsing
can fail. Use `ReactiveHandler.component_registered?` to test membership.

Set these keyword arguments on `Components::Reactive::ReactiveHandler.new`
directly (#252). The integration helper uses the defaults. In error messages
below, angle brackets stand for the actual value.

| Input | Result outside the limit | What to change |
|---|---|---|
| `max_message_bytes` and `max_body_bytes` each default to 65,536. Each accepts UInt32 values from 0 through 2,147,483,646. | A larger UInt32 raises `ArgumentError` with `<option> must be at most 2147483646 bytes, got <value>`. Zero admits only empty payloads. | Size each budget for its encoded bytes. Use a positive limit for JSON. |
| One complete text or binary WebSocket message, including all fragments | Close 1009, `WebSocket message exceeds <limit> bytes`. In-budget binary data is ignored. | Split work into separate complete messages or raise `max_message_bytes`. Use Crystal 1.22.0+ for reliable delivery when a ping or pong arrives between fragments. Crystal 1.19 can join adjacent fragments, but a control frame can clear the shared buffer. |
| One final WebSocket control frame, 0–125 bytes | Close 1002, without a reason. | Send a single short ping, pong or close frame. |
| HTTP action body, declared or read, up to `max_body_bytes` | HTTP 413, `Connection: close` and `{"success":false,"error":"HTTP action body exceeds <limit> bytes"}`. An invalid or conflicting Content-Length gives HTTP 400, `Content-Length must be one unsigned decimal integer`. | Send one correct UInt64 decimal length or omit it. Reduce the body or raise the body limit. |
| `max_sessions`, 0–65,535, default 1,024 | The handler checks the shared open count even before registration. An extra socket closes with 1013, `Open sessions cannot exceed <limit>`. | Disconnect idle sockets or raise the admission limit. `active_sessions` counts registered IDs only. |
| `max_components`, 0–65,535, initially 10,000 distinct IDs across handlers | `ReactiveHandler::CapacityError` with `Registered components cannot exceed <limit>` or `max_components <limit> is below the registered count <count>`. | Replace an existing ID, unregister unused components or raise the shared cap. Omitting it preserves the current setting. |

Pass an `HTTP::Server::Context` to `call`. A stand-in of another type no
longer matches. The `enable_http_fallback` reader and setter still work,
and the predicate `enable_http_fallback?` is available.

Send a JSON object. A malformed body gets HTTP 400 with the parser message.
An empty body gives `Expected BeginObject but was EOF at line 1, column 1`.
Socket parse and validation errors return `type: "error"` with
`Failed to process message: ` before the reason. The socket stays open.

- Register with `{"type":"register","sessionId":"s","components":["a"]}`.
  Use a nonempty string and an array of strings, even if empty. Missing
  fields give `sessionId must be nonempty` or `Missing components`.
  Re-registering replaces both the ID and subscriptions. The latest socket
  to claim an ID receives messages for it.
- Send `{"type":"action","componentId":"a","method":"save","event":null}`.
  Missing or empty strings give `componentId must be nonempty` or
  `method must be nonempty` (HTTP 400 on fallback). Omitting `event` on a
  socket gives `Missing event`. HTTP allows omission. Use `register`,
  `action` or `ping` on sockets. Other types give `Unknown message type: <type>`.

#### HTML and images

Pass complete attribute values. Remove trailing line feeds from numeric
strings and tokens (#179, #211). The following failures raise `ArgumentError`
unless a more specific error is given.

| Input | Accepted value and example | Failure |
|---|---|---|
| `id` | Nonempty, free of ASCII whitespace, e.g. `order-1` | `ID cannot be empty` or `ID cannot contain ASCII whitespace` |
| `tabindex`, `Ol.start`, `Li.value` | Digits with an optional leading minus, e.g. `-1`. No conversion to a machine integer. | `tabindex must be an integer`, `start attribute must be an integer` or `value attribute must be an integer` |
| `Html.lang` | Empty for unknown, or a complete language tag such as `en-US`, private use or grandfathered syntax | `Invalid language tag format: <value>` |
| `Td` and `Th` `colspan`, `Col` and `Colgroup` `span` | ASCII digits, 1–1,000. Use `1` for a single column. | `<name> must be a positive integer`, `<name> must be at least 1` or `<name> must be at most 1000` |
| `Td` and `Th` `rowspan` | ASCII digits, 0–65,534. Use `0` for the rest of the row group. | `rowspan must be a non-negative integer` or `rowspan must be at most 65534` |
| `Textarea` `rows` and `cols` | Digits, 1–2,147,483,647. Use `1` for the minimum. | `<name> must be a positive integer`, `<name> must be at least 1` or `Invalid Int32: <inspected value>` on overflow |
| `Select.size` | Positive digits of any length. Use `1` or omit the attribute. | `size must be a positive integer` for malformed text, `size must be at least 1` for all zeros |
| `Progress.max` | Positive finite Float64, including exponents, e.g. `1e2` | `max must be greater than zero` for nonpositive numbers, `max must be a number` for malformed or overflowing values |
| `Progress.value` and `Meter` numbers | Use `0.5`. Progress accepts unsigned Float64 decimals. Meter keeps signed decimal text for `value`, `min`, `max`, `low`, `high` and `optimum`. Neither takes exponents here. | `<name> must be a number` or, for Progress overflow, `Invalid Float64: <inspected value>` |
| `Script.async` and `defer` | Use the empty string or the attribute's own name in any ASCII case. Omit for false. `Integration.reactive_script_tag` now emits `defer="defer"`. | Strings `true` and `false` give `async is a boolean attribute` or `defer is a boolean attribute` |
| `Link` with a `preload` token anywhere in `rel` | Set `as` to `fetch`, `font`, `image`, `script`, `style` or `track` in any ASCII case, in either attribute order. Remove preload for other destinations. | `Invalid 'as' value for preload: <value>`, including a blank value when missing at render time |
| `Link`, `Source`, `Embed` and `Object` MIME `type` | Supply a token pair and valid optional parameters, e.g. `text/plain; charset=utf-8`. | `Invalid MIME type format: <value>` |

`SafeSrcSet` now accepts a URL alone, a positive whole width such as `480w`
or a positive density such as `.5x` or `1e2x` (#211). Zero and fractional
widths invalidate the list. `parse` returns `nil`. For `a.png 0w`,
`parse!` raises `SafeSrcSet::UnsafeSrcSetError` with
`SafeSrcSet: invalid descriptor "0w" on candidate "a.png 0w" (expected e.g. "2x" or "480w")`.

HTML keyword checks now accept mixed ASCII case for image loading and
decoding, iframe loading, media preload, track kind, crossorigin, form
encoding and autocomplete, input and button types and area shapes (#211).
Empty crossorigin selects anonymous access and empty audio or video preload
means automatic. Forms accept `get`, `post` and `dialog` in any case (#179).

#### Rendering, scanning and caching

- For an empty external import map, the destination folder must exist
  and be writable when `render_import_map_as_file` writes the JSON.
  The working example creates the folder with `Dir.mkdir_p`, uses
  `Path["spec/test_js"]` as the source and a temporary output path,
  and sets `clear_cache_upon_change: false`. With the default setting,
  the first render clears the folder. An empty map has no matching
  import to recreate it, so the write raises `File::NotFoundError`.
- Use one complete CSS utility per token (#211). A line feed anywhere,
  even before a modifier separator, returns `nil`. `border-2` sets a
  2px width. Numeric suffixes including zero take precedence over colors
  (#179). Use a named color for color rules. `scale-N` needs unsigned digits
  that fit Float64. Overflow returns `nil`. Use `scale-100` for 1× (#178).
- `Skeleton` renders 1–100 placeholders (#210). Int32 counts clamp at
  either end. Omitted, invalid or out-of-Int32 text produces 3. Split
  longer lists into sections.
- `UI::Marquee` clamps copies to 2–1,000 and rounds per copy to 1–1,000
  (#183). A nonpositive or NaN ratio gives the minimum. A huge positive
  ratio saturates instead of raising `OverflowError`. Increase the period
  or item spacing if a capped strip falls short.
- `UI::DesignTokens::Color.hex` takes 6 or 8 hex digits after an optional
  `#`. Signs, spaces and other invalid digits raise `ArgumentError` with
  `Invalid hex color: <value>`. Use `#336699` (#187).
  `Color.parse_oklch` requires three finite numbers and an optional finite
  alpha after `/`. Bad counts, split wrappers, NaN and infinity raise
  `ArgumentError` with `Invalid oklch() literal: <css>`. Use
  `oklch(0.5 0.1 30 / 0.8)` (#185).
- `StoredPage.from_bytes` checks the 30-byte header plus seven UInt32
  field lengths against the actual byte count using a UInt64 sum (#179).
  A mismatch, even an oversized field, returns `nil` (cache miss).
  Rebuild the entry from the page instead of rescuing `OverflowError`.
- `TextScanning.literal_index` now counts negative byte offsets from the
  end (#192). Before `-bytesize` or past the final possible start it returns
  `nil`. Use `0` to search the whole string. Dependency and complexity
  caches keep 100 entries each, external, local and existing-import caches
  200 each. At 101 or 201 only the oldest entry leaves. Update expectations
  that assumed two evictions (#192).

#### Web controls and Apple apps

- `UI::Web::Renderer` now puts accessible names on toggle, slider and
  color inputs, pickers and fallback menus. Layout and test hooks stay
  on the wrapper. Select the control for `aria-label`. A picker exposes
  `listbox` (empty `group`) in place of `combobox`, with explicit
  `aria-selected` on each option. Replace the removed Cascade sample
  class `InitiativeDemo::WebRenderer` with `UI::Web::Renderer` (#223).
- AppKit charts and design-token colors follow light and dark changes in
  a live window. Offscreen rendering still uses `HIG_APPEARANCE` (#164).
  The [host notes](src/ui/app.cr) clarify that status 4 covers setup
  exceptions. Main-queue exceptions abort (134), and a timer exception
  can be swallowed with a later normal return (0). Use positive finite
  dimensions, including on iOS, or `ArgumentError` reports
  `UI::App.run: <dimension> must be a finite number of points greater than zero, got <points>` (#163).
  The README explains how Apple material roles and thickness differ and
  how to reproduce surface captures on 1× and 2× displays (#162).
- Rounded text and password prompts line up with typed text on Mac and
  iPhone. The horizontal inset is 6 points on macOS, 7 on iOS and zero
  for plain fields (#278, #225). Floating labels compile on Intel Macs
  with a simpler Swift expression (#278, #281). Path segments line up in
  Mac captures (#278, #274).
- iPhone cards now measure embedded stacks at the offered width. A missing,
  nonpositive or nonfinite width uses natural size. Height changes of at
  least 0.5 point trigger a new measurement. Fixed heights more than 0.5
  point too short clip content. Let the card size itself (#278, #226).
- On iOS and macOS 26 and later, tabs, toolbars, split sidebars, sheets
  and popovers let the system draw glass. Their material overrides have
  no effect there. Earlier versions retain material backgrounds where
  supported (#278, #272). The Swift method
  `MaterialSemanticResolver.shouldSkipModifier(_:)` is gone. Use
  `if let material = MaterialSemanticResolver.material(for: key)` to apply
  known materials. Unknown keys also resolve to `nil`. For the old predicate
  alone, test for nil, empty or a lowercased `system_resolved` or
  `systemresolved` key.
- On patched `UI::MountedScreen` views, macOS estimates the first garbage
  collection and reads data pages ahead of it. It ignores its own collections
  when learning the next trigger. Collections may be more frequent. Remounts
  can still pause during a tap (#275). The three-argument
  `UI::CollectionAfterRelease::TriggerTracker#observe` no longer compiles.
  Direct callers must pass `observe(collection_number, bytes_before_collection, last_collection_started_here, estimate, is_collecting_here)`. Use cumulative
  bytes before the last collection for argument two. The first four arguments
  are UInt64 and the last is Bool. The estimate is (data bytes + twice live
  bytes) divided by 3, rounded down. It replaces a learned trigger once the
  estimate doubles. Apps using the mounted screen need no tracker calls.

#### WebMCP page tools

Require `asset_pipeline/web_mcp` and use `FrontLoader#render_web_mcp`
to expose [typed tools](docs/webmcp.md) for the current page (#147).
The module accepts a CSP nonce. Supported browsers post validated JSON
with the session and CSRF token. Browsers without registration support
skip it. Keep ordinary controls available.

- Use unique names of 1–128 ASCII letters, digits, periods, underscores
  or hyphens, a nonempty description and a root-relative endpoint such
  as `/stories/find`. Begin with one slash. Exclude backslashes, fragments,
  ASCII controls, space and DEL. `ArgumentError` reports
  `Invalid WebMCP tool name or description`, `WebMCP requires a root-relative endpoint`
  or `Duplicate WebMCP tool name`. An empty list returns `""`.
- Declare concrete `JSON::Serializable` inputs with plain fields. Use
  strings, booleans, numbers, dense arrays, nested records and nullable
  versions of those types. Other unions, polymorphic types, converters and
  rooted fields fail compilation with `Unsupported WebMCP field type <type>`
  or `WebMCP requires a plain JSON field for <type>.<field>`.
  Keep keys unique per object. Rename `_method` and `_csrf` at any depth
  and `_json` at the root. Break cycles with an ID. These mistakes raise
  `ArgumentError` with `Duplicate WebMCP input key: <key>`,
  `Reserved Amber request parameter: <key>` or `Recursive WebMCP input: <type>`.
- Count the tools array and tool object in the 99-container JSON limit.
  Level 100 raises `JSON::Error` with `Nesting of 100 is too deep`.
  Flatten nested input records. Integers through 32 bits use their type's
  range. Wider integers and Float32/Float64 use ±9,007,199,254,740,991,
  with zero as the unsigned minimum. Send larger identifiers as strings.
- The browser throws `TypeError` with `Invalid WebMCP input` for out-of-range,
  nonfinite or mistyped values, fractional integers, ill-formed strings,
  sparse arrays, missing required keys or extra enumerable string keys on input records. Send only
  declared fields. Omit defaulted fields and reserve null for nullable ones.
  A different origin gives `Invalid WebMCP endpoint`. Include `csrf_metatag`
  to avoid `Missing CSRF token`. Return successful JSON directly. Redirects
  fail and non-success responses give `WebMCP request failed (<status>)`.
- In the separate [story sample](samples/webmcp/), open the page on
  `127.0.0.1` first. Other hosts get 403, a missing editor session gets 401,
  and a query or a POST type other than `application/json` gets 400.
  Send one decimal Content-Length matching 3–64 bytes (#296). Missing,
  mismatched or unavailable documents give 400. Over budget gives 400
  with `Request parameters exceed the max_document_body_bytes limit of 64.`
  Lookup needs `{"story_id":255}`. Other UInt8 IDs (0–254) give 403.
  An out-of-range ID, extra field or explicit null gives 400. Preview
  accepts `{ }` and defaults to 255 using the retained document. The
  browser pads `{}` to three bytes. These are sample rules.

#### Samples and release checks

- Cascade starts Crystal before drawing the iPhone view, restores the
  brand tint and scrollable dashboard and acknowledges sign-in locally
  (#224). The launch screen uses the full display (#270). Its phone form
  fits the safe width minus two 16-point margins, capped at 340 points.
  Dashboard cards share the remaining width around a 12-point gap, up
  to 160 points each. Detail, settings and tier-three columns shrink
  to fit the phone and wrap on Mac (#278, #274). Their design widths
  are 720, 600 and 640 points respectively. The web minimum is 320 px.
- For visual checks, replace the Mac showcase's `resolved_backdrop_path`
  with `BackdropFile.path_for(slug, appearance, worklist_path, directory)`.
  A missing worklist gives `Worklist not found: <path>`. Restore the file.
  With a named backdrop, no override and zero generated PNGs, both the
  Mac capture and `scripts/run_ios_hig_tests.sh` stop with
  `no backdrops in <dir>; run: python3 <dir>/generate_backdrops.py` (#298).
  The Mac raises `BackdropFile::WorklistMissing` or `BackdropFile::NotGenerated` respectively. The iOS script exits 1.
  Run the indicated command. An empty name or an unavailable appearance in a
  generated set leaves the backdrop blank.
- Cascade captures draw Mac labels once and stabilize the iPhone status
  bar (#271). Each native screen gets five captures. The first is compared with the
  baseline and the other four must match the first within the same
  tolerance. iOS waits 30 seconds for three consecutive drawn frames.
  A blank launch gets two retries, then `No iOS content for <slug> after 3 launches`.
  Check startup and the drawn signal. A moving screen uses the tenth
  picture with a warning. Let animations settle before capture.
  The Swift test summary accepts a positive test count alongside the
  Crystal example format. A missing count gives `No examples reported by <target>`.
  Run the test target that emits the suite total (#286).
- The tap-latency queue yields between measurements and prioritizes ready
  work (#240, #265). Merge main if the check reports
  `this commit's lane cannot run in shards; merge main into the branch`.
  Each shard has 12 minutes, including 60 seconds of overhead and two
  passes. Keep a row and the reference group within 330 seconds per pass.
  A row over budget gives `row <name> needs <seconds> s with its re-run; a shard has room for 660 s`.
  An oversized reference group gives `the rows others are compared with (<names>) do not fit in one shard`.
  Provide a nonempty list with unique names to avoid `the lane listed no rows`
  or `the lane listed a row twice`. A lost reservation or `MAC BUSY` (all
  crossed gates measured with more than two other cores busy) gets up to
  three dispatches total, then an error. Rerun on a quiet Mac.
- CI uses verified release archives (#290), measures Linux web coverage
  against `.coverage-floor` (#167, #169, #208), builds the API reference
  on pull requests (#298) and includes the Swift package suite in macOS
  release checks (#286). The Swift tests now account for motion, window
  appearance and timer startup (#161, #288).
- For the CI archive installer, use arm64 macOS or x86_64 or arm64 Linux.
  Other targets give `unsupported archive platform: <OS>-<arch>`. Linux
  reports `release archives require glibc 2.38 or newer` on older runtimes.
  Supply `RUNNER_TEMP`, `GITHUB_PATH` and `GITHUB_ENV` or it exits 1 with
  `missing <field>`. A download, SHA-256, source commit or version mismatch
  stops installation. Use the matching pinned archives.
- Linux coverage currently requires 90.7%. Add tests if coverage falls
  below the floor (exit 1). Use a floor from 0.0 through 100.0 with
  one decimal place. Keep line counts within 0–4,294,967,295 and covered
  lines at or below the total. Invalid data or an empty scope gives
  `coverage_report: <reason>` (exit 2). Use relative paths inside the
  project and existing spec files. Bad settings exit 64 before measurement.

## 0.44.3 (2026-12-23)

An app that depends on asset_pipeline downloads much less. The package tree
drops from 708 MB in 6,527 files (0.44.2) to 29 MB in 1,997 files. The API
is unchanged from 0.44.2, and so are Mica 0.10.6 and Beryl 0.2.10.

- Apple's Human Interface Guidelines pictures, screen captures and validation
  records moved out to a private repository (#259, #261, part of #244). The
  pictures the README and docs show stay in this package.
- The `apple-hig` skill now installs into apps as `asset_pipeline--apple-hig`.
  It works as text for everyone, and links each picture to Apple's own page.
  People with access to the private repository can download a picture with
  `fetch_image.sh`, which uses their GitHub login and checks the sha256.
- The phase 8 Amber sample no longer ships its installed shards and binaries (#181).
- The docs site is built from the released tag again, now with the README's
  pictures (#158, #261).
- `spec/web/package_tree_spec.cr` fails when the tracked files exceed 30 MB.

Measured on the standard Amber V2 app (medians of three cold runs of
`minecart install` over HTTPS). The slim tree was #259's first commit; this
release adds back 2.3 MB of public pictures:

| | 0.44.2 | Slim tree |
|---|---:|---:|
| Received, whole app | 743 MB | 155 MB |
| `lib/asset_pipeline` | 708 MB | 27 MB |
| Cold install | 183.5 s (55 to 654) | 37.1 s (29 to 44) |

The times varied with the shared network. The sizes are steady.

### Upgrading

Set asset_pipeline to `version: 0.44.3` (or the release commit) in your
`shard.yml`, then run `minecart update asset_pipeline`. Your app's code stays
the same. Minecart installs the `apple-hig` skill on the next install, unless
you pass `--skip-ai-docs`.

## 0.44.2 (2026-12-20)

asset_pipeline now pins Mica 0.10.6 so that an app can resolve Amber 2.0.0-beta.23,
Grant 0.32.1 and asset_pipeline 0.44.2 together. Beryl stays at 0.2.10.

### Upgrading

Update Grant and asset_pipeline together with `minecart update grant asset_pipeline`.
If your app pins Mica directly, set it to 0.10.6 first. See
[Amber #2331](https://github.com/amberframework/amber/issues/2331).

## 0.44.1 (2026-12-13)

asset_pipeline 0.44.1 moves to Mica 0.10.4. Its own code and API are
unchanged, and Beryl stays at 0.2.10.

- `mica` moves from 0.10.3 to 0.10.4. Mica 0.10.4 lets `crystal docs` build
  for every program that requires `mica/hpack`, so an Amber app that uses
  asset_pipeline can generate its API docs again. See the
  [Mica 0.10.4 release notes](https://github.com/amberframework/mica/releases/tag/v0.10.4).

### Upgrading

Run `minecart update asset_pipeline`. An app that pins Mica itself moves
that pin to 0.10.4.

## 0.44.0 (2026-12-12)

asset_pipeline 0.44.0 brings the second wave of APIs that apps built on the
earlier crimson-knight line of this library use: label tracking, line height
and a trailing link; form section tabs, drawn toggle appearances and a color
swatch picker; and interaction feedback, preview states and hovered and
pressed button faces. It adds public APIs, and an app that uses none of
them renders as before, so this is a minor release. Mica stays at 0.10.3
and Beryl at 0.2.10.

### Upgrade notes

- **A trailing link opens only `http`, `https` and `mailto` URLs (#138).**
  An app that sets a trailing link URL with any other scheme meets this:
  such a URL (`javascript:`, `data:`, `file:`, a custom app scheme, text
  with no scheme) keeps the link text and `#on_trailing_link_tap`, but the
  web renders no `href` and macOS and iOS open nothing. On macOS, handle
  such a destination in `#on_trailing_link_tap` (the web and iOS do not
  call it); `UI::Label#trailing_link_destination` shows what will open.
- **Tests that open windows run only with `AP_WINDOW_TESTS=1` (#111).**
  A bare `swift test` or `make test-macos` now skips (XCTest) or reports
  pending (Crystal) every test that puts a window on screen or posts key
  events. To run them on a test Mac, set `AP_WINDOW_TESTS=1`
  (`AP_WINDOW_TESTS=1 make test-macos`).
- **The first view with an interaction look installs app-wide monitors on
  macOS (#133).** Setting `interaction_feedback`, `preview_state` or a
  button's hovered or pressed face installs one local mouse event monitor
  and two notification observers for the app's lifetime. An app that sets
  none of these installs nothing.

### Added

- **Label tracking, line height and trailing link (#134, #138).**
  `UI::Label#tracking` (points of kerning after every character), `#line_height` (baseline to
  baseline; the difference from the font's natural line height is added as
  line spacing) and `#trailing_link_text` with `#on_trailing_link_tap`,
  `#trailing_link_url` and `#trailing_link_color`, ported from the
  crimson-knight line with the same names. On macOS tracking and line
  height draw on the plain AppKit label as kerning and line spacing; a
  label with a trailing link uses the SwiftUI text, where the link is a
  run inside the paragraph, and a screen update hands the mounted link the
  next block without mounting it again. iOS draws tracking, line height
  and the trailing link's text, color and destination in the SwiftUI label
  facade, without `#on_trailing_link_tap`. The web emits `letter-spacing`,
  `line-height` and an `<a>` (or an underlined `<span>`). A tracking
  outside ±`UI::Label::MAXIMUM_TRACKING_PT` (1000), or a line height not
  above zero or above `UI::Label::MAXIMUM_LINE_HEIGHT_PT` (10000), raises
  `UI::TypographyError`.
  A trailing link's URL is a destination only when its scheme is `http`,
  `https` or `mailto` (matched case-insensitively, surrounding whitespace
  trimmed; `UI::Label#trailing_link_destination`). Any other URL
  (`javascript:`, `data:`, `vbscript:`, `file:`, text with no scheme,
  malformed input) keeps the link text and `#on_trailing_link_tap` but has
  no destination: no `href` on the web and nothing opened on macOS or iOS,
  as for an empty URL.
- **Form section tabs (#132).** `Form#add_section` takes `tab_shape:`
  (`UI::TabShape` Angled, Rounded, Notched or Flush), `tab_icon:`,
  `panel_style:` and `tab_style:` (`UI::SurfaceStyle`). A section with a
  tab shape draws as a folder tab over a panel. On macOS such a form mounts
  as plain stacks with the surfaces drawn as layers and the tab cut to its
  outline (`APSKTabOutline`), which becomes the surface's shape so its drop
  shadows fall outside the slant; a screen update patches the form's stacks
  in place. A form with no tabbed section keeps the SwiftUI form. On the
  web the tab is cut with `clip-path` and a cut tab casts its drop shadows
  through `filter: drop-shadow()`.
- **Toggle appearances (#132, #139).** `UI::Toggle#appearance`
  (`UI::ToggleAppearance` Native, Pill, Rocker, Slide or LampPill) with
  `track_color`, `knob_color`, `on_color` and `lamp_color`. On macOS a
  drawn appearance mounts a layer-drawn switch of fixed size
  (`APSKMachinedSwitch`): a press shows on mouse-down and lets go when the
  pointer is dragged off it, and a flip moves the knob and assigns colors
  only. The web draws it from a hidden checkbox with no script. Native stays the default.
- **Color swatch picker (#132).** `UI::ColorSwatch` and
  `UI::ColorSwatchPicker` (a `UI::Picker` over named colors) with `UI::ColorSwatchPickerStyle`
  SwatchButton, SwatchRow, NamedPopup or BezelLamp and a
  `selection_ring_color`. macOS draws the palette in the picker facade with
  colors resolved for the current appearance; the web draws a radio row or a
  `<details>` menu. Other platforms show the swatch names as a plain picker.
  An empty palette raises `UI::SurfaceCraftError`.
- **Interaction feedback (#133).** `UI::InteractionFeedback` (`None`, `Sink`, `Lift`, `Edge`) and
  `UI::View#interaction_feedback`: an opt-in hover and press response.
  Sink moves the view down a point while pressed, Lift raises it two points
  over a soft shadow while hovered, Edge shows a two-point accent bar on the
  leading edge. On the web the view carries `data-ap-feedback` and the
  theme CSS styles it; on macOS the look is drawn on the view's surface
  layer. Nothing moves under Reduce Motion.
- `UI::PreviewState` (`None`, `Hover`, `Pressed`, `Focus`) and
  `UI::View#preview_state`: pins the shown interaction phase for previews
  and review workbenches (`data-ap-preview-state` on the web).
- `UI::Button#hovered_surface_style` and `#pressed_surface_style`: the
  faces a button shows while hovered and pressed, in place of its resting
  surface. On macOS each face is drawn once, beside the resting face, and
  hover and press only show one face and hide the others, so the pressed
  face shows in the frame of the mouse-down. The web renderer ignores
  them.
- On macOS the first view with a look installs one app-wide local mouse
  event monitor and two notification observers (menu tracking, window
  resigning key), which release a press on a SwiftUI-hosted control and
  live for the app's lifetime.
- A change of any of these on a mounted macOS screen is set in place
  (`UI::MountedScreen`) when the view holds its surface on a view of its
  own, as surface fills are.

### Changed

- On macOS a list row's drawn label (`APSKDrawnLabel`, #132) draws a text that
  fits on one line into a bitmap of its own and shows it as its layer's
  contents, skipping the backing store Core Animation prepared for each
  display; a truncated, wrapped or struck-through text draws as before.
  Measured on m4-mini-01 with `sample` over one run of the tap-latency row
  `effect_28_image_load_priority_120` (39 row labels redrawn per tap), the
  main thread spent 37 to 63 samples in label display before the change
  and 12 to 18 after.
- **A bare `swift test` or `make test-macos` puts no window on screen and
  types nothing into the frontmost app (#111).** Specs and tests that open windows
  or post synthetic key events run only when `AP_WINDOW_TESTS=1`;
  anywhere else they skip (XCTest) or report pending (Crystal) before a
  window appears:
  - XCTest: every test that opens a window gets it from a helper that calls
    `OnScreenWindows.show` first (AppKitLeavesTests' switch captures, presses
    and failed-action tests, AppKitToggleEffectStateTests and
    OverlayMotionCostTests); the popovers and menus those tests open appear
    only inside such a window. `OnScreenWindowsTests` fails if a test source
    orders a window front outside the gate, or if a test function shows a
    popover, menu, sheet or picker (or opens a split button's real menu)
    before it has a gated window.
  - Crystal: app_host_spec's fixture app, the three hig_validation specs
    that launch the HIG showcase, and ax_keys_spec (it posts key events,
    Cmd-Tab among them) check `WindowTests.may_open?`
    (spec/native_macos/support/window_tests.cr).
  - On a test Mac: `AP_WINDOW_TESTS=1 swift test`, `AP_WINDOW_TESTS=1 make test-macos`.

### Repository

- `scripts/version_references.rb` keeps every published version reference
  (shard.yml, `AssetPipeline::VERSION`, the README install snippet, the
  amber-lsp API card) equal to one source; CI runs its check (#136).
- The phase 6 cache spec asserts a cache hit and the render call count
  instead of a wall-clock ratio (#141).
- The tap-latency poster reports fewer rows on pull requests and holds the
  whole Mac for less time, and the hosted report-only lane gets 60 minutes
  (#123, #137).

## 0.43.0 (2026-12-10)

asset_pipeline 0.43.0 brings the APIs that apps built on the earlier
crimson-knight line of this library use: accessibility inputs on every view,
filling widths, keyboard shortcuts and bundled fonts, surface fills and
shadows, a plain text field style, bridge helpers for geometry and focus,
and the layout utilities (aspect ratio, hit testing, whitespace, load
priority, counter styles, ZStack alignment). It adds public APIs and changes
defaults (the ZStack's layout on every platform, an async image that now
loads natively, and two page base rules on the web), so this is a minor
release. Mica stays at 0.10.3 and Beryl at 0.2.10.

### Upgrade notes

Apps moving from the crimson-knight line meet both behavior changes below;
apps on 0.42.x meet the second:

- **`touch_passthrough = true` becomes `pass_hits_through`.** The fork's
  `UI::View#touch_passthrough` is not in this release. Write
  `view.pass_hits_through` (chainable), or
  `view.hit_testing = UI::HitTesting::PassThrough`. Taps and clicks then
  reach the view beneath: `pointer-events: none` on the web,
  `isUserInteractionEnabled` off on iOS, and on macOS the `UI::ZStack` hit
  test skips the view, so on macOS it takes effect when the view is a direct
  child of a `UI::ZStack`.
- **A ZStack child label or image keeps its natural size.** Old: on macOS
  and iOS a `UI::ZStack` stretched every child to the stack. New: a label,
  button, other control, image or sized shape is centered (or placed by the
  stack's alignment) at its natural size, as in SwiftUI; stacks, grids,
  scroll views, cards and other views with no natural size still fill it.
  Pass `UI::Alignment::Fill` to the ZStack to keep the stretch.

### Changed defaults

- **`UI::AsyncImage` on macOS and iOS.** Old: an empty image view. New: the
  view loads its URL (`URLSessionTask.priority` from `load_priority`) and
  shows the image; a failed load leaves it empty.
- **ZStack on the web.** Old: overlays pinned to the top-left corner. New:
  `display: grid; place-items` by the stack's alignment, each child in one
  grid cell.
- **Page base rules on the web.** Every rendered page now sets
  `user-select: none` on control labels and drag handles and
  `scrollbar-gutter: stable` on the page and on vertical scroll views,
  inside `@layer base`, so utility classes override them.

### All changes

- **Accessibility inputs on every view (#115).** `UI::View` gains
  `accessibility_hint`, `accessibility_role`, `accessibility_hidden`,
  `accessibility_traits`, `accessibility_identifier`,
  `accessibility_actions` (with `UI::AccessibilityAction`) and `focusable`,
  plus `default_accessibility_role`, `effective_accessibility_role`,
  `default_focusable` and `effective_focusable`. AppKit applies them to the
  native view (an `accessibility_identifier` wins over `test_id`); the web
  renderer emits ARIA and data attributes. A view with none set renders as
  before. Named actions and traits patch in place on a mounted screen.
  Also `accessibility_hidden?`. On iOS, every view the UIKit renderer builds
  through a SwiftUI facade (labels, images and most controls) takes the
  `accessibility_identifier`; the UIKit renderer does not apply the other
  inputs yet, and its other views take only `test_id`.
- **Filling widths (#116).** `UI::View#fill_horizontal` (and its chainable
  `grow!`): in a row the view takes the width the other children leave; in
  a column it is as wide as the column inside its padding.
  `UI::HStack#fill_equally` gives every child the same width;
  `UI::ScrollView#fill_vertical` takes the height its stack has left in
  place of a fixed `frame_height`. Predicates: `fill_horizontal?`,
  `fill_equally?`, `fill_vertical?`. AppKit applies all three; the web
  renderer applies `fill_horizontal` (`flex: 1 1 0%` in a row,
  `align-self: stretch` in a column); the UIKit renderer applies none yet.
- **Keyboard shortcuts and bundled fonts (#117).** `UI::KeyboardShortcut`
  and `UI::View#keyboard_shortcut` (or `with_keyboard_shortcut`) give a
  `UI::Button` a key that presses it, on plain and styled AppKit buttons;
  the web renderer emits `data-keyboard-shortcut` on any view and
  `accesskey` for a one-character key. On iOS the SwiftUI button facade
  binds it as `.keyboardShortcut`, as on a styled macOS button.
  `UI::FontRegistry.register_bundled_font_file` registers a font file an app
  ships, for the whole process (macOS and iOS; false elsewhere).
- **Surface fills, gradients and shadows (#118).** `UI::View` takes
  `background_fill_color` (a `UI::SurfaceColor`: a `UI::Color` or a
  `UI::ColorRole` the theme resolves), `linear_gradient` (`UI::LinearGradient`
  of `UI::GradientStop`s), `list_of_inner_shadows` and `list_of_drop_shadows`
  (`UI::InnerShadow`, `UI::DropShadow`), singly or together through
  `UI::SurfaceStyle` and `#surface_style=`. AppKit draws them as layers under
  the view's content and patches a changed surface in place; the web renderer
  emits `background-color`, a `linear-gradient` image and one `box-shadow`
  list; the UIKit renderer does not draw them yet. `#has_surface_style?` and
  `#surface_style_matches?(other)` compare surfaces. A `UI::LinearGradient`
  with fewer than two stops, or with stop positions outside 0 to 1 or out of
  order, raises `UI::SurfaceCraftError`; shadow values are passed through as
  given.
- **Plain text field and placeholder color (#119).**
  `UI::TextFieldStyle::Plain` is the platform's field with no border, bezel
  or background of its own, keeping the keyboard focus ring.
  `UI::TextField#placeholder_color` colors the placeholder; on the web it
  needs `public/css/ap-effects.css`. Both apply on AppKit, on the web, and
  on iOS through the SwiftUI text field facade.
- **Bridge helpers for geometry, focus and fixed hosting leaves (#120).**
  `objc_get_frame` (a view's frame in its superview), `objc_layout_now` (runs
  a view's layout, for specs and probes) and `ap_view_become_first_responder`
  in `UI::AppKit::LibObjCBridge`; `apsk_apply_intrinsic_size_to_fixed_host`
  and `apsk_restore_fixed_host_sizing` in `LibSwiftKitBridge` for a SwiftUI
  hosting leaf whose size the app fixes. macOS only, main thread only.
- **Layout utilities (#56, effect library wave C2).** New typed properties:
  `UI::View#aspect_ratio` (CSS `aspect-ratio`; a priority-999 Auto Layout
  ratio constraint on macOS and iOS; a `UI::AspectRatio`, or the chainable
  `aspect_ratio(width, height)`), `UI::View#hit_testing` /
  `#pass_hits_through` (`pointer-events: none`; `isUserInteractionEnabled` off
  on iOS; skipped by the ZStack's hit test on macOS), `UI::Label#whitespace`
  (`UI::Whitespace`, applied in Crystal on every platform plus
  `white-space-collapse` on the web; `UI::Label#displayed_text` is the text
  with it applied), and `UI::Image#load_priority` /
  `UI::AsyncImage#load_priority` (a `UI::LoadPriority`: `fetchpriority` and
  `loading` on the web; `URLSessionTask.priority` natively).
  `UI::CounterStyle` formats list markers, including the Chinese formal
  numerals, by the CSS Counter Styles algorithm. A `UI::ZStack` now places its
  children by its alignment on every platform, as SwiftUI does (web: `display:
  grid; place-items`, each child in one grid cell; macOS and iOS:
  `APSKOverlayStackView`): children with no natural size
  (`UI::View#fills_overlay?`, true by default: stacks, grids, scroll views,
  cards, maps, web views) fill the stack, and controls, images and sized
  shapes keep their natural size. **Breaking:** a label, button, other control
  or image in a ZStack is no longer stretched to the stack on macOS and iOS;
  pass `UI::Alignment::Fill` to keep the stretch. On the web, overlays are no
  longer pinned to the top-left corner. A `UI::AsyncImage` now loads its URL
  on macOS and iOS. Every rendered page sets `user-select: none` on control
  labels and drag handles and `scrollbar-gutter: stable` on the page and on
  vertical scroll views, inside `@layer base` so utilities override them. New
  utility classes: `place-*`, `line-clamp-*`, `aspect-*`,
  `scrollbar-gutter-*`, `pointer-events-*`, `whitespace-*`, `list-*`; the
  `select-*` classes add the `-webkit-` prefix. `component_css` takes `scope:`
  to write CSS `@scope`. See `docs/web-design-system/layout-utilities.md`.
- **A macOS async image is shown as its view's layer contents.** A bitmap
  image the loader decoded, centered and scaled to fit or stretched (no
  template, tint or frame), goes to `APSKAsyncImageView`'s layer as its
  `CGImage`, taken once and shared by the views that show the same image (a
  one-entry cache), instead of through `NSImageView`'s cell and inner image
  view, which looked up the image's best representation for every view in
  every display pass. A list that swaps the image of 40 rows on a tap no
  longer pays that per row. In those two modes the image shown, its scale,
  size and place are unchanged; every other image (vector, drawn,
  asset-catalog, unscaled, aligned off center) still goes through
  `NSImageView`, and emptying the view gives up the image's size as before.
- **A new image of the same size costs a list row nothing on macOS.** When a
  `UI::AsyncImage` lands an image the size of the one it shows, its image view
  no longer asks for layout (NSImageView asked three times per image), so the
  window skips its layout pass and the list does not measure or place the row
  again. Loads of one URL started in the same turn share one URL session task
  and one decoded image, so 40 rows swapped to the same URL read, decode and
  upload it once. The image shown, its size and its place are unchanged.
- **A list row with a fixed-width image keeps the fast row layout on macOS.**
  An image, `UI::VStack` or `UI::ZStack` with an exact width (minimum and
  maximum the same) and an aspect ratio, and no height limit of its own, now
  counts as fixed size, so its list row mounts as a row line (placed by frame)
  instead of an `NSStackView`. The row line takes the height from the ratio (a
  32-wide image at 16:9 is 18 high), the size it had before. Lists of such
  images no longer pay `NSStackView` layout on every patch.
- **A view makes its accessibility and shadow lists only when one is used.**
  `UI::View#accessibility_traits`, `#accessibility_actions`,
  `#list_of_inner_shadows` and `#list_of_drop_shadows` are made on first read
  or set, so a view that uses none allocates none (four fewer objects per
  view; a 120-row screen built again on each tap allocates about 11% less).
  The getters and setters are unchanged. New predicates that never make a list:
  `#has_accessibility_traits?`, `#has_accessibility_trait?(trait)` and
  `#has_accessibility_actions?`. A patch no longer calls into AppKit for a
  view that states no trait before or after.

## 0.42.1 (2026-12-09)

asset_pipeline 0.42.1 moves to Mica 0.10.3, so an application can depend on
it together with Amber 2.0.0-beta.21, and fixes the drawn label's text
through a scroll. No public API changes.

- **Mica.** Old: 0.10.2. New: 0.10.3. Mica 0.10.2's CRC-32 stopped with
  SIGILL at startup on ARMv8.0 processors without the optional CRC
  extension; 0.10.3 computes its tables without those instructions. Beryl
  stays at 0.2.10.
- **Drawn label (#126).** The label's layer keeps the picture of its text
  through a scroll.

## 0.42.0 (2026-12-08)

asset_pipeline 0.42.0 gives native macOS and iOS controls an action lifecycle
(pressed at once, busy, then the result) with the work off the main thread,
adds effects, motion tokens and an icon set on the web and Apple platforms,
and depends on the Mica and Beryl shards in place of vendored copies. It
raises the lowest supported Crystal to 1.19.0 and changes some public APIs
and defaults, so this is a minor release.

### Changed public APIs and defaults

Builds and dependencies:

- **Lowest Crystal.** Old: 1.10.1. New: 1.19.0. Native `UI::Action`s need
  execution contexts, which Crystal 1.21 turns on by default; in a native
  build without them, each tap shows a failure.
- **Mica and Beryl.** Old: vendored as `AssetPipeline::Mica` and
  `AssetPipeline::Beryl`. New: the `mica` 0.10.2 and `beryl` 0.2.10 shards,
  called as `::Mica` and `::Beryl`.
- **`AssetPipeline::SHA256Digest`.** Old: Crystal's `Digest::SHA256` below
  Crystal 1.21, Beryl's from 1.21. New: always Beryl's, with the same bytes.
- **`PageCache::Settings#stores_brotli?`.** Old: true from Crystal 1.21,
  false below. New: true on every supported Crystal.
  `PageCache::Settings::BROTLI_IS_AVAILABLE` is removed, and
  `StoredPage.brotli` returns `Bytes` (was `Bytes?`).
- **Apple bridge.** Old: one `objc_bridge.m`, with a `-framework` list passed
  by the app. New: one source per framework; build them with
  `scripts/build_native_bridge.rb` and pass only its archives.

Web:

- **Sheet, Popover, Snackbar, MenuButton, Tooltip and DisclosureGroup.** Old:
  inline styles. New: classes that need `public/css/ap-overlays.css` and
  `public/js/ap-overlays.js` on the page.
- **`public/js/amber-design-system.js`.** Old: a classic script. New: a
  re-export of `ap-controls.js`, loaded with `type="module"`.
- **Motion tokens.** `MotionScale#ease_standard` and `#ease_emphasized`: old
  `String`, new `UI::DesignTokens::CubicBezier`. `MotionScale#spring` is
  removed; use `spring_snappy`. `MotionScale.new` takes 21 fields (was 7), and
  `AmberTheme`'s `MotionScale` takes 3 more; change one field with
  `copy_with`. The standard curve: old
  `cubic-bezier(0.2, 0, 0, 1)`, new `cubic-bezier(0.25, 0.1, 0.25, 1)`.
  `--ap-motion-spring`: old a hand-drawn curve, new an alias of
  `--ap-motion-spring-snappy` for one release.
- **Page-wide colors.** Old: the browser's own accent, caret and selection
  colors. New: `web_tokens.css` sets `accent-color`, `caret-color` and
  `::selection` from the brand for the whole page.
- **Reduce Motion.** Old: every transition and animation ran 0.01 ms. New:
  controls, effects and drawing icons keep one 100 ms change, and busy
  spinners keep turning.

Web and native looks:

- **Corners.** Old: circular on the web and native layers. New: `Tokens#corner_shape` defaults to
  squircle: `corner-shape` on the web (the plain radius where a browser has
  none), continuous corners on native layers and SwiftUI shapes.
- **Glass brightness.** `MaterialStep#luminance` in the default material.
  Old: 0.0 on every step. New: 0.10 (ultra thin), 0.08, 0.06, 0.04 and 0.02
  (chrome).
- **`UI::GlassBackground` on the web.** Old: blur, saturation and fill. New:
  the frosted material effect, which adds a 1-pixel edge and a fade-in.

Views:

- **`UI::Snackbar`.** Old: it stayed until the app hid it (`duration` closed
  nothing) and had no close button. New: on the web, macOS and iOS it closes
  itself after `dismiss_after` (`Time::Span?`, 4 seconds; nil stays until
  closed), with an X close button by default (`has_close_button = false` removes
  it) and a countdown that pauses on hover and focus. `duration` still reads
  and writes the countdown in seconds.
- **`UI::Toggle` on macOS.** Old: the default `Switch` style drew a SwiftUI
  checkbox. New: it draws a switch; `ToggleStyle::System` mounts `NSSwitch`.
- **`UI::Label`, `UI::Button`, `UI::Toggle`, `UI::Checkbox` and `UI::Slider`
  on macOS.** Old: SwiftUI hosting views. New: plain AppKit views, unless the
  view sets a look AppKit cannot draw. An AppKit button in a background
  window takes the first click as activation only; before, it acted on that
  click. The drawn default switch and the expressive switch act on it.
- **`UI::TextField` on macOS.** Old: a SwiftUI hosting view. New: a plain
  AppKit field, unless it sets padding, a border or a shadow.
- **AutoFill in macOS text inputs.** Old: no input declared what it holds.
  New: an input that sets no `text_content_type` has AutoFill off, secure
  fields included, unless its keyboard is email, URL or phone, which now
  declares that type (on iOS too). A login form sets
  `UI::TextContentType::Username` and `::Password` to get password AutoFill.
- **`UI::DisclosureGroup` on macOS and iOS.** Old: drawn open or closed from
  `expanded`. New: it opens and closes on a click or tap, sets `expanded` and
  calls `on_toggle`.
- **`UI::Slider` width on macOS with no width set.** Old: 1 point in a row
  that gave it no frame. New: 200 points.
- **A vertical `UI::ScrollView` holding a `UI::VStack` on macOS.** Old: every
  row mounted. New: only rows near the screen;
  `Renderer#mounts_only_visible_rows = false` mounts every row.
- **macOS controls that run actions.** New: an AppKit-drawn control that
  stands outside a row keeps room for one error line below it, so a one-line
  failure leaves the views after it in place. So does one in a visible-row
  list's row of labels, buttons, toggles and fixed-size views, which makes
  that control taller at rest. A control in any other `HStack`, and one drawn
  by SwiftUI (a prominent, destructive or colored button, an icon button,
  `Form#submit_button`), grows while its message shows.
- **`UI::View#corner_radius` on AppKit views the renderer draws, such as
  stacks.** Old: ignored. New: honored.
- **`UI::View#clip_to_bounds` on AppKit.** Old: ignored. New: honored.
- **Native entry points called off the main thread.** Old: unchecked. New:
  `UI::MainThread::OffMainThreadError`.
- **Garbage collection on macOS.** Old: only when the collector's own trigger
  was reached. New: one may also start right after a control is activated;
  `UI::CollectionAfterRelease.enabled = false` turns that off.

### All changes

- **`UI::App.run { view }` is an app's whole native entry point** on macOS
  and iOS (#42): the application object, standard menus, one window or
  scene, and one `will_terminate` call on every quit path. In its live
  window a `VStack` with no background is transparent, so dark mode shows
  the window's own background.
- **Visible-row lists scroll without idle work landing in a busy frame**
  (#50, #83, #125). Rows sit in slots that hold their height, rows ahead of
  the scroll mount in idle time, and row views are reused. Idle work now
  leaves a run-loop pass that has already run 8 ms alone and tries again
  after 150 ms; before, it always mounted at least one row, which made the
  first frames of a scroll stall for 16 to 21 ms.
- **Theme and color utilities** (#79). `UI::DesignTokens::ColorMath`,
  `StateTint` and `ThemeColors` give every fill role a readable label and its
  hover, pressed and disabled tints. `web_tokens.css` adds them as
  `color-mix()` variables, writes each color as a `light-dark()` pair, and
  sets `accent-color`, `caret-color` and `::selection`. Swift gets the same
  colors as `APSKThemeColors`.
- **Checkboxes and sliders mount as plain AppKit controls** (#89), and **a
  floating label field prepares AppKit's editing path before its first
  focus** (#92), so the first tap takes about 12 ms where it took 17 to 19.
- **The native macOS spec lane passes again** (#122). `UI::ObjC`'s collection
  functions now have their bridge (`objc_bridge_collections.m`).
  `UI::ObjC.stack_set_views` maps gravity 0, 1 and 2 to AppKit's 1, 2 and 3
  (it passed the number through before) and raises `ArgumentError` for any
  other.
- **Mica 0.10.2.** shard.yml moves from `mica` 0.4.0 to 0.10.2, the version
  Grant 0.31.1 and Amber 2.0.0-beta.20 pin, so an application
  resolves asset_pipeline, Grant and Amber together. shard.lock records it by
  its sha256-v2 checksum (`113e9cc6…73f9`). No Mica API asset_pipeline calls
  changed (`Mica::Gzip`, `Mica::Brotli`, `Mica::Deflate::DecodeLimits`,
  `Mica::Error`); the releases in between change HTTP/2, HPACK, startup
  tables and the XML composing-character table. `make dependencies` removes
  its old stamp before reinstalling, since Minecart refuses an unpinned file
  in lib/, and three web specs time with `Time.measure` or `Time.instant`
  instead of the deprecated `Time.monotonic`, so the web suite compiles with
  no warnings.
- **Beryl 0.2.10.** shard.yml names `beryl` 0.2.10
  ([release notes](https://github.com/amberframework/beryl/releases/tag/v0.2.10)),
  pinned in shard.lock by its sha256-v2 checksum (`f7edf663…11ad`), the release
  Grant 0.31.1 and Amber 2.0.0-beta.20 move to, so an application with Amber,
  Grant and asset_pipeline resolves one Beryl. asset_pipeline uses Beryl's
  SHA-256 only, which 0.2.7 to 0.2.10 leave unchanged.
- **ShapeTransformationRenderedLookTests probes the bezel again.** Since #100
  a button that runs actions keeps room for its error line below its bezel,
  so the busy-look test read a pixel of that empty room instead of the
  circle. It now probes rows of the bezel (`effectSurfaceFrame`). Test only;
  the busy look itself did not change.
- **The macOS switch is drawn.** `UI::Toggle`'s default `Switch` style mounts
  `APSKDrawnSwitch` on macOS: the macOS 26 / 27 system switch's look, read from
  its own layer tree, drawn with Core Animation layers. macOS 26 and 27's
  `NSSwitch` is SwiftUI-hosted and lays itself out again on every scroll step,
  which stalled scrolling lists of toggles. The new `ToggleStyle::System` mounts
  AppKit's `NSSwitch`; on the web and in the SwiftUI fallback it is `Switch`.
- **A fixture line in the lane's own test no longer turns off "broken on
  main" tracking for every pull request run.** `tap_latency_analysis_test.rb`
  printed "re-run of r crossed taps_analyzed (99), which held in the first
  run" into the lane log; the poster read `r` as a row the run did not run
  and tracked no row for the run. The test now captures what the re-run step
  prints, and the poster skips (and logs) a well-formed line about a row the
  run did not run instead of tracking nothing. A line that names no row,
  or a row the lane ran that the poster does not keep (past its 200-row
  limit, or not a row name), still tracks nothing, and a `gate crossed:`
  line on a row the run did not run keeps the lane's FAIL from turning green.
- **A button turning disabled or loading restyles only itself.** `.am-button`'s
  disabled and loading rules set `cursor`, which every element inside the
  button inherits, so each state change restyled the whole subtree (480
  elements per frame when 40 premium glow borders turned `aria-disabled`
  together, 8-9 ms). The cursor now sits in rules that also need `:hover`:
  the pointer sees the same `not-allowed` and `progress` cursors, and the
  dimmed look (opacity 0.56, no transform) is unchanged.
- **The plain macOS slider mounts about 30 ms faster on a 40-row screen.**
  On macOS 26 a stock `NSSlider` builds a SwiftUI slider host inside itself
  (about 1.6 ms per slider to build, lay out and draw). `APSKAppKitSlider`
  now uses `APSKAppKitSliderCell`, whose `drawKnob(_:)` override keeps AppKit
  drawing the slider through its cell: the same track, knob, tick marks,
  track fill, focus ring and pressed look at rest, with no hosting view. While
  dragging, the knob shows AppKit's cell pressed look instead of the glass
  lift. Row 72 (`effect_72_accent_color`) first mount on m4-mini-01: 104-116
  ms before, 69-78 ms after.
- **Mica and Beryl are dependencies, not vendored copies.** shard.yml names
  `mica` and `beryl` from github.com/amberframework at exact versions (0.10.2
  and 0.2.10 in this release, above), and the committed shard.lock pins each
  by version and checksum. The copies under
  `src/asset_pipeline/vendor` (`AssetPipeline::Mica`, `AssetPipeline::Beryl`),
  their `*_VENDORED.json` manifests, license files and the specs that checked
  them are gone; the code requires `mica/brotli`, `mica/deflate` and Beryl's
  SHA-256 file and calls `::Mica` and `::Beryl`, so an application holds one
  Mica and one Beryl, shared with Amber and Grant.
- **The lowest supported Crystal is 1.19.0** (was 1.10.1), the floor Mica
  and Beryl declare. With it the Crystal-version gates are gone: SHA-256 is always
  Beryl's (no OpenSSL digest), and the page cache always stores a Brotli
  copy through Mica (`PageCache::Settings::BROTLI_IS_AVAILABLE` is removed;
  `stores_brotli?` defaults to true). gzip still uses `Compress::Gzip`, and
  Mica with `-Dwithout_zlib`.
- `make dependencies` installs Mica and Beryl from shard.lock with
  `$(SHARDS) install --frozen` (default `shards-alpha`), and every Makefile
  target that compiles Crystal depends on it, so `make test-latency-macos`,
  `make test-web` and the rest work from a fresh checkout.
- CI installs every compiler from a release archive checked against its
  sha256, installs dependencies with `shards install --frozen` (the locked
  commits), adds a job that installs with Minecart pinned by sha256 (which
  checks every lock checksum) and proves an altered checksum fails, tests at the
  declared floor and at Crystal 1.22.3, and the linkage check also proves no
  libbrotli is linked.

- **The tap-latency lane leaves a tap that waited out a process pause out of
  the press and action-start gates.** A tap whose press window (click post
  to the pressed look, past mouse-up for a switch, or to the mouse-up's
  dispatch when none showed) overlaps a process pause, with what is left
  after the pause within 16 ms (any overlap when no pressed look showed), is
  marked `in_process_pause` and left out of `pressed_within_16ms_percent`,
  `pressed_p95_ms`, `pressed_from_dispatch_p95_ms`, `input_queue_p50_ms` and
  `input_queue_mean_ms`; one whose action window (mouse-up post to the
  action) does so, or that was posted before a paused press showed (its
  action within 32 ms of the pressed look), is left out of
  `action_start_p95_ms` and `action_start_from_dispatch_p95_ms`. The new
  `taps_in_process_pause` counts them, at most 1 per row, re-run as one
  event like the pauses. `pressed_missing_taps` still counts every tap, and
  `press_taps` gives the press share's denominator.

- **Transformations (catalog item 79, wave C6c).** `UI::Effects::ShapeTransformation`
  turns a button into a round busy pill, pops it into a check on success or
  gives it the error color and mark on failure, and opens it back at rest,
  while the view's frame holds. Swift: `APSKShapeTransformation` (a mask
  path morph on `APSKShapeMorph`, a cap layer that pops, and read-backs of
  the shape, mask width, glyph and token timings). Web: the C6c row 79 block
  of `public/css/ap-effects.css` (a `clip-path` close on `spring-snappy`).
  Catalog page 79, tap-latency rows `effect_79_transformations` and
  `effect_79_transformations_failure`, and the web lane's
  `effects.79-transformations` gates.
- **C6c row 11: floating label field.** `UI::TextFieldStyle` (`Automatic`,
  `FloatingLabel`) and `TextField#style`, plus `TextField#error_message`
  and `TextField#disabled?`. The floating label field is an inset box whose
  label floats up and scales to 75 % on focus while a 2-point accent
  underline grows from the center; focus in on `ease-out` over
  `duration-fast`, focus out on `ease-standard` over `duration-instant`,
  error colors on `ease-out` over `duration-fast`, and the 100 ms cross-fade
  under Reduce Motion. Web: `UI::Web::Renderer` writes an `<input>` with a
  one-space placeholder and its `<label for>`, and the C6c row 11 block of
  `public/css/ap-effects.css` animates `translate` and `scale`. macOS:
  `APSKFloatingLabelField` (AppKitLeaves), with timings passed from
  Crystal and the C entry points `apsk_floating_label_field_drive_focus`,
  `_set_error`, `_state` and `_timing`; a mounted screen shows a new error
  message in place. Catalog page 11, the web lane's
  `effects.11-floating-label-field.*` gates and the tap-latency row
  `effect_11_floating_label_field`.
- **C6c row 62: the expressive slider.** `UI::SliderStyle` (`:automatic`,
  `:expressive`) and `UI::Slider#style`: the Material 3 Expressive slider,
  a 16-point track cut by a 4 × 44 handle with 6-point gaps and a stop dot.
  The handle narrows to 2 points while pressed (`spring-interactive`),
  follows a drag one to one, snaps onto a step on `spring-snappy`, and after
  a failed action springs back on `spring-smooth` held to `duration-slow`
  with the active track in the error color. `UI::Slider` now runs actions
  (`action_builder:`, `on_outcome:`, `disabled`), once per release, with
  the native action phases. Actions run on the expressive style: a slider
  given an `action_builder` is drawn expressive, and setting
  `SliderStyle::Automatic` on it raises `ArgumentError`. A `UI::MountedScreen`
  patch keeps an expressive slider (and its running action) in place. Swift: `APSKExpressiveSlider` and its view and
  state, the `apsk_make_expressive_slider` and `apsk_expressive_slider_*`
  entry points, and `APSKSliderValueCarrier` behind `apsk_slider_set_value`.
  Web: `--ap-slider-value` on a drawn slider over a real range input (C6c
  row 62 blocks in `ap-effects.css` and `ap-controls.js`). Catalog page 62,
  web lane gates, and tap-latency rows `effect_62_expressive_slider`,
  `effect_62_slider_failure` (the slider's revert on the `toggle_failure`
  revert gates, through `EffectRows.add_reverting_view`; the helper reads
  the slider's handle layer) and `effect_62_slider_failure_screen_cost`
  (the screen's cost while a slider's action fails and reverts; the lane
  takes a per-row `interval_ms:`).
- **Collections start right after a control is activated (macOS).**
  `UI::CollectionAfterRelease` starts the garbage collection an app is about
  to need on a background thread 4 ms after a control activation, when the
  allocation since the last collection reaches 60 % of the trigger and no
  mouse button is held. The collector still stops every thread, but the stop
  lands while the main thread sleeps between inputs, not inside the next
  press. It adds collections (32 to 47 per run in the tap-latency gc row).
  Turn it off with `UI::CollectionAfterRelease.enabled = false`.

- **Control shape and indicator motion (BUILD_PLAN C6b).** Two effects,
  `UI::Effects::PressSqueeze` (survey row 56) and `UI::Effects::LitButton`
  (row 36); a new view, `UI::SplitButton` (row 16), with a menu of
  `MenuButton::MenuItem`s; `SegmentedControl#style` (`UI::SegmentedControlStyle`
  `:automatic`, `:connected` for row 17, `:gliding` for row 55); and
  `ToggleStyle::Expressive` (row 47); the default switch is drawn (see above).
  Every press has its own press-in curve (`spring-interactive`, started in
  the mouse-down's frame) and release curve (`spring-snappy`, colors on
  `ease-out` over `duration-fast`). Swift: `APSKPressSqueeze`,
  `APSKLitButton`, `APSKEffectSurfaceHost` (an AppKit button gives up its
  bezel to an effect that draws its surface), `APSKShapeMorph`,
  `APSKGlidingIndicator`, `APSKExpressiveSwitch`,
  `APSKAppKitSegmentedControl` and `APSKAppKitSplitButton`. Web: the C6b
  section of `public/css/ap-effects.css` and `UI::Web::Renderer`'s drawn
  segmented control, split button (a `popover` placed by CSS anchor
  positioning) and expressive switch. Six catalog pages, the native
  `UI::ValidationScenes::ControlShapesScene` with its capture tool, six
  tap-latency rows and the web lane's `effects.*` gates for each page.
- **The tap-latency lane gates `unsettled_cycles` at 0 on the settle rows,
  and loop effects click through their loop.** A settle row whose main run
  loop still turns after the 1.5 s cap now fails, instead of posting the
  click in motion unseen. An effect row built on a settle row keeps
  `settle: true` unless its effect loops: a loop never lets the main run
  loop settle, so its row clicks through it on the fixed clock.

- **Disclosure, overlays and toasts (wave C6a).** New `UI::Accordion` (one
  section open at a time), `UI::ShareButton` and the
  `UI::Effects::StateCursor` effect; `UI::Snackbar` gains an X close button,
  `dismiss_after` (paused on hover and focus) and an exit motion;
  `Popover#trigger_label` renders a trigger that opens it. On the web,
  tooltips, menus and popovers are anchored with CSS anchor positioning and
  stay inside the window (`ap-overlays.js` places them where anchor
  positioning is missing). Native AppKit and UIKit views for each. The
  overlay pages' web gate `main_thread.frames_over_refresh` (max 0) counts
  stretches of main-thread work longer than one measured refresh interval
  inside the motions; `main_thread.max_ms` is recorded, not gated.
  **Breaking for web pages:** the Sheet, Popover, Snackbar, MenuButton,
  Tooltip and DisclosureGroup web visits no longer write inline styles; they
  emit classes styled by `public/css/ap-overlays.css` and behavior from
  `public/js/ap-overlays.js`. Link both on any page that renders them (see
  `docs/web-design-system/README.md`).
- **Reduce Motion: owners of a reduced-motion form keep a 100 ms change.**
  The utility CSS base layer's kill switch (`0.01ms !important` under
  `prefers-reduced-motion: reduce`) still stops every other element. Controls
  (`data-ap-control`) and what is inside them, effect elements
  (`data-ap-effect`) and drawing icons (`data-ap-icon-draw`) now run each
  transition and animation once, in `--ap-motion-duration-reduced-motion`
  (100 ms), instead of 0.01 ms. A busy control's own spinner and elements
  marked `data-ap-reduced-motion="continue"` (not their contents) keep turning; `UI::Effect::WebHost`
  writes that mark when every effect on a view is `ReducedMotionForm::Continue`.
- **Busy indicators (BUILD_PLAN C4).** Five views, `UI::Skeleton` (with
  `UI::Skeleton.text_block`), `UI::StatusDot`, `UI::ThinkingBar`,
  `UI::DotRingLoader` and `UI::Marquee`, and six effects:
  `UI::Effects::SweepingShimmer`, `FlowingGradient`, `PulseRing`, `DotRing`,
  `StaggeredEntrance` and `MarqueeScroll`. Every one runs on the render
  server (Core Animation natively; `transform` and `opacity` only on the
  web, in the new `public/css/ap-effects.css`). The three loops take
  `trigger: :while_busy`, which runs them only while their control is busy
  and at least `hold-busy-min`. Reduce Motion stops every loop except the
  dot ring spinner, and turns the staggered entrance into one cross-fade.
  New motion tokens: `loop-spin`, `loop-shimmer`, `loop-pulse`, `loop-flow`
  and `marquee-pace`. `UI::Effect::WebAttributes` takes `data-ap-*` option
  attributes (`UI::Effect::DataAttribute`), and `UI::Effect::WebHost.apply_effect`
  writes one effect on one element. Swift: `APSKBusyLoop` (the shared loop
  with its Reduce Motion stop and busy hold), and `LoopingGradient.swift`,
  `PulseRing.swift`, `Stagger.swift` and `Marquee.swift` in `Effects/`;
  `APSKEffectLayerFollower.onResize`. The effect catalog pages
  (`docs/web-design-system/catalog/effects/`), the native
  `UI::ValidationScenes::EffectsScene` with its 2x capture tool, and the web
  lane's `effects.*` gates (per page: 4 ms p95 per refresh interval, and
  `main_thread.frames_over_refresh` max 0, stretches of main-thread work
  longer than one measured refresh interval; `main_thread.max_ms` is
  recorded, not gated). On the web, effects that cannot all show on one
  element (two on one pseudo-element, or a pulse ring with a shimmer or flow
  that clips it) raise `UI::Effect::ConflictingWebEffectsError`
  (`UI::Effect::PseudoElement`, `WebAttributes#clips_host?`,
  `#draws_past_host?`, `WebHost.check_pseudo_elements`). `PulseRing` takes
  `color:` for a view with no fill of its own. See
  `docs/web-design-system/effects.md`.
- **Fixed: a sideways-only `UI::ScrollView` squeezed its content to the
  viewport width** on AppKit and UIKit, so it never scrolled. Its content now
  keeps its own width and is at least the viewport's height (`UI::ColumnView`,
  and the marquee strip on renderers with no marquee view of their own).
- **`UI::Marquee` mounts as a plain clipping view on AppKit and UIKit.** Its
  window is a view of the marquee's width and height that clips, holding the
  strip at its own width, in place of a sideways scroll view, so a swipe no
  longer scrolls it. On AppKit each copy is one view (`APSKMarqueeCopyView`)
  that draws its whole bounds into its layer, so text the slide brings in
  from outside the window is always drawn; its items are isolated (U+2068 to
  U+2069) on the strip's writing direction, so right-to-left items keep their
  order, and its joins are widened to `item_spacing`. A strip mounts 4 native
  views in place of 13, and 40 strips mount in about a quarter of the time.
- **`UI::Marquee` shows text across the whole loop at any window width.**
  A strip of two copies slid by one copy left the window past the strip's
  end late in each loop whenever one copy and its gap (one period) was
  narrower than the window. AppKit and UIKit now measure the first copy at
  mount and hold `UI::Marquee#copy_count_to_cover` copies, enough that the
  window slid by one period still ends inside the strip;
  `UI::Effects::MarqueeScroll` takes `copy_count:` and slides by the strip's
  width over that count (`APSKMarqueeScroll(pace:copyCount:)`), still 100
  points per `marquee-pace`. **The web output changes:** each of the two
  copies repeats the items `UI::Marquee#item_rounds_per_copy` times, until
  their gaps alone cover the marquee's `width`, so `translateX(-50%)` stays
  exact without measuring text; every repeat after the first round is
  `aria-hidden`. The fallback strip repeats its items the same way. On
  UIKit every copy after the first is now hidden from assistive technology.
- **AppKit honors `UI::View#clip_to_bounds`** (`NSView.clipsToBounds`), as
  UIKit, Android and the web already did.
- **A dropped frame is work longer than one measured refresh interval.** The
  macOS tap-latency lane and the web latency lane used to count frames whose
  bin held more than a fixed 16 ms of main-thread work. A bin can hold up to
  one full interval, so 16.1 to 16.4 ms of work in a 16.67 ms refresh failed
  that limit while still making its refresh, and unchanged code failed it at
  random. Both lanes now count stretches of main-thread work longer than one
  refresh interval of the display under test; a stretch is work run back to
  back (run-loop passes or tasks less than 1 ms apart count as one). The
  interval is measured, never assumed: on macOS the median gap between the
  probe's display-link ticks in each row, on the web the median gap between
  120 `requestAnimationFrame` callbacks. Each run records it as
  `refresh_interval_ms`. The effect rows' gate is now
  `effect_frames_over_refresh` (still no more than the base row's, 0 for
  `press`) and the web gate `main_thread.frames_over_refresh` (max 0); the
  macOS `Dropped frames` column follows the same rule (`frame_gate.rb`). The
  4 ms p95 budget stays a p95 of main-thread time per refresh interval and
  the stall gates still count single run-loop passes over 16 ms. The web
  lane's busiest bin (`main_thread.max_ms`, which was held to 16 ms) is now
  recorded, not gated: the dropped-frame rule replaces it. A process pause
  (the analysis's `list_of_process_pauses`, below) is left out of the effect
  rows' stretches. No other limit changed.

- **The tap-latency lane counts process pauses apart from main-thread
  stalls.** A pass over 16 ms in which the display link's own thread stopped
  for more than two frames, with at most 16 ms of the pass still ticking and
  no app work in it, is the process or the display stopping (at #68's
  refused pardon, a burst of process launches). `stall_count` and
  `stall_p95_ms` now count main-thread stalls only, and
  `process_pause_count` is gated at 1 per row (31 of 2875 row runs since #48
  had one, one had four).
- **The tap-latency lane's far-apart rows wait for the main run loop to
  settle, `toggle_failure` taps every 2.5 s, and a switch's press is read
  from its knob.** On macOS 26, AppKit's update cycle holds a queued click
  until the next frame while a display update is pending, and an `NSSwitch`
  keeps one pending for about 1.2 s after each state change (about 2.3 s
  after its revert on macOS 27). At 2 s apart the row's clicks landed on the
  edge of that motion, and its input-queue gates split between runs on
  identical code (p50 0.35 to 12.7 ms); at 2.5 s they were 0.32 to 0.42 ms
  in 6 of 6 runs. On the rows that tap seconds apart (`settle: true`), the
  probe now starts each cycle, one interval after the previous one, once the
  main run loop has slept 25 ms, keeps that wait out of the input latency,
  and records it (`settle_wait_ms`, `unsettled_cycles`). The rows that tap
  every few hundred milliseconds keep the fixed clock, and a second click
  meant to land in motion does not wait. On macOS 27 a held switch's knob
  fades while the toggle's mean luma barely moves, so the probe also reads
  the knob for a switch's pressed look. No limit or baseline changed.
- **Effects follow their control's state, and every effect gets a lane row
  (effect seam F2b).** An effect on a control is sent each state change
  (`APSKEffect.apply(state:)`, `UI::Effect::ControlState`): on macOS, hover
  from one tracking area per control view, pressed from AppKit's highlight,
  focus, disabled and the switch's revert; on macOS and iOS, the action phases;
  resolved to one state (`APSKEffectControlState`) and sent in the control's
  own Core Animation transaction (`APSKEffectStateObservers`,
  StateCarriers.swift). `ActionPhase.swift` reads `delay-busy` and
  `hold-success` from the generated motion tokens and holds busy on screen for
  at least `hold-busy-min` (300 ms). The macOS tap-latency lane gains effect
  rows, `effect_<NN>_<slug>`, registered with one line each
  (`TapLatencyProbe::EffectRows`, also from another shard's own probe), with
  a per-frame cost gate (at most 4 ms added at p95), hover, busy-floor and
  motion-against-token gates, and the `quick` and `press_120` rows.

- **Surfaces: frosted material, squircle corners, background patterns and a
  face-aware avatar** (BUILD_PLAN C5, survey rows 08, 61, 14, 57, 43, 45).
  `UI::Effects::FrostedMaterial` is one material layer: `backdrop-filter`
  blur, saturation and brightness on the web (new
  `--ap-material-brightness-<step>` tokens), `NSVisualEffectView` /
  `UIVisualEffectView` natively, with Liquid Glass on 26; `GlassBackground`
  now renders through it on the web. `UI::CornerShape` is a design token
  (`Tokens#corner_shape`, default squircle, overridable by a `Brand`) and a
  per-view `corner_shape`: `corner-shape: squircle` on the web with the plain
  radius as the fallback, `cornerCurve = .continuous` and continuous SwiftUI
  rounded rectangles natively. `UI::Effects::BackgroundPattern` tiles a
  grid, dots, stripes or a checkerboard (CSS gradients and `.ap-bg-*`
  utilities; one `CGPattern` layer natively). `UI::Avatar` crops a photo to
  the largest face with Apple Vision on a `ui-work` worker, once per photo
  and cached; the web uses a crop found ahead of time
  (`AssetPipeline::Images::FaceCropManifest`, `scripts/find_face_crops.cr`).
  Each Linux fallback is documented in `docs/web-design-system/effects.md`.
  New web lane: `make test-latency-web-surfaces` (frame gate
  `worst_frames_over_refresh`, max 0: stretches of main-thread work longer
  than one measured refresh interval).
- **asset_pipeline ships its own icon set** (60 icons, replacing emoji
  icons). `public/icons/ap-icons.svg` is one SVG sprite on a 24-unit grid with
  a 1.75 stroke and one accent dot on object and state icons; `ap-icons.css`
  adds the filled variant (`data-ap-icon-filled`) and stroke draw-in on the
  motion tokens, with Reduce Motion handled. `UI::Icons::Generator`
  (`crystal run scripts/regenerate_icons.cr`) turns the sprite into
  `APSKIcons.swift`, Core Graphics paths for macOS and iOS drawn by
  `APSKIconLayer`, and into the `UI::Icon::Glyph` enum, so
  `UI::Icon.named(:typo)` fails the build. The catalog page is
  `output/icons.html`; `scripts/icon_outline_check.rb` checks that web and
  macOS edges agree within 1 pt, in y-up and flipped hosts. See `docs/web-design-system/icons.md`.
- **The effect seam: `UI::Effect` and `UI::View#with_effect`.** An effect is a
  typed struct that declares where it runs (`runs_on :render_server` or
  `runs_on :main_thread`; the build fails without one) and draws itself on
  each platform: `web_attributes` (its `data-ap-effect` name and `--ap-*`
  custom properties), `attach_native(layer)` (its own `@_cdecl` Swift entry
  point), `reduced_motion_form` and `linux_fallback`. The web renderer writes
  the attributes; the AppKit and UIKit renderers attach every view's effects
  to the layer behind its native view after each visit, so an effect from
  another shard needs no renderer change; Android keeps the static look. The
  Swift side is a new `Effects/` folder (Foundation and QuartzCore only, for
  macOS and iOS): the `APSKEffect` protocol, `APSKEffectHost` (one effect per
  name on a layer, kept alive by the layer), Reduce Motion with change
  notifications, gradient, shape and replicator layer builders, a bounds
  follower, a spring builder in the design guide's response and damping form,
  and a probe effect for specs. `UI::Effect::StructuralCheck` lists per-frame
  APIs in an effect folder for the performance gate. See
  `docs/web-design-system/effects.md`.
- **Breaking (Crystal): `MotionScale` curves are typed and `spring` is
  gone.** `ease_standard` and `ease_emphasized` are now
  `UI::DesignTokens::CubicBezier`, not `String`; `MotionScale#spring` is
  removed, and `Tokens#lookup("motion.spring")` returns nil. Migrate a brand
  override from `ease_standard: "cubic-bezier(a, b, c, d)"` to
  `ease_standard: UI::DesignTokens::CubicBezier.new(a, b, c, d)`, and read
  a curve's CSS with `#to_css`; use `spring_snappy` (or `spring_smooth`,
  `spring_interactive`) for the old spring.
- **Motion tokens everywhere, from one source.** `UI::DesignTokens::MotionScale`
  now holds the design guide's 16 motion tokens: four durations, the busy
  delay, the busy and success holds, the stagger step, the Reduce Motion
  cross-fade, four Apple Core Animation curves (`UI::DesignTokens::CubicBezier`)
  and three springs in Apple's response and damping-fraction form
  (`UI::DesignTokens::Spring`). `ease-standard` is now Core Animation's
  default `cubic-bezier(0.25, 0.1, 0.25, 1)` (was Material's `(0.2, 0, 0, 1)`).
  The web CSS gains every token, each spring as a `linear()` curve plus its
  duration, and a `prefers-reduced-motion` block; the springs' `linear()`
  math runs in Crystal and is checked against `scripts/spring_linear.rb`.
  `--ap-motion-spring` is kept for one release as an alias of
  `--ap-motion-spring-snappy`; the `MotionScale#spring` field is gone.
  Swift: the package now compiles the motion tokens
  (`Sources/AssetPipelineSwiftKit/Tokens/AssetPipelineMotion.swift`), with
  each curve as `CAMediaTimingFunction` and `UnitCurve.bezier` and each
  spring as SwiftUI `.spring(response:dampingFraction:)`, a
  `CASpringAnimation` factory and UIKit `springDuration`/`bounce`. Parity
  fix: `easeStandard` is `UnitCurve.bezier` with the CSS numbers, not
  `UnitCurve.easeInOut`. Crystal: `UI::Motion` returns the tokens as
  `Time::Span` values. See `docs/web-design-system/motion-tokens.md`.
- **`public/js/ap-controls.js`, the control lifecycle runtime.** One ES
  module, no build step: runs every `data-ap-control` with a
  `data-ap-action` through pending, busy, success or error and back to rest
  (with the revert of a value control), writes `data-ap-state`,
  `aria-busy`, `aria-invalid` and `aria-describedby`, dispatches the `ap:*`
  events, reads its timers from the motion tokens, keeps the effect
  registry (`data-ap-effect`, `registerEffect`), and with
  `<html data-ap-debug>` checks each transition against the timing
  contract. It loads `design-system.js`. **Breaking:**
  `public/js/amber-design-system.js` is now a one-line re-export of
  `ap-controls.js` for one release; load it with `type="module"`.
- **`make test-latency-web`, the web latency lane.** It drives the control
  lifecycle catalog page (`docs/web-design-system/catalog/control-lifecycle.html`)
  in Chrome for Testing 158.0.8127.36, pinned and hash-checked before every
  run, over the repo's CDP harness, and gates first paint, busy, results,
  holds, per-frame main-thread time, INP and Reduce Motion
  (`spec/web_latency/thresholds.yml`). `make test-swift-motion` builds the
  Swift package for the macOS and iOS Simulator slices.
- `CDPProbes::DevTools` keeps CDP events instead of dropping them
  (`take_events`, `wait_for_event`).

- **A state change patches the screen instead of rebuilding it.**
  `UI::MountedScreen` keeps a screen mounted on the AppKit or UIKit renderer;
  `update(view)` matches the new `UI::View` tree against the mounted one by
  identity (a view's `id`, or else its position among its siblings) and
  changes only what differs: a label's text, a button's title, disabled
  state and colors, and a toggle's value are set on the mounted native
  control; a control's tap, flip or typing callback is pointed at the new
  view; `VStack` and `HStack` children are inserted, removed or moved; any
  other difference mounts that subtree alone again. Matching views keep
  their hosting views. A text field keeps what the person typed unless the
  screen sets a different text, and a toggle keeps a flip the screen does
  not override. `UI::App.run` keeps its window's screen mounted, and
  `UI::App.update_view` runs the view block again and patches the window
  (call it from a `UI::ActionOutcome::Changed` block or an `on_outcome`
  hook). New:
  `UI::Button#label=` (reactive), `UI::View#native_inputs_match?`,
  `UI::View#adopt_native_state_from` and the `@[UI::RuntimeState]`
  annotation for instance variables a patch never compares.
- **The macOS app window sets explicit full-screen content limits**
  (200x150 to 100000x100000). Without them, every size change inside the
  window ran a second, window-wide constraint solve in a later frame (about
  13 ms on a 40-row screen); with them, that pass is gone. Full screen and
  tiling work as before.
- **A programmatic toggle or slider value equal to the current one no longer
  swallows the person's next change** (`BoolStorage` / `DoubleStorage`
  `setProgrammatically` left their suppress flag set).
- **Native controls answer a tap at once and run real work off the main
  thread.** `UI::Button`, `UI::IconButton` and `UI::Toggle` take an
  `action:` (a `UI::Action`, whose `perform` runs in the new `ui-work`
  execution context, `UI::ActionWorkers`); `UI::Form#submit_button` copies
  the typed values on the main thread and submits them the same way. The
  SwiftUI facades own the phases after touch-up (`Facades/ActionPhase.swift`):
  pending at once (further taps are dropped), busy about 100 ms after
  touch-up (an 80 ms timer, then SwiftUI's next frame; a spinner in place
  of the label, the control keeps its size and is disabled, VoiceOver hears
  "Busy"), then the outcome the action returns
  (`UI::ActionOutcome::Success` shows a check mark, `::Failure` shows its
  message under the control, `::Changed` runs its main-thread patch). A long
  action can call `report_progress(fraction)` from `perform`; the control
  then shows a thin progress bar along its bottom edge while busy.
  `UI::Toggle` takes an `action_builder:` that builds the action from the
  new value. `UI::MainQueue.post` hands work from any thread back to the
  main thread (libdispatch on macOS and iOS, drained by the `UI::App.run`
  run loop), and `UI::App.run` gives the default context's ready fibers
  (the `Log` writer, plain `spawn`s) a turn at the end of every run-loop
  pass (`UI::MainQueue.install_run_loop_turns`).
  `on_tap` and `on_change` keep working for instant main-thread changes.
- **The main fiber stays on the main thread.** `UI::MainThread`
  (`src/ui/native/main_thread.cr`) keeps the main thread's scheduler out of
  Crystal's syscall handoff, so a blocking call on the main thread no longer
  moves the main fiber to a pool thread (crimson-knight/crystal#118), and
  native entry points raise `UI::MainThread::OffMainThreadError` off the main
  thread.
- **The tap-latency lane measures the busy and result looks.** New rows
  `slow` (a 1 s `action:`), `slow_failure`, `double_tap` and `persist` (20
  runs in a row), with gates for busy within 120 ms of touch-up, the result
  within 50 ms of the work, and no second action from a tap while busy. The
  probe's display link moved to its own thread: on the main run loop it held
  every click until the next frame, the 0 to 17 ms "click waits for the
  app" the phase 0 baseline carried.

- **The Apple bridge carries its own link requirements.** `objc_bridge.m` is
  split by framework into the core views plus `objc_bridge_web_view.m`
  (WebKit), `_map_view` (MapKit, CoreLocation), `_video_player` (AVKit,
  AVFoundation), `_notifications` (UserNotifications) and `_app_shell` (menu
  bar, status item, status bar, window configuration, quick actions). Each
  Crystal `lib` that binds them declares its frameworks with
  `@[Link(framework: ...)]`. `scripts/build_native_bridge.rb --platform
  macos|ios-simulator|ios` builds every source into
  `libasset_pipeline_bridge.a` (and, with `--swiftkit`,
  `libAssetPipelineSwiftKit.a`) and prints the `--link-flags` value. An app
  passes only those archives: no `-framework` list, and the linker pulls only
  the members the app calls. A renderer visits every view type, so WebKit,
  MapKit and AVKit still come with it; an app that never schedules a
  notification no longer links UserNotifications. AssetPipelineSwiftKit now
  pins swift-snapshot-testing to exactly 1.17.7, commits `Package.resolved`,
  and the script builds with `--force-resolved-versions`. Build scripts that compiled
  `objc_bridge.m` alone must compile every `objc_bridge*.m` source or use the
  script.

## 0.41.0 (2026-11-29)

asset_pipeline 0.41.0 stores Brotli in the page cache by default, written in
Crystal by Mica, and removes the `-Dasset_pipeline_brotli` build flag, so
this is a minor release. The page cache now guards its compressed copies
against BREACH with the same rule as Amber's compression pipe.

- **The page cache stores Brotli by default, with no build flag.** A stored
  page gets its Brotli copy (quality 5, window 22) from Mica, written in
  Crystal, beside its gzip copy, so `Accept-Encoding: br` gets `br` on every
  page-cache hit and the app links no libbrotlienc. The
  `-Dasset_pipeline_brotli` flag and the libbrotlienc binding are removed;
  `PageCache::Settings#stores_brotli = false` turns Brotli off. The vendored
  Mica moves from 37e8b019 (`deflate`) to v0.3.0, 68e5c22c (`compression`:
  DEFLATE plus Brotli), the copy Amber carries. Crystal older than 1.21
  cannot build Mica, so there the page cache stores no Brotli copy and
  `stores_brotli = true` is accepted but stores nothing. Upgrading: drop
  `-Dasset_pipeline_brotli` from your build; an app on Crystal 1.10 to 1.20
  that used the flag to serve `br` moves to Crystal 1.21 or newer to keep
  serving it.

- **BREACH guard for the page cache (CVE-2013-3587).** `PageCache#answer_from`
  serves a stored gzip or Brotli copy only when
  `Components::Cache::BreachGuard.may_compress_response_to?` allows it, the
  same rule as Amber's `Amber::Pipe::Compression`: same-origin, same-site and
  user-initiated requests, and top-level page loads from other sites, get the
  compressed copy; cross-site iframes and subresources, and clients without
  fetch metadata whose `Referer` names another host or port, get the
  uncompressed copy. Page-cache answers now carry `Vary: Accept-Encoding,
  Sec-Fetch-Site, Sec-Fetch-Mode, Sec-Fetch-Dest`.

## 0.40.1 (2026-11-25)

The vendored Beryl moves from 7d678c08 (0.1.0) to 0.2.1, the Beryl the Amber
stack's Beryl-adoption release carries everywhere (Amber 2.0.0-beta.16,
Grant 0.28.0). asset_pipeline still requires only `crypto` from it (SHA-256
for fingerprints, Subresource Integrity and page-cache keys), so an app's
binary and the hashes are unchanged; the copy now holds the whole of Beryl,
so one security fix to Beryl is one re-vendor across the stack.

## 0.40.0 (2026-11-24)

On Crystal 1.21 or newer, asset_pipeline 0.40.0 hashes with Beryl's SHA-256
in every build, and its page cache and reactive components require only the
server side of HTTP. With Amber 2.0.0-beta.15 on crystal-alpha, whose
`http/server` leaves TLS out unless an app asks for it, a default
`amber new` app links no OpenSSL without any build flag. Fingerprints,
Subresource Integrity values and cache keys are the same bytes as before.

### The page cache and reactive components require only the server side of HTTP

The page cache (`components/cache`) requires `http/server` instead of `http`,
and the reactive components require
`http/server/handlers/websocket_handler` instead of `http/web_socket`. Neither
used `HTTP::Client` or opened a WebSocket connection. On crystal-alpha, whose
`http/server` leaves TLS out unless the program asks for it, a default Amber
app then links no OpenSSL; on stock Crystal nothing changes, since its
`http/server` still requires `openssl`.

### Beryl is the default SHA-256 on Crystal 1.21 or newer

`AssetPipeline::SHA256Digest` (asset fingerprints, Subresource Integrity
values, page-cache keys) is the vendored Beryl SHA-256 whenever the compiler
is Crystal 1.21 or newer, with or without `-Dwithout_openssl`, so an app
links no OpenSSL for it. Older compilers keep Crystal's `Digest::SHA256`.
Both give the same bytes.

## 0.39.0 (2026-11-22)

An app compiled with asset_pipeline 0.39.0 can be built with
`-Dwithout_zlib -Dwithout_openssl` and link neither libz nor OpenSSL:
precompressed assets and stored pages are gzipped by Mica's DEFLATE and
fingerprints are hashed by Beryl's SHA-256, both in Crystal, and on Apple
Silicon, Linux AArch64 and x86-64 Beryl hashes with the processor's SHA
instructions. An ordinary build behaves as 0.38.0 did.

### No libz in an app built with `-Dwithout_zlib`

Precompressed assets (`app.css.gz`) and the page cache's stored pages are
gzip. Crystal's `Compress::Gzip` calls libz. Every gzip stream here now goes
through `AssetPipeline::GzipCoding`: Crystal's `Compress::Gzip` in an
ordinary build, and in a build made with `crystal build -Dwithout_zlib` a
pinned copy of [Mica](https://github.com/amberframework/mica)'s DEFLATE,
written in Crystal (`src/asset_pipeline/vendor`, pinned by commit and
per-file sha256 in `MICA_VENDORED.json`; it needs Crystal 1.21 or newer).
Both write one gzip member at level 6 with no modification time, and each
expands what the other wrote. The compressed bytes of the two differ, so a
`.gz` file and a stored page's gzip `ETag` change when an app switches the
flag on; an ordinary build writes the bytes it wrote before.
`scripts/check_default_require_linkage.rb` now also builds its probes with
the flag and checks that they link no libz.

### No OpenSSL in an app built with `-Dwithout_openssl`

Asset fingerprints, Subresource Integrity values and page-cache keys are
SHA-256. Crystal's `Digest::SHA256` calls OpenSSL, which was the only reason
this shard linked it. Every SHA-256 here now goes through
`AssetPipeline::SHA256Digest`: Crystal's digest in an ordinary build, and in
a build made with `crystal build -Dwithout_openssl` a pinned copy of
[Beryl](https://github.com/amberframework/beryl)'s SHA-256, written in
Crystal (`src/asset_pipeline/vendor`, pinned by commit and per-file sha256
in `BERYL_VENDORED.json`; it needs Crystal 1.21 or newer). The digests are
the same bytes either way, so fingerprints and cache keys do not change.
`scripts/check_default_require_linkage.rb` now also builds its probes with
the flag and checks that they link no libssl or libcrypto.

### Also

- The vendored copy of Beryl under `src/asset_pipeline/vendor` (`AssetPipeline::Beryl`) moves from
  `6eef806d` (B2, portable code) to amberframework/beryl `7d678c08`
  (F1, amberframework/beryl#3, and F2, amberframework/beryl#4), pinned by
  commit and per-file sha256 in `BERYL_VENDORED.json`. SHA-2, HMAC, AES-GCM,
  ChaCha20-Poly1305 and XChaCha20-Poly1305 run on the processor's SHA, AES,
  carry-less multiply and vector instructions on Apple Silicon, Linux AArch64
  and x86-64, and on portable code elsewhere; Beryl measures every hash, HMAC
  and AEAD at least as fast as OpenSSL 4.1.0 on an Apple M1 Max. The bytes
  each one produces are unchanged.
- The vendored copy of Mica under `src/asset_pipeline/vendor` (`AssetPipeline::Mica`) moves to
  amberframework/mica `37e8b019` (amberframework/mica#29, faster Inflate),
  pinned by commit and per-file sha256 in `MICA_VENDORED.json`. Only
  the decoder (`mica/deflate/inflater.cr`) changed: it inflates the same
  bytes faster.
- The markup helpers behind the accessibility matchers
  (`spec/web/support`) and `scripts/validate_design_system_manifest.cr` read
  attribute values and element text without lookahead or backreferences
  (`SpecSupport::HtmlScanning`), so the spec suite and the script run on
  Mica, the default `Regex` engine of crystal-alpha from
  1.21.0-incremental-6. On PCRE2 they give the answers the old patterns
  gave. Nothing under `src` changed.
- CI checks every regex in `src`, `spec` and `scripts` against Mica's
  dialect (`scripts/check_regex_on_mica.sh`).

## 0.38.0

### Default require links no PCRE2

`require "asset_pipeline"` no longer runs regular expressions, so an Amber
application that loads only the default require builds without libpcre2.
Hand-written, linear-time scanners replace every pattern on that path, in
static assets, import maps, the dependency analyzer, the Stimulus renderer,
and the framework registry (the script renderer and platform gates had none).

- Each scanner keeps the exact accepted and rejected inputs of the pattern it
  replaced, including Unicode `\s` and `\w`, `$` before a final newline,
  PCRE2's caseless `ſ` for `s`, and the `ArgumentError` raised for text that
  is not valid UTF-8. `spec/web/asset_pipeline/text_scanning_spec.cr`
  compares each one with its former pattern over edge cases, every Unicode
  scalar value for the character classes, and seeded random inputs. `\w`
  follows PCRE2 10.43 and later, where nonspacing marks and connector
  punctuation are word characters; an older libpcre2 left them out.
- `scripts/check_default_require_linkage.rb` builds a probe that exercises the
  default require (import map, Stimulus script, dependency analysis, static
  asset compile and verify) and checks that `otool -L`/`ldd` and `nm` show no
  PCRE2, next to a control probe that must show it. CI runs it on Crystal
  `latest`.
- The page cache a generated Amber app loads by default
  (`asset_pipeline/components/base/stateless_view` and
  `asset_pipeline/components/cache/configuration`, required by its
  `config/initializers/page_cache.cr`) links no PCRE2 either.
  `Components::Cache::PageAnswer.refuses_coding?`, the Accept-Encoding
  `q=0` check, is hand-written and answers exactly as `/(^|;)q=0(\.0*)?$/`
  did, including `$` before one final newline;
  `spec/web/components/cache/page_answer_spec.cr` compares the two. The
  linkage script builds a third probe,
  `spec/web/linkage/generated_app_initializers_probe.cr`, with exactly those
  requires.
- The scanners are at least as fast as the patterns they replaced. Literal
  searches jump with `memchr` to the literal's least common byte, `\s` and `\w`
  runs are read byte by byte until the first non-ASCII byte, and
  `DependencyAnalyzer` checks its content for valid UTF-8 once instead of once
  per scanner (scanners take `source_is_valid_utf8: true` from a caller that
  has checked) and accepts all-ASCII text eight bytes at a time.
  `PageAnswer.refuses_coding?` reads the last parameter in place.
- The UI system, components, CSS engine, and generators keep their code and
  are reached only through their own requires; the README lists which require
  loads what.

### Changed

- `FrameworkRegistry.register_framework` takes
  `Array(FrameworkRegistry::ImportNameMatcher)` (a `Proc(String, Bool)`) for
  `patterns:`. The `Array(Regex)` overload still works; calling it links PCRE2.
- `DependencyAnalyzer::EXTERNAL_LIBRARY_PATTERNS` and
  `DependencyAnalyzer::LOCAL_MODULE_PATTERNS` are removed. The analyzer
  reports the same libraries and class names from the scanners in
  `AssetPipeline::JavascriptSourceScan`.
- `AssetPipeline::VERSION` now matches `shard.yml` (it read `0.37.0` in the
  0.37.1 release).
