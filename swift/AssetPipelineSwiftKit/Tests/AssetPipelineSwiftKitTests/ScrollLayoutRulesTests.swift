// Wave C7's Swift layout rules, with the cases of
// spec/web/ui/layout/layout_math_spec.cr, so macOS and iOS land on the
// same numbers as the Crystal methods (and the web). Plus the masonry
// layout's cache, the snap helper and the collapsing header on AppKit.

import XCTest
import SwiftUI
@testable import AssetPipelineSwiftKit
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

final class ScrollSnapRuleTests: XCTestCase {
    private let edges: [(leading: Double, length: Double)] = [(0, 400), (400, 400), (800, 400)]

    func testRestsWhereTheScrollStoppedWhenSnappingIsOff() {
        let rule = APSKScrollSnapRule(snap: .none, align: .start, viewportLength: 400)
        XCTAssertEqual(rule.targetOffset(restingOffset: 130, childEdges: edges, contentLength: 1200), 130)
    }

    func testMandatoryAlwaysMovesToTheNearestChild() {
        let rule = APSKScrollSnapRule(snap: .mandatory, align: .start, viewportLength: 400)
        XCTAssertEqual(rule.targetOffset(restingOffset: 190, childEdges: edges, contentLength: 1200), 0)
        XCTAssertEqual(rule.targetOffset(restingOffset: 210, childEdges: edges, contentLength: 1200), 400)
    }

    func testProximityMovesOnlyWhenNearAPoint() {
        let rule = APSKScrollSnapRule(snap: .proximity, align: .start, viewportLength: 400)
        XCTAssertEqual(rule.targetOffset(restingOffset: 100, childEdges: edges, contentLength: 1200), 0)
        XCTAssertEqual(rule.targetOffset(restingOffset: 190, childEdges: edges, contentLength: 1200), 190)
    }

    func testScrollPaddingStopsAStartAlignedChildShortOfTheEdge() {
        let rule = APSKScrollSnapRule(snap: .mandatory, align: .start, viewportLength: 400, leadingPadding: 10)
        XCTAssertEqual(rule.targetOffset(restingOffset: 380, childEdges: edges, contentLength: 1200), 390)
    }

    func testCentersAChildInsideThePaddedViewport() {
        let rule = APSKScrollSnapRule(snap: .mandatory, align: .center, viewportLength: 400)
        XCTAssertEqual(rule.snapOffsets(childEdges: [(0, 200), (200, 200), (400, 200)], contentLength: 600), [0, 100, 200])
    }

    func testEndAlignsAChildAgainstTheTrailingEdge() {
        let rule = APSKScrollSnapRule(snap: .mandatory, align: .end, viewportLength: 400)
        XCTAssertEqual(rule.snapOffsets(childEdges: edges, contentLength: 1200), [0, 400, 800])
    }

    func testClampsOffsetsToTheScrollableRange() {
        let rule = APSKScrollSnapRule(snap: .mandatory, align: .start, viewportLength: 400, leadingPadding: 10)
        XCTAssertEqual(rule.snapOffsets(childEdges: edges, contentLength: 1000), [0, 390, 600])
    }

    func testTheProximityFractionMatchesCrystal() {
        XCTAssertEqual(APSKScrollSnapRule.proximityFraction, 0.3)
    }
}

final class CollapsingHeaderRuleTests: XCTestCase {
    func testCollapsesOverTheHeightItLosesAndClampsPastIt() throws {
        let header = try APSKCollapsingHeaderRule()
        XCTAssertEqual(header.collapseDistance, 88)
        XCTAssertEqual(header.progress(at: -20), 0)
        XCTAssertEqual(header.progress(at: 44), 0.5)
        XCTAssertEqual(header.progress(at: 400), 1)
    }

