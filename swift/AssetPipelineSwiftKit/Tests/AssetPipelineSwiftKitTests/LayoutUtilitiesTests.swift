// The layout utilities' native side (BUILD_PLAN wave C2): the aspect-ratio
// constraint, pass-through hit testing on the macOS overlay stack, and the
// async image loader's URLSessionTask priority.

import XCTest
@testable import AssetPipelineSwiftKit
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

final class LayoutUtilitiesTests: XCTestCase {
    func testAspectRatioIsOneReplaceableConstraint() {
        let view = APSKPlatformView()
        APSKLayout.setAspectRatio(16.0 / 9.0, on: view)
        APSKLayout.setAspectRatio(4.0 / 3.0, on: view)
        let ratios = view.constraints.filter { $0.identifier == APSKLayout.aspectRatioConstraintIdentifier && $0.isActive }
        XCTAssertEqual(ratios.count, 1)
        XCTAssertEqual(Double(ratios[0].multiplier), 4.0 / 3.0, accuracy: 0.0001)
        XCTAssertEqual(ratios[0].priority.rawValue, 999)
        XCTAssertFalse(view.translatesAutoresizingMaskIntoConstraints)
    }

    func testAspectRatioHoldsUnderLayout() {
        let container = APSKPlatformView(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
        let media = APSKPlatformView()
        container.addSubview(media)
        APSKLayout.setAspectRatio(16.0 / 9.0, on: media)
        NSLayoutConstraint.activate([
            media.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            media.topAnchor.constraint(equalTo: container.topAnchor),
            media.widthAnchor.constraint(equalToConstant: 320),
        ])
        #if canImport(UIKit)
        container.layoutIfNeeded()
        #else
        container.layoutSubtreeIfNeeded()
        #endif
        XCTAssertEqual(media.frame.height, 180, accuracy: 0.5)
    }

    func testPassThroughMarkRoundTrips() {
        let view = APSKPlatformView()
        XCTAssertFalse(APSKLayout.passesHitsThrough(view))
        APSKLayout.setPassesHitsThrough(true, on: view)
        XCTAssertTrue(APSKLayout.passesHitsThrough(view))
        #if canImport(UIKit)
        XCTAssertFalse(view.isUserInteractionEnabled)
        #endif
        APSKLayout.setPassesHitsThrough(false, on: view)
        XCTAssertFalse(APSKLayout.passesHitsThrough(view))
        #if canImport(UIKit)
        XCTAssertTrue(view.isUserInteractionEnabled)
        #endif
    }

    #if canImport(AppKit) && !canImport(UIKit)
    /// A stack holding a control and an overlay over the control's center.
    private func makeOverlayStack() -> (stack: APSKOverlayStackView, control: NSView, overlay: NSView) {
        let stack = APSKOverlayStackView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
        let control = NSView()
        let overlay = NSView()
        stack.addSubview(control)
        stack.addSubview(overlay)
        // The control fills the stack (marked, as a `UI::VStack` is); the overlay
        // is 100 x 50, centered.
        APSKOverlayLayout.setFills(true, on: control)
        NSLayoutConstraint.activate([
            overlay.widthAnchor.constraint(equalToConstant: 100),
            overlay.heightAnchor.constraint(equalToConstant: 50),
        ])
        stack.layoutSubtreeIfNeeded()
        return (stack, control, overlay)
    }

    func testOverlayStackTakesTheFrontChildByDefault() {
        let made = makeOverlayStack()
        XCTAssertTrue(made.stack.hitTest(NSPoint(x: 100, y: 50)) === made.overlay)
    }

    func testOverlayStackSkipsAPassThroughChild() {
        let made = makeOverlayStack()
        APSKLayout.setPassesHitsThrough(true, on: made.overlay)
        XCTAssertTrue(made.stack.hitTest(NSPoint(x: 100, y: 50)) === made.control)
        XCTAssertTrue(made.stack.hitTest(NSPoint(x: 10, y: 10)) === made.control)
        XCTAssertNil(made.stack.hitTest(NSPoint(x: 300, y: 50)))
    }

    func testOverlayStackSkipsEverythingInsideAPassThroughChild() {
        let made = makeOverlayStack()
        let badge = NSView(frame: NSRect(x: 10, y: 10, width: 20, height: 20))
        badge.translatesAutoresizingMaskIntoConstraints = true
        made.overlay.addSubview(badge)
        APSKLayout.setPassesHitsThrough(true, on: made.overlay)
        XCTAssertTrue(made.stack.hitTest(NSPoint(x: 70, y: 45)) === made.control)
    }

    func testOverlayStackInsideASuperviewUsesTheSuperviewsCoordinates() {
        let window = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        let made = makeOverlayStack()
        window.addSubview(made.stack)
        made.stack.frame = NSRect(x: 100, y: 100, width: 200, height: 100)
        made.stack.layoutSubtreeIfNeeded()
        APSKLayout.setPassesHitsThrough(true, on: made.overlay)
        XCTAssertTrue(window.hitTest(NSPoint(x: 200, y: 150)) === made.control)
        XCTAssertTrue(window.hitTest(NSPoint(x: 20, y: 20)) === window)
    }

    func testMakeOverlayStackReturnsTheOverlayStackClass() {
        let pointer = apskLayoutMakeOverlayStack(APSKOverlayAlignment.top.rawValue)
        let view = Unmanaged<NSView>.fromOpaque(pointer).takeRetainedValue()
        XCTAssertEqual((view as? APSKOverlayStackView)?.alignment, .top)
    }

    func testOverlayStackCentersAChildAtItsNaturalSizeAndFillsAMarkedOne() {
        let stack = APSKOverlayStackView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
        let label = NSTextField(labelWithString: "Centered")
        let backdrop = NSView()
        stack.addSubview(backdrop)
        stack.addSubview(label)
        APSKOverlayLayout.setFills(true, on: backdrop)
        stack.layoutSubtreeIfNeeded()
        XCTAssertEqual(backdrop.frame, stack.bounds)
        XCTAssertEqual(label.frame.midX, 100, accuracy: 1)
        XCTAssertEqual(label.frame.midY, 50, accuracy: 1)
        XCTAssertLessThan(label.frame.width, 200)
    }

    /// A `UI::VStack` backdrop: an `NSStackView`, which hugs its content,
    /// still fills the stack once it is marked (`UI::View#fills_overlay?`).
    func testOverlayStackFillsAMarkedStackViewThatHugsItsContent() {
        let stack = APSKOverlayStackView(frame: NSRect(x: 0, y: 0, width: 300, height: 120))
        let backdrop = NSStackView(views: [NSTextField(labelWithString: "Backdrop")])
        backdrop.orientation = .vertical
        let empty = NSStackView()
        stack.addSubview(backdrop)
        stack.addSubview(empty)
        APSKOverlayLayout.setFills(true, on: backdrop)
        APSKOverlayLayout.setFills(true, on: empty)
        stack.layoutSubtreeIfNeeded()
        XCTAssertEqual(backdrop.frame, stack.bounds)
        XCTAssertEqual(empty.frame, stack.bounds)
    }

    /// A `Fill` stack pinned at 160 x 36 (priority 999, as the renderer pins
    /// it) keeps that size around a hosted button and stretches the backdrop.
    func testFillStackKeepsItsPinnedSizeAroundAHostedButton() {
        let host = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
        let stack = APSKOverlayStackView()
        stack.alignment = .fill
        stack.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(stack)
        let width = stack.widthAnchor.constraint(equalToConstant: 160)
        let height = stack.heightAnchor.constraint(equalToConstant: 36)
        width.priority = NSLayoutConstraint.Priority(999)
        height.priority = NSLayoutConstraint.Priority(999)
        NSLayoutConstraint.activate([
            width, height,
            stack.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            stack.topAnchor.constraint(equalTo: host.topAnchor),
        ])
        let button = ButtonFacade.makeButton(label: "Buy now", overrides: ButtonOverrides(), actionToken: 0)
        let glow = NSStackView()
        stack.addSubview(button)
        stack.addSubview(glow)
        host.layoutSubtreeIfNeeded()
        XCTAssertEqual(stack.frame.width, 160, accuracy: 0.5)
        XCTAssertEqual(stack.frame.height, 36, accuracy: 0.5)
        XCTAssertEqual(glow.frame, stack.bounds)
        XCTAssertEqual(button.frame.midX, 80, accuracy: 1)
        XCTAssertEqual(button.frame.midY, 18, accuracy: 1)
    }

    /// Marking a child before it joins a stack places it when it is added.
    func testFillMarkSetBeforeTheChildJoinsTheStackIsHonored() {
        let stack = APSKOverlayStackView(frame: NSRect(x: 0, y: 0, width: 120, height: 80))
        let backdrop = NSView()
        APSKOverlayLayout.setFills(true, on: backdrop)
        stack.addSubview(backdrop)
        stack.layoutSubtreeIfNeeded()
        XCTAssertEqual(backdrop.frame, stack.bounds)
        XCTAssertTrue(APSKOverlayLayout.fills(backdrop))
        APSKOverlayLayout.setFills(false, on: backdrop)
        XCTAssertFalse(APSKOverlayLayout.fills(backdrop))
    }
    #endif

    #if canImport(UIKit)
    func testUIKitOverlayStackCentersALabelAndFillsAMarkedStackView() {
        let stack = APSKOverlayStackView(frame: CGRect(x: 0, y: 0, width: 300, height: 120))
        let backdrop = UIStackView(arrangedSubviews: [UILabel()])
        let label = UILabel()
        label.text = "Centered"
        stack.addSubview(backdrop)
        stack.addSubview(label)
        APSKOverlayLayout.setFills(true, on: backdrop)
        stack.layoutIfNeeded()
        XCTAssertEqual(backdrop.frame, stack.bounds)
        XCTAssertEqual(label.frame.midX, 150, accuracy: 1)
        XCTAssertEqual(label.frame.midY, 60, accuracy: 1)
        XCTAssertLessThan(label.frame.width, 300)
    }

    func testUIKitFillStackKeepsItsPinnedSizeAroundAHostedButton() {
        let host = UIView(frame: CGRect(x: 0, y: 0, width: 400, height: 200))
        let stack = APSKOverlayStackView()
        stack.alignment = .fill
        stack.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(stack)
        let width = stack.widthAnchor.constraint(equalToConstant: 160)
        let height = stack.heightAnchor.constraint(equalToConstant: 36)
        width.priority = UILayoutPriority(999)
        height.priority = UILayoutPriority(999)
        NSLayoutConstraint.activate([
            width, height,
            stack.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            stack.topAnchor.constraint(equalTo: host.topAnchor),
        ])
        let button = ButtonFacade.makeButton(label: "Buy now", overrides: ButtonOverrides(), actionToken: 0)
        let glow = UIStackView()
        stack.addSubview(button)
        stack.addSubview(glow)
        host.layoutIfNeeded()
        XCTAssertEqual(stack.frame.width, 160, accuracy: 0.5)
        XCTAssertEqual(stack.frame.height, 36, accuracy: 0.5)
        XCTAssertEqual(glow.frame, stack.bounds)
    }

    func testUIKitPassThroughTurnsOffUserInteractionSoTheTapReachesTheButton() {
        let stack = APSKOverlayStackView(frame: CGRect(x: 0, y: 0, width: 200, height: 100))
        let control = UIButton(type: .system)
        let overlay = UIView()
        stack.addSubview(control)
        stack.addSubview(overlay)
        APSKOverlayLayout.setFills(true, on: control)
        APSKOverlayLayout.setFills(true, on: overlay)
        stack.layoutIfNeeded()
        XCTAssertTrue(stack.hitTest(CGPoint(x: 100, y: 50), with: nil) === overlay)
        APSKLayout.setPassesHitsThrough(true, on: overlay)
        XCTAssertFalse(overlay.isUserInteractionEnabled)
        XCTAssertTrue(stack.hitTest(CGPoint(x: 100, y: 50), with: nil) === control)
    }
    #endif

    func testAsyncImageLoaderSetsThePriorityAndLoadsTheImage() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("apsk-layout-test-\(UUID().uuidString).png")
        try Self.onePixelPNG.write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        #if canImport(UIKit)
        let imageView = UIImageView()
        #else
        let imageView = NSImageView()
        #endif
        let load = APSKAsyncImageLoader.load(url, into: imageView, priority: URLSessionTask.highPriority)

        let loaded = expectation(description: "image set on the main queue")
        func poll() {
            if imageView.image != nil { loaded.fulfill(); return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.02, execute: poll)
        }
        poll()
        wait(for: [loaded], timeout: 15)
        XCTAssertEqual(load.taskPriority, URLSessionTask.highPriority)
    }

