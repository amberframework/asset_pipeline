import UIKit
import XCTest

/// Rows of buttons mounted and changed through `UI::MountedScreen`, in a real
/// window. A changed row is compared with a freshly mounted row of the same
/// children. The rows are written as `row_host.cr` reads them.
final class CascadeRowTests: CascadeWindowTestCase {
    private typealias Mount = @convention(c) (UnsafePointer<CChar>, Double, Int32) -> UnsafeMutableRawPointer
    private typealias Update = @convention(c) (UnsafePointer<CChar>, Double, Int32) -> Int32

    private func function<T>(_ name: String, as type: T.Type) -> T {
        unsafeBitCast(dlsym(UnsafeMutableRawPointer(bitPattern: -2), name)!, to: type)
    }

    private let spacer = "~"
    private let start = "start,primary,,Start route"
    private let save = "save,secondary,,Save"
    private let share = "share,secondary,,Share"
    private let go = "go,primary,,Go"
    private let download = "download,secondary,,Download the map"

    /// Mounts a row of *children*, *width* points wide or as wide as it likes.
    private func mount(_ children: [String], width: CGFloat?, natural: Bool = true) -> UIStackView {
        let pointer = function("cascade_row_mount", as: Mount.self)(
            children.joined(separator: ";"), Double(width ?? 0), natural ? 1 : 0)
        let row = Unmanaged<UIStackView>.fromOpaque(pointer).takeUnretainedValue()
        show(row)
        return row
    }

    /// Changes the mounted row, which has to stay the same native stack.
    private func change(to children: [String], width: CGFloat?, natural: Bool = true) {
        let kept = function("cascade_row_update", as: Update.self)(
            children.joined(separator: ";"), Double(width ?? 0), natural ? 1 : 0)
        XCTAssertEqual(kept, 1, "the row was mounted again")
        settle()
    }

    /// The frames of the row's children, without the empty view after them.
    private func frames(_ children: [String], width: CGFloat?) -> [CGRect] {
        let row = mount(children, width: width)
        defer { row.removeFromSuperview() }
        return row.arrangedSubviews.prefix(children.count).map(\.frame)
    }

    private func ownWidths(_ children: [String]) -> [CGFloat] {
        children.map { $0 == spacer ? 0 : frames([$0], width: nil)[0].width }
    }

    private func neededWidth(_ children: [String]) -> CGFloat {
        ownWidths(children).reduce(0, +) + 12 * CGFloat(max(children.count - 1, 0))
    }

    /// Every button is as wide as its own label, and 12 points separate two
    /// neighbors, from the leading edge on.
    private func checkOwnWidths(_ row: UIStackView, _ children: [String], _ message: String) {
        var edge: CGFloat = 0
        for (index, (view, own)) in zip(row.arrangedSubviews, ownWidthsOf(children)).enumerated() {
            if children[index] != spacer {
                XCTAssertEqual(view.frame.width, own, accuracy: 0.5, "\(message), width of child \(index)")
            }
            XCTAssertEqual(view.frame.minX, edge, accuracy: 0.5, "\(message), place of child \(index)")
            edge = view.frame.maxX + 12
        }
    }

    /// Own widths, measured once: a measurement mounts another row.
    private var knownWidths: [String: CGFloat] = [:]
    private func ownWidthsOf(_ children: [String]) -> [CGFloat] { children.map { knownWidths[$0] ?? -1 } }

    /// Mounts the first row, checks it, changes it step by step to the last
    /// one, and compares it with a fresh row of the same children: at a phone's
    /// width, with 8 points to spare, at the exact width, and too narrow. All
    /// of it with ids on the buttons, and again without.
    private func checkChange(_ rows: [[String]], line: UInt = #line) {
        withIdsAndWithout(rows) { checkChangeOnce($0, line: line) }
    }

