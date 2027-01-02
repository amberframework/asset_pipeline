import UIKit
import XCTest

let settleLogs = NSTemporaryDirectory()

func settleAppend(_ file: String, _ line: String) {
    print("PROBE \(file): \(line)")
    let path = settleLogs + file
    if !FileManager.default.fileExists(atPath: path) { FileManager.default.createFile(atPath: path, contents: nil) }
    let handle = FileHandle(forWritingAtPath: path)!
    handle.seekToEndOfFile(); handle.write((line + "\n").data(using: .utf8)!); handle.closeFile()
}

/// Ends the process when one case takes longer than the limit in limit.txt.
final class SettleWatchdog {
    static let shared = SettleWatchdog()
    private let lock = NSLock(); private var since = Date(); private var now = ""; private var resume = -1; private var on = false
    private let limit: TimeInterval
    private init() {
        limit = TimeInterval((try? String(contentsOfFile: settleLogs + "limit.txt", encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "") ?? 25
        Thread.detachNewThread { [self] in
            while true {
                Thread.sleep(forTimeInterval: 0.5)
                lock.lock(); let bad = on && Date().timeIntervalSince(since) > limit; let what = now; let next = resume; lock.unlock()
                if bad {
                    print("RESULT FROZEN after \(limit) s: \(what)"); fflush(stdout)
                    settleAppend("frozen.txt", what)
                    if next >= 0 { try? String(next).write(toFile: settleLogs + "grid-start.txt", atomically: true, encoding: .utf8) }
                    exit(9)
                }
            }
        }
    }
    func begin(_ what: String, resume next: Int = -1) { lock.lock(); since = Date(); now = what; resume = next; on = true; lock.unlock() }
    func end() { lock.lock(); on = false; lock.unlock() }
}

final class SettleProbeTests: CascadeWindowTestCase {
    private typealias Mount = @convention(c) (UnsafePointer<CChar>, Double, Int32) -> UnsafeMutableRawPointer
    private typealias Update = @convention(c) (UnsafePointer<CChar>, Double, Int32) -> Int32
    private func function<T>(_ name: String, as type: T.Type) -> T {
        unsafeBitCast(dlsym(UnsafeMutableRawPointer(bitPattern: -2), name)!, to: type)
    }
    private func turns(_ quick: Bool) {
        if quick {
            for _ in 0..<3 { window.layoutIfNeeded(); RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.03)) }
        } else { settle() }
    }
    private func mount(_ c: [String], _ width: CGFloat, natural: Bool = true, quick: Bool = false) -> UIStackView {
        let p = function("cascade_row_mount", as: Mount.self)(c.joined(separator: ";"), Double(width), natural ? 1 : 0)
        let row = Unmanaged<UIStackView>.fromOpaque(p).takeUnretainedValue()
        let root = window.rootViewController!.view!
        root.addSubview(row)
        row.translatesAutoresizingMaskIntoConstraints = false
        row.topAnchor.constraint(equalTo: root.safeAreaLayoutGuide.topAnchor, constant: 40).isActive = true
        row.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 24).isActive = true
        turns(quick)
        return row
    }
    private func change(_ c: [String], _ width: CGFloat, natural: Bool = true, quick: Bool = false) {
        let kept = function("cascade_row_update", as: Update.self)(c.joined(separator: ";"), Double(width), natural ? 1 : 0)
        XCTAssertEqual(kept, 1, "remounted"); turns(quick)
    }
    private func hosted(_ view: UIView) -> Bool { String(describing: type(of: view)).contains("HostingView") }
    private func below(_ view: UIView, in row: UIView) -> [CGRect] {
        let children = (view as? UIStackView)?.arrangedSubviews ?? view.subviews
        return children.flatMap { child -> [CGRect] in
            let counts = hosted(child) || child is UIStackView || child is UIScrollView || child is UIControl || view === row
            return (counts ? [child.convert(child.bounds, to: row)] : []) + (hosted(child) ? [] : below(child, in: row))
        }
    }
    private func text(_ f: [CGRect]) -> String { f.map { String(format: "%.1f+%.1f", $0.minX, $0.width) }.joined(separator: " ") }
    private func differs(_ a: [CGRect], _ b: [CGRect]) -> Bool {
        a.count != b.count || zip(a, b).contains { abs($0.minX - $1.minX) > 0.5 || abs($0.width - $1.width) > 0.5 || abs($0.height - $1.height) > 0.5 }
    }

    /// The case in replay.txt: natural|width|row|row...
    func testReplay() throws {
        for line in try String(contentsOfFile: settleLogs + "replay.txt", encoding: .utf8).split(separator: "\n") {
            let parts = line.components(separatedBy: "|"), natural = parts[0] == "true", width = CGFloat(Double(parts[1])!)
            SettleWatchdog.shared.begin(String(line))
            let start = Date()
            let row = mount(parts[2].components(separatedBy: ";"), width, natural: natural)
            for next in parts.dropFirst(3) { change(next.components(separatedBy: ";"), width, natural: natural) }
            let done = "RESULT replay done in \(String(format: "%.1f", Date().timeIntervalSince(start))) s: \(line) :: \(text(below(row, in: row)))"
            print(done); settleAppend("replay-done.txt", done)
            row.removeFromSuperview(); SettleWatchdog.shared.end()
        }
    }

    private func short(_ view: UIView) -> String {
        let name = String(describing: type(of: view))
        return (name.count > 44 ? String(name.prefix(44)) + "…" : name) + String(format: "@%04x", UInt(bitPattern: Unmanaged.passUnretained(view).toOpaque().hashValue) & 0xffff)
    }
    private func dump(_ view: UIView, in row: UIView, _ depth: Int, _ out: inout [String]) {
        let f = view.convert(view.bounds, to: row), pad = String(repeating: "  ", count: depth)
        out.append(String(format: "%@%@ x=%.1f w=%.1f h=%.1f intrinsic=%.1f hug=%.0f resist=%.0f ambiguous=%@", pad, short(view), f.minX, f.width, f.height,
                          view.intrinsicContentSize.width, view.contentHuggingPriority(for: .horizontal).rawValue,
                          view.contentCompressionResistancePriority(for: .horizontal).rawValue, view.hasAmbiguousLayout ? "YES" : "no"))
        for c in view.constraints where c.firstAttribute != .top && c.firstAttribute != .bottom && c.firstAttribute != .height && c.firstAttribute != .centerY {
            out.append("\(pad)  | \(String(describing: c).replacingOccurrences(of: "   (active)", with: ""))")
        }
        if !hosted(view) { for child in view.subviews { dump(child, in: row, depth + 1, &out) } }
    }

    /// Prints every horizontal constraint of the row of review finding MAJOR 1, fresh and updated.
    func testConstraints() throws {
        let first = [",,,X,column", ",primary,,Share,nest", ",primary,,Start route,overlay"], last = [",,,X,column", ",primary,,Share,nest", ",primary,,Go,overlay"]
        for width in [180, 160, 138] as [CGFloat] {
            SettleWatchdog.shared.begin("constraints \(width)")
            var out: [String] = []
            let fresh = mount(last, width)
            out.append("== \(width) fresh: \(text(below(fresh, in: fresh)))"); dump(fresh, in: fresh, 0, &out); fresh.removeFromSuperview()
            let row = mount(first, width)
            out.append("== \(width) before the change: \(text(below(row, in: row)))"); dump(row, in: row, 0, &out)
            change(last, width)
            out.append("== \(width) updated: \(text(below(row, in: row)))"); dump(row, in: row, 0, &out)
            // Does a second layout pass from a clean start move the updated row to the fresh widths?
            row.setNeedsLayout(); for v in row.arrangedSubviews { v.setNeedsLayout(); v.invalidateIntrinsicContentSize() }; settle()
            out.append("== \(width) updated, laid out once more: \(text(below(row, in: row)))")
            // And the same row taken out of the window and put back?
            let root = row.superview!; row.removeFromSuperview(); root.addSubview(row)
            row.topAnchor.constraint(equalTo: root.safeAreaLayoutGuide.topAnchor, constant: 40).isActive = true
            row.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 24).isActive = true; settle()
            out.append("== \(width) updated, out of the window and back: \(text(below(row, in: row)))")
            row.removeFromSuperview()
            try out.joined(separator: "\n").write(toFile: settleLogs + "constraints-\(Int(width)).txt", atomically: true, encoding: .utf8)
            print("RESULT constraints \(width) written, \(out.count) lines")
            SettleWatchdog.shared.end()
        }
    }

    /// Buttons and labels directly in the row: every kind of change against a fresh row.
    func testGrid() {
        var list: [(String, [String], [String])] = []
        for n in [2, 3] {
            for pattern in 0..<(1 << n) {
                for ids in [true, false] {
                    func child(_ slot: Int, _ word: String, _ label: Bool) -> String { "\(ids ? "s\(slot)" : ""),\(label ? "" : "secondary"),,\(word),\(label ? "text" : "")" }
                    let words = ["Save", "Start route", "Download the map"]
                    let kinds = (0..<n).map { (pattern >> $0) & 1 == 1 }
                    let base = (0..<n).map { child($0, words[$0], kinds[$0]) }
                    let tag = "n=\(n) kinds=\(kinds.map { $0 ? "label" : "button" }.joined(separator: "+")) ids=\(ids)"
                    for i in 0..<n {
                        for other in ["Go", "Download the map", "Share"] where other != words[i] && !(other == "Share" && words[i] != "Download the map") {
                            var start = base; start[i] = child(i, other, kinds[i]); list.append(("label \(tag)", start, base))
                        }
                        var end = base; end[i] = child(i, "Go", kinds[i]); list.append(("label \(tag)", base, end))
                        var fewer = base; fewer.remove(at: i); list.append(("insert \(tag)", fewer, base))
                    }
                    for j in 0...n { var more = base; more.insert(child(9, "Share", false), at: j); list.append(("remove \(tag)", more, base)) }
                    list.append(("reorder \(tag)", base.reversed(), base))
                    if n == 3 { list.append(("reorder \(tag)", [base[1], base[2], base[0]], base)) }
                }
            }
        }
        let widths: [CGFloat] = [354, 240, 200, 160, 110, 60]
        let from = Int((try? String(contentsOfFile: settleLogs + "grid-start.txt", encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "") ?? 0
        var wanted: [String: [CGRect]] = [:]
        var index = 0
        var counts: [String: Int] = [:]
        for (tag, start, end) in list {
            for width in widths {
                defer { index += 1 }
                if index < from { continue }
                SettleWatchdog.shared.begin("grid \(index) \(tag) \(width) \(start) -> \(end)", resume: index + 1)
                let key = "\(width)|" + end.joined(separator: ";")
                if wanted[key] == nil { let f = mount(end, width, quick: true); wanted[key] = below(f, in: f); f.removeFromSuperview() }
                let row = mount(start, width, quick: true); change(end, width, quick: true)
                var got = below(row, in: row); row.removeFromSuperview()
                var verdict = "same"
                if differs(got, wanted[key]!) {
                    let f = mount(end, width); let slow = below(f, in: f); f.removeFromSuperview()
                    let again = mount(start, width); change(end, width); got = below(again, in: again); again.removeFromSuperview()
                    verdict = differs(got, slow) ? "DIFFERS updated \(text(got)) fresh \(text(slow))" : "same after the long wait"
                }
                counts[String(verdict.prefix(7)), default: 0] += 1
                if verdict != "same" { settleAppend("grid.txt", "\(index) \(tag) \(width) \(start) -> \(end): \(verdict)") }
                SettleWatchdog.shared.end()
            }
        }
        print("PROBE grid \(index) cases, \(list.count) changes at \(widths.count) widths: \(counts.sorted { $0.key < $1.key })")
    }
}