    /// The session task is made and started on the loader's task queue (the
    /// first use of `URLSession` sets up the networking stack), after the
    /// main-queue turn that asked for it, so a screen's loads never run
    /// beside its mount.
    func testAsyncImageLoaderStartsTheTaskOffTheMainThreadAfterThisTurn() throws {
        let url = try Self.temporaryFile(Self.onePixelPNG, extension: "png")
        defer { try? FileManager.default.removeItem(at: url) }
        let imageView = Self.makeImageView()
        let load = APSKAsyncImageLoader.load(url, into: imageView, priority: URLSessionTask.lowPriority)
        XCTAssertNil(load.taskPriority, "the task was started in the turn that asked for it")
        waitUntilFinished(load)
        XCTAssertEqual(load.taskStartedOnMainThread, false)
        XCTAssertEqual(load.taskPriority, URLSessionTask.lowPriority)
        XCTAssertNotNil(imageView.image)
    }

    /// A load replaced in the turn that asked for it never makes its task.
    func testAsyncImageLoadReplacedBeforeItStartsMakesNoTask() throws {
        let first = try Self.temporaryFile(Self.onePixelPNG, extension: "png")
        let second = try Self.temporaryFile(Self.onePixelPNG, extension: "png")
        defer {
            try? FileManager.default.removeItem(at: first)
            try? FileManager.default.removeItem(at: second)
        }
        let imageView = Self.makeImageView()
        let replaced = APSKAsyncImageLoader.load(first, into: imageView, priority: URLSessionTask.lowPriority)
        let latest = APSKAsyncImageLoader.load(second, into: imageView, priority: URLSessionTask.lowPriority)
        waitUntilFinished(replaced)
        waitUntilFinished(latest)
        XCTAssertNil(replaced.taskPriority, "the replaced load made a task")
        XCTAssertEqual(latest.taskPriority, URLSessionTask.lowPriority)
        XCTAssertNotNil(imageView.image)
    }