    private func checkChangeOnce(_ rows: [[String]], line: UInt) {
        for child in Set(rows.joined()) { knownWidths[child] = ownWidths([child])[0] }
        let last = rows.last!
        let needed = neededWidth(last).rounded(.up)
        for width in [354, needed + 8, needed] where width > 0 {
            let fresh = mount(last, width: width)
            checkOwnWidths(fresh, last, "fresh row in \(width), buttons \(buttons)")
            let wanted = fresh.arrangedSubviews.map(\.frame)
            let wantedRules = rules(fresh)
            fresh.removeFromSuperview()

            let row = mount(rows[0], width: width)
            if width >= neededBy(rows[0]) { checkOwnWidths(row, rows[0], "before the change in \(width), buttons \(buttons)") }
            for next in rows.dropFirst() { change(to: next, width: width) }
            checkOwnWidths(row, last, "after the change in \(width), buttons \(buttons)")
            let got = row.arrangedSubviews.map(\.frame)
            XCTAssertEqual(got.count, wanted.count, "views in the row in \(width), buttons \(buttons)", line: line)
            XCTAssertEqual(rules(row), wantedRules, "resistance and space of each view in \(width), buttons \(buttons)", line: line)
            for (index, (frame, fresh)) in zip(got, wanted).enumerated() {
                XCTAssertEqual(frame.minX, fresh.minX, accuracy: 0.5, "place of view \(index) in \(width), buttons \(buttons)", line: line)
                XCTAssertEqual(frame.width, fresh.width, accuracy: 0.5, "width of view \(index) in \(width), buttons \(buttons)", line: line)
                XCTAssertEqual(frame.height, fresh.height, accuracy: 0.5, "height of view \(index) in \(width), buttons \(buttons)", line: line)
            }
            row.removeFromSuperview()
        }
        compareWithAFreshRow(rows, widths: tooNarrow(for: last), line: line)
    }

    /// The resistance of each view in *row* and the space after it. UIKit names
    /// the row's own spacing by a value of its own, so that one reads as 12.
    private func rules(_ row: UIStackView) -> [[CGFloat]] {
        row.arrangedSubviews.map { view in
            let space = row.customSpacing(after: view)
            return [CGFloat(view.contentCompressionResistancePriority(for: .horizontal).rawValue),
                    space == UIStackView.spacingUseDefault ? 12 : space]
        }
    }

    private func neededBy(_ children: [String]) -> CGFloat {
        ownWidthsOf(children).reduce(0, +) + 12 * CGFloat(max(children.count - 1, 0))
    }

    // MARK: Buttons with ids and without

    /// "with ids" or "without ids", for the messages.
    private var buttons = ""

    /// Runs *check* with an id on every child, and then with none. A child
    /// with an id is matched by it, so it stays when a neighbor leaves. One
    /// without is matched by its place, and takes what the new child there
    /// shows. A spacer has no id.
    private func withIdsAndWithout(_ rows: [[String]], _ check: ([[String]]) -> Void) {
        buttons = "with ids"
        check(rows.map { row in
            row.enumerated().map { $1.hasPrefix(",") ? "child\($0)\($1)" : $1 }
        })
        buttons = "without ids"
        check(rows.map { row in
            row.map { $0 == spacer ? $0 : String($0[$0.firstIndex(of: ",")!...]) }
        })
        buttons = ""
    }

    // MARK: Changes of a natural_widths row

    func testAppendAButton() { checkChange([[start, save], [start, save, share]]) }

    func testAppendALongButton() { checkChange([[go], [go, download]]) }

    func testInsertFirst() { checkChange([[save, share], [start, save, share]]) }

    func testInsertInTheMiddle() {
        checkChange([[start, share], [start, save, share]])
        checkChange([[go, save], [go, download, save]])
    }

    /// With ids the first button leaves. Without them each button takes the
    /// label of the next one and the last button leaves.
    func testRemoveFirst() {
        checkChange([[start, save, share], [save, share]])
        checkChange([["start,secondary,,Start route", save, share], [save, share]])
    }

    func testRemoveLast() { checkChange([[start, save, share], [start, save]]) }

    func testChangeTheRoleOfTheFirst() {
        checkChange([["a,secondary,,Save changes", "b,secondary,,Cancel"], ["a,primary,,Save changes", "b,secondary,,Cancel"]])
    }

    func testChangeTheRoleOfTheLast() {
        checkChange([["a,primary,,Save changes", "b,secondary,,Cancel"], ["a,primary,,Save changes", "b,destructive,,Cancel"]])
    }

    func testChangeTheStyle() {
        checkChange([["a,,bordered,Save changes", "b,,bordered,Cancel"], ["a,,prominent,Save changes", "b,,bordered,Cancel"]])
        checkChange([["a,,bordered,Save changes", "b,,bordered,Cancel"], ["a,,bordered,Save changes", "b,,prominent,Cancel"]])
    }

