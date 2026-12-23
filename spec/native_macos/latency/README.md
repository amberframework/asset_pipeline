# Tap-latency lane (macOS)

`make test-latency-macos` checks that a tap on an asset_pipeline native
control feels native: the pressed look is committed within 16 ms of the click
being posted, and the main thread never runs a pass longer than 16 ms. It
prints the measurements table, then the gate table, and exits nonzero when a
gate is crossed.

It needs a Mac with a logged-in GUI session (AppKit opens a real window).

## Files

| File | What it is |
|---|---|
| `tap_latency_probe.cr` | The probe's start: requires `tap_latency_probe_app.cr` and `effect_rows.cr`, then runs. |
| `effect_row_registry.cr` | The effect rows (BUILD_PLAN 2.5): `TapLatencyProbe::EffectRows.add_effect` and `add_view`, one line per effect; see "Effect rows" below. |
| `effect_rows.cr` | The effect rows asset_pipeline registers (today the lane's own state probe, `effect_00_state_probe`). |
| `effect_frame_cost.rb` | The per-frame cost check for effect rows: main-thread time per refresh interval against the row each one is built on, and the stretches of work longer than one refresh interval. |
| `frame_gate.rb` | The dropped-frame rule shared by `effect_frame_cost.rb` and `tap_latency_analysis.rb`: the measured refresh interval and the stretches of main-thread work; see "The dropped-frame rule" below. |
| `effect_rows_test.rb` | Unit tests for the effect rows, their gates and measures (standard-library minitest); `make test-latency-macos` runs them first. |
| `outside_load.rb` | How many cores other work kept busy while a row of a shard ran, from iostat (CI, below). |
| `row_seconds.json` | How long one pass of each row takes, from the lane logs named in it. Only the split of a run into shards reads it (CI, below); no gate does. Add a new row here with the seconds its lane log prints; until then it is planned at 125 s. |
| `tap_latency_probe_app.cr` | The probe app: renders a `UI::Button`, a label and N rows of (Label, Button, Toggle) through `UI::AppKit::Renderer` and keeps the screen mounted (`UI::MountedScreen`); the rows sit in a 760-point scroll view, which mounts only the rows on screen (phase 3, `UI::AppKit::VisibleRows`). Before the measured screen it mounts a one-row warm-up screen, so the first mount does not carry AppKit's and SwiftUI's one-time start-up. A tap that changes the screen builds the tree again and patches the mounted native views (`PROBE_UPDATE=rebuild` mounts a new tree instead, as apps did before phase 2). In the action rows the button has an `action:` that runs off the main thread, and its outcome patches the label in place. |
| `tap_latency_probe_helper.m` | Records every timestamp on one monotonic clock: run-loop pass start and end (ordered after Core Animation's commit), display-link ticks (from a display link on its own thread, see below), synthetic mouse-down and mouse-up (stamped by a background thread at fixed times with 0 to 17 ms of jitter, or, on `settle:` rows, one interval after the previous cycle's start, then posted from the main queue) and their dispatch, on the rows that set `settle:` the wait for the main run loop to settle before each cycle, the end of the first mount's forced layout and draw, the first pass after which the target button's pixels show the press, and, in the action rows, the first pass after mouse-up whose button label ink has fallen under 40% of its rest amount (busy) and whose result label changed. |
| `tap_latency_analysis_test.rb` | Unit tests for the analysis and the gates on hand-built `rows.txt` files (standard-library minitest); `make test-latency-macos` runs them first. |
| `tap_latency_analysis.rb` | Derives per-tap latencies, stalls over 16 ms split by cause (collection, render, synchronous action work, other), collection pauses, the measured refresh interval and dropped frames. |
| `run_tap_latency_lane.rb` | Runs each row of `thresholds.yml` once under a deadline (a hung probe is sampled, then killed), prints both tables and applies the gates. |
| `thresholds.yml` | The gates, the per-row probe settings, the known-failure marks and the regression tolerances. |
| `baseline.json` | Today's values on the reference mini (the worst of three runs per gate), with the machine, compiler and date. |

## Rows

| Row | Probe |
|---|---|
| `press` | handler does nothing, 40-row screen, 100 taps every 300 ms |
| `rerender` | each tap changes the counter and every row label of the 40-row screen, which is patched; 30 taps every 600 ms |
| `rerender_rapid` | the same, 40 taps every 350 ms |
| `rerender_one_row` | each tap changes the counter and one row of the 40-row screen (a typical tap), 30 taps every 600 ms |
| `rerender_120`, `rerender_rapid_120`, `rerender_one_row_120` | the three rows above on the 120-row screen |
| `slow` | the button's `action:` makes a 1 s blocking call on a `ui-work` thread; the outcome patches the label (no rebuild), 20 taps every 2 s |
| `gc` | no rebuild; 230 MB retained and a background thread allocating, 100 taps every 300 ms |
| `slow_failure` | the same action fails; the button shows the error, 10 taps every 2 s |
| `double_tap` | the `slow` action, with a second click 400 ms into each one (while busy and disabled), 20 cycles every 2 s |
| `double_tap_pending` | the same with 30 ms clicks, the second 30 ms after the first one's mouse-up: while the button is pending, still enabled, before busy; only the second-click gate and the pressed and stall gates apply |
| `remount` | each tap mounts the whole 40-row screen again (`PROBE_UPDATE=rebuild`, a navigation), 20 taps every 800 ms |
| `toggle_failure` | the probe control is a `UI::Toggle` (the drawn switch, `APSKDrawnSwitch`, clicked on the switch; style `system` mounts AppKit's `NSSwitch`) whose `action:` fails after 600 ms; the toggle slides back to off and takes the error color; 10 taps every 2.5 s |
| `persist` | each tap writes the app state to disk on the main thread, then patches the screen (Happy Coach's `persist!`), 20 taps every 600 ms, run 20 times in a row |
| `quick` | the button's `action:` ends 90 ms after touch-up, 10 ms into busy, so busy holds for `hold-busy-min` (300 ms); the button carries the lane's seam probe effect (draws nothing), so the probe sees each state it receives; 30 taps every 700 ms |
| `press_120` | `press` on the 120-row screen; `reference_only`: it runs only when an effect used in lists is built on it |
| `effect_<NN>_<slug>` | one row per registered effect, on the row its scenario is built on ("Effect rows") |

The update rows (every `rerender*` row and `persist`) also print a third
table: the view after the tap, on glass after touch-up (the display refresh
after the first pass whose counter label changed, found by the label's
picture as in the action rows), and the main-thread time to apply the
change (the patch alone; building the view tree again is the app's own work
and is reported as `build_ms` in `summary.json`).

The action rows also print a second table: the busy look after touch-up, the
result after the work finished, and how many actions started.

## What "pressed look within 16 ms" measures

The probe window is the frontmost app's key window, where a person's click
lands. The capture Mac's screen is locked, so no app there is ever active, and
an AppKit control in an inactive window takes the first click as activation
only; the probe's app and window therefore answer as active and key
(`ProbeFrontmostApplication`, `ProbeKeyWindow`).

The pressed time runs from the moment the click is posted (the click thread
stamps it at its scheduled time, the way a person clicks; on a `settle:` row,
once the main run loop has settled) to the end of the first
main-thread pass after which the target button's pixels differ from its look
just before the press. That is when the pass committed the look to Core
Animation; it reaches the glass at the next display refresh, about one frame
later, which the measurements table prints as "On glass within 16 ms". The
gate is the commit; it counts the time the click waits behind a busy main
thread, a rebuild or a collection. A tap whose pressed look never appears
before mouse-up is counted in `pressed_missing_taps`, which must be 0. The
rest look is read at mouse-down dispatch, so each read of the button's pixels
runs inside the measured time; that cost is the same for every row and every
change. The probe reads a view's pixels by rendering its layer into a small
bitmap (about 1 ms); the view's own `cacheDisplayInRect` rebuilt the layer
tree after every subview change, such as the spinner going in, and cost 20
to 30 ms on the main thread, a stall the probe caused itself. The reads run after the pass's end mark, so
their time (up to three renders, about 3 ms, per pass while an action runs)
is not counted in the pass or in stalls.

On a switch (`toggle_failure`), the pressed look is also read from the knob:
the brightest luma along the switch's middle row, and the middle and width of
the run of pixels near it, against the knob at mouse-down. A change of more
than 24 in brightness, 1 pixel in place or 2 pixels in width counts. The mean
luma of the whole toggle barely moves when only the knob changes. The probe
reads the switch's layers, and a held switch draws its knob as a glass lens
that only the window server composites, so in the layer read the held knob
fades away. The screen still shows the knob, as a lens, on macOS 26 and 27
(window-server captures, the view-layer report's
lane-investigation-2026-11-30/toggle_failure-fix/knob-window-server). On
macOS 27 the knob starts to fade from the layer read 58 to 87 ms after
mouse-down, close to the row's 80 ms mouse-up, so on a switch the watch runs
past mouse-up until the knob changes, and the flip counts too. On m4-mini-02
(macOS 27.2.1) the luma read alone saw no pressed look in 10 of 10 taps;
with the knob read, all 30 taps of three runs were seen before their
mouse-up (pressed look after dispatch, p95 80 to 87 ms). Effect rows built
on `toggle_failure` (such as `effect_47_expressive_switch_revert`) inherit
the knob read. Each tap records which read saw its press (`press_seen_by`:
`luma` or `knob`) and whether it came after mouse-up
(`press_after_mouse_up`); neither is gated.

Taps are paired by order: AppKit dispatches events in the order they were
posted, so the k-th dispatch belongs to the k-th post (a row whose counts
differ has lost an event and analyzes no taps), and a tap's action must start
between its own mouse-up dispatch and the next one. A tap whose handler never
ran is not counted, so the count gate catches it.

Two columns explain a miss: "Click waits for the app" (post to AppKit's
dispatch) and "Pressed look after dispatch". Until phase 1 an idle window
made every click wait 0 to 17 ms for its dispatch. The cause was the
harness: a display link on the main run loop makes AppKit hold posted events
until the next frame. With a bare `NSButton` on the reference mini the wait
was 1.2 ms (p50) with no display link, with the link on its own thread or
with a `CVDisplayLink`, and 6 to 11 ms with the window's link on the main run
loop (the view-layer report's phase1-evidence/click-wait-experiment). The
helper now runs the window's display link on its own thread, so its ticks
mark every refresh.

### The dropped-frame rule

A frame is dropped when a stretch of main-thread work runs longer than one
refresh interval of the display under test. A stretch is work run back to
back: run-loop passes less than 1 ms apart count as one, since a gap that
short leaves no time to produce a frame. A longer stretch keeps the display
from getting a frame on time.

The refresh interval is measured, never assumed: the median gap between the
display link's ticks in each row's `rows.txt`. Each row records it as
`refresh_interval_ms` (in `summary.json`, `lane_summary.json` and the
measurements table), and the lane prints it before the gate table. At 60 Hz
it is 16.67 ms and at 120 Hz 8.33 ms. The `Dropped frames` column counts,
for each stretch longer than the interval, the refreshes it covers tick to
tick, and at least one.

The effect gate used to count frames whose bin held more than a fixed 16 ms
of work. A bin can hold up to one full interval, so 16.1 to 16.4 ms of work in
a 16.67 ms refresh failed that limit while still making its refresh;
unchanged code failed it at random. The 4 ms budget stays a p95 of
main-thread time per refresh interval, and the stall gates still count
single run-loop passes longer than 16 ms: a stall is a pass that long, a
dropped frame is work longer than the display's interval. The shared code
is `frame_gate.rb`.

### When a click starts: the settle wait

On macOS 26, while an app has a display update pending, AppKit's update cycle
holds a click that is already queued until the display's next submission
deadline, so the click waits 0 to 17 ms with the main thread idle. A control
whose motion runs from the main thread keeps an update pending until the
motion ends: an `NSSwitch` keeps the main run loop turning every frame for
about 1.2 s after each state change, though its knob looks still after about
0.37 s. A click posted at a fixed time landed in that motion in some runs and
after it in others, so a row's input-queue gates split between runs on
identical code (`toggle_failure`, "The revert after a failed action").

The rows that tap seconds apart (`slow`, `slow_failure`, `toggle_failure`,
`double_tap`, `double_tap_pending`) are meant to start each cycle on an idle
app, and set `settle: true`. On those rows each cycle starts once the main
run loop has settled. From its scheduled time, the click thread waits until
the loop has slept for 25 ms (one and a half frames at 60 Hz, so a loop that
turns on every refresh never reads as settled). If it had to wait, it then
waits a fresh random part of a frame, so posts do not lock to the refresh,
and checks again. The click is stamped after the wait, so the wait is not
part of the input latency. A settle row counts each interval from the
previous cycle's start, so a wait never carries into the next cycle. On
macOS 27 the switch keeps the main run loop turning for about 2.3 s after
its revert (about 1.2 s on macOS 26), longer than the row's 2.5 s cycle
allows, so there each `toggle_failure` cycle waits about 0.65 s; with fixed
times the waits piled up to the cap and the input-queue p50 split between
0.6 and 6 ms again. Each wait is recorded: `settle_wait_ms` per tap in
`taps.json`, and its p50, p95 and max plus `unsettled_cycles` (a loop still
turning after 1.5 s, posted anyway) in `summary.json`. The wait is not
gated; `unsettled_cycles` is, at 0, on every settle row, so a change that
keeps the main run loop turning past the cap fails there instead of hiding
in the wait.

Effect rows built on `slow`, `slow_failure` and `toggle_failure` (scenarios
`:busy`, `:failure` and `:revert`) inherit `settle: true`, so a state effect
there waits out its own motion before each cycle. A loop effect (`motion:
:loop`) keeps the main run loop turning for as long as it shows, so its row
sets `settle: false` and clicks through the loop on the fixed clock, as the
press-screen loop rows do.

Every other row keeps the fixed clock. `press`, `gc`, the rerender rows and
the effect rows tap every 300 to 800 ms, as a person tapping quickly does: a
change that keeps the main run loop turning longer after a tap puts the next
click into that motion, and their input-queue and pressed gates catch it. A
loop effect's row taps through the loop on the same fixed clock.

Some clicks land in motion on purpose. The second click of `double_tap`
comes 400 ms after the first mouse-down, about 320 ms into the first one's
action while the button shows busy; across nine lane runs every one of them
was posted in motion, and AppKit held it a frame (p50 9.8 ms). The second
click of `double_tap_pending` comes 30 ms after the first one's mouse-up,
while it is still pending and before busy shows; every one was posted in
motion too (p50 7.6 ms). Neither second click waits to settle. On hover rows
the click follows the pointer's arrival by 120 ms, in whatever motion the
hover starts, as a person's click would.

The audit behind this (nine full lane runs on m4-mini-01, every row): a click
posted while the main run loop was turning every frame waited a p50 of 4 to
15 ms, and every other click 0.34 to 0.55 ms. Only `toggle_failure`, at 2 s
apart, landed in motion as a rule (62 of its 90 clicks). About one first click
in 60 in `slow`, `double_tap` and `double_tap_pending` was posted just after
a burst of four or five run-loop wakes that came after hundreds of
milliseconds of quiet, and some of them waited a frame. Two effect rows
click in motion without being held: `effect_48_accordion` (21 of 200 clicks)
and `effect_55_gliding_indicator` (8 of 100), where the previous tap's
motion is still running. Most single-event misses the lane re-runs are a
different thing: one main-thread pass of 20 to 120 ms in an otherwise quiet
row, which the settle wait does not change.

### Process pauses

Most of those single long passes are not the app's main thread at work: the
process, or the display it draws to, stops. The display link runs on its
own thread (since #48), and through ordinary main-thread passes of 17 to
31 ms it keeps ticking every 16.7 ms. In 9 of 14 single passes of 35 to
120 ms its ticks stopped for the whole pass, and in 2 more for 82 to 94% of
it. At the stall that refused `toggle_failure`'s pardon at #68 (87.8 ms,
ticks missing for 88.9 ms, no app work in it), the Mac's system log shows
dasd and launchd starting eight `contactsd` processes at once: 2432 log
lines in 300 ms, against 8 to 238 in quiet windows of the same half hour
(investigations/toggle_failure.md on m4-mini-01).

The analysis keeps such a pass apart. A pass over 16 ms is a process pause
when, inside the pass, the display link's ticks stopped for more than two
refresh intervals (the row's median tick interval), the part of the pass
in which they still ticked is 16 ms or less, and the app did under 1 ms of
its own work in it (collection, render, action). So a pause hides at most
one frame of main-thread time. `stall_count` and `stall_p95_ms` count
main-thread stalls only; `process_pause_count` counts the pauses, gated at
1 per row, and the measurements table lists them beside the stalls. In 2875
row runs recorded on m4-mini-01 since #48 (2026-11-29 to 12-01), 31 had one
pause and one had four. `stalls.json` lists every long pass with its
`tick_gap_ms` and `process_pause`.

A tap whose press lands in a pause waits it out, so its pressed look comes
late with no app work to blame (at #76, tap 77 of `effect_00_state_probe`:
dispatched after 2.75 ms, pressed look 87 ms after the click, inside an 86.7
ms pause; every other tap under 7 ms). The analysis keeps such a tap apart.
Its press window runs from the click post to the pressed look (past mouse-up
for a switch), or to the mouse-up's dispatch when no pressed look showed.
When the window overlaps a process pause and what is left of it after the
pause fits in 16 ms (any overlap, when no pressed look showed), the tap is
marked `in_process_pause` in `taps.json` and left out of
`pressed_within_16ms_percent`, `pressed_p95_ms`,
`pressed_from_dispatch_p95_ms` and the input-queue gates; a press slower
than the pause explains stays in and fails them. `pressed_missing_taps`
still counts every tap. In the same way the action window, from the mouse-up
post to the action start, marks `action_in_process_pause` and leaves the tap
out of `action_start_p95_ms` and `action_start_from_dispatch_p95_ms`, as
does a mouse-up posted before a paused press showed whose action starts
within 32 ms of the pressed look (it waits behind that press's pass).
`taps_in_process_pause` counts the taps either mark caught, gated at 1 per
row as the pauses are, and `press_taps` the taps the press share divides by
(the one-event re-run uses it too). Of the 3580 row runs kept on m4-mini-01
(surveyed 2026-12-01), 21 had one such tap and one had three (`press` at
aea0dc06). The effect rows' frame gate leaves pause passes out of its
stretches too (`effect_frame_cost.rb`).

The busy look is found by the button label's ink: the pixels whose luma stands
more than 48 from the button's median (its bezel). At rest and while pressed
the label gives about 380 such pixels on the reference mini; the spinner that
takes its place gives under 20, the check mark about 40. Busy is the first
pass after mouse-up whose ink falls under 40% of the rest amount; the release
animation keeps the text, so it never counts. The result is the first pass
after the work finished whose label picture (mean luma of an 8 by 4 grid)
changed by more than 6 in some cell.

Stalls are counted from 100 ms before the first click. The probe's start-up
(the window's first layout, 25 to 28 ms, about 0.9 s before the first click)
is a mount cost, which the phase 3 mount gates measure.

The busy row taps every 350 ms. At 300 ms the rebuild (about 270 ms) kept the
main thread almost fully busy, and when the Mac carried other load the row
fell behind on every tap (multi-second waits); 200 ms was worse. At 350 ms each
press still lands behind the previous rebuild, and the queue stays bounded.

### Frame-held clicks

On macOS 26 AppKit's update cycle (`NSApplicationUpdateCycleEnabled`, on for
apps built on the macOS 26 SDK) can hold a click that is already in the
app's event queue until the next frame. It does so when an update already
ran earlier in the click's frame: the click reaches AppKit's queue about
0.1 ms after the post, the main thread goes back to sleep, and AppKit
dispatches the click 0.5 to 1 ms after the next vsync, 8 to 16.7 ms later.
The runner's priority and launch context do not change it (late-click A/B,
2026-12-02: Standard and Interactive launchd agents, 50 late clicks, all
held this way). A person's click in the same frame waits the same.

Seth's ruling (2026-12-02, pick C): every click stays measured; the hold is
reported apart and fails nothing; any delay the app adds on top of it still
fails. The helper marks each mouse-down and mouse-up when its `postEvent`
returns (kinds 47 and 48, in AppKit's queue). A mouse-down or mouse-up is
frame-held when all of these hold, each
limit set from the measured distributions (6,900 instrumented clicks on both
minis, and 12 lane runs per mini):

| Condition | Limit | Measured |
|---|---|---|
| In AppKit's queue soon after the post | at most 1 ms | p99 0.21 ms over all clicks; held clicks at most 0.31 ms |
| The main thread slept while the click waited: its passes from the queueing to the next vsync | at most 1 ms in all, and the dispatching pass starts after that vsync | held clicks at most 0.07 ms (instrumented), 0.78 ms (lane runs, timed from the post); a main thread busy with the app's own work ran 1 to 15 ms |
| An update earlier in the click's frame: a main-thread pass started after the frame's vsync and before the post | at most 3 ms after that vsync | held clicks 0.001 to 2.3 ms; 4.6 ms and later only with a busy main thread |
| Dispatched at the next frame: after the first vsync after the queueing | at most 1.5 ms | held clicks 0.53 to 0.98 ms |
| The update pass is AppKit's: its length (and that of any pass still running at the frame's vsync), and no render, build, action, worker perform or collection of the app from the frame's vsync to the dispatch | at most 3 ms, and none | held clicks p95 0.22 ms, at most 2.0 ms; passes across the vsync at most 0.07 ms; none of the 82 held clicks overlapped app work |
| One frame: the next vsync follows the frame's within 1.5 refresh intervals | no missed tick | a missed tick or a pause is not a frame hold |

A frame-held click stays in every press gate. `pressed_within_16ms_percent`,
`pressed_p95_ms` and the input-queue gates take it less its hold (dispatch
less queueing): the time before AppKit's queue plus the time from dispatch to
the pressed look. `pressed_from_dispatch_p95_ms` is unchanged. Every other
click, every limit and every baseline is unchanged. `taps.json` keeps each
click's whole wait and marks `frame_held` with `frame_hold_ms`; the summary
counts `frame_held_taps`, gives `frame_hold_ms` (p50 / p95 / max) and lists
`frame_held_clicks`, and the lane prints a "frame-held clicks" table after
the measurements table (per row: the count, the holds, and each click's hold
and pressed look after dispatch). A click held twice, dispatched off a
vsync, or waiting on a busy main thread is not frame-held and keeps its
whole wait. A probe built before kind 47 classifies no click.

A mouse-up is held the same way, and the same rule classifies it (in the
A/B runs 275 mouse-ups waited 8 ms or more, each dispatched within 1.5 ms
after the next vsync). For a frame-held mouse-up, the measures from the
mouse-up post (`action_start_p95_ms`, the busy look, the view on glass and
the first and final change) are taken less its hold, and
`action_start_from_dispatch_p95_ms` is unchanged. `taps.json` marks
`mouseup_frame_held` with `mouseup_frame_hold_ms`; the summary counts
`frame_held_mouse_ups` and gives `mouseup_frame_hold_ms`, and the lane's
table lists both per row. A probe built before kind 48 classifies no
mouse-up.

## The revert after a failed action

The `toggle_failure` row times what the person sees when a toggle's action
fails (design guide sections 1.3 and 2.2): the switch takes the error color
(a red tint behind its track and a red ring around it) and slides back to
its old value. The helper reads two things after the end of each action's
work, at the end of every main-thread pass, for one second:

- the error mark: the first pass whose well (the `NSSwitch` and its error
  mark) holds more than 20 pixels whose red leads green and blue by 60;
- the knob: the middle of the brightest run along the switch's middle row.
  Its place is read once, 450 ms after mouse-up (the flip's own slide has
  ended; the row's work runs 600 ms). The first pass whose knob is more
  than 1 pixel from that place marks the revert starting, and each later
  pass that moves it again marks a step; the last step is the slide
  settling. A knob that never moves is a missing revert, whatever else
  changed on the switch.
- the read's timing: the 450 ms read runs on a strict main-queue timer
  with 1 ms leeway, so the host cannot coalesce it onto the work end, and
  the watch starts from the first work end after this tap's mouse-up, so a
  late read still watches its own tap. A read that runs after the work has
  ended writes a late-read mark (kind 41, the delay in microseconds); the
  tap records it as `revert_late_read_ms` and the summary counts
  `revert_late_read_taps`. Its place may already be the outcome's, so a
  missing revert on such a tap is a measurement fault to look at, not a
  verdict on the app. Recorded, not gated.

Times run to the display refresh after the marking pass, as the other
on-glass columns do. AppKit's switch slides with SwiftUI's animation on the
main thread, so the run loop turns every frame while the knob moves and
every frame is read. Its length is AppKit's, near 290 ms on macOS 26,
whatever an animation context asks for; the 200 ms floor catches a knob that
jumps.

The row taps every 2.5 s, so each click lands 1.65 to 1.8 s after the previous
action's work ended. On macOS 26 an `NSSwitch` keeps its motion running for
about 1.2 s after each state change: the main run loop turns every frame until
then, though the knob looks still after about 0.37 s. While that motion runs,
AppKit's update cycle holds a click that is already in the app's event queue
until the next frame deadline (its scheduler, `_modeScheduling` in AppKit,
waits for the display's submission deadline while an update is pending), so
the click waits 0 to 17 ms with the main thread idle.

At 2 s apart, the clicks landed 1.15 to 1.3 s after the work, on the edge of
that motion. On identical code the row's input-queue p50 ranged from 0.35 to
12.7 ms between runs, most of them under 1.6 ms or above 4.5 ms: every click
posted later than about 1.24 s after the work was fast, and most posted
earlier waited for a frame. Runs started over ssh never showed it; runs under
the lane's launchd agent, in the logged-in session, showed it in about half of
them. Turning the update cycle off (`NSApplicationUpdateCycleEnabled`) removed
the wait but made the switch's own flip reach the pixels 7 to 19 ms later
(p50), so the row moves its taps clear of the motion instead. A click during a
switch's motion still waits for the next frame; that is AppKit's behavior on
macOS 26. A user feels it as a later pressed look: in the slow runs the
switch's pressed look reached the screen at p50 76 to 79 ms, against 60 ms in
fast runs. No row gates a second click inside that 1.2 s window today. PR #67
describes the traces and the 2.5 s verification. The row also sets `settle:`
("When a click starts: the settle wait"), so a click here waits out the tail
at any spacing; the row keeps 2.5 s.

## Gates and known failures

Three kinds of gate, in `thresholds.yml`:

- **Contract gates.** `pressed_within_16ms_percent >= 100`,
  `pressed_p95_ms <= 16` (over the presses that showed),
  `action_start_p95_ms <= 16` (mouse-up posted to the Crystal action),
  `pressed_missing_taps <= 0`, `stall_count <= 0`, `stall_p95_ms <= 16`,
  `process_pause_count <= 1`, `taps_in_process_pause <= 1` and
  `collection_pause_p95_ms <= 16`.
- **Regression gates.** `pressed_from_dispatch_p95_ms` and
  `action_start_from_dispatch_p95_ms`: the same two times measured from
  AppKit's dispatch instead of the click post, so they carry no idle wait and
  repeat within a few percent from run to run; and `input_queue_p50_ms` and
  `input_queue_mean_ms`, the wait from the click post to that dispatch, which
  the other two leave out (the p50 because the idle wait spreads 0 to 17 ms;
  the mean because main-thread work that holds clicks for part of every
  frame moves it while the p50 may not). They are never known failures: each
  is compared with the row's baseline, and a value past baseline + max(25 %,
  3 ms) (max(25 %, 4 ms) for the input-wait p50, max(15 %, 2 ms) for its
  mean) turns the lane red
  even on a row that meets the contract. These are what catch a change that
  makes every tap slower.
- **Action gates** (the rows listed under `rows:`): `busy_within_120ms_percent
  >= 100` (busy committed within 120 ms of the mouse-up post),
  `busy_missing_taps <= 0`, `result_within_50ms_percent >= 100` (the result
  label changed within 50 ms of the work finishing).
- **Update gates** (the update rows): `apply_p95_ms <= 4` (the patch's
  main-thread time), `view_on_glass_p95_ms <= 33` (the view after the tap
  on glass within two frames of touch-up) and `view_missing_taps <= 0`. The lane adds two row
  gates: `extra_actions_started <= 0` for a row with `second_tap_ms` (a tap
  while busy must not start a second action) and `runs_completed` for a row
  with `repeat:` (every run must finish; a hung run is sampled and killed).
- **Mount gates** (phase 3): `first_mount_ms <= 50` on `press` and
  `rerender` (the 40-row screen's first mount, from the start of its render
  to the end of its first layout and draw, forced at once) and
  `render_to_commit_p95_ms <= 16` on `remount` (a tap's render start to the
  end of the pass that commits it; on that row each tap mounts the whole
  screen again). The probe finds the button and the result label by native
  view pointer, so a control backed by an AppKit view or a SwiftUI hosting
  view is watched the same way, and it reads pixels over the window
  background, since a plain AppKit label draws on a clear layer.
- **The count gate.** Every planned tap must reach the handler. It is never
  a known failure, because a tap that never fires would drop out of the
  per-tap gates and leave them reading better than the app is.

Today's code crosses several contract gates (the idle dispatch wait, the
full rebuild, the synchronous action, stop-the-world collection), so those
gates are listed under the row's `known_failures`. A known failure on a
stall, collection or missing-press gate keeps the lane green while the value
is no worse than the row's baseline plus the tolerance in `thresholds.yml`;
past that, the lane turns red and names the gate. The three click-relative
gates (`report_while_known`) carry the idle wait, which spreads them by up to
a frame from run to run, so while a row is a known failure on one, its value
is reported, not banded, and the regression gates watch for slowdowns. When
a known failure starts passing, the lane prints a notice; remove the mark in
the same change that fixed it, and from then on the gate is hard.

Each run prints the probe binary's sha256 and saves it as `probe.sha256`
beside the run, so a run that linked a stale archive can be told apart.

### One event, one re-run

On the mini, a run sometimes crosses a gate on one random event: one 16 to
22 ms pass, or 99 of 100 presses in time, in a different row each run. The
lane gives such a gate one re-run of its row before it fails:

- **One event** means the gate would hold with that event taken out: one late
  tap in a share, one missing tap or one stall in a count, or the worst value
  of a p95, p50 or mean (the analysis keeps the values behind each gate in
  the summary's `gate_samples`). A tap that never reached its handler, a run
  that hung and a second tap that started work are never pardoned.
- An effect row's `effect_frames_over_refresh` counts the same long passes
  by the measured refresh interval, so one stretch over its reference row's
  count is one event too. Its re-run is measured against the reference row
  of the first pass, which is not re-run. `effect_added_p95_ms` keeps no
  samples and is never re-run.
- The row runs again into `OUT/rerun/<row>`. A gate the re-run does not
  cross is `PARDONED`; a gate it crosses again fails, so a real slowdown
  still turns the lane red. Every limit stays the same.
- Each pardon prints a `pardoned:` line, and the verdict counts them
  ("N single-event misses pardoned after a re-run"). The CI comment repeats
  the count.
- The poster keeps every row's last ten runs, pardoned or clean, in
  `~/build/tap-latency-ci/state/pardon_history.json`, where the lane cannot
  write. A row's third pardon within its last ten runs fails the commit and
  opens an investigation note in `~/build/tap-latency-ci/investigations/<row>.md`.
  Once the cause is fixed, append a section whose heading says "cleared"
  to the note and remove the row from the history file, so its window
  starts again. Tests: `/usr/bin/ruby scripts/check_tap_latency_pardon_history_test.rb`.
- A row with an open investigation on a host in which main itself was
  pardoned 3 times within 10 of main's own runs is broken on main and
  assigned to its own fix (Seth's ruling of 2026-12-02). Pull requests' runs
  never count toward it; until then the row fails a pull request as before,
  and the verdict says "not broken on main". On a pull request, a row broken
  on main fails the commit (a refused pardon or a crossed gate) only when
  the pull request changes it or makes it worse:
  - It changes the row when its diff touches one of the row's `sources:` in
    `thresholds.yml` (under `rows:`, or under `effect_rows:` for an effect
    row; a `_120` row without its own list takes its base row's), one of
    `probe_screen_sources:` (the probe screen's own views), or the lane
    and probe code, which changes every row. The shared AppKit renderer
    and bridge are in no row's list: a change there is caught when it makes
    a row worse, not as a change to the row. A row without `sources:`,
    a pull request based on another branch than main, and a diff GitHub
    cannot list in full change every row.
  - It makes the row worse when a gate the row crossed measures beyond the
    worst value of that gate in the investigation's runs of main. A gate
    with no value from main, and a re-run that lost a tap, hung or measured
    nothing, count as worse.
  - Otherwise the comment lists the row under "Broken on main (tracked, not
    failing this PR)", the note gets a section, and the status is green if
    nothing else fails. Runs of main are judged as before, so the
    investigation sees every miss.
  - Only main's pardons count toward broken on main: a run of main that
    crosses a gate in both runs counts as a run without a pardon.
- The poster keeps each investigation's record in
  `~/build/tap-latency-ci/state/investigations.json`: where it starts in the
  note, and its runs: every pardoned run of the opening window with its
  gate values, and every run of main, clean or pardoned, from then on (a
  backfill keeps note listings that do not join the live window as
  separate stretches). It is open until a heading that says
  "cleared" (`## <time>: cleared ...` or `## Cleared ...`) follows that
  point in the note, or the row is removed from the
  pardon history. While the record cannot be read, no row is tracked (every
  row fails as before) and the file is left for a person to fix. A note
  opened before the record existed is recorded with
  `/usr/bin/ruby ~/build/tap-latency-ci/check_tap_latency_for_open_branches.rb --backfill-investigation ROW`.
  Tests: `/usr/bin/ruby scripts/check_tap_latency_broken_on_main_test.rb`.
- The poster reads the lane log's `pardoned:`, `gate crossed:` and
  `re-run of` lines. A line that names no row in the `ROW / GATE` form
  could belong to any row, so the run tracks nothing; so does a line about
  a row the lane ran but the poster does not keep (past its 200-row limit,
  or not a row name), since that row's pardon never reaches the history. A
  well-formed line about a row the run did not run (one not in `rows run:`)
  judges no row of this run: it is logged and skipped, and a `gate crossed:`
  line on such a row keeps the lane's FAIL from turning green. The lane's
  own tests keep fixture output of these shapes out of the log (`tap_latency_analysis_test.rb` captures what the
  re-run step prints).

## Effect rows

Every effect in the effect library gets a row, `effect_<NN>_<slug>`
(BUILD_PLAN section 2.5): the probe's screen with the effect on every row and
on the control the probe taps, measured against the row it is built on. A
wave registers its effect with one line; no entry in `thresholds.yml` is
needed:

```crystal
# effect_rows.cr: an effect on a control, every row's and the tapped one
TapLatencyProbe::EffectRows.add_effect 51, "drawn_check", on: :toggle, motion: :state, scenario: :revert { UI::Effects::StrokeDraw.new }
# an effect that is a view of its own, added to every row
TapLatencyProbe::EffectRows.add_view 18, "skeleton", motion: :loop, lists: true { UI::Skeleton.new(shape: :line, width: 80.0, height: 10.0) }
# a drawn control: added to every row and tapped itself, first and last segment in turn
TapLatencyProbe::EffectRows.add_view 17, "connected_buttons", motion: :state, taps: true, click_at: {0.17, 0.83} { connected_segments }
# a switch style on every toggle, in the failing-switch scenario
TapLatencyProbe::EffectRows.add_switch_style 47, "expressive_switch_revert", UI::ToggleStyle::Expressive, scenario: :revert
```

| Choice | Values | What it does to the row |
|---|---|---|
| number | 0 to 99 | the survey row; catalog items without one take 78 (stepper roll), 79 (transformations), 80 (toast close), 81 (icon set); 0 is the lane's state probe |
| `on:` | `:button`, `:toggle`, `:label` | which control of each row carries the effect (and the tapped control, when it is of that kind) |
| `motion:` | `:static`, `:state`, `:loop` | on the press screen, 40 taps (static: proves no regression) or 100 taps every 300 ms (a loop runs 30 s of motion with taps through it) |
| `scenario:` (`add_view`: `:press` or `:patch`; with `:patch` a view can follow `TapLatencyProbe.tap_count`, so each tap changes it) | `:press` (default), `:quick`, `:busy`, `:failure`, `:revert`, `:patch` | the states the tapped control goes through, and the row the effect row is built on: `press`, `quick`, `slow`, `slow_failure`, `toggle_failure`, `rerender` |
| `lists:` | `true` | a second row, `<name>_120`, on the 120-row screen, built on `press_120` (or `rerender_120`) |
| `taps:` (`add_view`) | `true` | the added view takes the place of the probe's button, so every tap presses it (a drawn control's press, selection or flip); the pressed gate reads its pixels |
| `click_at:` (`add_view`) | two fractions of the width, default `{0.5, 0.5}` | where odd and even taps land on the tapped view: a segmented control alternates two segments so every tap selects; a toggle is clicked on its switch |
| `add_switch_style` | a `UI::ToggleStyle` | every toggle takes the style, the tapped one included; with `:revert`, the failing switch of `toggle_failure` (its error mark and knob slide back are read from the drawn switch); no effect states are read |
| `drive:` | a `Proc(Void*, Int32, Nil)` (`add_view` only) | each tap also acts on the first row's mounted added view, as the person would (row 48 clicks an accordion header, row 80 closes and presents the toast): the proc gets the native view and the tap number inside the tap's main-thread turn, so the frame-cost gates measure what the action adds |
| `hover:` | `true` | the pointer arrives on the tapped control 120 ms before each mouse-down and leaves 60 ms after the mouse-up; adds `hover_first_change_p95_ms` and `hover_missing_taps`. Hover is measured on the tapped control, so a hover effect registers `on: :button` (`:toggle` with `:revert`); an effect meant for a card goes on the button for its row |
| `over_tapped_control:` | `true` (`add_view` only) | the view lies over the tapped button in a `UI::ZStack` instead of joining each row, so every click must pass through it to reach the button (a pass-through overlay); not with `lists:` |

`run_tap_latency_lane.rb` asks the probe for its rows
(`PROBE_LIST_EFFECT_ROWS=1`) and adds them to the run. An effect row takes
its base row's gates, known failures and baseline values; `effect_rows:` in
`thresholds.yml` adds known failures for one row. On top, each effect row
gets:

- `effect_added_p95_ms`: the main-thread time per refresh interval it adds over
  its base row in the same run, at p95, at most 4 ms (`effect_frame_cost.rb`);
  a row may hold this gate as a known failure (`effect_rows:` in
  `thresholds.yml`): it then stays green while it is no worse than the row's
  own `effect_added_p95_ms` in the host's baseline file plus the tolerance,
  and fails past that. The visible-rows scroll rows do (Seth's pick,
  2026-12-01: 4.0 ms stays the target; a hand-written AppKit list adds
  4.9-7.7 ms under the same code);
- `effect_frames_over_refresh`: stretches of main-thread work longer than one
  measured refresh interval (see "The dropped-frame rule"), no more than its
  base row had (none, for `press`); a process pause (see "Process pauses")
  is left out of the stretches. A row may hold it as a known failure the same
  way. The visible-rows scroll rows hold it, with `stall_count` and
  `stall_p95_ms`, at the worst of the drawn-switch runs on each mini, with no
  slack (`known_failure_tolerance:` under the row in `effect_rows:`), so any
  rise fails (Seth's pick, 2026-12-02); every other row keeps them strict;
- `motion_duration_error_ms`: each animation its effects start for a state,
  against the nearest motion token in `web_tokens.css` (durations, each
  spring's settle time within 0.1 %, the Reduce Motion fade), within one
  frame (16.7 ms); only rows whose effect starts a motion;
- with `hover:`, the hover gates above; on `quick`, `busy_min_hold_ms`;
- when the tapped control carries the effect (and on `quick`),
  `effect_state_missing_taps`: every tap must reach the effect as pressed,
  so the press gates cannot pass on AppKit's own pressed look alone.

A registration that cannot run fails when the probe starts: hover on a
control the probe does not tap, `lists:` on a scenario with no 120-row
screen, or `over_tapped_control:` with `lists:`. The motion gate takes the nearest token, since an effect does not
declare which token each motion plays. An effect whose cost comes from
following the pointer every frame (the holographic ticket) keeps its own
frame-cost probe; these rows post one arrival per tap, not a stream of
moves.

**How the probe sees effect states.** SwiftKit sends a control's state to the
effects attached to it (`APSKEffectStateObservers`, StateCarriers.swift):
hover from a tracking area on the control's view, pressed from AppKit's
highlight, focus, disabled and the action phases from the control, and revert
when a switch slides back. The probe installs SwiftKit's state and motion
listeners (`APSKEffectStateAudit`) and marks those of the tapped control. A
posted mouse-moved event does not reach a tracking area, so the probe posts
the enter and exit events AppKit would make, addressed to the effect's
tracking area (its `userInfo` names it).

**Effects from another shard.** The premium shard builds its own probe: a
main file that requires asset_pipeline's `tap_latency_probe_app.cr` (from its
locked `lib/asset_pipeline`), then its own rows file, then calls
`TapLatencyProbe.run`, linked with its Swift package as well as SwiftKit.
`run_tap_latency_lane.rb --probe <its probe> --only <its effect rows>
--effect-thresholds <its thresholds file>` runs those rows and the base rows
they need, against asset_pipeline's `baseline.json` on the same mini; its
thresholds file holds only an `effect_rows:` map of known failures. The
build, from the shard's root, mirrors asset_pipeline's Makefile target:

```
clang -fobjc-arc -c lib/asset_pipeline/spec/native_macos/latency/tap_latency_probe_helper.m -o build/latency/helper.o
MACOSX_DEPLOYMENT_TARGET=26.0 crystal-alpha build spec/latency/premium_probe.cr -o build/latency/probe -Dmacos \
  --link-flags="$PWD/build/latency/helper.o <bridge archive> -Wl,-force_load,<SwiftKit archive> -Wl,-force_load,<its Swift archive>"
```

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

- **Gate: our Mac minis.** `scripts/check_tap_latency_for_open_branches.rb`
  runs as a LaunchAgent in each lane host's logged-in GUI session (plist
  beside it): m4-mini-01 and m4-mini-02. Every 5 minutes it runs `make
  test-latency-macos` for each ready same-repository pull request and each
  head of main or a standalone release branch
  that touches the native UI, posts the commit status `tap-latency (our
  runner)` with the host at the start of its description, and comments both
  tables on the pull request. Each run goes through
  `cluster-pool run --whole-mac --isolate timing` on the mini as several
  short jobs ("Shards", below). No other pool job can run beside one. The build
  and every shard use `--priority merge-gate`, because a merge waits for
  this status: on main, on `release/*` and on every PR that is ready for
  review. The pool then starts them before its normal jobs. After each run the poster reads this Mac's
  `list_of_waiting_tickets` from `cluster-pool capacity --json`. Waiting
  work or an unreadable queue ends the pass between commits. Before a
  retry the poster keeps the claim and tally, releases the Mac and checks
  the queue and head every 30 seconds. After two hours it reports a check
  error if it still cannot resume. It is a status check, not an
  Actions runner, because the repository is public and a self-hosted runner
  would run workflows edited in fork pull requests.
- **The lane host.** m4-mini-02 runs the lanes. It hosts no GitHub Actions
  runners, so a lane there pauses no CI job; on m4-mini-01, which runs the
  ci account's seven runners, lanes paused Drafting Room's specs past their
  time limit (2026-12-06). m4-mini-01's poster leaves every commit
  m4-mini-02 can measure. It takes only a commit that re-records
  `baseline.json` and not `baseline.m4-mini-02.json`, one whose Makefile
  reads only `baseline.json`, or one with no m4-mini-02 baseline at the
  commit or on main. The first line of `~/build/tap-latency-ci/lane_host`
  names another lane host (both hosts' files must agree); `any` lets
  whichever host is free take each commit, as before. **While m4-mini-02
  is down**, write `any` there on m4-mini-01: commits m4-mini-02 would
  measure otherwise wait with no status. Remove it when m4-mini-02 is back.
- **Two hosts, one status.** A host takes a commit only when it has no fresh status: right before the lane it checks the commit
  again, posts a pending `claimed; starting the lane`, waits 20 s, and runs
  the lane only if its claim is the earliest fresh claim since the commit's
  last other status, so two hosts never run one commit. A host that loses
  re-posts any result its claim covered, and only the winner posts an error
  status. A pending status counts as fresh for the pool's whole deadline
  plus 15 minutes. A commit that has only the single-host context
  `tap-latency (m4-mini-01, our runner)` gets that result carried over, with
  no second run. Each host keeps its own pardon history, investigations,
  logs and runs in its own `~/build/tap-latency-ci`, so a row's third pardon
  is refused per host, within that host's last ten runs. Each host names
  itself in the first line of `~/build/tap-latency-ci/host_label` (no file
  means m4-mini-01). A new host's baseline must be on main before its poster
  starts. Until then it runs no lane on a commit without its own copy of
  that file (m4-mini-01 takes those); it still posts the statuses that need
  no lane (native UI unchanged, no lane at the commit, a carried result).
- **Up to three runs, 2 of 3 to fail** (Seth's ruling of 2026-12-05). A
  pull request's head runs the lane up to three times on the host that won
  it, each run in fresh folders, on the same tree and against the same
  baseline. Run 2 starts only when run 1 fails; run 3 only when runs 1 and 2
  disagree on a gate and no gate failed in both. A gate (a `ROW / GATE` crossing not tracked as broken
  on main, or a row's refused pardon) fails the commit only when it failed
  in 2 runs, so a real slowdown, which fails every run, still fails it.
  Every limit, held value and baseline stays the same, and each run counts
  on its own in the pardon history and the investigations. A run that
  breaks ends the series with an error. A head replaced between runs ends
  it with a final neutral status (see "A newer head stops the lane"). The pending status of runs 2 and 3 names the run and the
  results so far; the comment lists each run's crossings and the 2-of-3
  tally, with the last run's tables. Run 1 logs to `logs/<sha>.lane.log`,
  runs 2 and 3 to `logs/<sha>.run2.lane.log` and `.run3.lane.log`.
  Runs of main run once. This replaces pushing a same-tree re-test commit.
  Tests: `/usr/bin/ruby scripts/check_tap_latency_two_of_three_test.rb`.
- **Shards.** The queue takes an isolated Mac back from a job that stayed
  under half its reserved cores for 15 minutes, and the probe uses about
  0.03 of 8. So the poster splits a run into shards of at most 12 minutes,
  one whole-Mac job each, and gives the Mac back between them.
  - **The plan** (`TapLatencyShardPlan`) comes from the commit alone: the
    rows the built probe and `thresholds.yml` give (`run_tap_latency_lane.rb
    --list-rows`) and `row_seconds.json`. Every row is in exactly one shard.
    A shard has 720 s: up to 30 s of waiting for a settled Mac, 30 s for the
    unit tests, the warm-up and the tables, and 660 s for its rows, each
    counted twice so that every row may take its one re-run.
  - **One measurement of each reference row.** The rows effect rows are
    compared with (`press`, `press_120`, `rerender` and others) are in
    shard 1. Later shards read what shard 1 measured (`--reference-dir`), so
    the comparison is the one a single job makes.
  - **Between shards** other jobs use the Mac. A shard first waits until the
    processors were 85% idle for 3 s in a row (30 s at most), and from shard 2
    on runs five discarded taps, so its first row follows a probe run as it
    does within one job.
  - **Work outside the pool** can still start beside a shard (a test suite
    in a shell, say). The lane reads iostat every 5 s and prints how many
    cores other work kept busy during each row, over the busiest 15 s and
    without the probe (`outside_load.rb`). When every crossed gate was
    measured with more than 2 cores in use that way, the verdict is
    `MAC BUSY` (exit code 3) and the shard counts as "not run". The load is
    that of the measurement the gate stands on: the row's re-run when it
    measured the gate, otherwise the first run. For each gate with a re-run
    the lane prints both loads and which run decided, and keeps them in
    `rerun/decisions.jsonl` of the run's output. One gate
    crossed on a quiet Mac is a failure as always, and a shard that passed
    on a busy Mac passed. The poster's log names the five busiest programs
    at the start, every minute and at the end.
  - **One verdict** (`TapLatencyShardResults`). A shard counts when
    cluster-pool's own record says it held the whole Mac to its end and was
    neither canceled nor timed out, its verdict is not `MAC BUSY`, and it measured the plan's rows on the
    run's commit, probe hash, gate files (with the baseline) and host.
    Anything else is "not run": the shard is dispatched again, three times in
    all, and then the status is an error that names the shard and the reason.
    The first complete result of a shard stands. The complete results are
    merged into the output of one job, and only that reaches the pardon
    history, main's record, the 2-of-3 rule and the comment. A probe that
    did not finish ends the run at that shard.
  - **Logs.** `logs/<sha>.lane.log` is the merged run;
    `logs/<sha>.<start of the check>.shard<N>.dispatch<K>.lane.log` is each
    job, so a commit checked twice keeps both, and it ends with
    `poster: isolation: ...`. `state/lane_shards.jsonl` has each dispatch`s
    expected and measured seconds and its isolation.
  - A commit whose lane predates `--list-rows` gets an error status that asks
    for main to be merged into the branch.
  - Tests: `/usr/bin/ruby scripts/check_tap_latency_shards_test.rb`.
- **Which rows a commit runs** (the lane owner's rule, 2026-12-06). A
  commit on main always runs every row, so main's record, the pardon
  history and the investigations stay complete. A pull request head runs
  the core rows (every row of `thresholds.yml` `rows:` that is not
  `reference_only`) plus the effect rows its diff can change, passed to the
  lane as `LATENCY_FLAGS=--only ...`:
  - **every row** when the diff touches the probe app, the probe helper,
    the lane runner or the analysis code (any file of this folder except
    the ones below), the `Makefile` or `scripts/build_native_bridge.rb`;
    or shared rendering code every row depends on: `src/ui/renderers/`,
    `src/ui/native/`, `src/ui/view.cr`, `src/ui/effects/surface_support.cr`,
    `src/ui/effects/control_shapes_bridge.cr`, the SwiftKit package
    (`Package.swift`, `Package.resolved`, `Sources/`), `shard.yml` and
    `shard.lock`, plus every file that every row's Crystal `sources:`
    import (worked out from their `require`s at that commit) and
    `probe_screen_sources:`; or a top-level key of `thresholds.yml` other
    than `rows:` and `effect_rows:`; or a part of `effect_rows.cr` outside
    the rows' entries that no entry names; or a diff the poster cannot list,
    or a commit whose merge base with main it cannot read;
  - **the core rows plus that row** when the diff touches a row's own
    `sources:` (an effect row without a list: the files that define the
    views and effects its entry names), any Crystal file those reach
    through relative `require`s, its entry in `effect_rows.cr`, its
    entry in `thresholds.yml`, or its entry in a baseline file;
  - **no row** for `README.md`, `row_seconds.json` and the `*_test.rb` files here (the hosted
    workflow runs those tests); a diff of only those needs no lane.

  A narrowed status ends with `(core rows + N effect rows)`, and the
  comment names the rows left out. Main never takes such a verdict for its
  own: a commit on main whose only result is a narrowed one is measured on
  every row. Tests: `scripts/check_tap_latency_row_selection_test.rb`.
- **The build is an ordinary pool job; only the measurement holds the
  Mac.** Run 1 of a commit builds the probe and the Pet Tracker app, runs this folder's
  unit-test files and lists the effect rows (`PROBE_LIST_EFFECT_ROWS=1`) and
  every row (`--list-rows`) in
  the lane's sandbox as `cluster-pool run` with 4 cores and no
  `--whole-mac`. The probe is kept in
  `~/build/tap-latency-ci/probes.noindex/<commit>-<toolchain>/` with its
  sha256 (toolchain: the compiler, Swift, clang and macOS build), out of
  every lane's reach, for 14 days. Each shard then runs
  `make -o build/latency-macos/tap_latency_probe test-latency-macos` as the
  whole-Mac job, so make builds nothing there. Every later shard and run
  copies the kept probe back (after checking its hash) into a fresh tree at the same path,
  since the probe names its fixtures by the path it was built at.
- **A newer head stops the lane.** While a pull request's build or lane
  runs, the poster reads the pull request's head every 30 seconds. Once it
  moved, the poster sends TERM to the job's `cluster-pool run`, which stops
  the job's processes and drops its lease (the whole-Mac one included),
  kills the lane's process groups after 30 seconds, and posts a final
  neutral status for the replaced commit: success, described `Superseded by
  a newer head (<sha>); the lane was stopped, no verdict for this commit`,
  so the required check reaches an end. Such a status never counts as a
  result: a commit that is a head again is measured. Main is never stopped.
- **Cached verdicts.** Each verdict is kept in `state/verdict_cache.json`
  under its commit, the probe's sha256, the row set, the toolchain and the
  machine class (model, chip, cores, memory), so a pull request head's
  verdict on fewer rows never stands in for main's full verdict.
- **Week report.** Each measured run is recorded in `state/lane_runs.jsonl`,
  each verdict in `state/lane_verdicts.jsonl`, and each effect gate that
  first fails on main (an effect regression a pull request head skipped) in
  `state/effect_regressions_on_main.jsonl` and the status log.
  `/usr/bin/ruby check_tap_latency_for_open_branches.rb --week-report` (in
  `~/build/tap-latency-ci`, `--report-days N` for another span) prints
  lane-hours per day, the 2-of-3 failure rate with every row and with the
  narrowed rows, and the effect regressions first seen on main.
- **Owner of a failing main lane: the asset_pipeline lane** (the session
  that owns this folder and the poster). A main run that fails, and every
  effect regression first seen on main, goes to it to fix or to re-baseline
  under the investigation procedure above.
- **Queue order.** Main goes first, followed by standalone `release/*`
  branches in name order, ready release PRs, then other ready PRs. Within
  each PR group, `lane-priority` goes first, then the highest number. Each
  branch contributes only its current Git ref. A draft on a release branch
  also keeps that branch out of the standalone list. The poster refreshes
  the list after each lane when continuing the pass. If the refresh fails,
  it keeps the previous list and verifies PR heads before claiming them.
- **Timing comparisons.** Manual runs of the hosted workflow retain the
  numeric `rows.txt` files in `tap-latency-events` for seven days. Replaying
  these events lets two runners score the same clicks and display ticks.
  The lane wakes when each probe exits. The warm-up, tap spacing, settle
  check, final observation window and repeat counts stay the same.
- **A baseline per host.** m4-mini-01 gates against `baseline.json`; every
  other host gates against `baseline.<host>.json` beside it, recorded on that
  host with `make record-latency-baseline-macos
  LATENCY_BASELINE=spec/native_macos/latency/baseline.<host>.json` (worst of
  three runs, the same limits and tolerances). A commit without its own copy
  of that file is measured against main's copy. A commit that edits
  `baseline.json` but not `baseline.<host>.json` re-baselines m4-mini-01
  only and is left to m4-mini-01; re-record every host's file to let any
  host take it. The comment's tables start with the baseline used.
  A pending status under the old context counts as a run in progress, so
  deploy the new poster to every host before the old one starts another run.
- **What branch code can reach.** The lane runs the branch's own Makefile,
  Ruby and probe in the console session (the display link needs it). The
  poster holds only a fine-grained token limited to this repository (the
  four permissions below), in `~/build/tap-latency-ci/secrets/github_token`
  (mode 600). It calls the GitHub API from its own Ruby, so the token stays
  in its memory and never reaches a child process's arguments or
  environment, where another process of the same user could read it. The git
  repository is a bare clone in `~/build/tap-latency-ci/repo`, and git runs
  with hooks, fsmonitor and credential helpers off; each run gets a fresh
  tree of the commit, with no `.git`. Every run gets its own folders (the
  tree, the output, a temp folder and a build cache that starts empty) under
  `~/build/tap-latency-ci/lanes.noindex/<run id>` (Spotlight skips any
  folder whose name ends in `.noindex`, so the build is not indexed during
  the measurement) and its own profile that allows writes to those only; when the run ends its output moves out of reach and
  the folders and profile are removed. A process a run leaves behind keeps a
  profile whose folders are gone, so it cannot write the next run.
  The lane runs in a child with a minimal environment under
  `sandbox-exec`. The profile, written by the poster from main, denies:
  - every file write outside `/dev` and the lane's own folders (the fresh
    tree, the run output, a temp folder and private Crystal, clang,
    SwiftPM and gem caches, all under `~/build/tap-latency-ci`) and the per-user
    TemporaryItems folder Foundation uses for atomic writes, so the lane
    cannot replace a tool in `/opt/homebrew/bin` or plant anything another
    program runs later;
  - every read in the home folder outside those folders;
  - every preferences write (cfprefsd writes `~/Library/Preferences` for the
    caller, and some apps run commands from their preferences) and every
    preferences read outside the global and Apple domains;
  - launching programs through LaunchServices (`open`) or Apple events,
    which would run them outside the sandbox;
  - connections to any Unix socket except DNS, which covers the ssh and gpg
    agents;
  - keychain lookups and the pasteboard;
  - signals to any process outside the lane's own sandbox (the poster, the
    quiet-Mac guardian, other users' processes through sudo).

  Before and after every run, the poster also stops and kills every process
  still running in the lane sandbox (found with `sandbox_check`), so what a
  branch leaves behind does not load the CPU during the next measurement.
  A lane run gets a deadline (an hour, or the pool's wait and limit plus ten
  minutes); past it the run is killed and the status is error.

  Each pass first proves the sandbox and refuses to run otherwise. It makes
  a canary file in the home folder and beside the token, a listening canary
  socket, and checks that a sandboxed read of either file, a read of the
  token, the `gh` login or the ssh keys, a write into the repository,
  `~/.cache`, `/private/tmp`, the per-user cache folder, `/Users/Shared`,
  `/opt/homebrew/bin`, `/usr/local/bin`, `/Applications`, another run's
  folders or the kept output, a preferences
  write, an `open` of a canary app, a connection to the canary socket,
  `ssh-add -l` against every agent socket, a lookup of a canary keychain
  item, a signal to a process outside the sandbox and `sudo -u ci` all fail, and that the sweep kills a canary process the sandbox
  leaves running.
  The check passes `SWIFT_BUILD_FLAGS` with `--disable-sandbox
  --disable-keychain` (macOS does not nest sandboxes) and SwiftPM's cache,
  config and security paths in the private cache. A status is success only
  when the lane exits 0 and prints its PASS line; a run with no verdict line
  is an error. A branch that edits the lane folder or the Makefile gets the
  verdict marked and a warning in its comment.
- **A quiet Mac.** Outside work on the mini gave single 40-124 ms
  main-thread stalls in random rows, in which the probe did no work: the
  GitHub Actions jobs of the `ci` user (headless Chrome, compilers) and the
  aerial wallpaper. From the moment cluster-pool grants a lane until it
  ends, the poster pauses (SIGSTOP) every process a `Runner.Worker` of the
  `ci` user started, and this user's wallpaper extension, and pauses jobs
  that start during the lane too. The runner's Listener and Worker keep
  running, so GitHub keeps the job; a paused job only takes longer, and
  the pause counts toward its `timeout-minutes`. Everything is resumed
  (SIGCONT) when the lane ends, fails or passes its deadline.
  - The pids and the run go to `state/quiet_pause.json` before any is
    paused. Each lane run starts a guardian (outside the pass's process
    group, and out of the sandbox's signal reach) that waits for the pass
    lock and then resumes whatever is on record, so a pass that dies, even
    by SIGKILL, leaves nothing paused. Once the lane's whole deadline plus ten
    minutes has passed since the pause began, the guardian resumes its
    run's pause even while the pass still holds the lock. The next pass
    also resumes any record at its start.
  - Runners are found by their processes, so moving a runner to another
    Mac needs no change.
  - **Runners whose jobs measure wall-clock time** (a 60-minute soak, a
    timing run) are listed, one folder name under `actions-runner/` per
    line, in `~/build/tap-latency-ci/unpausable_runners` (`#` starts a
    comment). Their jobs are never paused, and while one of their jobs
    runs, the host starts no lane: it logs `waiting:` once per pass and
    leaves the commit to the other host or a later pass. On m4-mini-01 the
    file lists `AgentC-Consulting-amber_game_kit_premium-1`, whose soaks
    a pause turned from 60 minutes into 3 hours (2026-12-02).
  - The poster signals `ci` processes through `sudo -n -u ci /bin/kill`;
    the narrowest sudoers rule is `agentc ALL=(ci) NOPASSWD: /bin/kill`.
  - Every gate and limit is unchanged. Each lane log ends with a
    `poster: paused N process(es)` line.
- **The token's permissions.** A fine-grained token for
  `amberframework/asset_pipeline` only, with exactly these permissions (every
  call the status check makes is listed; git fetches the public repository
  without credentials):

  | Permission | Why | API calls |
  |---|---|---|
  | Commit statuses: Read and write | read whether a commit already has this check's status, read the hosts' claims, and post it | `GET /repos/{repo}/commits/{sha}/status`, `GET /repos/{repo}/commits/{sha}/statuses`, `POST /repos/{repo}/statuses/{sha}` |
  | Pull requests: Read and write | list open pull requests and their changed files, and comment the tables (the issue-comments endpoint accepts Pull requests write) | `GET /repos/{repo}/pulls`, `GET /repos/{repo}/pulls/{n}/files`, `POST /repos/{repo}/issues/{n}/comments` |
  | Contents: Read-only | find the head of main, the recent main commits and the files changed since the last reported one | `GET /repos/{repo}/commits/main`, `GET /repos/{repo}/commits?sha=main`, `GET /repos/{repo}/compare/{base}...{head}` |
  | Metadata: Read-only | required by GitHub for every fine-grained token | none directly |

  Everything else, Issues included, stays at No access.
- **Install** (as the logged-in user of the mini, from a commit on main):
  write the token to `~/build/tap-latency-ci/secrets/github_token` with mode
  600; copy the script to `~/build/tap-latency-ci/` and the plist to
  `~/Library/LaunchAgents/`; then
  `launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/consulting.agentc.tap-latency-check.plist`.
- **Report: GitHub's hosted runner.** `.github/workflows/tap-latency-macos.yml`
  builds and runs the lane on `macos-26` with `--report-only`. Its timing
  does not hold steady (two runs of one commit: the rebuild row's pressed
  time was 1.5 s and 26 s at p50, against 1.9 ms on the mini), so it proves
  the lane builds and runs, and never gates on timing. It runs only at
  release time (tags, release/** branches, manual runs) until our own macOS
  test VMs take over.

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

## Pet Tracker

The core row `pet_tracker` runs the built Mac sample on the desktop with the
same `film.sh profile` display link as the paired recording. Use
`make test-latency-macos LATENCY_FLAGS="--only pet_tracker"` on a logged-in
Apple silicon Mac. The build job prepares the app alongside the probe.

In CI the row is in one shard of a run, planned at the 41.3 s its lane logs
show (`row_seconds.json`). The poster keeps the built app beside the probe
(`PetTracker.app`, `pet.sha256`) and copies it into every shard's fresh
checkout after checking the hash over its files. An app that is missing or
changed is built again with the probe. The app's hash is part of the verdict
cache key. The load of other work is read beside this row as beside any
other, and a story that does not finish fails the run as
`FAIL (probe did not finish)`. The row takes no pardon re-run.

A poster from before this row keeps the probe only. Its first shard after a
build still has the app. In any other shard, `make test-latency-macos` builds
the app from the shard's own checkout before the lane starts, and only when
`LATENCY_FLAGS` names `pet_tracker` or has no `--only`. That took about 75 s
on m4-mini-02, inside the shard's 12 minutes. Each such run then measures its
own build of the same source.


The row checks every event from ready through theme, including the edits
inside Add Pip. The profile writes display ticks, run-loop passes and actual
action dispatch times. The median tick gap sets the exact work budget in
nanoseconds. The display gap budget rounds that refresh up to the next
whole millisecond (12 ms at 85 Hz). Each event must sustain 58 fps or more.
A pass or display gap spanning an input boundary counts on both sides.
The gate includes delayed commits and checks the expected page at each cue.
Missing, late or out-of-order actions, incomplete traces, and dispatches
without a matching pass fail the row. This row uses absolute budgets and
does not require a synthetic baseline or a second simulator in CI.