    /// A finished load drops its task, so the view it stays attached to (as
    /// its latest load) does not keep the task and its response alive.
    func testAsyncImageLoadDropsItsTaskWhenItFinishes() throws {
        let url = try Self.temporaryFile(Self.onePixelPNG, extension: "png")
        defer { try? FileManager.default.removeItem(at: url) }
        let imageView = Self.makeImageView()
        let load = APSKAsyncImageLoader.load(url, into: imageView, priority: URLSessionTask.lowPriority)
        waitUntilFinished(load)
        XCTAssertNotNil(imageView.image)
        XCTAssertTrue(APSKAsyncImageLoader.isCurrentLoad(load, of: imageView))
        XCTAssertFalse(load.holdsItsTask)
    }

    /// With both dimensions pinned, the ratio has nothing to decide (as on
    /// the web): no constraint, the size stays, and the ratio is recorded.
    func testAspectRatioAddsNoConstraintWhenTheSizeIsPinned() {
        let view = APSKPlatformView()
        // The renderers pin a sized shape at 999, below a size the app sets.
        let width = view.widthAnchor.constraint(equalToConstant: 32)
        let height = view.heightAnchor.constraint(equalToConstant: 18)
        width.priority = NSLayoutConstraint.Priority(999)
        height.priority = NSLayoutConstraint.Priority(999)
        NSLayoutConstraint.activate([width, height])
        XCTAssertNil(APSKLayout.setAspectRatio(16.0 / 9.0, on: view))
        XCTAssertNil(APSKLayout.aspectRatioConstraint(of: view))
        XCTAssertEqual(Double(APSKLayout.aspectRatio(of: view) ?? 0), 16.0 / 9.0, accuracy: 0.0001)
    }