    /// The same button gets another label, and another button takes its place.
    func testChangeTheLabel() {
        checkChange([[go, "save,secondary,,Save"], [go, "save,secondary,,Download the map"]])
        checkChange([[go, save], [go, download]])
    }

    func testReorder() { checkChange([[start, save, share], [share, start, save]]) }

    func testARowThatStartsEmpty() { checkChange([[], [start, save]]) }

    func testARowThatIsEmptiedAndFilledAgain() { checkChange([[start, save], [], [start, save]]) }

    func testASpacerComes() {
        checkChange([[start, save], [start, spacer, save]])
        checkChange([[start, save], [start, save, spacer]])
    }

    func testASpacerGoes() { checkChange([[start, spacer, save], [start, save]]) }

    // MARK: Changes in a squeezed row

    /// These get an id for their place, or none, so each button stays and
    /// takes what the new button in its place shows.
    private let longFirst = ",secondary,,Start route"
    private let shortSecond = ",secondary,,Save"

    /// Mounts "Start route", "Save", "Share" in a row too narrow for them,
    /// changes it to *children*, and compares it with a fresh row: with 8
    /// points to spare, at the exact width, and 10, 25 and 40 points too narrow.
    private func checkInASqueezedRow(_ children: [String], line: UInt = #line) {
        checkSqueezed([longFirst, shortSecond, ",secondary,,Share"], children, line: line)
    }

    /// Changes the squeezed row *before* to *children* and compares it with a
    /// fresh one, as above.
    private func checkSqueezed(_ before: [String], _ children: [String], line: UInt = #line) {
        withIdsAndWithout([before, children]) { rows in
            for child in Set(rows.joined()) { knownWidths[child] = ownWidths([child])[0] }
            let needed = neededBy(rows[1]).rounded(.up)
            XCTAssertGreaterThan(neededBy(rows[0]), needed + 8, "the first row is not squeezed", line: line)
            compareWithAFreshRow(rows, widths: [needed + 8, needed] + tooNarrow(for: rows[1]), line: line)
        }
    }

    /// Changes a row that needs no more than *children* do, so it may still
    /// fit: at the exact width of *children*, and too narrow for them.
    private func checkUntilSqueezed(_ before: [String], _ children: [String], line: UInt = #line) {
        withIdsAndWithout([before, children]) { rows in
            for child in Set(rows.joined()) { knownWidths[child] = ownWidths([child])[0] }
            compareWithAFreshRow(rows, widths: [neededBy(rows[1]).rounded(.up)] + tooNarrow(for: rows[1]), line: line)
        }
    }

    /// 10, 25 and 40 points less than *children* need.
    private func tooNarrow(for children: [String]) -> [CGFloat] {
        [10, 25, 40].map { neededBy(children).rounded(.up) - $0 }
    }

    /// Changes the first of *rows* step by step to the last one and compares
    /// the place and size of every view with a fresh row, in each width.
    private func compareWithAFreshRow(_ rows: [[String]], widths: [CGFloat], line: UInt) {
        let last = rows.last!
        for width in widths {
            let fresh = mount(last, width: width)
            let wanted = fresh.arrangedSubviews.map(\.frame)
            fresh.removeFromSuperview()

            let row = mount(rows[0], width: width)
            for next in rows.dropFirst() { change(to: next, width: width) }
            let got = row.arrangedSubviews.map(\.frame)
            XCTAssertEqual(got.count, wanted.count, "views in the row in \(width), buttons \(buttons)", line: line)
            for (index, (frame, fresh)) in zip(got, wanted).enumerated() {
                XCTAssertEqual(frame.minX, fresh.minX, accuracy: 0.5, "place of view \(index) in \(width), buttons \(buttons)", line: line)
                XCTAssertEqual(frame.width, fresh.width, accuracy: 0.5, "width of view \(index) in \(width), buttons \(buttons)", line: line)
                XCTAssertEqual(frame.height, fresh.height, accuracy: 0.5, "height of view \(index) in \(width), buttons \(buttons)", line: line)
            }
            row.removeFromSuperview()
        }
    }

    /// Changes the first button to *first*, then the second one to *second*.
    private func checkInASqueezedRow(first: String, second: String, line: UInt = #line) {
        checkInASqueezedRow([first, shortSecond], line: line)
        checkInASqueezedRow([longFirst, second], line: line)
    }

