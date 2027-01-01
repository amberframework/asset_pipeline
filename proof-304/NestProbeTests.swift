import UIKit
import XCTest

/// Prints what holds the width of a `natural_widths` row inside other views,
/// and what each idea alone changes.
final class NestProbeTests: CascadeWindowTestCase {
    private typealias Mount = @convention(c) (UnsafePointer<CChar>, Double, Int32) -> UnsafeMutableRawPointer
    private func mount(_ children: [String], _ width: CGFloat, _ natural: Int32 = 1) -> UIStackView {
        let function = unsafeBitCast(dlsym(UnsafeMutableRawPointer(bitPattern: -2), "cascade_row_mount")!, to: Mount.self)
        let row = Unmanaged<UIStackView>.fromOpaque(function(children.joined(separator: ";"), Double(width), natural)).takeUnretainedValue()
        show(row)
        return row
    }
    private func all(_ view: UIView) -> [UIView] {
        view.subviews.flatMap { child -> [UIView] in
            String(describing: type(of: child)).contains("HostingView") ? [child] : [child] + all(child)
        }
    }
    private func isHosted(_ view: UIView) -> Bool { String(describing: type(of: view)).contains("HostingView") }
    private func dump(_ title: String, _ row: UIStackView) {
        let text = ([row] + all(row)).map { view in
            let frame = view.convert(view.bounds, to: row)
            let kind = isHosted(view) ? "H" : view is UIStackView ? "S" : "V"
            let resist = Int(view.contentCompressionResistancePriority(for: .horizontal).rawValue)
            return "\(kind)[\((frame.minX * 10).rounded() / 10),\((frame.width * 10).rounded() / 10)]r\(resist)\(view.hasAmbiguousLayout ? "?" : "")"
        }.joined(separator: " ")
        print("PROBE NEST \(title): \(text)")
    }
    private func widthZero(_ view: UIView, _ priority: Float) -> [NSLayoutConstraint] {
        view.constraints.filter { $0.firstAttribute == .width && $0.secondItem == nil && $0.constant == 0 && $0.priority.rawValue == priority && $0.relation == .equal }
    }

    func testWhatHoldsTheNestedRow() {
        let kinds = ["natnest", "column+natnest", "fillcolumn+natnest", "overlay+natnest", "card+natnest", "nest+natnest", "inscroll+natnest",
                     "field+natnest", "text+natnest", "natnest+column", "natnest+fillcolumn", "natnest+overlay", "natnest+card", "natnest+nest"]
        for (natural, width) in [(1, 354), (0, 0), (1, 0)] as [(Int32, CGFloat)] {
            for kind in kinds {
                let row = mount(["route,secondary,,Go,\(kind)", "save,secondary,,Save"], width, natural)
                dump("\(kind) in \(natural == 1 ? "natural" : "plain") \(width) as built", row)
                let resistances = all(row).filter(isHosted).map { ($0, $0.contentCompressionResistancePriority(for: .horizontal)) }
                for (view, now) in resistances where now.rawValue < 952 { view.setContentCompressionResistancePriority(UILayoutPriority(952), for: .horizontal) }
                settle()
                dump("\(kind) \(natural) \(width) hosted at 952", row)
                for (view, now) in resistances { view.setContentCompressionResistancePriority(now, for: .horizontal) }
                let pulls = ([row] + all(row)).flatMap { widthZero($0, 951) }
                NSLayoutConstraint.deactivate(pulls)
                settle()
                dump("\(kind) \(natural) \(width) without \(pulls.count) pulls", row)
                row.removeFromSuperview()
            }
        }
    }

    func testWhetherTheEmptyViewNeedsItsOwnWidth() {
        for kind in ["", "natnest", "column", "overlay", "scroll", "field"] {
            for open in [false, true] {
                let row = mount(["route,secondary,,Go,\(kind)", "save,secondary,,Save"], 354)
                if open { row.insertArrangedSubview(UIView(), at: 1); settle() }
                dump("empty view at 1, \(kind), open child \(open)", row)
                NSLayoutConstraint.deactivate(([row] + all(row)).flatMap { widthZero($0, 1) })
                settle()
                dump("empty view free, \(kind), open child \(open)", row)
                row.removeFromSuperview()
            }
        }
    }
}