    func testInterpolatesHeightAndTitleSizeFromTheProgress() throws {
        let header = try APSKCollapsingHeaderRule()
        XCTAssertEqual(header.height(at: 0), 152)
        XCTAssertEqual(header.height(at: 0.5), 108)
        XCTAssertEqual(header.height(at: 1), 64)
        XCTAssertEqual(header.titleSize(at: 0.5), 27)
        XCTAssertEqual(header.titleScale(at: 1), 0.6875)
    }

    func testRejectsACollapsedHeightThatIsNotSmaller() {
        XCTAssertThrowsError(try APSKCollapsingHeaderRule(expandedHeight: 64, collapsedHeight: 64))
    }
}

final class MasonryPlacementTests: XCTestCase {
    func testPutsEachCellInTheShortestColumnLeadingColumnOnTies() throws {
        XCTAssertEqual(try APSKMasonryPlacement.columns(heights: [100, 40, 60, 30], columnCount: 2, spacing: 8), [0, 1, 1, 0])
    }

    func testFillsEveryColumnOnceBeforeStackingWhenCellsAreEqual() throws {
        XCTAssertEqual(try APSKMasonryPlacement.columns(heights: [10, 10, 10, 10], columnCount: 3), [0, 1, 2, 0])
    }

    func testRejectsZeroColumns() {
        XCTAssertThrowsError(try APSKMasonryPlacement.columns(heights: [1], columnCount: 0))
    }

    func testFramesStackEachColumnWithTheRowSpacing() throws {
        let placement = try APSKMasonryPlacement.frames(heights: [100, 40, 60, 30], width: 208, columnCount: 2,
                                                        columnSpacing: 8, rowSpacing: 8)
        XCTAssertEqual(placement.frames, [
            CGRect(x: 0, y: 0, width: 100, height: 100),
            CGRect(x: 108, y: 0, width: 100, height: 40),
            CGRect(x: 108, y: 48, width: 100, height: 60),
            CGRect(x: 0, y: 108, width: 100, height: 30),
        ])
        XCTAssertEqual(placement.height, 138)
    }
}

final class LayoutMathTests: XCTestCase {
    func testRoundsToTheNearestStepHalfwayUpAsCSSRoundDoes() throws {
        XCTAssertEqual(try APSKLayoutMath.roundToStep(17.3, step: 2), 18)
        XCTAssertEqual(try APSKLayoutMath.roundToStep(17.0, step: 2), 18)
        XCTAssertEqual(try APSKLayoutMath.roundToStep(16.9, step: 2), 16)
        XCTAssertEqual(try APSKLayoutMath.roundToStep(-1.0, step: 2), 0)
    }

    func testCyclesIndexesWithTheSignOfTheCountAsCSSModDoes() throws {
        XCTAssertEqual(try APSKLayoutMath.cycleIndex(7, count: 6), 1)
        XCTAssertEqual(try APSKLayoutMath.cycleIndex(-1, count: 6), 5)
        XCTAssertEqual(try APSKLayoutMath.cycleHueDegrees(8, count: 6), 120)
    }

    func testThePingPongWalkGoesOutAndBack() {
        XCTAssertEqual((0..<8).map { APSKScrollDrive.pingPong($0, stepsEachWay: 3) }, [0, 1, 2, 3, 2, 1, 0, 1])
    }
}