    func testSqueezedLabel() {
        checkInASqueezedRow([shortSecond, ",secondary,,Share"])
        checkInASqueezedRow(first: ",secondary,,Start the route", second: ",secondary,,Send")
        let before = [longFirst, shortSecond, ",secondary,,Share"]
        checkUntilSqueezed(before, [longFirst, ",secondary,,Download the map"])
        checkUntilSqueezed(before, [shortSecond, longFirst, ",secondary,,Share"])
    }

    func testSqueezedRowThatStaysTheSame() {
        let row = [longFirst, shortSecond, ",secondary,,Share"]
        checkUntilSqueezed(row, row)
    }

    func testSqueezedRole() {
        checkInASqueezedRow(first: ",primary,,Start route", second: ",destructive,,Save")
        checkInASqueezedRow([",destructive,,Start route", shortSecond])
    }

    func testSqueezedStyle() {
        checkInASqueezedRow(first: ",secondary,prominent,Start route", second: ",secondary,borderless,Save")
        checkInASqueezedRow([longFirst, ",secondary,prominent,Save"])
    }

    func testSqueezedIcon() {
        checkInASqueezedRow(first: ",secondary,,Start route,symbol", second: ",secondary,,Save,symbol")
    }

    /// The font is drawn by a label; an iPhone button keeps the system's font.
    func testSqueezedFontSize() {
        checkInASqueezedRow(first: ",secondary,,Start route,size", second: ",secondary,,Save,size")
        checkInASqueezedRow(first: ",,,Start,text+size", second: ",,,Save,text+size")
    }

    func testSqueezedEnabledState() {
        checkInASqueezedRow(first: ",secondary,,Start route,disabled", second: ",secondary,,Save,disabled")
    }

    func testSqueezedColorsAndCorners() {
        checkInASqueezedRow(first: ",secondary,,Start route,background+radius", second: ",secondary,,Save,foreground")
    }

    /// A `UI::Label` takes its next text in place too.
    func testSqueezedText() {
        let before = [",secondary,,Start route", ",,,One,text", ",secondary,,Share"]
        checkSqueezed(before, [",secondary,,Start route", ",,,Two,text"])
        checkSqueezed(before, [",secondary,,Start route", ",,,Two words,text"])
    }

    // MARK: Rows that do not ask for natural widths

    /// Such a row holds its children and nothing else, with UIKit's own
    /// resistance and spacing, and shares its width equally.
    func testARowThatDoesNotAskIsLeftAloneBeforeAndAfterChanges() {
        let changes = [[[go, save], [go, save, share]], [[save, share], [go, save, share]], [[go, save, share], [go, save]],
                       [[go, save, share], [share, go, save]], [[go, save], ["go,secondary,,Go", save]], [[], [go, save]]]
        for rows in changes { withIdsAndWithout(rows, checkChangeLeavesAlone) }
    }

    private func checkChangeLeavesAlone(_ rows: [[String]]) {
        let last = rows.last!
        let fresh = mount(last, width: 354, natural: false)
        let wanted = fresh.arrangedSubviews.map(\.frame)
        fresh.removeFromSuperview()

        let row = mount(rows[0], width: 354, natural: false)
        checkLeftAlone(row, rows[0])
        change(to: last, width: 354, natural: false)
        checkLeftAlone(row, last)
        for (frame, fresh) in zip(row.arrangedSubviews.map(\.frame), wanted) {
            XCTAssertEqual(frame.minX, fresh.minX, accuracy: 0.5, "\(rows)")
            XCTAssertEqual(frame.width, fresh.width, accuracy: 0.5, "\(rows)")
        }
        row.removeFromSuperview()
    }

    private func checkLeftAlone(_ row: UIStackView, _ children: [String]) {
        XCTAssertEqual(row.arrangedSubviews.count, children.count, "\(children)")
        let equal = (354 - 12 * CGFloat(max(children.count - 1, 0))) / CGFloat(max(children.count, 1))
        for view in row.arrangedSubviews {
            XCTAssertEqual(view.contentCompressionResistancePriority(for: .horizontal), .defaultHigh, "\(children)")
            XCTAssertEqual(row.customSpacing(after: view), UIStackView.spacingUseDefault, "\(children)")
            XCTAssertEqual(view.frame.width, equal, accuracy: 0.5, "\(children)")
        }
    }

