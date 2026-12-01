// ToastStackSlotTests — a parked toast gives its stack slot back exactly as
// it was before the toast came in: its size along the stack's orientation
// and its share of the stack's spacing (review cd299737, MAJOR 1).
// Window-free: the stacks are laid out by hand, and the toast is parked and
// unparked directly (its exit needs a window; OverlaysTests drives the full
// exit in a window).

#if os(macOS)
import AppKit
import XCTest
@testable import AssetPipelineSwiftKit

final class ToastStackSlotTests: XCTestCase {
    /// Where the toast sits among its neighbors.
    private enum Slot { case middle, last }

    private struct Layout: Equatable {
        let stackSize: NSSize
        let neighborFrames: [NSRect]
    }

    /// A toast presented before it has a window, as the lane makes it: it
    /// waits, visible and clear, to come in.
    private func makePresentedToast() -> APSKAppKitToastView {
        let toast = APSKAppKitToastView(message: "Saved", actionLabel: "Undo", closeLabel: "Close",
                                        dismissAfter: 0, pausesOnHover: false,
                                        closeToken: 0, actionToken: 0, dismissToken: 0)
        toast.reduceMotionOverride = true
        toast.voiceOverOverride = false
        toast.present()
        return toast
    }

    /// Two labels arranged the way the renderer adds children.
    private func makeStack(_ orientation: NSUserInterfaceLayoutOrientation) -> (NSStackView, [NSView]) {
        let neighbors: [NSView] = [NSTextField(labelWithString: "Above"), NSTextField(labelWithString: "Below")]
        let stack = NSStackView()
        neighbors.forEach(stack.addArrangedSubview)
        stack.orientation = orientation
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsetsZero
        return (stack, neighbors)
    }

    /// Adds the toast at `slot`: between the labels, or after them.
    private func arrange(_ toast: NSView, in stack: NSStackView, at slot: Slot) {
        switch slot {
        case .middle: stack.insertArrangedSubview(toast, at: 1)
        case .last: stack.addArrangedSubview(toast)
        }
    }

    /// Sizes the stack to its content and lays it out, then reads it.
    private func layOut(_ stack: NSStackView, _ neighbors: [NSView]) -> Layout {
        stack.setFrameSize(stack.fittingSize)
        stack.layoutSubtreeIfNeeded()
        return Layout(stackSize: stack.frame.size, neighborFrames: neighbors.map(\.frame))
    }

    private func checkParkedToastGivesItsSlotBack(_ orientation: NSUserInterfaceLayoutOrientation, _ slot: Slot,
                                                  file: StaticString = #filePath, line: UInt = #line) {
        let (stack, neighbors) = makeStack(orientation)
        let before = layOut(stack, neighbors)

        let toast = makePresentedToast()
        arrange(toast, in: stack, at: slot)
        let presented = layOut(stack, neighbors)
        XCTAssertNotEqual(presented, before, "the presented toast takes a slot", file: file, line: line)

        toast.park()
        XCTAssertTrue(stack.arrangedSubviews.contains(toast), file: file, line: line)
        XCTAssertFalse(toast.isHidden, file: file, line: line)
        let parked = layOut(stack, neighbors)
        print("ToastStackSlot \(orientation == .vertical ? "vertical" : "horizontal") \(slot):",
              "before \(before.neighborFrames) presented \(presented.neighborFrames) parked \(parked.neighborFrames)")
        XCTAssertEqual(parked, before, "the parked toast leaves no gap", file: file, line: line)

        toast.unpark()
        XCTAssertEqual(layOut(stack, neighbors), presented, "unparking restores the slot", file: file, line: line)
        stack.arrangedSubviews.forEach {
            XCTAssertEqual(stack.customSpacing(after: $0), NSStackView.useDefaultSpacing,
                           "the spacing is restored", file: file, line: line)
        }
    }

    func testVerticalStackMiddleToast() { checkParkedToastGivesItsSlotBack(.vertical, .middle) }
    func testVerticalStackLastToast() { checkParkedToastGivesItsSlotBack(.vertical, .last) }
    func testHorizontalStackMiddleToast() { checkParkedToastGivesItsSlotBack(.horizontal, .middle) }
    func testHorizontalStackLastToast() { checkParkedToastGivesItsSlotBack(.horizontal, .last) }

    /// A custom spacing the host set keeps its value across a park.
    func testParkRestoresAHostsCustomSpacing() {
        let (stack, neighbors) = makeStack(.vertical)
        stack.setCustomSpacing(20, after: neighbors[1])
        let before = layOut(stack, neighbors)
        let toast = makePresentedToast()
        arrange(toast, in: stack, at: .last)
        _ = layOut(stack, neighbors)
        toast.park()
        XCTAssertEqual(stack.customSpacing(after: neighbors[1]), 0)
        XCTAssertEqual(layOut(stack, neighbors).neighborFrames, before.neighborFrames)
        toast.unpark()
        XCTAssertEqual(stack.customSpacing(after: neighbors[1]), 20)
    }

    /// The AppKit fact behind the fix: a stack keeps its spacing on both
    /// sides of a zero-height arranged view, so the gap between its
    /// neighbors doubles; with the spacing after it set to 0 the gap matches
    /// a hidden (detached) view.
    func testZeroSizeArrangedViewKeepsSpacingUnlessItsSpacingIsZero() {
        func box(_ height: CGFloat) -> NSView {
            let view = NSView()
            view.translatesAutoresizingMaskIntoConstraints = false
            view.heightAnchor.constraint(equalToConstant: height).isActive = true
            view.widthAnchor.constraint(equalToConstant: 100).isActive = true
            return view
        }
        func gap(_ configure: (NSStackView, NSView) -> Void) -> CGFloat {
            let above = box(20), middle = NSView(), below = box(20)
            middle.translatesAutoresizingMaskIntoConstraints = false
            let stack = NSStackView(views: [above, middle, below])
            stack.orientation = .vertical
            stack.spacing = 8
            stack.alignment = .leading
            stack.edgeInsets = NSEdgeInsetsZero
            configure(stack, middle)
            stack.setFrameSize(stack.fittingSize)
            stack.layoutSubtreeIfNeeded()
            return abs(above.frame.minY - below.frame.maxY)
        }
        let hidden = gap { _, middle in middle.isHidden = true }
        let zeroHeight = gap { _, middle in middle.heightAnchor.constraint(equalToConstant: 0).isActive = true }
        let zeroHeightNoSpacing = gap { stack, middle in
            middle.heightAnchor.constraint(equalToConstant: 0).isActive = true
            stack.setCustomSpacing(0, after: middle)
        }
        XCTAssertEqual(hidden, 8)
        XCTAssertEqual(zeroHeight, 16)
        XCTAssertEqual(zeroHeightNoSpacing, hidden)
    }
}
#endif
