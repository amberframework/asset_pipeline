# Tap-latency lane (macOS)

`make test-latency-macos` checks that a tap on an asset_pipeline native
control feels native: the pressed look is committed within 16 ms of the click
reaching the app, and the main thread never runs a pass longer than 16 ms. It
prints the measurements table, then the gate table, and exits nonzero when a
gate is crossed.

It needs a Mac with a logged-in GUI session (AppKit opens a real window).

## Files

| File | What it is |
|---|---|
| `tap_latency_probe.cr` | The probe app: renders a `UI::Button`, a label and N rows of (Label, Button, Toggle) through `UI::AppKit::Renderer`, rebuilding the whole tree on each tap the way the sample hosts do. |
| `tap_latency_probe_helper.m` | Records every timestamp on one monotonic clock: run-loop pass start and end (ordered after Core Animation's commit), display-link ticks, synthetic mouse-down and mouse-up (stamped by a background thread at fixed times with 0 to 17 ms of jitter, then posted from the main queue) and their dispatch, and the first pass after which the target button's pixels show the press. |
| `tap_latency_analysis.rb` | Derives per-tap latencies, stalls over 16 ms split by cause (collection, render, synchronous action work, other), collection pauses and dropped frames. |
| `run_tap_latency_lane.rb` | Runs each row of `thresholds.yml` once under a deadline (a hung probe is sampled, then killed), prints both tables and applies the gates. |
| `thresholds.yml` | The gates, the per-row probe settings, the known-failure marks and the regression tolerances. |
| `baseline.json` | Today's values on the reference mini (the worst of three runs per gate), with the machine, compiler and date. |

## Rows

| Row | Probe |
|---|---|
| `press` | handler does nothing, 40-row screen, 100 taps every 300 ms |
| `rerender` | each tap rebuilds the 40-row screen, 30 taps every 600 ms |
| `rerender_rapid` | the same, 40 taps every 350 ms: each press lands while the previous rebuild still holds the main thread |
| `slow` | the action makes a 1 s blocking call on the main thread, then rebuilds, 8 taps every 2 s |
| `gc` | no rebuild; 230 MB retained and a background thread allocating, 100 taps every 300 ms |

## What "pressed look within 16 ms" measures

The pressed time runs from the moment the click is posted (the click thread
stamps it at its fixed time, the way a person clicks) to the first main-thread
pass after which the target button's pixels differ from its look just before
the press. So it counts the time the click waits behind a busy main thread, a
rebuild or a collection, and it needs a visible change: a tap whose pressed
look never appears before mouse-up counts as a miss (and as 1000 ms in
`pressed_p95_ms`). The rest look is read at mouse-down dispatch, so each read
of the button's pixels runs inside the measured time; that cost is the same
for every row and every change.

Two columns explain a miss: "Click waits for the app" (post to AppKit's
dispatch) and "Pressed commit after click arrives" (dispatch to the end of the
pass that handled it). On an idle window the click waits 0 to 17 ms, one
display-link tick, for its dispatch. That floor did not move when the click was
posted from the main queue, so it looks like AppKit's frame-paced event
delivery rather than the harness; it is recorded in the baseline as a known
failure for Phase 1 to take on.

The busy row taps every 350 ms. At 300 ms the rebuild (about 270 ms) kept the
main thread almost fully busy, and when the Mac carried other load the row
fell behind on every tap (multi-second waits); 200 ms was worse. At 350 ms each
press still lands behind the previous rebuild, and the queue stays bounded.

## Gates and known failures

Every row has six timing gates: `pressed_within_16ms_percent >= 100`,
`pressed_p95_ms <= 16`, `stall_count <= 0`, `stall_p95_ms <= 16`,
`collection_pause_p95_ms <= 16` and `action_start_p95_ms <= 16` (mouse-up
posted to the Crystal action starting; it catches work added to the tap path
that the rebuild rows' long stalls would hide). There is also a count gate that
is never a known failure: every planned tap must reach the handler, because a
tap that never fires would drop out of the per-tap gates and leave them reading
better than the app is.

Today's code crosses most timing gates (the idle dispatch floor, the full
rebuild, the synchronous action, stop-the-world collection), so those gates are
listed under the row's `known_failures`. A known failure keeps the lane green
while the measured value is no worse than the row's baseline plus the
tolerance in `thresholds.yml`; past that, the lane turns red and names the
gate. The pressed share straddles 16 ms today, so it varies by many points
from run to run (one tap is 12.5 points on the 8-tap slow row). While a row is
a known failure on it, the share is reported but not banded, and
`pressed_p95_ms` carries the regression check; a press that is lost or late
reads up to 1000 ms there. A row that reaches 100 % gets the hard gate. A gate that is not a known failure turns the lane red as soon as it is
crossed. When a known failure starts passing, the lane prints a notice; remove
the mark in the same change that fixed it.

## Commands

```
make test-latency-macos                 # gate against baseline.json
make record-latency-baseline-macos      # rewrite baseline.json: worst of three fresh runs
make test-latency-macos LATENCY_FLAGS=--report-only   # print, never fail on timing (a probe that does not finish still fails)
/usr/bin/ruby spec/native_macos/latency/tap_latency_analysis.rb build/latency-macos/runs/<stamp>/<row>
```

Each run writes `rows.txt`, `summary.json`, `taps.json`, `stalls.json` and
`stderr.txt` per row, plus `lane_summary.json` and `candidate_baseline.json`,
under `build/latency-macos/runs/<stamp>/`.

## CI

- **Gate: our Mac mini.** `scripts/check_tap_latency_for_open_branches.rb`
  runs as a LaunchAgent in the mini's logged-in GUI session (plist beside
  it). Every 5 minutes it runs `make test-latency-macos` for each
  same-repository pull request and push to main that touches the native UI,
  posts the commit status `tap-latency (m4-mini-01, our runner)`, and
  comments both tables on the pull request. Each run goes through
  `cluster-pool dispatch` reserving eight of the mini's ten cores, so no
  4-core pool job runs beside a measurement. It is a status check, not an
  Actions runner, because the repository is public and a self-hosted runner
  would run workflows edited in fork pull requests.