    // MARK: Fresh rows

    private var rows: [[String]] { [[go, save], [start, save, share], [go, download], [download, go], [save]] }

    /// Every button keeps the width of its own label for as long as the row
    /// fits, down to the last point, 12 points apart from the leading edge.
    func testButtonsKeepTheirLabelWidthWhileTheRowFits() {
        for children in rows {
            let own = ownWidths(children)
            let needed = neededWidth(children)
            for width in [nil, needed.rounded(.up), needed + 8, 354] as [CGFloat?] {
                var edge: CGFloat = 0
                for (frame, wanted) in zip(frames(children, width: width), own) {
                    XCTAssertEqual(frame.width, wanted, accuracy: 0.5, "\(children) in \(String(describing: width))")
                    XCTAssertEqual(frame.minX, edge, accuracy: 0.5, "\(children) in \(String(describing: width))")
                    edge = frame.maxX + 12
                }
            }
        }
    }

    /// A row too narrow for its labels keeps every button inside it, in order.
    func testARowTooNarrowKeepsItsButtonsInside() {
        for children in rows {
            let needed = neededWidth(children)
            for missing in [1, 10, 40] as [CGFloat] {
                var edge: CGFloat = 0
                for frame in frames(children, width: needed - missing) {
                    XCTAssertGreaterThan(frame.width, 0, "\(children)")
                    XCTAssertEqual(frame.minX, edge, accuracy: 0.5, "\(children)")
                    XCTAssertEqual(frame.height, 44, accuracy: 0.5, "\(children)")
                    edge = frame.maxX + 12
                }
                XCTAssertLessThanOrEqual(edge - 12, needed - missing + 0.5, "\(children)")
            }
        }
    }

    // MARK: Every kind of child (STUDY.md of #304)

    /// The hosted views, stacks and scroll views at any depth below *view*,
    /// each with its name and its frame in *row*.
    private func framesBelow(_ view: UIView, in row: UIView) -> [(String, CGRect)] {
        let children = (view as? UIStackView)?.arrangedSubviews ?? view.subviews
        return children.flatMap { child -> [(String, CGRect)] in
            let name = String(describing: type(of: child))
            let counts = name.contains("HostingView") || child is UIStackView || child is UIScrollView
            let own = counts ? [(String(name.prefix(20)), child.convert(child.bounds, to: row))] : []
            return own + framesBelow(child, in: row)
        }
    }

    /// Compares the row after the changes in *rows* with a fresh row of the
    /// last children: every view at any depth, within half a point.
    private func checkAtAnyDepth(_ rows: [[String]], widths: [CGFloat] = [354, 240, 200, 150], line: UInt = #line) {
        for width in widths {
            let fresh = mount(rows.last!, width: width)
            let wanted = framesBelow(fresh, in: fresh)
            fresh.removeFromSuperview()
            let row = mount(rows[0], width: width)
            for children in rows.dropFirst() { change(to: children, width: width) }
            let got = framesBelow(row, in: row)
            let place = "\(buttons), \(rows) in \(width)"
            XCTAssertEqual(got.count, wanted.count, "number of views, \(place)", line: line)
            for (one, other) in zip(got, wanted) {
                XCTAssertEqual(one.1.minX, other.1.minX, accuracy: 0.5, "start of \(other.0), \(place)", line: line)
                XCTAssertEqual(one.1.width, other.1.width, accuracy: 0.5, "width of \(other.0), \(place)", line: line)
                XCTAssertEqual(one.1.height, other.1.height, accuracy: 0.5, "height of \(other.0), \(place)", line: line)
            }
            row.removeFromSuperview()
        }
    }

    /// A button inside *kind* of view: a neighbor changes its label, nothing
    /// changes, a neighbor leaves, comes and moves, and the button's own
    /// label gets shorter and longer.
    private func checkAButtonInside(_ kind: String, line: UInt = #line) {
        let route = "route,,,Route,\(kind)", long = "route,secondary,,Start route,\(kind)", short = "route,secondary,,Go,\(kind)"
        let changes = [[[route, save], [route, share]], [[route, save], [route, save]], [[route, save, share], [route, save]],
                       [[save, route], [save, route, share]], [[route, save, share], [share, route, save]],
                       [[long, save], [short, save]], [[short, save], [long, save]]]
        for rows in changes { withIdsAndWithout(rows) { checkAtAnyDepth($0, line: line) } }
    }

