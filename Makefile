# Phase 10C.0 — Root Makefile for the asset_pipeline shard repo.
#
# Targets:
#   test-web       — runs the default web spec lane with plain `crystal`.
#   test-macos     — runs the macOS native spec lane with `acrystal -Dmacos`
#                    + ObjC bridge + AppKit/ApplicationServices framework
#                    link flags. Requires the macOS SwiftKit static lib
#                    (built via `swift build -c release`).
#   test-ios       — placeholder; see docs/initiative-cross-platform-ui/native-compile-matrix.md
#                    Currently `attempted-blocked` on cross-compiled libgc.
#                    Implementation deferred to Phase 10D / native runner phase.
#   test-android   — placeholder; see native-compile-matrix.md.
#                    Currently `attempted-blocked` on Crystal stdlib host-only.
#                    Implementation deferred to Phase 10D / native runner phase.
#   test-latency-macos — builds the tap-latency probe and runs the macOS
#                    tap-latency lane (spec/native_macos/latency/): prints the
#                    measurements table and exits nonzero when a gate in
#                    thresholds.yml is crossed. Needs a logged-in GUI session.
#   record-latency-baseline-macos — reruns the lane and rewrites baseline.json.
#   test-latency-ios / test-latency-android — placeholders; see
#                    spec/native_macos/latency/README.md.
#   test-all       — runs `test-web` + `test-macos`.
#   lint           — runs Phase 10A.0a's convention-rule runner
#                    (`scripts/lint_conventions.cr`).
#
# Bridge object file lifecycle:
#   `make test-macos` depends on `src/ui/native/objc_bridge.o`
#   (`$(AP_BRIDGE_OBJ)`) and `src/ui/native/swiftkit_bridge.o`
#   (`$(SK_BRIDGE_OBJ)`). Both are compiled with `-fno-objc-arc`
#   (the bridges manage their own memory). The `.o` files are .gitignored
#   build artifacts — never check them in.

CRYSTAL       ?= crystal
ACRYSTAL      ?= acrystal

AP_BRIDGE_OBJ := src/ui/native/objc_bridge.o
AP_BRIDGE_SRC := src/ui/native/objc_bridge.m
SK_BRIDGE_OBJ := src/ui/native/swiftkit_bridge.o
SK_BRIDGE_SRC := src/ui/native/swiftkit_bridge.m

SWIFTKIT_DIR  := swift/AssetPipelineSwiftKit
SWIFTKIT_LIB  := $(SWIFTKIT_DIR)/.build/release/libAssetPipelineSwiftKit.a
# Extra `swift build` flags. The tap-latency status check passes
# --disable-sandbox --disable-keychain: it already runs the build inside its
# own sandbox, which denies keychain lookups, and macOS does not nest
# sandboxes, so SwiftPM's manifest sandbox would fail.
SWIFT_BUILD_FLAGS ?=

MACOS_FRAMEWORKS := \
	-framework AppKit -framework Foundation \
	-framework SwiftUI -framework Combine \
	-framework ApplicationServices -framework CoreFoundation \
	-framework CoreGraphics -framework ImageIO -framework QuartzCore \
	-framework UserNotifications \
	-framework WebKit -framework MapKit -framework CoreLocation \
	-framework AVKit -framework AVFoundation \
	-lobjc

MACOS_LINK_FLAGS := \
	$(abspath $(AP_BRIDGE_OBJ)) $(abspath $(SK_BRIDGE_OBJ)) \
	-Wl,-force_load,$(abspath $(SWIFTKIT_LIB)) \
	$(MACOS_FRAMEWORKS) \
	-Wl,-rpath,/usr/lib/swift

.PHONY: test-web test-macos test-ios test-android test-all lint clean-bridges \
	test-latency-macos record-latency-baseline-macos test-latency-ios test-latency-android

test-web:
	$(CRYSTAL) spec spec/web/

test-macos: $(AP_BRIDGE_OBJ) $(SK_BRIDGE_OBJ) $(SWIFTKIT_LIB)
	$(ACRYSTAL) spec spec/native_macos/ -Dmacos \
		--link-flags="$(MACOS_LINK_FLAGS)"

test-ios:
	@echo "[test-ios] iOS spec lane is attempted-blocked."
	@echo "[test-ios] See docs/initiative-cross-platform-ui/native-compile-matrix.md"
	@echo "[test-ios] First actionable error: cross-compiled libgc missing."
	@echo "[test-ios] Existing iOS path (libcascade.a + Xcode) is at"
	@echo "[test-ios]   samples/initiative-cross-platform-ui-demo/ios/build_crystal_lib.sh"

