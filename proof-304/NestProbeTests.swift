import UIKit
import XCTest

/// Measures what holds a `natural_widths` row inside another one wider than its content.
final class NestProbeTests: CascadeWindowTestCase {
    private typealias Mount = @convention(c) (UnsafePointer<CChar>, Double, Int32) -> UnsafeMutableRawPointer
    private func mount(_ children: [String], _ width: CGFloat) -> UIStackView {
        let function = unsafeBitCast(dlsym(UnsafeMutableRawPointer(bitPattern: -2), "cascade_row_mount")!, to: Mount.self)
        let row = Unmanaged<UIStackView>.fromOpaque(function(children.joined(separator: ";"), Double(width), 1)).takeUnretainedValue()
        show(row)
        return row
    }
    private func line(_ name: String, _ view: UIView) {
        let widths = view.constraints.filter { $0.firstAttribute == .width && $0.secondItem == nil }
            .map { "w\($0.relation.rawValue)\($0.constant)@\($0.priority.rawValue)" }
        print("PROBE NEST \(name) \(String(describing: type(of: view)).prefix(24)) x \(view.frame.minX) w \(view.frame.width) own \(view.intrinsicContentSize.width) hug \(view.contentHuggingPriority(for: .horizontal).rawValue) resist \(view.contentCompressionResistancePriority(for: .horizontal).rawValue) ambiguous \(view.hasAmbiguousLayout) \(widths)")
    }
    private func dump(_ title: String, _ row: UIStackView) {
        print("PROBE NEST == \(title)")
        line("outer", row)
        for (i, child) in row.arrangedSubviews.enumerated() {
            line("outer[\(i)]", child)
            if let nested = child as? UIStackView {
                for (j, inner) in nested.arrangedSubviews.enumerated() { line("inner[\(j)]", inner) }
            }
        }
    }
    func testWhatHoldsTheNestedRow() {
        for label in ["Start route", "Go"] {
            let row = mount(["route,secondary,,\(label),natnest", "save,secondary,,Save"], 354)
            let nested = row.arrangedSubviews[0] as! UIStackView
            dump("fresh \(label)", row)
            for constraint in nested.constraintsAffectingLayout(for: .horizontal) {
                print("PROBE NEST affects nested: \(constraint)".prefix(390))
            }
            let space = nested.arrangedSubviews.last!
            let empty = space.constraints.first { $0.firstAttribute == .width && $0.secondItem == nil }
            empty?.priority = UILayoutPriority(100)
            settle()
            dump("inner space at 100, \(label)", row)
            empty?.priority = UILayoutPriority(1)
            nested.arrangedSubviews[0].setContentHuggingPriority(UILayoutPriority(251), for: .horizontal)
            nested.arrangedSubviews[1].setContentHuggingPriority(UILayoutPriority(251), for: .horizontal)
            settle()
            dump("inner space at 1, inner children hug 251, \(label)", row)
            nested.arrangedSubviews[0].setContentHuggingPriority(UILayoutPriority(250), for: .horizontal)
            nested.arrangedSubviews[1].setContentHuggingPriority(UILayoutPriority(250), for: .horizontal)
            space.isHidden = true
            settle()
            dump("inner space hidden, \(label)", row)
            row.removeFromSuperview()
        }
    }
}