    func testAButtonInAnOverlay() { checkAButtonInside("overlay") }

    func testAButtonInAColumn() { checkAButtonInside("column") }

    func testAButtonInACard() { checkAButtonInside("card") }

    func testAButtonInANestedRow() { checkAButtonInside("nest") }

    func testAButtonInANestedNaturalRow() { checkAButtonInside("natnest") }

    func testAButtonInAScrollView() { checkAButtonInside("inscroll") }

    func testATextField() { checkAButtonInside("field") }

    /// A natural row inside another one: where the nested row stands, a
    /// natural row in a natural row in a natural row, and a natural row in a
    /// column, an overlay or a card.
    func testANaturalRowInsideOtherViews() {
        let changes = [[["route,secondary,,Start route,natnest", save, share], ["route,secondary,,Go,natnest", save]],
                       [[save, "route,secondary,,Go,natnest", share], [save, "route,secondary,,Start route,natnest", share]],
                       [[save, "route,secondary,,Start route,natnest"], [share, "route,secondary,,Go,natnest"]]]
        for rows in changes { withIdsAndWithout(rows) { checkAtAnyDepth($0) } }
        for kind in ["natnest+natnest", "natnest+column", "natnest+fillcolumn", "natnest+overlay", "natnest+card"] {
            checkAButtonTwoViewsDeep(kind)
        }
    }

    /// Other views inside a natural row that stands in a natural row.
    func testOtherViewsInsideANestedNaturalRow() {
        for kind in ["column", "fillcolumn", "overlay", "card", "nest", "inscroll", "field"] {
            checkAButtonTwoViewsDeep("\(kind)+natnest")
        }
    }

    /// The button's label gets shorter and longer, and a neighbor leaves.
    private func checkAButtonTwoViewsDeep(_ kinds: String, line: UInt = #line) {
        let long = "route,secondary,,Start route,\(kinds)", short = "route,secondary,,Go,\(kinds)"
        for rows in [[[long, save], [short, save]], [[short, save], [long, save]], [[long, save, share], [long, share]]] {
            withIdsAndWithout(rows) { checkAtAnyDepth($0, widths: [354, 200], line: line) }
        }
    }

    private let close = "close,,bordered,X"

    /// "One after the other from the leading edge, and the row's spare width
    /// stays free after the last child": a nested natural row is as wide as
    /// its children and gaps, and the next child starts one spacing after it.
    /// In a row that is too narrow its first child gives way, and "Save" stays whole.
    func testTheOuterRowTakesTheSpareWidth() {
        let saved = ownWidths([save])[0]
        withIdsAndWithout([["route,secondary,,Start route,natnest", save], ["route,secondary,,Go,natnest", save]]) { rows in
            for (before, last, label) in [(rows[0], rows[0], "Start route"), (rows[1], rows[1], "Go"),
                                          (rows[0], rows[1], "Go"), (rows[1], rows[0], "Start route")] {
                let content = ownWidths(["a,secondary,,\(label)"])[0] + 4 + ownWidths([close])[0]
                for width in [354, 240, 200, 150] as [CGFloat] {
                    let row = mount(before, width: width)
                    change(to: last, width: width)
                    let nested = row.arrangedSubviews[0] as! UIStackView, place = "in \(width), \(buttons), \(before) to \(last)"
                    let fits = content + 12 + saved <= width
                    let own = nested.arrangedSubviews.prefix(2).map(\.frame.width).reduce(4, +)
                    let wanted = fits ? content : own
                    XCTAssertEqual(nested.frame.width, wanted, accuracy: 0.5, "nested row \(place)")
                    XCTAssertEqual(row.arrangedSubviews[1].frame.minX, wanted + 12, accuracy: 0.5, "Save \(place)")
                    XCTAssertEqual(row.arrangedSubviews[1].frame.width, saved, accuracy: 0.5, "width of Save \(place)")
                    XCTAssertLessThanOrEqual(wanted + 12 + saved, width + 0.5, "inside the row \(place)")
                    row.removeFromSuperview()
                }
            }
        }
    }

