# Phase 10C.0 — Root Makefile for the asset_pipeline shard repo.
#
# Targets:
#   test-web       — runs the default web spec lane with `$(CRYSTAL)`
#                    (default crystal-alpha; the CI jobs that check stock
#                    Crystal pass CRYSTAL=crystal).
#   test-macos     — runs the macOS native spec lane with `acrystal -Dmacos`,
#                    linking the bridge archive and the SwiftKit archive that
#                    scripts/build_native_bridge.rb builds. The frameworks
#                    come from the `@[Link]` annotations on the bridge `lib`
#                    blocks, so no framework list is passed.
#                    It first runs check-objc-msgsend-bindings, before the
#                    bridge build and the spec compile.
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
#   test-latency-web — runs the web latency lane (spec/web_latency/): pins and
#                    verifies Chrome for Testing, drives the control lifecycle
#                    catalog page over the repo's CDP harness, and exits
#                    nonzero when a gate in spec/web_latency/thresholds.yml
#                    is crossed.
#   test-swift-motion — builds AssetPipelineSwiftKit (with the generated
#                    Tokens/AssetPipelineMotion.swift) for the macOS and iOS
#                    Simulator slices.
#   test-latency-ios / test-latency-android — placeholders; see
#                    spec/native_macos/latency/README.md.
#   dependencies   — installs Mica and Beryl into lib/ from shard.lock with
#                    `$(SHARDS) install --frozen` (default shards-alpha). Every
#                    target that compiles Crystal depends on it.
#   test-all       — runs `test-web` + `test-macos`.
#   lint           — runs Phase 10A.0a's convention-rule runner
#                    (`scripts/lint_conventions.cr`), after
#                    check-objc-msgsend-bindings.
#   check-objc-msgsend-bindings — fails if a Crystal file under src/ or
#                    spec/ binds objc_msgSend outside
#                    spec/native_macos/support/objc_rect_message.cr
#                    (Crystal binds a C symbol once per program).
#
# Bridge archive lifecycle:
#   `make test-macos` depends on build/native/macos/link_flags, which
#   scripts/build_native_bridge.rb writes together with
#   build/native/macos/libasset_pipeline_bridge.a (every objc_bridge*.m
#   source, the collection bridge objc_bridge_collections.m among them, plus
#   swiftkit_bridge.m and app_host.m) and libAssetPipelineSwiftKit.a.
#   build/ is .gitignored; never check the archives in.

CRYSTAL       ?= crystal-alpha
ACRYSTAL      ?= acrystal
SHARDS        ?= shards-alpha

# Mica and Beryl, installed from shard.lock. The stamp lives in lib/, so
# deleting lib/ installs them again, and so does a change to shard.yml or
# shard.lock. --frozen installs exactly the locked commits; shards-alpha also
# checks each checksum. Minecart refuses a file in lib/ that shard.lock does not
# pin, so the old stamp is removed before a reinstall (a dependency bump).
LOCKED_SHARDS_STAMP := lib/.shards-installed

$(LOCKED_SHARDS_STAMP): shard.yml shard.lock
	rm -f $@
	$(SHARDS) install --frozen
	touch $@

dependencies: $(LOCKED_SHARDS_STAMP)

# The bundled libgc.a of agent-crystal 1.22.3-incremental-6 targets macOS 26.0.
MACOS_MINIMUM ?= 26.0

