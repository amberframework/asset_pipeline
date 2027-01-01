import UIKit
import XCTest

/// Prints how wide views that are not hosted come out inside a plain and a
/// natural inner row, and the widths of nested natural rows.
final class ContentProbeTests: CascadeWindowTestCase {
    private typealias Mount = @convention(c) (UnsafePointer<CChar>, Double, Int32) -> UnsafeMutableRawPointer
    private func mount(_ children: [String], _ width: CGFloat) -> UIStackView {
        let name = "cascade_row_mount"
        let mount = unsafeBitCast(dlsym(UnsafeMutableRawPointer(bitPattern: -2), name)!, to: Mount.self)
        let row = Unmanaged<UIStackView>.fromOpaque(mount(children.joined(separator: ";"), Double(width), 1)).takeUnretainedValue()
        show(row)
        return row
    }
    private func first(_ kind: AnyClass, in view: UIView) -> UIView? {
        view.isKind(of: kind) ? view : view.subviews.lazy.compactMap { self.first(kind, in: $0) }.first
    }
    private func size(_ kind: AnyClass, _ child: String, _ width: CGFloat = 354) -> String {
        let row = mount([child, "save,secondary,,Save"], width)
        defer { row.removeFromSuperview() }
        guard let view = first(kind, in: row) else { return "none" }
        return String(format: "%.2fx%.2f", view.frame.width, view.frame.height)
    }

    func testKindsOfView() {
        let leaves: [(String, AnyClass)] = [("r,,,Some rich text,rich", UITextView.self), ("s,,,,spinner", UIActivityIndicatorView.self),
                                            ("p,,,,progress", UIActivityIndicatorView.self), ("i,,,,image", UIImageView.self)]
        for (leaf, kind) in leaves {
            let alone = mount([leaf], 0); let own = alone.arrangedSubviews[0].frame.size; alone.removeFromSuperview()
            print("PROBE \(leaf) own \(String(format: "%.2fx%.2f", own.width, own.height)) directly \(size(kind, leaf))")
            for around in ["column", "fillcolumn", "overlay"] {
                print("PROBE \(leaf) \(around): plain inner row \(size(kind, "\(leaf)+\(around)+nest")) natural inner row \(size(kind, "\(leaf)+\(around)+natnest"))")
            }
        }
    }

    func testNestedRows() {
        for label in ["Start route", "Go"] {
            for kind in ["natnest", "natnest+card", "nest"] {
                for width in [354, 240, 200, 150] as [CGFloat] {
                    let row = mount(["route,secondary,,\(label),\(kind)", "save,secondary,,Save"], width)
                    let outer = row.arrangedSubviews[0], save = row.arrangedSubviews[1]
                    let nested = (outer as? UIStackView) ?? (outer.subviews.lazy.compactMap { self.first(UIStackView.self, in: $0) }.first as? UIStackView)
                    let inner = nested?.arrangedSubviews.map { String(format: "%.2f", $0.frame.width) } ?? []
                    print("PROBE \(label) \(kind) in \(width): first child \(String(format: "%.2f", outer.frame.width)) nested row \(String(format: "%.2f", nested?.frame.width ?? -1)) its views \(inner) Save at \(String(format: "%.2f", save.frame.minX)) wide \(String(format: "%.2f", save.frame.width))")
                    row.removeFromSuperview()
                }
            }
        }
    }
}
