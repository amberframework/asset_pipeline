# Trail Pack

Which item is missing for the Pine Ridge hike? Switch on **Water bottle**, choose **Review trip**, then **Edit list**. Uncheck any item to see review become unavailable. **Restart demo** on the review screen restores the original three items. Each window starts a fresh, in-memory trip.

## Build on Apple silicon

Use the Apple Swift toolchain with the macOS SDK (tested with Swift 6.3.3). The macOS 14+ app builds directly from this checkout. The targets use the system SDK and in-tree sources only. From this directory run

```sh
make build       # ad hoc signed ../../build/trail-pack/TrailPack.app
make spec        # checklist, launch arguments and offscreen button and layout tests
make capture     # run that binary offscreen, write six PNGs to ../../build/trail-pack/screens
make ios-check   # arm64 iOS 17 simulator SDK type-check
sh Tests/SigningRetry.sh  # fail signing and verification separately, then retry each build
```

For an interactive session, use `make run`. The view spec checks **Review trip** at three and four items, triggers it and **Edit list** through SwiftUI, then confirms removing Water disables review again. It measures the artwork and review tools at 699, 700 and 701 points, then triggers the SwiftUI **Restart demo** button at each width. The spec and capture use ordered-out AppKit windows. Capture exercises the one off switch via `NSSwitch.performClick`, checks that the pack is complete, then drives review and edit through the model. Inactive-window controls may appear gray. The compact capture is a resized Mac window. The iOS check requires an installed simulator SDK and verifies source compatibility only.

## How the two builds share code

The public build combines the Crystal-generated Apple color, spacing and radius tokens with AssetPipelineSwiftKit’s corner shape and Mac button style. SwiftUI supplies the system switches, progress indicator, window and scrolling. The layout stacks below 700 points. The illustration draws locally with Canvas.

Both builds compile `Shared/` unchanged. `Pack.swift` owns item membership and the review rule. `TrailView.swift` owns both screens. Its presentation receives a read-only snapshot for the edition label, trip artwork and optional review tools. The open entry point picks `OpenTrail`. A separate private target can supply its own presentation, such as a route that tracks packing progress and a reusable kit action. Those extensions are proposals. This sample contains the complete open build and needs no additional modules or credentials.
