# Pet Tracker

Pet Tracker is a local foster-list demo. Sign in with the **prefilled demo account**. Continue with Passkey is a local shortcut. Neither path contacts a server or enrolls a passkey. Use sample data only. The app keeps the records in an atomic JSON file under Application Support/PetTracker/records.json in its container. The fields on the sign-in form and the Keep signed in switch belong to this demonstration. No password or authentication token is saved.

## Start with the public views

[The list](list.cr) builds cards from the filtered pets. [The full form](form.cr) edits a draft. Both return a public `UI::View`. [The shared screen helpers](screens.cr) supply the sidebar, navigation, fields and actions. [The other chapters](chapters.cr) use those helpers for validation, detail, removal and sign-in. The host supplies a compact or wide layout and selects the narrow layout when the available measure falls below the brand breakpoint.

Set the brand once on the renderer.

```crystal
renderer.design_tokens = UI::DesignTokens::Tokens.default.with_brand(UI::DesignTokens::Amber.new)
```

Mount the same public tree on each platform and keep the native root between actions.

```crystal
store = PetTracker::Store.new("03")
screen = PetTracker::Screens.new(store, compact: false)
mounted = UI::MountedScreen.new(renderer, screen.build)
store.dispatch("filter", "2")
changes = mounted.update(screen.build)
# When changes.root_replaced? is true, show mounted.native_view again.
```

* `view.styled(:heading)` selects a text role. `stack.gap(:roomy)` selects a step in the spacing scale. Omitting either leaves the view's usual role or spacing in place.
* `UI::Card.new(content, folded: true)` adds a corner fold. Use `card.identified(id, label) { ... }` to give it an accessible name and a primary action. A plain card has no action.
* `UI::Label.new("Small records. ", emphasis: "Good homes.")` uses two text styles within one wrapping label. `glyph:` takes a public icon, such as `:paw`. A button styled as `:status` or `:positive_status` remains a button.
* `slider.knob_icon = :crystal` selects the bundled vector knob. `slider.tick_labels` adds a legend without changing the value range. `UI::TextArea#character_limit` uses an optional unsigned 16-bit count. The native footer shows the count next to `helper_text` when both are supplied.
* Place the licensed variable fonts, italic face and vectors in the app's resources. The build copies the font licenses from [the shared font directory](../cross_platform/fonts/). AppKit and UIKit use their own stack views, input controls, focus system, buttons, scroll views and layout constraints. The macOS and iOS renderers mount each public child through the same visitor contract.

The [store](store.cr) validates the name, species, coordinator, age (1–12), group size (1–99) and notes (up to 400 characters). It writes only on a committed change. Search checks the name, species and record ID. Select a status to adopt, open a card to edit, or use Remove and confirm. Cancel leaves the record unchanged.

## Build and check

Use an Apple silicon Mac with Xcode 26, the repository's Crystal toolchain and frozen shards. Run the following commands from the repository root.

```sh
shards-alpha install --frozen
bash samples/pet_tracker/build.sh mac "$TMPDIR/pet-mac"
open "$TMPDIR/pet-mac/PetTracker.app"
bash samples/pet_tracker/build.sh mac "$TMPDIR/pet-restart" restart
ruby scripts/check_pet_tracker_views.rb
ruby spec/pet_tracker/public_views_test.rb
crystal-alpha spec spec/pet_tracker spec/web/ui/renderers/component_roles_spec.cr
```

The app uses separate mounts for the shared shell and the current route. The host retains visited pages and patches the active tree after each action. Record IDs follow cards through filtering. A validated submission prepares its keyed card while the success indicator runs. The next list update consumes that candidate or releases it. The scale of the text is part of the layout, so a scale change starts a fresh set of mounts.

The restart check launches the actual store and AppKit host four times with an isolated home under the temporary directory. It verifies a rejected save, a successful save, an edit, adoption, filtering, canceled removal and confirmed removal across processes.

