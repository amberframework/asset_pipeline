import UIKit
import XCTest

/// Reviewer's probes: a changed natural_widths row against a fresh one.
final class ProbeRowTests: CascadeWindowTestCase {
    private typealias Mount = @convention(c) (UnsafePointer<CChar>, Double, Int32) -> UnsafeMutableRawPointer
    private typealias Update = @convention(c) (UnsafePointer<CChar>, Double, Int32) -> Int32
    private func function<T>(_ name: String, as type: T.Type) -> T {
        unsafeBitCast(dlsym(UnsafeMutableRawPointer(bitPattern: -2), name)!, to: type)
    }
    private func mount(_ children: [String], _ width: CGFloat) -> UIStackView {
        let p = function("cascade_row_mount", as: Mount.self)(children.joined(separator: ";"), Double(width), 1)
        let row = Unmanaged<UIStackView>.fromOpaque(p).takeUnretainedValue()
        show(row)
        return row
    }
    private func update(_ children: [String], _ width: CGFloat) {
        XCTAssertEqual(function("cascade_row_update", as: Update.self)(children.joined(separator: ";"), Double(width), 1), 1)
    }
    private func leaves(_ view: UIView, _ root: UIView) -> [CGRect] {
        guard let stack = view as? UIStackView else { return [view.convert(view.bounds, to: root)] }
        return stack.arrangedSubviews.flatMap { leaves($0, root) }
    }
    private func check(_ steps: [[String]], widths: [CGFloat], together: Bool = false, line: UInt = #line) {
        for width in widths {
            let fresh = mount(steps.last!, width); let wanted = leaves(fresh, fresh); fresh.removeFromSuperview()
            let row = mount(steps[0], width)
            for step in steps.dropFirst() { update(step, width); if !together { settle() } }
            settle()
            let got = leaves(row, row)
            print("PROBE \(steps.last!) \(width) wanted \(wanted.map { [$0.minX, $0.width] }) got \(got.map { [$0.minX, $0.width] })")
            XCTAssertEqual(got.count, wanted.count, line: line)
            for (g, w) in zip(got, wanted) {
                XCTAssertEqual(g.minX, w.minX, accuracy: 0.5, "x in \(width)", line: line)
                XCTAssertEqual(g.width, w.width, accuracy: 0.5, "width in \(width)", line: line)
                XCTAssertEqual(g.height, w.height, accuracy: 0.5, "height in \(width)", line: line)
            }
            row.removeFromSuperview()
        }
    }
    private let widths: [CGFloat] = [354, 240, 200, 150]

    func testStyleGoesAway() {
        check([["a,primary,borderless,Start route", "b,secondary,,Save"], ["a,primary,,Start route", "b,secondary,,Save"]], widths: widths)
        check([["a,primary,prominent,Start route", "b,secondary,,Save"], ["a,primary,default,Start route", "b,secondary,,Save"]], widths: widths)
    }
    func testTwoUpdatesInOneTurn() {
        check([[",secondary,,Start route", ",secondary,,Save", ",secondary,,Share"], [",secondary,,Go", ",secondary,,Save"],
               [",secondary,,Save changes", ",secondary,,Cancel"]], widths: widths, together: true)
    }
    func testLabelBackAndForthWithAnAppend() {
        check([["a,secondary,,Download the map"], ["a,secondary,,Go", "b,secondary,,Share"],
               ["a,secondary,,Download the map", "b,secondary,,Share", "c,secondary,,Go"], ["a,secondary,,Start route", "c,secondary,,Go"]], widths: widths)
    }
    func testNestedRowOfButtons() {
        check([[",secondary,,Start route,nest", ",secondary,,Save"], [",secondary,,Go,nest", ",secondary,,Share"]], widths: widths)
        check([[",secondary,,Go,nest", ",secondary,,Save"], [",secondary,,Start route,nest", ",secondary,,Share"]], widths: widths)
    }
    func testAnUpdateThatChangesNothing() {
        let row = ["a,primary,,Start route", "b,secondary,,Save"]
        check([row, row, row], widths: widths)
    }
}
