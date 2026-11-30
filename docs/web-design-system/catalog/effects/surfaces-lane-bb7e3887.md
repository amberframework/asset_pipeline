# Tap-latency lane at bb7e3887 on m4-mini-01: surfaces excerpt

Lines copied from the lane log (make test-latency-macos) by
`scripts/write_surfaces_measured.rb`: the four surfaces effect rows on the
40-row and 120-row screens, the plain press row's known failures,
every failed gate, the pardons and the verdict.

| Row | Gate | Limit | Measured | Baseline | Allowed while known | Status |
|---|---|---|---|---|---|---|
| press | first_mount_ms | <= 50.0 | 82.1 | 81.2 | <= 102 | KNOWN FAIL |
| toggle_failure | click wait before AppKit dispatches it, mean (ms, vs baseline) | <= 3.7 | 6.0 | 1.7 | <= 3.7 | FAIL |
| effect_08_frosted_material | taps that reached the handler | >= 40 | 40 | n/a |  | PASS |
| effect_08_frosted_material | pressed look committed within 16 ms of the click (% of taps) | >= 100 | 100 | n/a |  | PASS |
| effect_08_frosted_material | pressed look committed after the click, p95 (ms) | <= 16.0 | 4.7 | n/a |  | PASS |
| effect_08_frosted_material | action start after mouse-up, p95 (ms) | <= 16.0 | 1.8 | n/a |  | PASS |
| effect_08_frosted_material | taps whose pressed look never appeared | <= 0 | 0 | n/a |  | PASS |
| effect_08_frosted_material | pressed look after AppKit dispatched the click, p95 (ms, vs baseline) | <= 7.7 | 4.1 | 4.7 | <= 7.7 | PASS |
| effect_08_frosted_material | action start after AppKit dispatched mouse-up, p95 (ms, vs baseline) | <= 4.3 | 0.6 | 1.3 | <= 4.3 | PASS |
| effect_08_frosted_material | click wait before AppKit dispatches it, p50 (ms, vs baseline) | <= 5.6 | 0.4 | 1.6 | <= 5.6 | PASS |
| effect_08_frosted_material | click wait before AppKit dispatches it, mean (ms, vs baseline) | <= 3.5 | 0.5 | 1.5 | <= 3.5 | PASS |
| effect_08_frosted_material | main-thread stalls over 16 ms | <= 0 | 0 | n/a |  | PASS |
| effect_08_frosted_material | main-thread stall length, p95 (ms) | <= 16.0 | 0.0 | n/a |  | PASS |
| effect_08_frosted_material | collection pause, p95 (ms) | <= 16.0 | 0.0 | n/a |  | PASS |
| effect_08_frosted_material | first_mount_ms | <= 50.0 | 96.6 | 81.2 | <= 102 | KNOWN FAIL |
| effect_08_frosted_material_120 | taps that reached the handler | >= 40 | 40 | n/a |  | PASS |
| effect_08_frosted_material_120 | pressed look committed within 16 ms of the click (% of taps) | >= 100 | 100 | n/a |  | PASS |
| effect_08_frosted_material_120 | pressed look committed after the click, p95 (ms) | <= 16.0 | 4.8 | n/a |  | PASS |
| effect_08_frosted_material_120 | action start after mouse-up, p95 (ms) | <= 16.0 | 2.4 | n/a |  | PASS |
| effect_08_frosted_material_120 | taps whose pressed look never appeared | <= 0 | 0 | n/a |  | PASS |
| effect_08_frosted_material_120 | pressed look after AppKit dispatched the click, p95 (ms, vs baseline) | <= 6.5 | 4.1 | 3.5 | <= 6.5 | PASS |
| effect_08_frosted_material_120 | action start after AppKit dispatched mouse-up, p95 (ms, vs baseline) | <= 3.8 | 0.6 | 0.8 | <= 3.8 | PASS |
| effect_08_frosted_material_120 | click wait before AppKit dispatches it, p50 (ms, vs baseline) | <= 5.2 | 0.4 | 1.2 | <= 5.2 | PASS |
| effect_08_frosted_material_120 | click wait before AppKit dispatches it, mean (ms, vs baseline) | <= 3.2 | 0.5 | 1.2 | <= 3.2 | PASS |
| effect_08_frosted_material_120 | main-thread stalls over 16 ms | <= 0 | 0 | n/a |  | PASS |
| effect_08_frosted_material_120 | main-thread stall length, p95 (ms) | <= 16.0 | 0.0 | n/a |  | PASS |
| effect_08_frosted_material_120 | collection pause, p95 (ms) | <= 16.0 | 0.0 | n/a |  | PASS |
| effect_14_squircle_corners | taps that reached the handler | >= 40 | 40 | n/a |  | PASS |
| effect_14_squircle_corners | pressed look committed within 16 ms of the click (% of taps) | >= 100 | 100 | n/a |  | PASS |
| effect_14_squircle_corners | pressed look committed after the click, p95 (ms) | <= 16.0 | 4.6 | n/a |  | PASS |
| effect_14_squircle_corners | action start after mouse-up, p95 (ms) | <= 16.0 | 1.6 | n/a |  | PASS |
| effect_14_squircle_corners | taps whose pressed look never appeared | <= 0 | 0 | n/a |  | PASS |
| effect_14_squircle_corners | pressed look after AppKit dispatched the click, p95 (ms, vs baseline) | <= 7.7 | 4.1 | 4.7 | <= 7.7 | PASS |
| effect_14_squircle_corners | action start after AppKit dispatched mouse-up, p95 (ms, vs baseline) | <= 4.3 | 0.6 | 1.3 | <= 4.3 | PASS |
| effect_14_squircle_corners | click wait before AppKit dispatches it, p50 (ms, vs baseline) | <= 5.6 | 0.4 | 1.6 | <= 5.6 | PASS |
| effect_14_squircle_corners | click wait before AppKit dispatches it, mean (ms, vs baseline) | <= 3.5 | 0.4 | 1.5 | <= 3.5 | PASS |
| effect_14_squircle_corners | main-thread stalls over 16 ms | <= 0 | 0 | n/a |  | PASS |
| effect_14_squircle_corners | main-thread stall length, p95 (ms) | <= 16.0 | 0.0 | n/a |  | PASS |
| effect_14_squircle_corners | collection pause, p95 (ms) | <= 16.0 | 0.0 | n/a |  | PASS |
| effect_14_squircle_corners | first_mount_ms | <= 50.0 | 85.4 | 81.2 | <= 102 | KNOWN FAIL |
| effect_14_squircle_corners_120 | taps that reached the handler | >= 40 | 40 | n/a |  | PASS |
| effect_14_squircle_corners_120 | pressed look committed within 16 ms of the click (% of taps) | >= 100 | 100 | n/a |  | PASS |
| effect_14_squircle_corners_120 | pressed look committed after the click, p95 (ms) | <= 16.0 | 4.6 | n/a |  | PASS |
| effect_14_squircle_corners_120 | action start after mouse-up, p95 (ms) | <= 16.0 | 1.7 | n/a |  | PASS |
| effect_14_squircle_corners_120 | taps whose pressed look never appeared | <= 0 | 0 | n/a |  | PASS |
| effect_14_squircle_corners_120 | pressed look after AppKit dispatched the click, p95 (ms, vs baseline) | <= 6.5 | 4.1 | 3.5 | <= 6.5 | PASS |
| effect_14_squircle_corners_120 | action start after AppKit dispatched mouse-up, p95 (ms, vs baseline) | <= 3.8 | 0.7 | 0.8 | <= 3.8 | PASS |
| effect_14_squircle_corners_120 | click wait before AppKit dispatches it, p50 (ms, vs baseline) | <= 5.2 | 0.4 | 1.2 | <= 5.2 | PASS |
| effect_14_squircle_corners_120 | click wait before AppKit dispatches it, mean (ms, vs baseline) | <= 3.2 | 0.5 | 1.2 | <= 3.2 | PASS |
| effect_14_squircle_corners_120 | main-thread stalls over 16 ms | <= 0 | 0 | n/a |  | PASS |
| effect_14_squircle_corners_120 | main-thread stall length, p95 (ms) | <= 16.0 | 0.0 | n/a |  | PASS |
| effect_14_squircle_corners_120 | collection pause, p95 (ms) | <= 16.0 | 0.0 | n/a |  | PASS |
| effect_43_background_patterns | taps that reached the handler | >= 40 | 40 | n/a |  | PASS |
| effect_43_background_patterns | pressed look committed within 16 ms of the click (% of taps) | >= 100 | 100 | n/a |  | PASS |
| effect_43_background_patterns | pressed look committed after the click, p95 (ms) | <= 16.0 | 4.6 | n/a |  | PASS |
| effect_43_background_patterns | action start after mouse-up, p95 (ms) | <= 16.0 | 1.6 | n/a |  | PASS |
| effect_43_background_patterns | taps whose pressed look never appeared | <= 0 | 0 | n/a |  | PASS |
| effect_43_background_patterns | pressed look after AppKit dispatched the click, p95 (ms, vs baseline) | <= 7.7 | 4.0 | 4.7 | <= 7.7 | PASS |
| effect_43_background_patterns | action start after AppKit dispatched mouse-up, p95 (ms, vs baseline) | <= 4.3 | 0.6 | 1.3 | <= 4.3 | PASS |
| effect_43_background_patterns | click wait before AppKit dispatches it, p50 (ms, vs baseline) | <= 5.6 | 0.3 | 1.6 | <= 5.6 | PASS |
| effect_43_background_patterns | click wait before AppKit dispatches it, mean (ms, vs baseline) | <= 3.5 | 0.4 | 1.5 | <= 3.5 | PASS |
| effect_43_background_patterns | main-thread stalls over 16 ms | <= 0 | 0 | n/a |  | PASS |
| effect_43_background_patterns | main-thread stall length, p95 (ms) | <= 16.0 | 0.0 | n/a |  | PASS |
| effect_43_background_patterns | collection pause, p95 (ms) | <= 16.0 | 0.0 | n/a |  | PASS |
| effect_43_background_patterns | first_mount_ms | <= 50.0 | 94.6 | 81.2 | <= 102 | KNOWN FAIL |
| effect_43_background_patterns_120 | taps that reached the handler | >= 40 | 40 | n/a |  | PASS |
| effect_43_background_patterns_120 | pressed look committed within 16 ms of the click (% of taps) | >= 100 | 100 | n/a |  | PASS |
| effect_43_background_patterns_120 | pressed look committed after the click, p95 (ms) | <= 16.0 | 5.0 | n/a |  | PASS |
| effect_43_background_patterns_120 | action start after mouse-up, p95 (ms) | <= 16.0 | 1.8 | n/a |  | PASS |
| effect_43_background_patterns_120 | taps whose pressed look never appeared | <= 0 | 0 | n/a |  | PASS |
| effect_43_background_patterns_120 | pressed look after AppKit dispatched the click, p95 (ms, vs baseline) | <= 6.5 | 4.3 | 3.5 | <= 6.5 | PASS |
| effect_43_background_patterns_120 | action start after AppKit dispatched mouse-up, p95 (ms, vs baseline) | <= 3.8 | 0.7 | 0.8 | <= 3.8 | PASS |
| effect_43_background_patterns_120 | click wait before AppKit dispatches it, p50 (ms, vs baseline) | <= 5.2 | 0.4 | 1.2 | <= 5.2 | PASS |
| effect_43_background_patterns_120 | click wait before AppKit dispatches it, mean (ms, vs baseline) | <= 3.2 | 0.5 | 1.2 | <= 3.2 | PASS |
| effect_43_background_patterns_120 | main-thread stalls over 16 ms | <= 0 | 0 | n/a |  | PASS |
| effect_43_background_patterns_120 | main-thread stall length, p95 (ms) | <= 16.0 | 0.0 | n/a |  | PASS |
| effect_43_background_patterns_120 | collection pause, p95 (ms) | <= 16.0 | 0.0 | n/a |  | PASS |
| effect_45_face_crop_avatar | taps that reached the handler | >= 40 | 40 | n/a |  | PASS |
| effect_45_face_crop_avatar | pressed look committed within 16 ms of the click (% of taps) | >= 100 | 100 | n/a |  | PASS |
| effect_45_face_crop_avatar | pressed look committed after the click, p95 (ms) | <= 16.0 | 4.6 | n/a |  | PASS |
| effect_45_face_crop_avatar | action start after mouse-up, p95 (ms) | <= 16.0 | 1.2 | n/a |  | PASS |
| effect_45_face_crop_avatar | taps whose pressed look never appeared | <= 0 | 0 | n/a |  | PASS |
| effect_45_face_crop_avatar | pressed look after AppKit dispatched the click, p95 (ms, vs baseline) | <= 7.7 | 4.0 | 4.7 | <= 7.7 | PASS |
| effect_45_face_crop_avatar | action start after AppKit dispatched mouse-up, p95 (ms, vs baseline) | <= 4.3 | 0.6 | 1.3 | <= 4.3 | PASS |
| effect_45_face_crop_avatar | click wait before AppKit dispatches it, p50 (ms, vs baseline) | <= 5.6 | 0.4 | 1.6 | <= 5.6 | PASS |
| effect_45_face_crop_avatar | click wait before AppKit dispatches it, mean (ms, vs baseline) | <= 3.5 | 0.4 | 1.5 | <= 3.5 | PASS |
| effect_45_face_crop_avatar | main-thread stalls over 16 ms | <= 0 | 0 | n/a |  | PASS |
| effect_45_face_crop_avatar | main-thread stall length, p95 (ms) | <= 16.0 | 0.0 | n/a |  | PASS |
| effect_45_face_crop_avatar | collection pause, p95 (ms) | <= 16.0 | 0.0 | n/a |  | PASS |
| effect_45_face_crop_avatar | first_mount_ms | <= 50.0 | 97.5 | 81.2 | <= 102 | KNOWN FAIL |
| effect_45_face_crop_avatar_120 | taps that reached the handler | >= 40 | 40 | n/a |  | PASS |
| effect_45_face_crop_avatar_120 | pressed look committed within 16 ms of the click (% of taps) | >= 100 | 100 | n/a |  | PASS |
| effect_45_face_crop_avatar_120 | pressed look committed after the click, p95 (ms) | <= 16.0 | 4.8 | n/a |  | PASS |
| effect_45_face_crop_avatar_120 | action start after mouse-up, p95 (ms) | <= 16.0 | 2.2 | n/a |  | PASS |
| effect_45_face_crop_avatar_120 | taps whose pressed look never appeared | <= 0 | 0 | n/a |  | PASS |
| effect_45_face_crop_avatar_120 | pressed look after AppKit dispatched the click, p95 (ms, vs baseline) | <= 6.5 | 4.0 | 3.5 | <= 6.5 | PASS |
| effect_45_face_crop_avatar_120 | action start after AppKit dispatched mouse-up, p95 (ms, vs baseline) | <= 3.8 | 0.7 | 0.8 | <= 3.8 | PASS |
| effect_45_face_crop_avatar_120 | click wait before AppKit dispatches it, p50 (ms, vs baseline) | <= 5.2 | 0.4 | 1.2 | <= 5.2 | PASS |
| effect_45_face_crop_avatar_120 | click wait before AppKit dispatches it, mean (ms, vs baseline) | <= 3.2 | 0.5 | 1.2 | <= 3.2 | PASS |
| effect_45_face_crop_avatar_120 | main-thread stalls over 16 ms | <= 0 | 0 | n/a |  | PASS |
| effect_45_face_crop_avatar_120 | main-thread stall length, p95 (ms) | <= 16.0 | 0.0 | n/a |  | PASS |
| effect_45_face_crop_avatar_120 | collection pause, p95 (ms) | <= 16.0 | 0.0 | n/a |  | PASS |
| effect_08_frosted_material | main-thread time the effect adds per frame over its baseline row, p95 (ms) | <= 4.0 | -0.7 | n/a |  | PASS |
| effect_08_frosted_material | frames with more than 16 ms of main-thread work | <= 0 | 0 | n/a |  | PASS |
| effect_08_frosted_material_120 | main-thread time the effect adds per frame over its baseline row, p95 (ms) | <= 4.0 | -0.3 | n/a |  | PASS |
| effect_08_frosted_material_120 | frames with more than 16 ms of main-thread work | <= 0 | 0 | n/a |  | PASS |
| effect_14_squircle_corners | main-thread time the effect adds per frame over its baseline row, p95 (ms) | <= 4.0 | -0.8 | n/a |  | PASS |
| effect_14_squircle_corners | frames with more than 16 ms of main-thread work | <= 0 | 0 | n/a |  | PASS |
| effect_14_squircle_corners_120 | main-thread time the effect adds per frame over its baseline row, p95 (ms) | <= 4.0 | -0.4 | n/a |  | PASS |
| effect_14_squircle_corners_120 | frames with more than 16 ms of main-thread work | <= 0 | 0 | n/a |  | PASS |
| effect_43_background_patterns | main-thread time the effect adds per frame over its baseline row, p95 (ms) | <= 4.0 | -1.0 | n/a |  | PASS |
| effect_43_background_patterns | frames with more than 16 ms of main-thread work | <= 0 | 0 | n/a |  | PASS |
| effect_43_background_patterns_120 | main-thread time the effect adds per frame over its baseline row, p95 (ms) | <= 4.0 | -0.3 | n/a |  | PASS |
| effect_43_background_patterns_120 | frames with more than 16 ms of main-thread work | <= 0 | 0 | n/a |  | PASS |
| effect_45_face_crop_avatar | main-thread time the effect adds per frame over its baseline row, p95 (ms) | <= 4.0 | -0.8 | n/a |  | PASS |
| effect_45_face_crop_avatar | frames with more than 16 ms of main-thread work | <= 0 | 0 | n/a |  | PASS |
| effect_45_face_crop_avatar_120 | main-thread time the effect adds per frame over its baseline row, p95 (ms) | <= 4.0 | -0.2 | n/a |  | PASS |
| effect_45_face_crop_avatar_120 | frames with more than 16 ms of main-thread work | <= 0 | 0 | n/a |  | PASS |

```
pardoned: double_tap / stall_count: 1 in the first run, one event over; 0 in the re-run
pardoned: double_tap / stall_p95_ms: 73.6 in the first run, one event over; 0.0 in the re-run
gate crossed: toggle_failure / input_queue_mean_ms: measured 6.0, slower than the baseline 1.7 (allowed <= 3.7)
tap-latency lane: FAIL (1 of 385 gates crossed; 2 single-event misses pardoned after a re-run)
cluster-pool: tap-latency bb7e3887 (bb7e3887236b-10018461472e5834) failed on m4-mini-01 in 958.0s; used 0.07 of 8 cores, 0.42 of 4.0 GB RAM, 0.0 of 3.0 GB storage
```
