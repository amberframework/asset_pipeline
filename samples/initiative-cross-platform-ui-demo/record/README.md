# Record the native check screens

On a Mac with an iPhone 17 simulator runtime and FFmpeg on PATH, build CascadeDemo for the simulator and install the repository's locked dependencies. Run from the repository root.

```sh
demo=samples/initiative-cross-platform-ui-demo
out=$(mktemp -d "$TMPDIR/film.XXXXXX")
bash "$demo/record/build-mac.sh" "$out"
bash "$demo/record/record.sh" "$out/movie" /path/to/CascadeDemo.app "$out/videos"
```

The manual Native recording workflow builds both hosts and uploads `demo-movies`. The recorder uses an isolated simulator. It sends SIGINT only to its own simctl recording and deletes only the device it created.

The Mac prepares the native trees before starting the clock. The simulator removes its caption on the out point to timestamp the end of a static last scene. FFmpeg samples the variable-rate video at 30 Hz before cutting the three seconds of pre-roll.

Both apps consume the same six entries from Story.swift. They show sign-in, dashboard and detail, switch to dark at 15 seconds, then show settings and platform controls. This is a recording test. It drives scene mounts directly and does not type credentials or submit a booking. The final Workshop story depends on its screens and live state.

The Mac encoder captures a 900 × 640 AppKit content view into timestamped H.264 frames. The private window stays offscreen so it never captures other apps. Window materials can appear flat. The simulator records its own display. The app-generated captions are part of each track. FFmpeg removes pre-roll, scales the tracks to a shared height and joins them without changing playback speed. The script checks all six transitions against their shared start time and validates the duration of each video. Inspect the six frame PNGs for clipping, wrong appearances or an empty host before sharing any recording.

### Compare presentation times

The app logs measure when each host requests a scene. `alignment.py` also measures when the displayed picture changes. It compares the content area at 30 samples per second with the stable views on both sides of each change. This check is specific to the five distinct transitions in this script.

For the paired video only, trim a single leading interval from the later track. Keep the original frame timestamps relative to the cut. Do not change speed or make intermediate edits. Refuse a missing change, an offset over one second or a remaining difference over nine samples (300 ms). The solo videos stay intact. The paired duration check accounts for the one trim. Run `python3 -B alignment_test.py` from this directory for the boundaries.