On a fresh profile, `PET_CHAPTER` can start at 01, 02, 03, 04, 05a, 05b, 06, 07a or 07b. The default 07a opens the demo sign-in. Chapters 01–05 teach the shorter form. The full app adds age, group size and notes. Saved records take precedence over chapter fixtures. The dedicated capture and film modes use isolated state.

## Web

### Live web app

```sh
crystal-alpha run samples/pet_tracker/web_server.cr -- --port 4180
open http://127.0.0.1:4180/
```

[The web server](web_server.cr) serves the same `PetTracker::Screens` tree the Mac and iPhone apps mount, through `UI::Web::Renderer` with the Amber brand. Sign in with the demo account, open a record, add a pet, adopt, filter and switch the theme. `--port` selects the port (default 4180), `--bind` the address (default 127.0.0.1) and `--data` the directory for `records.json` (default `pet-tracker-web` under the temporary directory). The file is the same archive the Apple hosts keep and is replaced atomically after each committed change, so records survive a restart. Each browser receives its own sign-in, page and draft through a session cookie; the server keeps the 64 most recently used sessions.

[The host](web_host.cr) connects events to the store with no web code in the screens:

1. While rendering, the renderer's `on_view_rendered` hook gives the host each view and its element. The host keeps every view that has an id and a callback (a button, card, field, toggle, segmented control, tab bar, slider, stepper or confirmation dialog), and it marks the element with `data-live` and `data-live-key`.
2. [The page script](web_live.js) posts `{target, control_value}` for each click, keystroke, toggle change, segment, tab or step to `/events`. It sends events one at a time and in order. Consecutive values for the same field are merged.
3. The host finds the named view from the last render and calls the callback that the screen gave it, the same block a native control calls. That block passes the action to `PetTracker::Store#dispatch`. The theme button is the exception, because on Apple platforms the host owns appearance. On the web it sets `data-ap-theme` on the root, which selects Paper or Ember over the system appearance.
4. The host builds the tree again and returns the new body. The script patches that body into the page. Unchanged elements stay where they are. Elements with ids are matched by id, so cards follow their records through filtering. A field keeps its focus and caret while the person types.

The host selects the compact layout below the brand's `md` breakpoint and the narrow layout below `lg`, and changes layout when the window crosses either. The first paint already has the right layout. The server reads the window's measure from the `Sec-CH-Viewport-Width` client hint or from a cookie the page script keeps. On a first visit with neither, a one-line page records the measure and loads again before anything paints. The compact layout keeps the iPhone app's 16 pt side margin and the safe-area insets. Its navigation bar has 44 pt buttons and its tab bar is pinned to the bottom edge, with a record's Save changes resting above it. Route, layout and theme changes use a view transition. New cards and notices animate in, and [the page styles](web_live.css) take their durations and curves from the brand's motion tokens. With Reduce Motion, the page changes in one frame. After sign-in the host shows the loading page, then the list, as the native host does.

The headless Chrome check drives the whole story at 1440×900 and 390×844, adding Pip as a rabbit. It asserts each step's result, the layout of the first paint, the phone's margins and pinned bars, and the desktop header and totals, then saves a screenshot of every step:

```sh
crystal-alpha build samples/pet_tracker/web_server.cr -o "$TMPDIR/pet-web"
crystal-alpha run spec/pet_tracker/pet_tracker_web_check.cr -- --server "$TMPDIR/pet-web" --out pet-results/web-live
```

### Static export

```sh
bash samples/pet_tracker/web.sh "$TMPDIR/pet-web"
```

Serve that directory as static files and open `03.html` or `06-compact.html`. The export includes both layout variants of all nine chapters, with the appearance selected by the browser. It calls `UI::Web::Renderer#render_document` with the same screen tree. It is a static tutorial preview, and nothing in it persists.