    /// The nested row as first, middle and last child, and three rows deep.
    func testANestedRowIsAsWideAsItsChildrenInEveryPlace() {
        for label in ["Start route", "Go"] {
            let nested = "route,secondary,,\(label),natnest", own = ownWidths(["a,secondary,,\(label)"])[0]
            let other = ownWidths([save])[0], x = ownWidths([close])[0]
            let deeper = own + 4 + x + 4 + x
            let cases: [([String], [CGFloat])] = [
                ([nested, save], [own + 4 + x, other]),
                ([save, nested, save], [other, own + 4 + x, other]),
                ([save, nested], [other, own + 4 + x]),
                (["\(nested)+natnest", save], [deeper, other])]
            for (children, widths) in cases {
                var edge: CGFloat = 0
                for (frame, wanted) in zip(frames(children, width: 354), widths) {
                    XCTAssertEqual(frame.minX, edge, accuracy: 0.5, "\(children)")
                    XCTAssertEqual(frame.width, wanted, accuracy: 0.5, "\(children)")
                    edge = frame.maxX + 12
                }
            }
        }
    }

    /// A nested row cuts nothing: each view inside it keeps its own width, and
    /// so does a caption that is as wide as the row, inside a natural row and
    /// inside a plain one.
    func testANestedRowCutsNoOtherView() {
        let go = ownWidths(["a,secondary,,Go"])[0], x = ownWidths([close])[0]
        let caption = ownWidths([",,,A long caption below,text"])[0]
        let small = ownWidths([",,,caption,text"])[0]
        XCTAssertGreaterThan(caption, go + 4 + x + 8, "the caption is the widest")
        let cases: [(String, CGFloat, Bool)] = [
            ("column+natnest", max(go, small) + 4 + x, true), ("overlay+natnest", go + 4 + x, true),
            ("fillcolumn+natnest", caption + 4 + x, true), ("inscroll+natnest", 90 + 4 + x, true),
            ("card+natnest", ownWidths(["a,secondary,,Go,card"])[0] + 4 + x, true),
            ("natnest+column", go + 4 + x, true), ("natnest+overlay", go + 4 + x, true),
            ("natnest+fillcolumn", caption, true), ("natnest+fillcolumn", caption, false)]
        for (kind, wanted, natural) in cases {
            let row = mount(["route,secondary,,Go,\(kind)", save], width: natural ? 354 : nil, natural: natural)
            let frame = row.arrangedSubviews[0].frame
            XCTAssertEqual(frame.width, wanted, accuracy: 0.5, "\(kind), natural \(natural)")
            row.removeFromSuperview()
        }
    }

    // MARK: Views that are not hosted, inside a nested natural row (fourth review of #304)

    private func firstView(of kind: AnyClass, in view: UIView) -> UIView? {
        view.isKind(of: kind) ? view : view.subviews.lazy.compactMap { self.firstView(of: kind, in: $0) }.first
    }

    /// How wide the first view of *kind* is in a 354 point natural row of
    /// *child* and "Save"; -1 when the row has no such view.
    private func width(of kind: AnyClass, in child: String) -> CGFloat {
        let row = mount([child, save], width: 354)
        defer { row.removeFromSuperview() }
        return firstView(of: kind, in: row)?.frame.width ?? -1
    }

    /// *leaf* in a column, a `Fill` column and an overlay inside a nested
    /// natural row: at least as wide as by itself, and as in a plain inner row.
    private func checkIsDrawnAsInAPlainRow(_ leaf: String, _ kind: AnyClass, line: UInt = #line) {
        let own = ownWidths([leaf])[0]
        XCTAssertGreaterThan(own, 0, "\(leaf) has a width of its own", line: line)
        for around in ["column", "fillcolumn", "overlay"] {
            let plain = width(of: kind, in: "\(leaf)+\(around)+nest")
            let natural = width(of: kind, in: "\(leaf)+\(around)+natnest")
            XCTAssertGreaterThanOrEqual(natural, own - 0.5, "\(leaf) in \(around): its own width", line: line)
            XCTAssertGreaterThanOrEqual(natural, plain - 0.5, "\(leaf) in \(around): as in a plain inner row", line: line)
        }
    }

    func testARichTextInANestedNaturalRowIsDrawnAsInAPlainRow() {
        checkIsDrawnAsInAPlainRow("r,,,Some rich text,rich", UITextView.self)
    }