- **What branch code can reach.** The lane runs the branch's own Makefile,
  Ruby and probe in the console session (the display link needs it). The
  poster holds only a fine-grained token limited to this repository (commit
  statuses and pull requests), in `~/build/tap-latency-ci/secrets/github_token`
  (mode 600), and calls `gh` with an empty config directory. The lane runs
  in a child with a minimal environment under `sandbox-exec`: the profile,
  written by the poster from main, denies the whole home folder except the
  checkout, the run output and the build caches, and denies keychain
  lookups. Each pass first checks that a sandboxed read of the token, the
  `gh` login and the ssh keys fails, and refuses to run otherwise. The
  check passes `SWIFT_BUILD_FLAGS="--disable-sandbox --disable-keychain"`
  because macOS does not nest sandboxes.
- **Install** (as the logged-in user of the mini, from a commit on main):
  create a fine-grained token for `amberframework/asset_pipeline` only, with
  Commit statuses and Pull requests set to read and write; write it to
  `~/build/tap-latency-ci/secrets/github_token` with mode 600; copy the
  script to `~/build/tap-latency-ci/` and the plist to
  `~/Library/LaunchAgents/`; then
  `launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/consulting.agentc.tap-latency-check.plist`.
- **Report: GitHub's hosted runner.** `.github/workflows/tap-latency-macos.yml`
  builds and runs the lane on `macos-26` with `--report-only`. Its timing
  does not hold steady (two runs of one commit: the rebuild row's pressed
  time was 1.5 s and 26 s at p50, against 1.9 ms on the mini), so it proves
  the lane builds and runs, and never gates on timing.

## iOS Simulator and Android emulator lanes

`make test-latency-ios` and `make test-latency-android` are placeholders that
exit 2. What each lane needs:

- **iOS Simulator** (UIKit renderer, the same click plan). The probe has to
  run inside a simulator app: cross-compile the probe as a static library the
  way `samples/initiative-cross-platform-ui-demo/ios/build_crystal_lib.sh`
  builds `libcascade.a` (`--cross-compile --target arm64-apple-ios-simulator`),
  with Boehm cross-built for the simulator SDK (the single-binary
  `crystal-alpha spec -Dios` path links the macOS `libgc` and fails), and a
  SwiftKit simulator slice. Port the helper's recording to UIKit:
  `CFRunLoopObserver` on the main run loop is unchanged, `CADisplayLink`
  replaces the `NSWindow` display link, and the touch-down and touch-up
  arrival marks come from a `UIWindow` `sendEvent:` override instead of an
  `NSEvent` local monitor. Drive the click plan from an XCUITest
  (`XCUICoordinate.press(forDuration:)` for down, hold and up at fixed
  times); `xcrun simctl io` records the screen but posts no touches, so
  XCUITest is the driver.
  The app dumps `rows.txt` into its container; the lane copies it out with
  `xcrun simctl get_app_container` and reuses `tap_latency_analysis.rb`
  unchanged (the row kinds are the same).
- **Android emulator** (`adb shell input tap`, `dumpsys gfxinfo`). Blocked on
  a Linux-targeted Crystal for Android (`-Dandroid` fails on
  `c/sys/epoll` with the host stdlib) plus the NDK toolchain. Once a probe APK
  builds: reset frame stats with `adb shell dumpsys gfxinfo <package> reset`,
  post the click plan with `adb shell input motionevent DOWN|UP x y` at fixed
  times (`input tap` cannot hold 80 ms), have the host log touch arrival and
  `Choreographer` frame callbacks to logcat with `SystemClock.uptimeNanos`, and
  read per-frame timings from `dumpsys gfxinfo <package> framestats` for the
  stall and dropped-frame columns.
