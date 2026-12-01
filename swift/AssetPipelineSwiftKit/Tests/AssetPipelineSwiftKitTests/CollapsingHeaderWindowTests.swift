// The collapsing header container laid out in a window (never shown): the
// content starts under the expanded header and moves one to one with the
// scroll. Headless specs do not lay the document out as a window does.
import XCTest
#if canImport(AppKit) && !canImport(UIKit)
import AppKit
@testable import AssetPipelineSwiftKit

@MainActor
final class CollapsingHeaderWindowTests: XCTestCase {
    func testTheContentStartsUnderTheHeaderAndMovesOneToOne() throws {
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        for _ in 0..<20 {
            let row = NSView(); row.translatesAutoresizingMaskIntoConstraints = false
            row.heightAnchor.constraint(equalToConstant: 40).isActive = true
            stack.addArrangedSubview(row)
        }
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        stack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.documentView = stack
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: scrollView.contentView.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scrollView.contentView.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scrollView.contentView.topAnchor),
        ])
        scrollView.heightAnchor.constraint(equalToConstant: 360).isActive = true
        scrollView.widthAnchor.constraint(equalToConstant: 360).isActive = true
        let title = strdup("Inbox")
        defer { free(title) }
        let container = Unmanaged<NSView>.fromOpaque(apskMakeCollapsingHeaderContainer(Unmanaged.passRetained(scrollView).toOpaque(), title!, 152, 64, 32, 22)!).takeRetainedValue()
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 400, height: 400), styleMask: [.titled], backing: .buffered, defer: true)
        window.contentView = container
        window.contentView?.layoutSubtreeIfNeeded()
        let header = APSKCollapsingHeaderContainer.header(in: container)!
        XCTAssertEqual(APSKScrollGeometry.offset(of: scrollView, isHorizontal: false), 0, accuracy: 0.5)
        XCTAssertEqual(header.progress, 0)
        // The content top sits just under the expanded header.
        let first = stack.arrangedSubviews[0]
        let top = first.convert(CGPoint(x: 0, y: first.bounds.maxY), to: container)
        XCTAssertEqual(top.y, 360 - 152, accuracy: 0.5)
        APSKScrollGeometry.scroll(scrollView, to: 44, isHorizontal: false)
        window.contentView?.layoutSubtreeIfNeeded()
        XCTAssertEqual(header.progress, 0.5, accuracy: 0.001)
        let topAfter = first.convert(CGPoint(x: 0, y: first.bounds.maxY), to: container)
        XCTAssertEqual(topAfter.y, 360 - 152 + 44, accuracy: 0.5)
    }
}
#endif