#if canImport(AppKit) && !canImport(UIKit)
@MainActor
final class ScrollLayoutAppKitTests: XCTestCase {
    /// A vertical scroll view of *count* rows *rowHeight* tall in a flipped stack.
    private func makeScrollView(count: Int, rowHeight: CGFloat, viewport: CGSize) -> NSScrollView {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        for _ in 0..<count {
            let row = NSView()
            row.translatesAutoresizingMaskIntoConstraints = false
            row.heightAnchor.constraint(equalToConstant: rowHeight).isActive = true
            stack.addArrangedSubview(row)
        }
        let scrollView = NSScrollView(frame: CGRect(origin: .zero, size: viewport))
        scrollView.hasVerticalScroller = true
        scrollView.documentView = stack
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: scrollView.contentView.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scrollView.contentView.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scrollView.contentView.topAnchor),
        ])
        scrollView.layoutSubtreeIfNeeded()
        return scrollView
    }

    func testAMandatorySnapSettlesOnThePaddedChildEdgeWhenALiveScrollEnds() {
        let scrollView = makeScrollView(count: 6, rowHeight: 100, viewport: CGSize(width: 200, height: 200))
        APSKScrollSnapHelper.attach(to: scrollView, snap: .mandatory, align: .start, leadingPadding: 10,
                                    trailingPadding: 0, isHorizontal: false)
        let pointer = Unmanaged.passUnretained(scrollView).toOpaque()
        XCTAssertEqual(apskScrollViewLiveScrollTo(pointer, 170, 0), APSKDriveStatus.drove.rawValue)
        XCTAssertEqual(apskScrollViewOffset(pointer, 0), 190, accuracy: 0.5)
    }

    func testAProximitySnapStaysPutWhenFarFromEveryPoint() {
        let scrollView = makeScrollView(count: 6, rowHeight: 300, viewport: CGSize(width: 200, height: 200))
        APSKScrollSnapHelper.attach(to: scrollView, snap: .proximity, align: .start, leadingPadding: 0,
                                    trailingPadding: 0, isHorizontal: false)
        let pointer = Unmanaged.passUnretained(scrollView).toOpaque()
        _ = apskScrollViewLiveScrollTo(pointer, 150, 0)
        XCTAssertEqual(apskScrollViewOffset(pointer, 0), 150, accuracy: 0.5)
    }

    /// A snapped vertical list whose last live scroll stopped at 170 pt, 20 pt
    /// short of the padded target at 190 pt.
    private func settledList(reduceMotion: Bool = false) -> (NSScrollView, APSKScrollSnapHelper) {
        APSKScrollSnapHelper.reduceMotionOverride = reduceMotion
        let scrollView = makeScrollView(count: 6, rowHeight: 100, viewport: CGSize(width: 200, height: 200))
        let helper = APSKScrollSnapHelper.attach(to: scrollView, snap: .mandatory, align: .start, leadingPadding: 10,
                                                 trailingPadding: 0, isHorizontal: false)
        _ = apskScrollViewLiveScrollTo(Unmanaged.passUnretained(scrollView).toOpaque(), 170, 0)
        return (scrollView, helper)
    }

    override func tearDown() {
        APSKScrollSnapHelper.reduceMotionOverride = nil
        super.tearDown()
    }

    func testTheSettleIsOneAdditiveTranslationSpringFromWhereTheContentWas() throws {
        let (scrollView, helper) = settledList()
        XCTAssertTrue(scrollView.documentView?.wantsLayer ?? false, "layer-backed from mount")
        let spring = try XCTUnwrap(helper.listOfSettleAnimations().first as? CASpringAnimation)
        XCTAssertEqual(helper.listOfSettleAnimations().count, 1)
        XCTAssertEqual(spring.keyPath, "transform.translation.y")
        XCTAssertTrue(spring.isAdditive)
        // 20 pt short of the target: a flipped document starts 20 pt down
        // (positive y), an unflipped one 20 pt up.
        let expected: Double = scrollView.contentView.isFlipped ? 20 : -20
        XCTAssertEqual((spring.fromValue as? NSNumber)?.doubleValue ?? .nan, expected, accuracy: 0.5)
        XCTAssertEqual((spring.toValue as? NSNumber)?.doubleValue ?? .nan, 0)
        XCTAssertTrue(helper.isWatchingForPress)
    }

    func testARightToLeftSettleStartsTheContentToTheLeft() throws {
        APSKScrollSnapHelper.reduceMotionOverride = false
        let scrollView = makeRightToLeftCarousel()
        let helper = APSKScrollSnapHelper.attach(to: scrollView, snap: .mandatory, align: .start, leadingPadding: 10,
                                                 trailingPadding: 0, isHorizontal: true)
        _ = apskScrollViewLiveScrollTo(Unmanaged.passUnretained(scrollView).toOpaque(), 170, 1)
        let spring = try XCTUnwrap(helper.listOfSettleAnimations().first as? CASpringAnimation)
        XCTAssertEqual(spring.keyPath, "transform.translation.x")
        XCTAssertEqual((spring.fromValue as? NSNumber)?.doubleValue ?? .nan, -20, accuracy: 0.5)
    }

    func testAPressDuringTheSettleRemovesTheSpringAndStopsWatching() {
        let (scrollView, helper) = settledList()
        helper.endSettleForPress()
        XCTAssertTrue(helper.listOfSettleAnimations().isEmpty)
        XCTAssertFalse(helper.isWatchingForPress)
        XCTAssertEqual(apskScrollViewOffset(Unmanaged.passUnretained(scrollView).toOpaque(), 0), 190, accuracy: 0.5)
    }

    func testTheWatchForAPressEndsWhenTheSpringHasSettled() {
        let (_, helper) = settledList()
        let duration = helper.listOfSettleAnimations().first?.duration ?? 0
        let settled = expectation(description: "the watch ends")
        DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.1) { settled.fulfill() }
        wait(for: [settled], timeout: duration + 2)
        XCTAssertFalse(helper.isWatchingForPress)
    }

    func testASecondSettleAddsToTheFirstInsteadOfCuttingItOff() {
        let (scrollView, helper) = settledList()
        _ = apskScrollViewLiveScrollTo(Unmanaged.passUnretained(scrollView).toOpaque(), 270, 0)
        XCTAssertEqual(helper.listOfSettleAnimations().count, 2)
    }

    func testUnderReduceMotionTheSnapLandsWithNoSpringAndNoWatch() {
        let (scrollView, helper) = settledList(reduceMotion: true)
        XCTAssertEqual(apskScrollViewOffset(Unmanaged.passUnretained(scrollView).toOpaque(), 0), 190, accuracy: 0.5)
        XCTAssertTrue(helper.listOfSettleAnimations().isEmpty)
        XCTAssertFalse(helper.isWatchingForPress)
    }

    func testTheCollapsingHeaderFollowsTheScrollOffset() throws {
        let scrollView = makeScrollView(count: 20, rowHeight: 40, viewport: CGSize(width: 300, height: 300))
        let title = strdup("Inbox")
        defer { free(title) }
        let retained = Unmanaged.passRetained(scrollView).toOpaque()
        let container = try XCTUnwrap(apskMakeCollapsingHeaderContainer(retained, title!, 152, 64, 32, 22))
        defer { Unmanaged<NSView>.fromOpaque(container).release() }
        var state = [Double](repeating: 0, count: 4)
        for (offset, height, scale) in [(0.0, 152.0, 1.0), (44.0, 108.0, 27.0 / 32.0), (88.0, 64.0, 0.6875)] {
            _ = apskScrollViewScrollTo(container, offset, 0)
            XCTAssertEqual(apskCollapsingHeaderState(container, &state), 1)
            XCTAssertEqual(state[1], height, accuracy: 0.001, "height at \(offset)")
            XCTAssertEqual(state[2], scale, accuracy: 0.001, "title scale at \(offset)")
            XCTAssertEqual(state[3], offset / 88, accuracy: 0.001, "tint at \(offset)")
        }
    }

    func testTheHeaderWritesNothingWhenTheProgressHasNotChanged() throws {
        let header = APSKCollapsingHeaderView(title: "Inbox", rule: try APSKCollapsingHeaderRule())
        XCTAssertTrue(header.apply(scrollOffset: 200))
        XCTAssertFalse(header.apply(scrollOffset: 300))
        XCTAssertEqual(header.writeCount, 1)
    }

    /// A sideways scroll view of five 100 pt panels in a 200 pt viewport,
    /// laid out right to left.
    private func makeRightToLeftCarousel() -> NSScrollView {
        let stack = NSStackView()
        stack.orientation = .horizontal
        stack.spacing = 0
        stack.userInterfaceLayoutDirection = .rightToLeft
        stack.translatesAutoresizingMaskIntoConstraints = false
        for _ in 0..<5 {
            let panel = NSView()
            panel.translatesAutoresizingMaskIntoConstraints = false
            panel.widthAnchor.constraint(equalToConstant: 100).isActive = true
            panel.heightAnchor.constraint(equalToConstant: 40).isActive = true
            stack.addArrangedSubview(panel)
        }
        let scrollView = NSScrollView(frame: CGRect(x: 0, y: 0, width: 200, height: 40))
        scrollView.userInterfaceLayoutDirection = .rightToLeft
        scrollView.hasHorizontalScroller = true
        scrollView.documentView = stack
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: scrollView.contentView.leadingAnchor),
            stack.topAnchor.constraint(equalTo: scrollView.contentView.topAnchor),
        ])
        scrollView.layoutSubtreeIfNeeded()
        return scrollView
    }

    func testARightToLeftCarouselSnapsFromItsRightEdgeWithThePaddingOnTheRight() {
        let scrollView = makeRightToLeftCarousel()
        XCTAssertEqual(APSKScrollGeometry.contentLength(of: scrollView, isHorizontal: true), 500, accuracy: 0.5)
        APSKScrollSnapHelper.attach(to: scrollView, snap: .mandatory, align: .start, leadingPadding: 10,
                                    trailingPadding: 0, isHorizontal: true)
        let pointer = Unmanaged.passUnretained(scrollView).toOpaque()
        _ = apskScrollViewLiveScrollTo(pointer, 170, 1)
        // 190 pt in from the right edge: the second panel's right edge sits
        // 10 pt in from the viewport's right edge.
        XCTAssertEqual(apskScrollViewOffset(pointer, 1), 190, accuracy: 0.5)
        XCTAssertEqual(Double(scrollView.contentView.bounds.origin.x), 500 - 200 - 190, accuracy: 0.5)
        let edges = APSKScrollGeometry.childEdges(of: scrollView, isHorizontal: true).map(\.leading).sorted()
        XCTAssertEqual(edges, [0, 100, 200, 300, 400])
    }

    func testTheHeaderTitleSitsAtTheTrailingBottomCornerRightToLeft() throws {
        let header = APSKCollapsingHeaderView(title: "Inbox", rule: try APSKCollapsingHeaderRule())
        header.userInterfaceLayoutDirection = .rightToLeft
        header.frame = CGRect(x: 0, y: 0, width: 300, height: 152)
        header.layout()
        XCTAssertEqual(header.titleLayer.anchorPoint, CGPoint(x: 1, y: 0))
        XCTAssertEqual(header.titleLayer.position.x, 284, accuracy: 0.001)
        header.userInterfaceLayoutDirection = .leftToRight
        header.layout()
        XCTAssertEqual(header.titleLayer.anchorPoint, CGPoint(x: 0, y: 0))
        XCTAssertEqual(header.titleLayer.position.x, 16, accuracy: 0.001)
    }

    func testTheHeaderDriveChangesTheHeaderOnEveryTap() throws {
        let scrollView = makeScrollView(count: 20, rowHeight: 40, viewport: CGSize(width: 300, height: 300))
        let title = strdup("Inbox")
        defer { free(title) }
        let container = try XCTUnwrap(apskMakeCollapsingHeaderContainer(Unmanaged.passRetained(scrollView).toOpaque(),
                                                                        title!, 152, 64, 32, 22))
        defer { Unmanaged<NSView>.fromOpaque(container).release() }
        for tap in 1...8 {
            var target = -1.0
            XCTAssertEqual(apskCollapsingHeaderDrive(container, Int32(tap), &target), APSKDriveStatus.drove.rawValue, "tap \(tap)")
            XCTAssertEqual(target, Double(APSKScrollDrive.pingPong(tap, stepsEachWay: 2)) * 44)
            // Land the scroll at once, as the lane's last step does.
            let header = try XCTUnwrap(APSKCollapsingHeaderContainer.header(in: Unmanaged<NSView>.fromOpaque(container).takeUnretainedValue()))
            _ = apskScrollViewScrollTo(container, Double(APSKScrollDrive.pingPong(tap, stepsEachWay: 2)) * 44, 0)
            XCTAssertEqual(header.progress, Double(APSKScrollDrive.pingPong(tap, stepsEachWay: 2)) * 0.5, accuracy: 0.001)
        }
    }
}
#endif

