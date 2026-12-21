<p align="center">
<a href="#install">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/amberframework/asset_pipeline-media/3e39e8285992fd6202c6699a3380d21c32a9552f/docs/brand/hero-dark.svg">
  <img alt="Asset Pipeline: a window of ultra-thin frosted glass and a window of regular frosted glass float over drifting colored shapes, which blur differently behind each material" src="https://raw.githubusercontent.com/amberframework/asset_pipeline-media/3e39e8285992fd6202c6699a3380d21c32a9552f/docs/brand/hero-light.svg" width="100%">
</picture>
</a>
</p>

<p align="center">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/amberframework/asset_pipeline-media/3e39e8285992fd6202c6699a3380d21c32a9552f/docs/brand/badges-dark.svg">
  <img alt="Crystal shard for web assets and a design system, with AppKit and UIKit renderers, MIT license" src="https://raw.githubusercontent.com/amberframework/asset_pipeline-media/3e39e8285992fd6202c6699a3380d21c32a9552f/docs/brand/badges-light.svg">
</picture>
</p>

Asset Pipeline is a Crystal shard for the whole front of an app: a web asset compiler, a token-driven design system, and a native UI layer that draws one view tree with AppKit and UIKit. It is the asset layer of [Amber V2](https://github.com/amberframework/amber).

## Install

Add the shard to your `shard.yml`:

```yaml
dependencies:
  asset_pipeline:
    github: amberframework/asset_pipeline
    version: 0.44.2
```

Install with [Minecart](https://github.com/crimson-knight/shards) and commit the resulting `shard.lock` with its checksums.

```bash
minecart install
```

The version is typed once, as `version:` in `shard.yml`. At a release, change it
there and run `ruby scripts/version_references.rb write`, which updates
`AssetPipeline::VERSION`, the snippet above, `.amber-lsp/api/asset_pipeline.yml`
(`applies_to`), and `fixtures/api_card_eval/shard.lock`. CI runs
`ruby scripts/version_references.rb check` on every pull request and fails when
any of them differs from `shard.yml`.

## What is in the shard

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/amberframework/asset_pipeline-media/3e39e8285992fd6202c6699a3380d21c32a9552f/docs/brand/features-dark.svg">
  <img alt="Six tiles: static assets, import maps, native Apple UI, materials, the design system and validation" src="https://raw.githubusercontent.com/amberframework/asset_pipeline-media/3e39e8285992fd6202c6699a3380d21c32a9552f/docs/brand/features-light.svg" width="100%">
</picture>

## Materials

A material is what sits behind a surface: it blurs, saturates and lifts whatever is behind it. `UI::Effects::FrostedMaterial` carries two settings, and each platform reads the one it draws best:

- **Thickness** (`thickness:`, ultra thin to chrome) sets the blur, fill and saturation on the web and Android, and picks the classic `UIBlurEffect` style on iOS.
- **Apple role** (`apple_role:`, such as a menu, a sidebar or a sheet) picks the classic `NSVisualEffectView` material on macOS. iOS does not read it.

On macOS 26 and iOS 26 and later, the default `native_material: :system_default` draws Liquid Glass instead (`NSGlassEffectView`, `UIGlassEffect`). Liquid Glass reads neither setting and draws without the 1 px edge. Pass `native_material: :frosted` to keep the classic material on every OS version.

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/amberframework/asset_pipeline-media/3e39e8285992fd6202c6699a3380d21c32a9552f/docs/brand/materials-dark.svg">
  <img alt="Five frosted tiles from ultra thin to chrome blur the same colored shapes more as the step grows, with blur 10 to 50 and opacity .20 to .87. Below, eight Apple roles with their NSVisualEffectMaterial numbers" src="https://raw.githubusercontent.com/amberframework/asset_pipeline-media/3e39e8285992fd6202c6699a3380d21c32a9552f/docs/brand/materials-light.svg" width="100%">
</picture>

On the web, macOS and iOS, apply a frosted material to a view with `with_effect`. On Android, use `UI::GlassBackground` instead. The Android renderer skips `with_effect`.

```crystal
panel = UI::VStack.new(spacing: 8.0)
panel.corner_radius = 20.0
panel.with_effect(UI::Effects::FrostedMaterial.new(thickness: :thin, apple_role: :sidebar))
```

| Platform | How the material is drawn |
|---|---|
| Web | `backdrop-filter: blur() saturate() brightness()` from the material tokens, a `color-mix()` fill and a 1 px edge. Without backdrop filter support, the fill gains 25 percentage points of opacity, capped at 100% (thin goes from 40% to 65%). Reduced transparency uses the opaque panel color and turns off blur. |
| macOS | `NSGlassEffectView` (Liquid Glass) on macOS 26 and later. Before 26, or always with `native_material: :frosted`: `NSVisualEffectView` with the material for `apple_role` (`:system_resolved` takes the popover material) |
| iOS | `UIVisualEffectView` with `UIGlassEffect` (Liquid Glass) on iOS 26 and later. Before 26, or always with `native_material: :frosted`: `UIBlurEffect` in the style for `thickness` (`:ultra_thin` is `.systemUltraThinMaterial`, through `:chrome`, `.systemChromeMaterial`) |
| Linux (planned) | The [documented fallback](docs/web-design-system/effects.md#surfaces-material-corner-shape-patterns-avatar-build_plan-c5) specifies a translucent fill with the same edge. A GTK renderer is still pending. |

The material fades in with its view over 150 ms, or a 100 ms cross-fade under Reduce Motion. The Apple window server or web compositor handles the blur.

## Native UI, as it renders

These are real captures of the AppKit renderer: `UI::ValidationScenes::SurfacesScene` drawn into a key window and photographed by the window server. In the first panel, **System** is Liquid Glass and **Frosted** is the classic material, over the same colored shapes.

<table>
<tr>
<td width="50%" align="center">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/amberframework/asset_pipeline-media/3e39e8285992fd6202c6699a3380d21c32a9552f/docs/brand/screenshots/native-frosted-dark.png">
  <img alt="Two frosted panels over an orange circle and yellow and green pills on navy: the left one is Liquid Glass, the right one the classic frosted material" src="https://raw.githubusercontent.com/amberframework/asset_pipeline-media/3e39e8285992fd6202c6699a3380d21c32a9552f/docs/brand/screenshots/native-frosted-light.png" width="400">
</picture>
<br><sub>Frosted material, settled. Dark and light follow your theme.</sub>
</td>
<td width="50%" align="center">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/amberframework/asset_pipeline-media/3e39e8285992fd6202c6699a3380d21c32a9552f/docs/brand/screenshots/native-frosted-appearing-dark.png">
  <img alt="The same two frosted panels caught mid-fade as they appear" src="https://raw.githubusercontent.com/amberframework/asset_pipeline-media/3e39e8285992fd6202c6699a3380d21c32a9552f/docs/brand/screenshots/native-frosted-appearing-light.png" width="400">
</picture>
<br><sub>The same panels caught mid-fade.</sub>
</td>
</tr>
</table>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/amberframework/asset_pipeline-media/3e39e8285992fd6202c6699a3380d21c32a9552f/docs/brand/screenshots/native-surfaces-dark.png">
  <img alt="A macOS window titled Surfaces holding the frosted material panels, round and squircle corners, four background patterns and three circular avatars showing initials" src="https://raw.githubusercontent.com/amberframework/asset_pipeline-media/3e39e8285992fd6202c6699a3380d21c32a9552f/docs/brand/screenshots/native-surfaces-light.png" width="100%">
</picture>

<sub>Captured on a Mac mini (macOS 27.2.1) at 1x by `scripts/surfaces_capture/capture_surfaces_scene.cr`.</sub>

To reproduce them, run these on a Mac from the repository root, while a user is logged in to the Mac's desktop: the tool opens a key window and the window server photographs it. The first line installs Mica and Beryl and builds the native bridge, which writes `build/native/macos/link_flags`.

```sh
make dependencies build/native/macos/link_flags
clang -c scripts/surfaces_capture/capture_helper.m -o build/surfaces_capture_helper.o -fobjc-arc
MACOSX_DEPLOYMENT_TARGET=26.0 crystal-alpha build scripts/surfaces_capture/capture_surfaces_scene.cr -Dmacos \
  -o build/capture_surfaces_scene --link-flags="$PWD/build/surfaces_capture_helper.o $(cat build/native/macos/link_flags)"
build/capture_surfaces_scene OUT_DIR
```

The catalog captures are 2x, so on a Retina display run the last line as shown. On a 1x display, such as a Mac mini on a plain monitor, it stops with `the main screen is 1.0x; catalog captures are 2x`; run `build/capture_surfaces_scene OUT_DIR --allow-1x` there, as for the captures above. Each file name ends in the scale, such as `effect-08-frosted-material_light_settled@1x.png`.

The rest of the Apple work is validated with paired macOS and iOS studies against the Human Interface Guidelines. Open the [validation dashboard](docs/apple-native-validation/index.html) or read the [status overview](docs/APPLE_NATIVE_UI_STATUS.md) (a dated snapshot).

## Web design system

A vanilla-JS, token-driven design system that ships from the same shard as the native renderers. No Node, no bundler. Components render to strings, CSS variables drive light and dark themes, and motion, charts and form flows are first-party SVG and JavaScript.

<table>
<tr>
<td width="50%">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/amberframework/asset_pipeline-media/3e39e8285992fd6202c6699a3380d21c32a9552f/docs/brand/screenshots/web-dashboard-dark.png">
  <img alt="The dashboard demo page: a sidebar, four summary cards and a table of launch work" src="https://raw.githubusercontent.com/amberframework/asset_pipeline-media/3e39e8285992fd6202c6699a3380d21c32a9552f/docs/brand/screenshots/web-dashboard-light.png" width="100%">
</picture>
<br><sub>Dashboard: tables, filters, charts, a command palette.</sub>
</td>
<td width="50%">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/amberframework/asset_pipeline-media/3e39e8285992fd6202c6699a3380d21c32a9552f/docs/brand/screenshots/web-pricing-dark.png">
  <img alt="The pricing demo page: an order summary with a seats slider and add-on checkboxes above three plan cards" src="https://raw.githubusercontent.com/amberframework/asset_pipeline-media/3e39e8285992fd6202c6699a3380d21c32a9552f/docs/brand/screenshots/web-pricing-light.png" width="100%">
</picture>
<br><sub>Pricing: real form states, validation and a live total.</sub>
</td>
</tr>
</table>

<sub>Headless Chrome at 1440 x 900, from the generated pages in [`output/`](output/) (`examples/web_design_system_demo.cr`).</sub>

## How one view tree becomes four UIs

```mermaid
flowchart LR
  Tree["UI::View tree<br/>VStack, Button, Label, effects"] --> Web["Web renderer<br/>HTML + CSS variables"]
  Tree --> AppKit["AppKit renderer<br/>macOS"]
  Tree --> UIKit["UIKit renderer<br/>iOS"]
  Tree --> Android["Android renderer"]
  Tokens["design tokens<br/>color, type, motion, material"] --> Web
  Tokens --> AppKit
  Tokens --> UIKit
  Tokens --> Android
  classDef tree fill:#2B3245,stroke:#DAB56E,color:#ECE7DD
  classDef out fill:#3F7A5F,stroke:#DAB56E,color:#ECE7DD
  class Tree,Tokens tree
  class Web,AppKit,UIKit,Android out
```

## Static assets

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

## Native Apple example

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

## What each require loads

| Require | Loads | Regular expressions |
|---|---|---|
| `require "asset_pipeline"` | FrontLoader, import maps, static assets, script and Stimulus renderers, framework registry, dependency analyzer, platform gates | None; links no PCRE2 |
| `require "asset_pipeline/components/base/stateless_view"` and `require "asset_pipeline/components/cache/configuration"` (what a generated Amber app's `config/initializers/page_cache.cr` requires) | Stateless views, the page cache and its stores | None; links no PCRE2 |
| `require "asset_pipeline/web_mcp"` | [WebMCP page tools](docs/webmcp.md) and typed JSON schemas for FrontLoader | Uses `Regex` |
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

## Where to look

- Native UI source: [`src/ui`](src/ui)
- macOS host showcase: [`samples/cross_platform/macos_host/hig_showcase.cr`](samples/cross_platform/macos_host/hig_showcase.cr)
- iOS host showcase: [`samples/cross_platform/ios_host/hig_bridge.cr`](samples/cross_platform/ios_host/hig_bridge.cr)
- Web design system: [`docs/web-design-system/README.md`](docs/web-design-system/README.md)
- Web and FrontLoader docs: [`docs/FRAMEWORK_INTEGRATION.md`](docs/FRAMEWORK_INTEGRATION.md), [`docs/USAGE_EXAMPLES.md`](docs/USAGE_EXAMPLES.md), [`docs/API_REFERENCE.md`](docs/API_REFERENCE.md)
- Images, screen captures and validation records: [amberframework/asset_pipeline-media](https://github.com/amberframework/asset_pipeline-media/tree/3e39e8285992fd6202c6699a3380d21c32a9552f), at the same paths they had here. Links into it name one commit, and its `SHA256SUMS` lists the sha256 of every file. Keeping them there holds this shard's package under 30 MB.

<details>
<summary>For agents: read these first, in order</summary>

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

</details>

> [!NOTE]
> The original FrontLoader flow (import maps, automatic cache clearing) is still here and still supported. Web-only users: start with the three web docs above.

## Contribute

Read [CONTRIBUTING.md](.github/CONTRIBUTING.md) to get started. Ask to take an issue, then link it in your pull request. Report a vulnerability as [SECURITY.md](SECURITY.md) describes.

Line coverage of `src/` is measured with kcov on Linux in CI (`scripts/coverage.sh`, over the `spec/web` suite that `make test-web` runs); `.coverage-floor` holds the floor, and a pull request that drops coverage below it fails. Raise the floor when coverage rises.

## License

MIT, see [LICENSE](LICENSE).

---

<p align="center"><a href="https://agentc.consulting"><sub>Maintained with <b>AgentC Consulting</b></sub></a></p>