NATIVE_BUILD      := build/native/macos
NATIVE_LINK_FLAGS := $(NATIVE_BUILD)/link_flags
NATIVE_SOURCES    := $(wildcard src/ui/native/objc_bridge*.m) \
                     src/ui/native/objc_bridge_internal.h \
                     src/ui/native/swiftkit_bridge.m \
                     src/ui/native/app_host.m \
                     $(wildcard swift/AssetPipelineSwiftKit/Sources/*/*.swift) \
                     $(wildcard swift/AssetPipelineSwiftKit/Sources/*/*/*.swift) \
                     swift/AssetPipelineSwiftKit/Package.swift

# Extra `swift build` flags for the SwiftKit archive. The tap-latency status
# check passes --disable-sandbox --disable-keychain: it already runs the
# build inside its own sandbox, which denies keychain lookups, and macOS does
# not nest sandboxes, so SwiftPM's manifest sandbox would fail.
SWIFT_BUILD_FLAGS ?=

.PHONY: dependencies check-objc-msgsend-bindings test-web test-macos test-ios test-android test-all lint clean-bridges \
	test-latency-macos record-latency-baseline-macos test-latency-ios test-latency-android \
	test-latency-web test-latency-web-surfaces test-swift-motion

test-web: $(LOCKED_SHARDS_STAMP)
	$(CRYSTAL) spec spec/web/ spec/pet_tracker/

# The spec runner resizes the default execution context to CRYSTAL_WORKERS
# when that is set (cluster-pool sets it to the job's cores). AppKit needs the
# main fiber on the main thread, which UI::MainThread guarantees only while
# the default context has one scheduler, so the lane runs without it.
test-macos: check-objc-msgsend-bindings $(LOCKED_SHARDS_STAMP) $(NATIVE_LINK_FLAGS)
	env -u CRYSTAL_WORKERS MACOSX_DEPLOYMENT_TARGET=$(MACOS_MINIMUM) $(ACRYSTAL) spec spec/native_macos/ -Dmacos \
		--link-flags="$$(cat $(NATIVE_LINK_FLAGS))"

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
LATENCY_PET := $(LATENCY_BUILD_DIR)/pet/PetTracker.app/Contents/MacOS/PetTracker
$(LATENCY_PET): $(LOCKED_SHARDS_STAMP) $(NATIVE_SOURCES) $(shell find samples/pet_tracker samples/cross_platform/fonts src/ui -type f) src/ui.cr scripts/build_native_bridge.rb
	bash samples/pet_tracker/build.sh mac "$(abspath $(LATENCY_BUILD_DIR))/pet"

LATENCY_OUT        ?= $(LATENCY_BUILD_DIR)/runs/$(shell date -u +%Y%m%dT%H%M%SZ)
LATENCY_BASELINE   ?= $(LATENCY_DIR)/baseline.json
LATENCY_FLAGS      ?=

$(LATENCY_HELPER_OBJ): $(LATENCY_DIR)/tap_latency_probe_helper.m
	mkdir -p $(LATENCY_BUILD_DIR)
	clang -c $< -o $@ -fobjc-arc -mmacosx-version-min=$(MACOS_MINIMUM)

$(LATENCY_PROBE): $(LOCKED_SHARDS_STAMP) $(LATENCY_PET) $(wildcard $(LATENCY_DIR)/*.cr) $(LATENCY_HELPER_OBJ) $(NATIVE_LINK_FLAGS) $(shell find src/ui -name "*.cr")
	MACOSX_DEPLOYMENT_TARGET=$(MACOS_MINIMUM) $(LATENCY_CRYSTAL) build $(LATENCY_DIR)/tap_latency_probe.cr -o $@ -Dmacos \
		--link-flags="$(abspath $(LATENCY_HELPER_OBJ)) $$(cat $(NATIVE_LINK_FLAGS))"

# A poster predating the app cache restores only the probe and uses -o to
# skip its prerequisites. A run that measures pet_tracker (named by --only,
# or no --only at all) then builds the missing app from its own checkout. A
# shard without that row builds nothing.
LATENCY_MEASURES_PET = $(if $(findstring --only,$(LATENCY_FLAGS)),$(findstring pet_tracker,$(LATENCY_FLAGS)),pet_tracker)

test-latency-macos: $(LATENCY_PROBE) $(if $(LATENCY_MEASURES_PET),$(if $(wildcard $(LATENCY_PET)),,$(LATENCY_PET)))
	/usr/bin/ruby $(LATENCY_DIR)/pet_tracker_latency_test.rb
	/usr/bin/ruby $(LATENCY_DIR)/tap_latency_analysis_test.rb
	/usr/bin/ruby $(LATENCY_DIR)/effect_rows_test.rb
	LATENCY_CRYSTAL=$(LATENCY_CRYSTAL) /usr/bin/ruby $(LATENCY_DIR)/run_tap_latency_lane.rb \
		--probe $(LATENCY_PROBE) --pet-tracker $(LATENCY_PET) --out $(LATENCY_OUT) --baseline $(LATENCY_BASELINE) $(LATENCY_FLAGS)

record-latency-baseline-macos: $(LATENCY_PROBE)
	LATENCY_CRYSTAL=$(LATENCY_CRYSTAL) /usr/bin/ruby $(LATENCY_DIR)/run_tap_latency_lane.rb \
		--probe $(LATENCY_PROBE) --out $(LATENCY_OUT) --baseline $(LATENCY_BASELINE) --record-baseline

# --- Web latency lane --------------------------------------------------
WEB_LATENCY_FLAGS ?=

test-latency-web: $(LOCKED_SHARDS_STAMP)
	LATENCY_CRYSTAL=$(LATENCY_CRYSTAL) /usr/bin/ruby spec/web_latency/run_web_latency_lane.rb $(WEB_LATENCY_FLAGS)

# The surfaces catalog pages (BUILD_PLAN C5): per-frame main-thread time, fade
# timing and Reduce Motion, gated by spec/web_latency/surfaces_thresholds.yml.
test-latency-web-surfaces: $(LOCKED_SHARDS_STAMP)
	LATENCY_CRYSTAL=$(LATENCY_CRYSTAL) /usr/bin/ruby spec/web_latency/run_surfaces_pages_lane.rb $(WEB_LATENCY_FLAGS)

# --- Swift motion tokens -----------------------------------------------
SWIFTKIT_DIR := swift/AssetPipelineSwiftKit

test-swift-motion:
	cd $(SWIFTKIT_DIR) && swift build -c release --product AssetPipelineSwiftKit $(SWIFT_BUILD_FLAGS)
	cd $(SWIFTKIT_DIR) && swift build -c release --product AssetPipelineSwiftKit $(SWIFT_BUILD_FLAGS) \
		--triple arm64-apple-ios16.0-simulator --sdk "$$(xcrun --sdk iphonesimulator --show-sdk-path)"

test-latency-ios:
	@echo "[test-latency-ios] not built yet; see $(LATENCY_DIR)/README.md (iOS Simulator lane)."
	@exit 2

test-latency-android:
	@echo "[test-latency-android] not built yet; see $(LATENCY_DIR)/README.md (Android emulator lane)."
	@exit 2

test-all: test-web test-macos
	@echo "[test-all] web + macOS lanes complete."
	@echo "[test-all] iOS / Android lanes: see native-compile-matrix.md"

lint: check-objc-msgsend-bindings $(LOCKED_SHARDS_STAMP)
	$(CRYSTAL) run scripts/lint_conventions.cr

check-objc-msgsend-bindings:
	$(CRYSTAL) run scripts/check_objc_msgsend_bindings.cr

$(NATIVE_LINK_FLAGS): $(NATIVE_SOURCES) scripts/build_native_bridge.rb
	mkdir -p $(NATIVE_BUILD)
	/usr/bin/ruby scripts/build_native_bridge.rb --platform macos \
		--minimum-os $(MACOS_MINIMUM) --output $(NATIVE_BUILD) --swiftkit \
		$(if $(SWIFT_BUILD_FLAGS),--swift-build-flags "$(SWIFT_BUILD_FLAGS)") > $@.tmp
	mv $@.tmp $@

clean-bridges:
	rm -rf build/native/macos