#if canImport(UIKit)
/// The UIKit half: the snap target set in scrollViewWillEndDragging, the
/// header container driven from scrollViewDidScroll, and a delegate the
/// scroll view already had kept in the chain.
@MainActor
final class ScrollLayoutUIKitTests: XCTestCase {
    private final class RecordingDelegate: NSObject, UIScrollViewDelegate {
        var didScrollCount = 0
        var didEndDeceleratingCount = 0
        func scrollViewDidScroll(_ scrollView: UIScrollView) { didScrollCount += 1 }
        func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) { didEndDeceleratingCount += 1 }
    }

    private func makeScrollView(count: Int, rowHeight: CGFloat) -> UIScrollView {
        let scrollView = UIScrollView(frame: CGRect(x: 0, y: 0, width: 200, height: 200))
        let stack = UIStackView()
        stack.axis = .vertical
        for _ in 0..<count {
            let row = UIView()
            row.heightAnchor.constraint(equalToConstant: rowHeight).isActive = true
            stack.addArrangedSubview(row)
        }
        stack.frame = CGRect(x: 0, y: 0, width: 200, height: CGFloat(count) * rowHeight)
        stack.layoutIfNeeded()
        scrollView.addSubview(stack)
        scrollView.contentSize = stack.frame.size
        return scrollView
    }

    func testTheSnapSetsThePaddedTargetWhenDraggingEnds() {
        let scrollView = makeScrollView(count: 6, rowHeight: 100)
        APSKScrollSnapHelper.attach(to: scrollView, snap: .mandatory, align: .start, leadingPadding: 10,
                                    trailingPadding: 0, isHorizontal: false)
        var target = CGPoint(x: 0, y: 170)
        scrollView.delegate?.scrollViewWillEndDragging?(scrollView, withVelocity: .zero, targetContentOffset: &target)
        XCTAssertEqual(target.y, 190, accuracy: 0.5)
    }

    func testTheHeaderContainerFollowsTheScroll() throws {
        let scrollView = makeScrollView(count: 30, rowHeight: 40)
        let title = strdup("Inbox")
        defer { free(title) }
        let container = try XCTUnwrap(apskMakeCollapsingHeaderContainer(Unmanaged.passRetained(scrollView).toOpaque(),
                                                                        title!, 152, 64, 32, 22))
        defer { Unmanaged<UIView>.fromOpaque(container).release() }
        var state = [Double](repeating: 0, count: 4)
        scrollView.contentOffset = CGPoint(x: 0, y: -152 + 44)
        XCTAssertEqual(apskCollapsingHeaderState(container, &state), 1)
        XCTAssertEqual(state[1], 108, accuracy: 0.001)
        XCTAssertEqual(state[2], 27.0 / 32.0, accuracy: 0.001)
    }

    func testADelegateTheScrollViewAlreadyHadStaysInTheChain() {
        let scrollView = makeScrollView(count: 6, rowHeight: 100)
        let existing = RecordingDelegate()
        scrollView.delegate = existing
        APSKScrollProgressObserver.attach(to: scrollView) { _ in }
        XCTAssertFalse(scrollView.delegate === existing)
        scrollView.contentOffset = CGPoint(x: 0, y: 50)
        XCTAssertGreaterThan(existing.didScrollCount, 0)
        scrollView.delegate?.scrollViewDidEndDecelerating?(scrollView)
        XCTAssertEqual(existing.didEndDeceleratingCount, 1)
    }
}
#endif
