ROOT := ../..
KIT := $(ROOT)/swift/AssetPipelineSwiftKit/Sources/AssetPipelineSwiftKit
PIPELINE := $(ROOT)/src/ui/design_tokens/dist/AssetPipelineTokens.swift \
            $(KIT)/Surfaces/CornerShape.swift $(KIT)/Facades/APSKBrandProminentButtonStyle.swift
SCREEN := $(PIPELINE) $(wildcard Shared/*.swift)
APP := $(SCREEN) TrailPack.swift LaunchMode.swift Capture.swift
OUT := $(ROOT)/build/trail-pack
BUNDLE := $(OUT)/TrailPack.app
BINARY := $(BUNDLE)/Contents/MacOS/TrailPack
SWIFTC := xcrun --sdk macosx swiftc -target arm64-apple-macosx14.0 -j 1 -parse-as-library -warnings-as-errors -module-cache-path $(OUT)/modules

# The executable becomes usable only after signing and verification succeed.
.DELETE_ON_ERROR:
.PHONY: build run spec capture ios-check
build: $(BINARY)

$(BINARY): $(APP) Makefile Info.plist
	mkdir -p $(BUNDLE)/Contents/MacOS
	cp Info.plist $(BUNDLE)/Contents/
	$(SWIFTC) $(APP) -o $@
	codesign --force --sign - $(BUNDLE)
	codesign --verify --strict $(BUNDLE)

run: build
	open $(BUNDLE)

spec:
	mkdir -p $(OUT)
	$(SWIFTC) Shared/Pack.swift LaunchMode.swift Tests/PackSpec.swift -o $(OUT)/PackSpec
	$(OUT)/PackSpec
	$(SWIFTC) $(SCREEN) Tests/TrailViewSpec.swift -o $(OUT)/TrailViewSpec
	$(OUT)/TrailViewSpec

capture: build
	$(BINARY) --capture $(OUT)/screens

ios-check:
	mkdir -p $(OUT)
	xcrun --sdk iphonesimulator swiftc -j 1 -parse-as-library -warnings-as-errors \
	  -target arm64-apple-ios17.0-simulator -module-cache-path $(OUT)/ios-modules -typecheck $(APP)
