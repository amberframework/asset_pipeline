import UIKit
import XCTest

/// Compares changed squeezed rows with fresh ones, with steps left out:
/// m0 the head, m1 equal resistances, m2 no showing, m3 no measuring, m4 neither.
final class TraceStepsTests: CascadeWindowTestCase {
    private typealias Mount = @convention(c) (UnsafePointer<CChar>, Double, Int32) -> UnsafeMutableRawPointer
    private typealias Update = @convention(c) (UnsafePointer<CChar>, Double, Int32) -> Int32
    private typealias SetMode = @convention(c) (Int32) -> Void
    private func f<T>(_ name: String, _ type: T.Type) -> T {
        unsafeBitCast(dlsym(UnsafeMutableRawPointer(bitPattern: -2), name)!, to: type)
    }
    private func mount(_ c: [String], _ w: CGFloat) -> UIStackView {
        let p = f("cascade_row_mount", Mount.self)(c.joined(separator: ";"), Double(w), 1)
        let row = Unmanaged<UIStackView>.fromOpaque(p).takeUnretainedValue()
        show(row)
        return row
    }
    private func widths(_ row: UIStackView) -> [Double] { row.arrangedSubviews.map { Double(($0.frame.width * 100).rounded() / 100) } }
    private func differ(_ a: [Double], _ b: [Double]) -> Bool { a.count != b.count || zip(a, b).contains { abs($0 - $1) > 0.5 } }

    func testTrace() {
        let setMode = f("ap_proof_set_mode", SetMode.self)
        let A = ",secondary,,Start route", B = ",secondary,,Save", C = ",secondary,,Share", D = ",secondary,,Download the map"
        let cases: [(String, [String], [String])] = [
            ("remove first", [A, B, C], [B, C]), ("label", [A, B, C], [A, D]), ("label same count", [A, B, C], [B, A, C]),
            ("label first", [A, B, C], [",secondary,,Start the route", B]), ("label second", [A, B, C], [A, ",secondary,,Send"]),
            ("disabled", [A, B, C], [A, B + ",disabled"]), ("background", [A, B, C], [A + ",background+radius", B]),
            ("foreground", [A, B, C], [A, B + ",foreground"]), ("role", [A, B, C], [",destructive,,Start route", B]),
            ("style", [A, B, C], [A, ",secondary,prominent,Save"]), ("borderless", [A, B, C], [A, ",secondary,borderless,Save"]),
            ("symbol", [A, B, C], [A + ",symbol", B]), ("size", [A, B, C], [A + ",size", B]),
            ("text size first", [A, B, C], [",,,Start,text+size", B]), ("text size second", [A, B, C], [A, ",,,Save,text+size"]),
            ("text", [A, ",,,One,text", C], [A, ",,,Two words,text"]), ("nothing changes", [A, B, C], [A, B, C]),
        ]
        var bad = [Int32: Int](), all = [Int32: Int](), unsteady = [Int32: Int]()
        for (name, from, to) in cases {
            setMode(0)
            var needed: CGFloat = 12 * CGFloat(to.count - 1)
            for child in to { let r = mount([child], 0); needed += r.arrangedSubviews[0].frame.width; r.removeFromSuperview() }
            needed = needed.rounded(.up)
            for width in [needed, needed - 10, needed - 25, needed - 40] {
                for mode in [0, 1, 2, 3, 4] as [Int32] {
                    setMode(mode)
                    let fresh = mount(to, width); let wanted = widths(fresh); fresh.removeFromSuperview()
                    let again = mount(to, width); let wantedAgain = widths(again); again.removeFromSuperview()
                    let row = mount(from, width); let before = widths(row)
                    let kept = f("cascade_row_update", Update.self)(to.joined(separator: ";"), Double(width), 1)
                    settle()
                    let got = widths(row); row.removeFromSuperview()
                    all[mode, default: 0] += 1
                    if differ(got, wanted) { bad[mode, default: 0] += 1 }
                    if differ(wantedAgain, wanted) { unsteady[mode, default: 0] += 1 }
                    print("TRACE \(name) | \(width) of \(needed) | m\(mode) \(differ(got, wanted) ? "DIFF" : "same") | fresh \(wanted) | got \(got) | before \(before) | kept \(kept)\(differ(wantedAgain, wanted) ? " | UNSTEADY \(wantedAgain)" : "")")
                }
            }
        }
        for mode in all.keys.sorted() { print("TRACE TOTAL m\(mode): \(bad[mode] ?? 0) of \(all[mode]!) differ, \(unsteady[mode] ?? 0) fresh rows unsteady") }
    }
}
