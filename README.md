# Asset Pipeline

Asset Pipeline now covers two related jobs for Crystal applications:

1. a production web asset compiler for import maps, JavaScript, styles, images,
   fonts, and other application-owned files
2. a native UI and host-integration layer for Apple platforms, with HIG-driven
   validation for macOS and iOS
3. a web-first design-system proof with semantic tokens, opinionated
   components, motion helpers, font handling, and screenshot validation

The native track is no longer hypothetical. As of April 17, 2026, the Apple
validation ledger reports:

- `61` implemented component or platform surfaces
- `49` auditable HIG studies passing with notes
- `16` intentionally skipped studies because they are system-owned shell or
  extension surfaces rather than in-app views
- `0` stale or invalid evidence rows in the current validation snapshot

## Installation

Add the shard to your `shard.yml`:

```yaml
dependencies:
  asset_pipeline:
    github: amberframework/asset_pipeline
    version: 0.43.0
```

Then run:

```bash
shards install
```

The version is typed once, as `version:` in `shard.yml`. At a release, change it
there and run `ruby scripts/version_references.rb write`, which updates
`AssetPipeline::VERSION`, the snippet above, `.amber-lsp/api/asset_pipeline.yml`
(`applies_to`), and `fixtures/api_card_eval/shard.lock`. CI runs
`ruby scripts/version_references.rb check` on every pull request and fails when
any of them differs from `shard.yml`.

### What each require loads