Browser controls differ from the native visitors. Slider uses the crystal on WebKit and Chromium with a static legend. Stepper, Toggle and SegmentedControl use the web renderer's own controls. TextArea displays its helper and the character count from the last render. SecureField uses the browser's password presentation. Avatar, icon tint, focus rings, shadows and the folded edge vary. NavigationStack, NavigationSplitView, TabView, Sheet and ConfirmationDialog do not reproduce Apple's interactive transitions or modal focus. Skeleton uses CSS animation. Local SVG portraits resolve a matching -dark.svg resource in dark mode.

## Capture and measure

Use a dedicated Mac runner. The [workflow](../../.github/workflows/pet-tracker.yml) calls `capture.sh build`, `capture.sh capture` and `capture.sh film` in order. It builds the pinned collector, both Apple apps, and an isolated iPhone 17 simulator. For Mac checkpoint mode, give the executable an existing directory in `PET_CAPTURE`. For the phone, the app writes checkpoints to its simulator Documents directory.

The geometry walk checks mounted content against its parent and the window. It permits vertical travel inside a scroll document, checks horizontal fit, skips platform scroll indicators and stops at system-control internals. It tests the requested safe rectangles on one simulator. The large text pass drives the brand's type scale at 1.35×. It does not change the user's system preferences.

`film.sh` waits for both real applications, publishes one future wall-clock start, then uses monotonic time on each platform. The script drives the same actions as the controls. It also performs a separate display-link pass without movie readback. The ten cues include the animated sign-in, list, Mochi, back, Pip, save, landing, adoption, filter and Ember.

Download the pet-film artifact, then run the following with Ruby and an FFmpeg build with libx264 and drawtext.

```sh
ruby samples/pet_tracker/measure.rb /path/to/pet-film
ruby samples/pet_tracker/compose.rb /path/to/pet-film "$TMPDIR/pet-movies"
```

The Apple builds compile Swift with `-O` and Crystal with `--release`. Run `build.sh` with the optional third argument `focus` for the capture probes. With those builds installed on a fresh dedicated simulator, run `bash spec/pet_tracker/focus.sh "$device" "$mac" "$out/focus"`. It saves the resting, focused and resigned fields at device scale, compares the rows containing glyph ink, and checks responder changes through the gesture installed by SwiftKit.

For the transition probe, run `build.sh` with the optional third argument `flicker`. On the phone, install that build on a fresh dedicated iPhone simulator and run `bash spec/pet_tracker/flicker.sh "$device" "$out/flicker"`. On the Mac, run `bash spec/pet_tracker/flicker.sh mac "$out/flicker" "$dest/PetTracker.app"`; the script launches that build alone and quits it when the report is written. The app signs in, goes back from a pet, cancels and saves the Add a pet sheet, changes tabs and switches the theme, in light and then dark, and signs in again. It samples each display frame and each commit. It fails when a sample after a transition's end shows a page other than the destination, when the departing sign-in page becomes more opaque again or shows its button without the success check mark, and when a theme change recolors the window over more than one commit or recolors any view twice. On the phone the script also records the simulator display. It fails when the recording contains a page that appears for one to three frames and then gives way to the previous image.

For the paired story, use a fresh output directory. Set `RUNNER_TEMP` to the private build folder and `device` to the UDID. Set `mac` to the executable in the Mac app bundle. On a local Mac with screen recording access, set `PET_SIMULATOR_WINDOW` to the dedicated Simulator window's exact title for the movie. That path captures only the requested simulator and the Mac window belonging to the new process. The app draws the arrow and touch marks in window coordinates. The display-link profile remains a separate pass. Omit the window variable on the hosted runner to use the original in-app layer recorder.

```sh
bash samples/pet_tracker/film.sh "$device" "$mac" "$out" profile
PET_SIMULATOR_WINDOW=PetTrackerProof bash samples/pet_tracker/film.sh "$device" "$mac" "$out"
ruby samples/pet_tracker/measure.rb "$out"
```

The movies preserve elapsed time and hold samples during still periods. Inspect the CSV display times to judge pacing. An encoded frame rate does not measure the display's response.