test-android:
	@echo "[test-android] Android spec lane is attempted-blocked."
	@echo "[test-android] See docs/initiative-cross-platform-ui/native-compile-matrix.md"
	@echo "[test-android] First actionable error: Crystal stdlib host-only"
	@echo "[test-android]   (require \"c/sys/epoll\" only ships on Linux Crystal builds)."
	@echo "[test-android] Needs Linux-targeted Crystal compiler + Android NDK."

# --- Tap-latency lane (macOS) -------------------------------------------
# The probe is a standalone AppKit program, not a spec; it is built here and
# run once per row of spec/native_macos/latency/thresholds.yml.
LATENCY_CRYSTAL    ?= crystal-alpha
LATENCY_DIR        := spec/native_macos/latency
LATENCY_BUILD_DIR  := build/latency-macos
LATENCY_HELPER_OBJ := $(LATENCY_BUILD_DIR)/tap_latency_probe_helper.o
LATENCY_PROBE      := $(LATENCY_BUILD_DIR)/tap_latency_probe
LATENCY_OUT        ?= $(LATENCY_BUILD_DIR)/runs/$(shell date -u +%Y%m%dT%H%M%SZ)
LATENCY_BASELINE   ?= $(LATENCY_DIR)/baseline.json
LATENCY_FLAGS      ?=

$(LATENCY_HELPER_OBJ): $(LATENCY_DIR)/tap_latency_probe_helper.m
	mkdir -p $(LATENCY_BUILD_DIR)
	clang -c $< -o $@ -fobjc-arc

$(LATENCY_PROBE): $(LATENCY_DIR)/tap_latency_probe.cr $(LATENCY_HELPER_OBJ) $(AP_BRIDGE_OBJ) $(SK_BRIDGE_OBJ) $(SWIFTKIT_LIB) $(shell find src/ui -name "*.cr")
	$(LATENCY_CRYSTAL) build $(LATENCY_DIR)/tap_latency_probe.cr -o $@ -Dmacos \
		--link-flags="$(abspath $(LATENCY_HELPER_OBJ)) $(MACOS_LINK_FLAGS)"

test-latency-macos: $(LATENCY_PROBE)
	LATENCY_CRYSTAL=$(LATENCY_CRYSTAL) /usr/bin/ruby $(LATENCY_DIR)/run_tap_latency_lane.rb \
		--probe $(LATENCY_PROBE) --out $(LATENCY_OUT) --baseline $(LATENCY_BASELINE) $(LATENCY_FLAGS)

record-latency-baseline-macos: $(LATENCY_PROBE)
	LATENCY_CRYSTAL=$(LATENCY_CRYSTAL) /usr/bin/ruby $(LATENCY_DIR)/run_tap_latency_lane.rb \
		--probe $(LATENCY_PROBE) --out $(LATENCY_OUT) --baseline $(LATENCY_BASELINE) --record-baseline

test-latency-ios:
	@echo "[test-latency-ios] not built yet; see $(LATENCY_DIR)/README.md (iOS Simulator lane)."
	@exit 2

test-latency-android:
	@echo "[test-latency-android] not built yet; see $(LATENCY_DIR)/README.md (Android emulator lane)."
	@exit 2

test-all: test-web test-macos
	@echo "[test-all] web + macOS lanes complete."
	@echo "[test-all] iOS / Android lanes: see native-compile-matrix.md"

lint:
	$(CRYSTAL) run scripts/lint_conventions.cr

$(AP_BRIDGE_OBJ): $(AP_BRIDGE_SRC)
	clang -c $(AP_BRIDGE_SRC) -o $(AP_BRIDGE_OBJ) -fno-objc-arc

$(SK_BRIDGE_OBJ): $(SK_BRIDGE_SRC)
	clang -c $(SK_BRIDGE_SRC) -o $(SK_BRIDGE_OBJ) -fno-objc-arc

$(SWIFTKIT_LIB): $(wildcard $(SWIFTKIT_DIR)/Sources/AssetPipelineSwiftKit/*.swift) \
                 $(wildcard $(SWIFTKIT_DIR)/Sources/AssetPipelineSwiftKit/**/*.swift) \
                 $(SWIFTKIT_DIR)/Package.swift
	swift build -c release --package-path $(SWIFTKIT_DIR) $(SWIFT_BUILD_FLAGS)

clean-bridges:
	rm -f $(AP_BRIDGE_OBJ) $(SK_BRIDGE_OBJ)
