# Pet Tracker

Pet Tracker is a local foster-list demo. Sign in with the **prefilled demo account**. Continue with Passkey is a local shortcut. Neither path contacts a server or enrolls a passkey. Use sample data only. The app keeps the records in an atomic JSON file under Application Support/PetTracker/records.json in its container. The fields on the sign-in form and the Keep signed in switch belong to this demonstration. No password or authentication token is saved.

## Start with the public views

[The list](list.cr) builds cards from the filtered pets. [The full form](form.cr) edits a draft. Both return a public `UI::View`. [The shared screen helpers](screens.cr) supply the sidebar, navigation, fields and actions. [The other chapters](chapters.cr) use those helpers for validation, detail, removal and sign-in. The host supplies a compact or wide layout and selects the narrow layout when the available measure falls below the brand breakpoint.

Set the brand once on the renderer.

```crystal
renderer.design_tokens = UI::DesignTokens::Tokens.default.with_brand(UI::DesignTokens::Amber.new)
```

Keep one `UI::MountedScreen` for the list. Display `screen.native_view` on first mount and again when `screen.update(tree)` reports `root_replaced?`. The chapter 03 fixture demonstrates three changes.

```crystal
store = PetTracker::Store.new("03")
screens = PetTracker::Screens.new(store, compact: false)
screen = renderer.mount(screens.pet_list)

statuses = [] of String
listener = screen.on_patch("toggle:1") do |event|
  if event.kind.property_changed? && event.property_name == "label"
    statuses << event.new_value.to_s
  end
end

store.dispatch("toggle", "1")
adoption = screen.update(screens.pet_list) # Looking for a home → Adopted
screen.remove_patch_listener(listener)

store.dispatch("filter", "1")
filtered = screen.update(screens.pet_list) # open:1 leaves, other cards move

store.dispatch("add")
store.dispatch("name", "Olive")
store.dispatch("save")
saved = screen.update(screens.pet_list) # open:4 enters
```

Read each summary's `events` in order. Adopting Mochi cross-fades the status label. Filtering fades out the removed card before native release on `UI::MainQueue` and moves the remaining cards into place. Saving slides and fades in Olive's new card. Root and route changes use the screen transition. Reduce Motion uses the brand's short opacity-only transition for every kind.

A listener on `"toggle:1"` runs before `screen.on_patch("cards")`, then `screen.on_patch` sees the event at the screen. Call `event.stop_propagation` to skip the remaining ancestors, or `event.prevent_default` to supply your own animation while keeping the update. For example, [the bridge](bridge.cr) prevents the default route transition while the host handles a push or pop. It uses `UI::MountedScreen::Routes` to keep the chrome and each page mounted.

The [tutorial](../../docs/initiative-cross-platform-ui/tutorial-ui-app.md#follow-a-pet-tracker-patch) covers property values, tree paths, listener removal and the same events on reactive web screens.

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

## Web output

```sh
bash samples/pet_tracker/web.sh "$TMPDIR/pet-web"
```

Serve that directory as static files and open `03.html` or `06-compact.html`. The export includes both layout variants of all nine chapters, with the appearance selected by the browser. It calls `UI::Web::Renderer#render_document` with the same screen tree. It is a static tutorial preview. To persist a browser edit or change screens, a web host must connect events to the store.

Browser controls differ from the native visitors. Slider uses the crystal on WebKit and Chromium with a static legend. Stepper, Toggle and SegmentedControl use the web renderer's own controls. TextArea displays its helper and the initial character count. The web preview does not recalculate the count while typing. SecureField uses the browser's password presentation. Avatar, icon tint, focus rings, shadows and the folded edge vary. NavigationStack, NavigationSplitView, TabView, Sheet and ConfirmationDialog cannot demonstrate Apple interactive transitions or modal focus in a static document. Skeleton uses CSS animation. Local SVG portraits resolve a matching -dark.svg resource in dark mode.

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

For the paired story, use a fresh output directory. Set `RUNNER_TEMP` to the private build folder and `device` to the UDID. Set `mac` to the executable in the Mac app bundle. On a local Mac with screen recording access, set `PET_SIMULATOR_WINDOW` to the dedicated Simulator window's exact title for the movie. That path captures only the requested simulator and the Mac window belonging to the new process. The app draws the arrow and touch marks in window coordinates. The display-link profile remains a separate pass. Omit the window variable on the hosted runner to use the original in-app layer recorder.

```sh
bash samples/pet_tracker/film.sh "$device" "$mac" "$out" profile
PET_SIMULATOR_WINDOW=PetTrackerProof bash samples/pet_tracker/film.sh "$device" "$mac" "$out"
ruby samples/pet_tracker/measure.rb "$out"
```

The movies preserve elapsed time and hold samples during still periods. Inspect the CSV display times to judge pacing. An encoded frame rate does not measure the display's response.
