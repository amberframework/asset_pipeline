# Phase 10C.0 — Root Makefile for the asset_pipeline shard repo.
#
# Targets:
#   test-web       — runs the default web spec lane with plain `crystal`.
#   test-macos     — runs the macOS native spec lane with `acrystal -Dmacos`,
#                    linking the bridge archive and the SwiftKit archive that
#                    scripts/build_native_bridge.rb builds. The frameworks
#                    come from the `@[Link]` annotations on the bridge `lib`
#                    blocks, so no framework list is passed.
#   test-ios       — placeholder; see docs/initiative-cross-platform-ui/native-compile-matrix.md
#                    Currently `attempted-blocked` on cross-compiled libgc.
#                    Implementation deferred to Phase 10D / native runner phase.
#   test-android   — placeholder; see native-compile-matrix.md.
#                    Currently `attempted-blocked` on Crystal stdlib host-only.
#                    Implementation deferred to Phase 10D / native runner phase.
#   test-all       — runs `test-web` + `test-macos`.
#   lint           — runs Phase 10A.0a's convention-rule runner
#                    (`scripts/lint_conventions.cr`).
#
# Bridge archive lifecycle:
#   `make test-macos` depends on build/native/macos/link_flags, which
#   scripts/build_native_bridge.rb writes together with
#   build/native/macos/libasset_pipeline_bridge.a (every objc_bridge*.m
#   source plus swiftkit_bridge.m) and libAssetPipelineSwiftKit.a.
#   build/ is .gitignored; never check the archives in.

CRYSTAL       ?= crystal
ACRYSTAL      ?= acrystal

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

.PHONY: test-web test-macos test-ios test-android test-all lint clean-bridges

test-web:
	$(CRYSTAL) spec spec/web/

test-macos: $(NATIVE_LINK_FLAGS)
	MACOSX_DEPLOYMENT_TARGET=$(MACOS_MINIMUM) $(ACRYSTAL) spec spec/native_macos/ -Dmacos \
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

test-all: test-web test-macos
	@echo "[test-all] web + macOS lanes complete."
	@echo "[test-all] iOS / Android lanes: see native-compile-matrix.md"

lint:
	$(CRYSTAL) run scripts/lint_conventions.cr

$(NATIVE_LINK_FLAGS): $(NATIVE_SOURCES) scripts/build_native_bridge.rb
	mkdir -p $(NATIVE_BUILD)
	/usr/bin/ruby scripts/build_native_bridge.rb --platform macos \
		--minimum-os $(MACOS_MINIMUM) --output $(NATIVE_BUILD) --swiftkit > $@.tmp
	mv $@.tmp $@

clean-bridges:
	rm -rf build/native/macos