    func testASpinnerInANestedNaturalRowIsDrawnAsInAPlainRow() {
        checkIsDrawnAsInAPlainRow("s,,,,spinner", UIActivityIndicatorView.self)
    }

    func testACircularProgressViewInANestedNaturalRowIsDrawnAsInAPlainRow() {
        checkIsDrawnAsInAPlainRow("p,,,,progress", UIActivityIndicatorView.self)
    }

    func testAnImageInANestedNaturalRowIsDrawnAsInAPlainRow() {
        checkIsDrawnAsInAPlainRow("i,,,,image", UIImageView.self)
    }

    /// A natural row inside a card inside a natural row shows both its buttons
    /// as wide as their own labels.
    func testANaturalRowInACardShowsItsContent() {
        let go = ownWidths(["a,secondary,,Go"])[0], x = ownWidths([close])[0]
        let row = mount(["route,secondary,,Go,natnest+card", save], width: 354)
        defer { row.removeFromSuperview() }
        let nested = firstView(of: UIStackView.self, in: row.arrangedSubviews[0]) as? UIStackView
        let widths = nested?.arrangedSubviews.prefix(2).map(\.frame.width) ?? []
        XCTAssertEqual(widths.count, 2, "the nested row and its two buttons")
        for (width, own) in zip(widths, [go, x]) { XCTAssertEqual(width, own, accuracy: 0.5) }
    }

    private func find<Kind: UIView>(_ kind: Kind.Type, in view: UIView) -> Kind? {
        (view as? Kind) ?? view.subviews.lazy.compactMap { self.find(kind, in: $0) }.first
    }

    /// An update keeps the place of a scrolling child: at the start, in the
    /// middle and at the far end; a neighbor changes, or nothing does.
    private func checkScrollPlace(_ kind: String, line: UInt = #line) {
        withIdsAndWithout([["route,,,Route,\(kind)", save], ["route,,,Route,\(kind)", share]]) { rows in
            for after in [rows[0], rows[1]] {
                let row = mount(rows[0], width: 354)
                let scroll = find(UIScrollView.self, in: row)!
                let farEnd = CGPoint(x: max(scroll.contentSize.width - scroll.bounds.width, 0),
                                     y: max(scroll.contentSize.height - scroll.bounds.height, 0))
                XCTAssertGreaterThan(farEnd.x + farEnd.y, 90, "the content scrolls", line: line)
                for part in [0, 0.5, 1] as [CGFloat] {
                    let place = CGPoint(x: (farEnd.x * part).rounded(), y: (farEnd.y * part).rounded())
                    scroll.contentOffset = place
                    settle()
                    change(to: after, width: 354)
                    XCTAssertTrue(scroll.window != nil, "kept, \(buttons)", line: line)
                    XCTAssertEqual(scroll.contentOffset.x, place.x, accuracy: 0.5, "\(buttons), \(after)", line: line)
                    XCTAssertEqual(scroll.contentOffset.y, place.y, accuracy: 0.5, "\(buttons), \(after)", line: line)
                    change(to: rows[0], width: 354)
                }
                row.removeFromSuperview()
            }
        }
    }

    func testAnUpdateKeepsTheHorizontalScrollPlace() { checkScrollPlace("scroll") }

    func testAnUpdateKeepsTheVerticalScrollPlace() { checkScrollPlace("vscroll") }

    /// A text field keeps the keyboard focus and the selected text.
    func testAnUpdateKeepsFocusAndSelection() {
        withIdsAndWithout([["route,,,Route,field", save], ["route,,,Route,field", share]]) { rows in
            let row = mount(rows[0], width: 354)
            let field = find(UITextField.self, in: row)!
            window.makeKey()
            XCTAssertTrue(field.becomeFirstResponder())
            field.insertText("Hello")
            settle()
            let from = field.position(from: field.beginningOfDocument, offset: 1)!
            let to = field.position(from: field.beginningOfDocument, offset: 3)!
            field.selectedTextRange = field.textRange(from: from, to: to)
            change(to: rows[1], width: 354)
            XCTAssertTrue(field.isFirstResponder, "focus, \(buttons)")
            let selected = field.selectedTextRange.map { field.text(in: $0) ?? "" }
            XCTAssertEqual(selected, "el", "selection, \(buttons)")
            row.removeFromSuperview()
        }
    }
}