    /// With only the width pinned, the ratio pins the height to the size it
    /// gives (a constant, not a multiplier the engine solves on each mount).
    func testAspectRatioSetsTheHeightForAPinnedWidth() {
        let container = APSKPlatformView(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
        let media = APSKPlatformView()
        container.addSubview(media)
        let width = media.widthAnchor.constraint(equalToConstant: 32)
        width.priority = NSLayoutConstraint.Priority(999)
        NSLayoutConstraint.activate([
            width,
            media.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            media.topAnchor.constraint(equalTo: container.topAnchor),
        ])
        let ratio = APSKLayout.setAspectRatio(16.0 / 9.0, on: media)
        XCTAssertEqual(ratio?.firstAttribute, .height)
        XCTAssertNil(ratio?.secondItem)
        XCTAssertEqual(Double(ratio?.constant ?? 0), 18, accuracy: 0.0001)
        XCTAssertEqual(Double(APSKLayout.aspectRatio(of: media) ?? 0), 16.0 / 9.0, accuracy: 0.0001)
        #if canImport(UIKit)
        container.layoutIfNeeded()
        #else
        container.layoutSubtreeIfNeeded()
        #endif
        XCTAssertEqual(media.frame.width, 32, accuracy: 0.5)
        XCTAssertEqual(media.frame.height, 18, accuracy: 0.5)
    }

    #if canImport(AppKit) && !canImport(UIKit)
    /// A view with a ratio and no size pin keeps the multiplier, and in a
    /// horizontal row it takes its own share without squeezing its
    /// neighbors: the label, button and switch keep their natural widths
    /// (a pinned dimension with the multiplier once collapsed the row, its
    /// label to 4 points and its controls to 0).
    func testUnpinnedAspectRatioInARowKeepsItsNeighborsAtTheirNaturalWidths() {
        let image = NSImageView()
        image.image = NSImage(size: NSSize(width: 64, height: 36))
        let box = NSStackView(views: [NSTextField(labelWithString: "Box")])
        for media in [image, box] as [NSView] {
            let label = NSTextField(labelWithString: "Row 1 · item 7")
            let button = NSButton(title: "Edit 1", target: nil, action: nil)
            let toggle = NSSwitch()
            let row = NSStackView(views: [label, button, toggle, media])
            row.orientation = .horizontal
            row.spacing = 8
            let ratio = APSKLayout.setAspectRatio(16.0 / 9.0, on: media)
            XCTAssertEqual(ratio?.secondAttribute, .height, "an unpinned view lost the multiplier")
            let container = NSView(frame: NSRect(x: 0, y: 0, width: 480, height: 200))
            container.addSubview(row)
            row.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                row.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                row.topAnchor.constraint(equalTo: container.topAnchor),
            ])
            container.layoutSubtreeIfNeeded()
            for neighbor in [label, button, toggle] as [NSView] {
                XCTAssertEqual(neighbor.frame.width, neighbor.fittingSize.width, accuracy: 0.5, "\(type(of: neighbor)) next to \(type(of: media))")
            }
            XCTAssertGreaterThan(media.frame.height, 0)
            XCTAssertEqual(media.frame.width / media.frame.height, 16.0 / 9.0, accuracy: 0.05, "\(type(of: media))")
        }
    }
    #endif

    /// With only the height pinned, the ratio pins the width; setting the
    /// ratio again replaces that pin instead of adding a second one.
    func testAspectRatioSetsTheWidthForAPinnedHeight() {
        let container = APSKPlatformView(frame: CGRect(x: 0, y: 0, width: 320, height: 480))
        let media = APSKPlatformView()
        container.addSubview(media)
        let height = media.heightAnchor.constraint(equalToConstant: 30)
        height.priority = NSLayoutConstraint.Priority(999)
        NSLayoutConstraint.activate([
            height,
            media.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            media.topAnchor.constraint(equalTo: container.topAnchor),
        ])
        APSKLayout.setAspectRatio(2, on: media)
        let ratio = APSKLayout.setAspectRatio(4.0 / 3.0, on: media)
        let ratios = media.constraints.filter { $0.identifier == APSKLayout.aspectRatioConstraintIdentifier && $0.isActive }
        XCTAssertEqual(ratios.count, 1)
        XCTAssertEqual(ratio?.firstAttribute, .width)
        XCTAssertEqual(Double(ratio?.constant ?? 0), 40, accuracy: 0.0001)
        #if canImport(UIKit)
        container.layoutIfNeeded()
        #else
        container.layoutSubtreeIfNeeded()
        #endif
        XCTAssertEqual(media.frame.width, 40, accuracy: 0.5)
        XCTAssertEqual(media.frame.height, 30, accuracy: 0.5)
    }

    /// A body that is not an image empties the view, as a view mounted for
    /// that URL would be: an image patched in place never keeps the old URL's
    /// picture.
    func testAsyncImageLoaderEmptiesTheViewWhenTheBodyIsNotAnImage() throws {
        let url = try Self.temporaryFile(Data("not an image".utf8), extension: "txt")
        defer { try? FileManager.default.removeItem(at: url) }
        let imageView = Self.makeImageView()
        imageView.image = APSKAsyncImageLoader.decodedImage(from: Self.onePixelPNG)
        let load = APSKAsyncImageLoader.load(url, into: imageView, priority: URLSessionTask.lowPriority)
        waitUntilFinished(load)
        XCTAssertNil(imageView.image)
    }

    /// A URL that fails after an image loaded (here a missing file) empties
    /// the view.
    func testAsyncImageLoaderEmptiesTheViewWhenTheNextURLFails() throws {
        let url = try Self.temporaryFile(Self.onePixelPNG, extension: "png")
        defer { try? FileManager.default.removeItem(at: url) }
        let imageView = Self.makeImageView()
        waitUntilFinished(APSKAsyncImageLoader.load(url, into: imageView, priority: URLSessionTask.highPriority))
        XCTAssertNotNil(imageView.image)

        let missing = url.deletingLastPathComponent().appendingPathComponent("apsk-missing-\(UUID().uuidString).png")
        waitUntilFinished(APSKAsyncImageLoader.load(missing, into: imageView, priority: URLSessionTask.highPriority))
        XCTAssertNil(imageView.image)
    }

    /// A URL that does not parse empties the view and drops the load still
    /// running for the earlier URL.
    func testAsyncImageLoaderEmptiesTheViewForAnUnparsableURL() throws {
        let url = try Self.temporaryFile(Self.onePixelPNG, extension: "png")
        defer { try? FileManager.default.removeItem(at: url) }
        let imageView = Self.makeImageView()
        let earlier = APSKAsyncImageLoader.load(url, into: imageView, priority: URLSessionTask.highPriority)
        let pointer = Unmanaged.passUnretained(imageView).toOpaque()
        "".withCString { apskLayoutLoadAsyncImage(pointer, $0, URLSessionTask.highPriority) }
        waitUntilFinished(earlier)
        XCTAssertNil(imageView.image)
    }

    /// Only the view's latest load sets its image: the earlier load is
    /// canceled, and a result it already had is dropped.
    func testAsyncImageLoaderShowsOnlyTheLatestLoad() throws {
        let first = try Self.temporaryFile(Self.onePixelPNG, extension: "png")
        let second = try Self.temporaryFile(Self.twoByOnePNG, extension: "png")
        defer {
            try? FileManager.default.removeItem(at: first)
            try? FileManager.default.removeItem(at: second)
        }
        let imageView = Self.makeImageView()
        let earlier = APSKAsyncImageLoader.load(first, into: imageView, priority: URLSessionTask.highPriority)
        let latest = APSKAsyncImageLoader.load(second, into: imageView, priority: URLSessionTask.highPriority)
        waitUntilFinished(earlier)
        waitUntilFinished(latest)
        XCTAssertEqual(imageView.image?.size.width, 2)
    }

    #if canImport(AppKit) && !canImport(UIKit)
    /// A new image of the same size changes only the view's contents: no
    /// constraint pass for the window. A new size still reaches Auto
    /// Layout, as `NSImageView` would report it.
    func testAsyncImageViewKeepsItsIntrinsicSizeForAnImageOfTheSameSize() {
        // A window that is never ordered in: its views take part in Auto
        // Layout passes, and nothing shows on screen.
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 200, height: 100),
                              styleMask: [.borderless], backing: .buffered, defer: true)
        let imageView = APSKAsyncImageView()
        imageView.translatesAutoresizingMaskIntoConstraints = false
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
        container.addSubview(imageView)
        NSLayoutConstraint.activate([
            imageView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            imageView.topAnchor.constraint(equalTo: container.topAnchor),
        ])
        window.contentView = container
        imageView.image = NSImage(size: NSSize(width: 64, height: 36))
        window.layoutIfNeeded()
        XCTAssertFalse(imageView.needsUpdateConstraints, "the first pass left constraints to update")
        XCTAssertEqual(imageView.frame.size, NSSize(width: 64, height: 36))

        imageView.image = NSImage(size: NSSize(width: 64, height: 36))
        XCTAssertFalse(imageView.needsUpdateConstraints, "a same-size image asked for a constraint pass")

        imageView.image = NSImage(size: NSSize(width: 32, height: 18))
        XCTAssertTrue(imageView.needsUpdateConstraints, "a new size never reached Auto Layout")
        window.layoutIfNeeded()
        XCTAssertEqual(imageView.frame.size, NSSize(width: 32, height: 18))
    }

    /// A decoded image (row 28's kind) is shown as the view's layer contents:
    /// no `NSImageView` subview, the image's `CGImage` at its own scale,
    /// placed as `imageScaling` places it. A same-size swap changes only the
    /// contents (no layout, no constraint pass); an alignment the layer
    /// cannot match goes through `NSImageView` again.
    func testAsyncImageViewShowsADecodedImageAsItsLayerContents() throws {
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 200, height: 100),
                              styleMask: [.borderless], backing: .buffered, defer: true)
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
        window.contentView = container
        let imageView = APSKAsyncImageView(frame: NSRect(x: 0, y: 0, width: 32, height: 18))
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(imageView)
        NSLayoutConstraint.activate([
            imageView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            imageView.topAnchor.constraint(equalTo: container.topAnchor),
        ])
        let first = try XCTUnwrap(APSKAsyncImageLoader.decodedImage(from: Self.png(width: 64, height: 36)))
        let second = try XCTUnwrap(APSKAsyncImageLoader.decodedImage(from: Self.png(width: 64, height: 36)))
        imageView.image = first
        window.layoutIfNeeded()
        imageView.layer?.displayIfNeeded()
        let layer = try XCTUnwrap(imageView.layer)
        XCTAssertTrue(imageView.subviews.isEmpty, "the image went through NSImageView's own image view")
        XCTAssertTrue(layer.contents.map { CFGetTypeID($0 as CFTypeRef) == CGImage.typeID } ?? false, "the layer shows no CGImage")
        XCTAssertEqual(layer.contentsGravity, .resizeAspect)
        XCTAssertEqual(layer.contentsScale, 1, "a 72 dpi image is shown at its own scale")
        XCTAssertEqual(imageView.intrinsicContentSize, NSSize(width: 64, height: 36))
        XCTAssertFalse(imageView.needsUpdateConstraints, "the first pass left constraints to update")

        let firstContents = layer.contents as CFTypeRef?
        imageView.image = second
        XCTAssertTrue(imageView.image === second)
        XCTAssertFalse(imageView.needsLayout, "a same-size image asked for layout")
        XCTAssertFalse(imageView.needsUpdateConstraints, "a same-size image asked for a constraint pass")
        XCTAssertNotNil(layer.contents)
        XCTAssertFalse((layer.contents as CFTypeRef?) === firstContents, "the layer still shows the old image")

        imageView.imageScaling = .scaleAxesIndependently
        XCTAssertEqual(layer.contentsGravity, .resize)
        imageView.imageAlignment = .alignTop
        XCTAssertNil(layer.contents, "a top-aligned image stayed in the layer, which centers it")
        XCTAssertTrue(imageView.image === second)
        XCTAssertTrue(imageView.cell?.objectValue as? NSImage === second, "a top-aligned image did not reach NSImageView")

        imageView.imageAlignment = .alignCenter
        XCTAssertNotNil(layer.contents, "a centered image did not return to the layer")
        XCTAssertNil(imageView.cell?.objectValue, "NSImageView kept the image the layer shows")
        XCTAssertTrue(imageView.image === second)
    }

    /// Emptying a view that showed its image as layer contents (a failed load,
    /// `showNothing`) gives up the image's size, as NSImageView does.
    func testAsyncImageViewGivesUpTheSizeWhenALayerImageIsCleared() throws {
        let (window, imageView) = Self.constrainedAsyncImageView()
        imageView.image = try XCTUnwrap(APSKAsyncImageLoader.decodedImage(from: Self.png(width: 64, height: 36)))
        window.layoutIfNeeded()
        XCTAssertEqual(imageView.frame.size, NSSize(width: 64, height: 36))
        XCTAssertNotNil(imageView.layer?.contents)

        imageView.image = nil
        XCTAssertNil(imageView.image)
        XCTAssertNil(imageView.layer?.contents)
        XCTAssertTrue(imageView.needsUpdateConstraints, "the emptied view kept its old size")
        window.layoutIfNeeded()
        XCTAssertNotEqual(imageView.frame.size, NSSize(width: 64, height: 36), "the emptied view kept its old size")
    }

    /// Only a bitmap the loader decoded, scaled to fit or stretched, takes the
    /// layer path: a drawn (vector) image and an unscaled image stay with
    /// NSImageView, which redraws them at the view's size, scale and look.
    func testAsyncImageViewLeavesVectorAndUnscaledImagesToNSImageView() throws {
        let (window, imageView) = Self.constrainedAsyncImageView()
        let drawn = NSImage(size: NSSize(width: 64, height: 36), flipped: false) { rect in
            NSColor.systemBlue.setFill()
            rect.fill()
            return true
        }
        imageView.image = drawn
        window.layoutIfNeeded()
        XCTAssertNil(imageView.layer?.contents, "a drawn image went to the layer")
        XCTAssertTrue(imageView.cell?.objectValue as? NSImage === drawn)

        imageView.imageScaling = .scaleNone
        let decoded = try XCTUnwrap(APSKAsyncImageLoader.decodedImage(from: Self.png(width: 64, height: 36)))
        imageView.image = decoded
        XCTAssertNil(imageView.layer?.contents, "an unscaled image went to the layer")
        XCTAssertTrue(imageView.cell?.objectValue as? NSImage === decoded)

        imageView.imageScaling = .scaleProportionallyUpOrDown
        XCTAssertNotNil(imageView.layer?.contents, "a decoded image scaled to fit stayed with NSImageView")
        XCTAssertNil(imageView.cell?.objectValue)
    }

    /// A same-size drawn image replacing a layer image goes to NSImageView,
    /// whose new inner image view must be laid out: the view asks for layout.
    func testAsyncImageViewAsksForLayoutWhenASameSizeImageLeavesTheLayer() throws {
        let (window, imageView) = Self.constrainedAsyncImageView()
        imageView.image = try XCTUnwrap(APSKAsyncImageLoader.decodedImage(from: Self.png(width: 64, height: 36)))
        window.layoutIfNeeded()
        XCTAssertFalse(imageView.needsLayout)
        XCTAssertNotNil(imageView.layer?.contents)

        let drawn = NSImage(size: NSSize(width: 64, height: 36), flipped: false) { rect in
            NSColor.systemBlue.setFill()
            rect.fill()
            return true
        }
        imageView.image = drawn
        XCTAssertTrue(imageView.needsLayout, "the view leaving the layer asked for no layout")
        XCTAssertNil(imageView.layer?.contents)
        XCTAssertTrue(imageView.cell?.objectValue as? NSImage === drawn, "NSImageView does not show the drawn image")
        window.layoutIfNeeded()
        XCTAssertEqual(imageView.frame.size, NSSize(width: 64, height: 36))
    }

    /// An async image view pinned at its leading and top edges in a window
    /// that is never ordered in.
    static func constrainedAsyncImageView() -> (NSWindow, APSKAsyncImageView) {
        let window = NSWindow(contentRect: NSRect(x: -4000, y: -4000, width: 200, height: 100),
                              styleMask: [.borderless], backing: .buffered, defer: true)
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 100))
        window.contentView = container
        let imageView = APSKAsyncImageView(frame: .zero)
        imageView.imageScaling = .scaleProportionallyUpOrDown
        imageView.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(imageView)
        NSLayoutConstraint.activate([
            imageView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            imageView.topAnchor.constraint(equalTo: container.topAnchor),
        ])
        return (window, imageView)
    }

    /// An opaque PNG of *width* x *height* pixels at 72 dpi.
    static func png(width: Int, height: Int) -> Data {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                                   samplesPerPixel: 3, hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB,
                                   bytesPerRow: 0, bitsPerPixel: 0)!
        return rep.representation(using: .png, properties: [:])!
    }
    #endif

    /// Results that land before the main queue gets to them are set in one
    /// main-queue block, in the order they landed: a tap that swaps every
    /// row's image sets them together, not one block per image.
    func testAsyncImageLandingsRunInOneMainQueueBlock() {
        var order: [String] = []
        let landed = expectation(description: "the landings and the later block ran")
        DispatchQueue.global(qos: .userInitiated).sync {
            for index in 0..<3 {
                APSKAsyncImageLoader.land {
                    if index == 0 { DispatchQueue.main.async { order.append("later block") } }
                    order.append("landing \(index)")
                    if index == 2 { DispatchQueue.main.async { landed.fulfill() } }
                }
            }
        }
        wait(for: [landed], timeout: 5)
        XCTAssertEqual(order, ["landing 0", "landing 1", "landing 2", "later block"])
    }

    /// Every load a turn asks for lands, and a load replaced in a later
    /// turn (its cancel handed off with that turn's starts) never shows.
    func testAsyncImageLoadsOfOneTurnAllLandAndALaterTurnReplacesThem() throws {
        let first = try Self.temporaryFile(Self.onePixelPNG, extension: "png")
        let second = try Self.temporaryFile(Self.twoByOnePNG, extension: "png")
        defer {
            try? FileManager.default.removeItem(at: first)
            try? FileManager.default.removeItem(at: second)
        }
        let views = (0..<5).map { _ in Self.makeImageView() }
        let earlier = views.map { APSKAsyncImageLoader.load(first, into: $0, priority: URLSessionTask.highPriority) }
        let handedOff = expectation(description: "the first turn's starts were handed off")
        DispatchQueue.main.async { handedOff.fulfill() }
        wait(for: [handedOff], timeout: 5)
        let latest = views.map { APSKAsyncImageLoader.load(second, into: $0, priority: URLSessionTask.highPriority) }
        (earlier + latest).forEach(waitUntilFinished)
        XCTAssertEqual(views.map { $0.image?.size.width }, Array(repeating: 2, count: 5))
        XCTAssertTrue(earlier.allSatisfy { $0.taskPriority == URLSessionTask.highPriority }, "an earlier load lost its task before the hand-off")
    }

    /// The loads of one URL that one turn asks for share one task and one
    /// decoded image: 40 rows swapped to the same URL decode it once.
    func testAsyncImageLoadsOfOneURLInOneTurnShareOneImage() throws {
        let url = try Self.temporaryFile(Self.twoByOnePNG, extension: "png")
        defer { try? FileManager.default.removeItem(at: url) }
        let views = (0..<5).map { _ in Self.makeImageView() }
        let loads = views.enumerated().map { index, view in
            APSKAsyncImageLoader.load(url, into: view, priority: index == 0 ? URLSessionTask.lowPriority : URLSessionTask.highPriority)
        }
        loads.forEach(waitUntilFinished)
        let first = try XCTUnwrap(views[0].image)
        XCTAssertEqual(first.size.width, 2)
        XCTAssertTrue(views.allSatisfy { $0.image === first }, "a load of the same URL decoded its own image")
        XCTAssertTrue(loads.allSatisfy { $0.taskPriority == URLSessionTask.highPriority }, "the shared task did not take the highest priority")
        XCTAssertFalse(loads.contains { $0.holdsItsTask })
    }

    /// The URL text parsed last is not parsed again; a different text, or
    /// the same buffer holding new text, is.
    func testAsyncImageURLTextIsParsedOncePerText() {
        var first = Array("file:///tmp/a.png".utf8CString)
        let parsedFirst = first.withUnsafeBufferPointer { APSKAsyncImageURLs.url(from: $0.baseAddress!) }
        XCTAssertEqual(parsedFirst, URL(string: "file:///tmp/a.png"))
        let again = Array("file:///tmp/a.png".utf8CString).withUnsafeBufferPointer { APSKAsyncImageURLs.url(from: $0.baseAddress!) }
        XCTAssertEqual(again, parsedFirst)
        first.replaceSubrange(12..<13, with: [CChar(UInt8(ascii: "b"))])
        let changed = first.withUnsafeBufferPointer { APSKAsyncImageURLs.url(from: $0.baseAddress!) }
        XCTAssertEqual(changed, URL(string: "file:///tmp/b.png"), "the same buffer with new text kept the old URL")
        let empty = Array("".utf8CString).withUnsafeBufferPointer { APSKAsyncImageURLs.url(from: $0.baseAddress!) }
        XCTAssertNil(empty, "an empty text parsed")
        let back = Array("file:///tmp/a.png".utf8CString).withUnsafeBufferPointer { APSKAsyncImageURLs.url(from: $0.baseAddress!) }
        XCTAssertEqual(back, URL(string: "file:///tmp/a.png"))
    }

    /// Waits until the result of *load* was applied or dropped on the main queue.
    private func waitUntilFinished(_ load: APSKAsyncImageLoad) {
        let finished = expectation(description: "the load finished on the main queue")
        func poll() {
            if load.isFinished {
                finished.fulfill()
                return
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.02, execute: poll)
        }
        poll()
        wait(for: [finished], timeout: 15)
    }

    #if canImport(UIKit)
    static func makeImageView() -> UIImageView { UIImageView() }
    #else
    static func makeImageView() -> NSImageView { APSKAsyncImageView() }
    #endif

    static func temporaryFile(_ data: Data, extension pathExtension: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("apsk-layout-test-\(UUID().uuidString).\(pathExtension)")
        try data.write(to: url)
        return url
    }

    /// A 2 x 1 PNG.
    static let twoByOnePNG = Data(base64Encoded:
        "iVBORw0KGgoAAAANSUhEUgAAAAIAAAABCAYAAAD0In+KAAAADklEQVR4nGP4z8AAQv8BD/kD/YURmXYAAAAASUVORK5CYII=")!

    /// A 1 x 1 PNG.
    static let onePixelPNG = Data(base64Encoded:
        "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==")!
}