| Require | Loads | Regular expressions |
|---|---|---|
| `require "asset_pipeline"` | FrontLoader, import maps, static assets, script and Stimulus renderers, framework registry, dependency analyzer, platform gates | None; links no PCRE2 |
| `require "asset_pipeline/components/base/stateless_view"` and `require "asset_pipeline/components/cache/configuration"` (what a generated Amber app's `config/initializers/page_cache.cr` requires) | Stateless views, the page cache and its stores | None; links no PCRE2 |
| `require "asset_pipeline/components"` | Components, the CSS engine, reactive components | Uses `Regex` |
| `require "asset_pipeline/ui"` | The cross-platform UI system | Uses `Regex` |
| `require "asset_pipeline/generators/brand_kit"` | The brand kit generator | Uses `Regex` |
| Other `asset_pipeline/...` entry points (`design_system`, `amber_integration`, native app support) | What their names say | Not checked; load them only when needed |

The default require scans text with hand-written, linear-time checks instead
of regular expressions, so an Amber application that loads only it does not
link libpcre2. The UI, components, CSS engine, and generators are reached only
through their own requires above. `scripts/check_default_require_linkage.rb`
proves both: it lists the files the default require loads and builds two
probes whose binaries must show no PCRE2: `spec/web/linkage/default_require_probe.cr`
for the default require, and `spec/web/linkage/generated_app_initializers_probe.cr`
for exactly the requires a generated Amber app's initializers make. A control
probe that uses `Regex` must show it.

```bash
/usr/bin/ruby scripts/check_default_require_linkage.rb
```

`AssetPipeline::FrameworkRegistry.register_framework` takes import-name checks
(`Array(FrameworkRegistry::ImportNameMatcher)`). The overload that takes
`Array(Regex)` still works; an application that calls it links PCRE2.

## What This Repo Does Now

### Native Apple UI

The shard includes a large native-first UI surface with AppKit and UIKit
renderers, host bridges, and validation studies for the Apple Human Interface
Guidelines.

Current native work includes:

- opinionated default components with HIG-tuned spacing and framing
- macOS and iOS showcase hosts for screenshot validation
- native platform services such as windows, menu bars, status items, quick
  actions, App Shortcuts, notifications, WidgetKit exports, and ActivityKit
  exports
- export-oriented scaffolds for system-owned surfaces instead of fake in-app
  stand-ins

### Legacy FrontLoader Asset Pipeline

The original FrontLoader flow is still here for import maps and web assets.
That part of the shard remains useful, but it is no longer the whole story.

### Application Static Assets

Amber V2 applications author files under `app/assets/` and compile them into
`public/assets/`. Every emitted file is named from its SHA-256 content digest,
including images, fonts, documents, WebAssembly, and other static files. CSS
and JavaScript references to local dependencies are rewritten to the compiled
URLs, and compressible files receive deterministic `.gz` siblings.

```crystal
require "asset_pipeline"

compiler = AssetPipeline::StaticAssets::Compiler.new(
  source_root: "app/assets",
  output_root: "public/assets",
  public_path: "/assets"
)

manifest = compiler.build
puts manifest.path("images/logo.svg")
puts manifest.integrity("stylesheets/app.css")
```

The manifest is written last, so a failed build cannot replace the last valid
release contract. Use `compiler.check` (or
`AssetPipeline::StaticAssets::Compiler.check(output_root: "public/assets")`)
in deployment validation to detect missing, modified, or incorrectly
precompressed output. Only files named by the prior manifest are pruned;
unrelated files beneath `public/` are not deleted.

### Web Design System

A vanilla-JS, token-driven design system that ships from the same Crystal shard
as the native renderers. No Node, no bundler, no Stimulus for canonical helpers.
Components render to strings; CSS variables drive light/dark themes; motion,
charts, and form flows are first-party SVG and JavaScript.

The current proof includes reusable Crystal wrappers for command palette,
schedule heatmap, payment/auth forms, theme switching, fields, pricing cards,
tabs, carousel, dialog, and timeline patterns. Chrome DevTools audits cover
keyboard behavior, sampled contrast, reduced motion, accessibility names, state
captures, axe-core, IBM Equal Access, and a light/dark screenshot matrix.

Agents start here, in order:

- Root agent instructions: `AGENTS.md`
- Design-system docs: `docs/web-design-system/README.md`
- Agent playbook: `docs/web-design-system/agent-playbook.md`
- Accessibility contract: `docs/web-design-system/accessibility-contract.md`
- Component API: `docs/web-design-system/component-api.md`
- Forbidden patterns: `docs/web-design-system/forbidden-patterns.md`
- Compiler command matrix: `docs/web-design-system/compiler-command-matrix.md`
- Refactor accountability: `docs/web-design-system/refactor-accountability.md`
- Phase 1 baseline: `docs/web-design-system/phase-1-baseline.md`

Reference:

- Visual language: `docs/web-design-system/visual-language.md`
- Evidence matrix: `docs/web-design-system/evidence.md`
- Agent DX gap analysis: `docs/web-design-system/agent-dx-gap-analysis.md`
- Agent DX roadmap: `docs/web-design-system/agent-dx-roadmap.md`
- Component catalog: `docs/web-design-system/component-catalog.md`
- Component contracts: `docs/web-design-system/component-contracts.md`
- Migration notes: `docs/web-design-system/migration.md`
- Demo generator: `examples/web_design_system_demo.cr`
- Static demo audit: `scripts/validate_web_demo.cr`
- Browser screenshot audit: `scripts/capture_web_demo_screenshots.cr`
- Axe-core accessibility audit: `scripts/axe_web_demo_audit.cr`
- IBM Equal Access accessibility audit: `scripts/ibm_web_demo_audit.cr`

## Native Apple Example

Here is the shape of the newer export-oriented API surface:

```crystal
shortcuts = UI::AppShortcuts.new(
  "Asset Pipeline",
  bundle_identifier: "com.example.asset-pipeline"
)

shortcuts.add_shortcut("Open Inbox") do |shortcut|
  shortcut.add_phrase("Open my inbox")
  shortcut.add_parameter("section", prompt: "Which section?", type: "string")
end

widgets = UI::Widgets.new("Asset Pipeline")
widgets.add_widget("Daily Summary", identifier: "daily-summary")

notifications = UI::NotificationsCatalog.new("Asset Pipeline")
notifications.add_category("exports") do |category|
  category.add_action("open", "Open Export", options: ["foreground"])
end

puts shortcuts.export_app_intents_scaffold
puts widgets.export_widgetkit_scaffold
puts notifications.export_swift_scaffold
```

## Where To Look

- Native UI source: `src/ui`
- macOS host showcase: `samples/cross_platform/macos_host/hig_showcase.cr`
- iOS host showcase: `samples/cross_platform/ios_host/hig_bridge.cr`
- Validation dashboard: generated locally by `.claude/skills/apple-platform-guide/validation/build_index.py`
- Apple native status overview: `docs/APPLE_NATIVE_UI_STATUS.md`
- design-system web proof: `docs/web-design-system/README.md`
- Web/frontloader docs: `docs/FRAMEWORK_INTEGRATION.md`,
  `docs/USAGE_EXAMPLES.md`, `docs/API_REFERENCE.md`

## Apple Validation Workflow

The Apple work is validated with paired macOS and iOS studies against HIG
reference imagery. The validation artifacts live under:

```text
.claude/skills/apple-platform-guide/validation/
```

That folder contains:

- per-component reports
- evidence manifests
- an index of the screenshot pairs (`../image_index.json`); fetch one with
  `crystal-alpha run scripts/fetch_skill_image.cr -- apple-platform-guide validation/screenshots/<file>`

The screenshots, backdrops and HTML dashboards are not tracked. A capture run
writes the screenshots on the machine that takes them, and `build_index.py` in
that folder then writes the dashboard (`index.html`) and its history pages.

## Legacy FrontLoader Notes

For existing web-only users of Asset Pipeline:

- import maps and FrontLoader remain supported
- automatic cache clearing remains available
- the older docs are still the right reference for purely web-asset usage

Start with:

- `docs/FRAMEWORK_INTEGRATION.md`
- `docs/USAGE_EXAMPLES.md`
- `docs/API_REFERENCE.md`
- generated API docs in `docs/`

## Status

The Apple-native work is finally at the point where the repo should be treated
as a real native UI and host-integration project, not just an experiment with
screenshots. The remaining work is mostly around deeper platform packaging and
contributor ergonomics, not whether the core surface exists.
