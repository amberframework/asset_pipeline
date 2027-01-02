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
    private func compareWithAFreshRow(_ rows: [[String]], widths: [CGFloat], accuracy: CGFloat = 0.5, heights: Bool = true, line: UInt) {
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
                XCTAssertEqual(frame.minX, fresh.minX, accuracy: accuracy, "place of view \(index) in \(width), buttons \(buttons)", line: line)
                XCTAssertEqual(frame.width, fresh.width, accuracy: accuracy, "width of view \(index) in \(width), buttons \(buttons)", line: line)
                if heights {
                    XCTAssertEqual(frame.height, fresh.height, accuracy: 0.5, "height of view \(index) in \(width), buttons \(buttons)", line: line)
                }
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

    // MARK: What natural_widths promises, as measured (sixth review of #304)

    private let saveButton = "a,secondary,,Save"
    private let routeButton = "b,secondary,,Start route"
    private let mapButton = "c,secondary,,Download the map"
    private let shareButton = "d,secondary,,Share"
    private let saveLabel = "l,,,Save,text"
    private let mapLabel = "m,,,Download the map,text"

    /// A changed label, a child that comes, one that leaves and a new order,
    /// each ending in *last*.
    private func everyKindOfChange(to last: [String], shorter: String) -> [[[String]]] {
        [[[shorter] + last.dropFirst(), last], [Array(last.dropFirst()), last], [last + [shareButton], last],
         [[last[last.count - 1]] + last.dropLast(), last]]
    }

    /// Two and three buttons directly in the row are a fresh row after every
    /// kind of change, from a row with room to one far too narrow.
    func testButtonsDirectlyInTheRowAreAFreshRowAtEveryWidth() {
        let changes = everyKindOfChange(to: [saveButton, routeButton, mapButton], shorter: "a,secondary,,Go")
            + everyKindOfChange(to: [saveButton, routeButton], shorter: "a,secondary,,Go")
        for rows in changes {
            withIdsAndWithout(rows) { compareWithAFreshRow($0, widths: [354, 200, 110, 60], line: #line) }
        }
    }

    /// Labels directly in a row that has room for its content are a fresh row
    /// after every kind of change.
    func testLabelsDirectlyInARowWithRoomAreAFreshRow() {
        for rows in everyKindOfChange(to: [saveLabel, routeButton, mapLabel], shorter: "l,,,Go,text") {
            withIdsAndWithout(rows) { compareWithAFreshRow($0, widths: [354], line: #line) }
        }
    }

    /// A row with a label that is too narrow for its content can end with other
    /// widths than a fresh row. In these two cases the first button is 0 points
    /// wide where a fresh row gives it 2, and the second one 55.7 instead of
    /// 53.7; the largest difference measured in any such row is 14 points. A
    /// wrapped label can also have another height (#307).
    func testARowTooNarrowWithALabelEndsNearAFreshRow() {
        let last = [saveButton, routeButton, mapLabel]
        for rows in [[[routeButton, mapLabel], last], [[saveButton, routeButton, "m,,,Go,text"], last]] {
            withIdsAndWithout(rows) { compareWithAFreshRow($0, widths: [160], accuracy: 2.5, heights: false, line: #line) }
        }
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

    // MARK: A changed row ends its layout (sixth review of #304)

    /// Buttons of an exact height in overlays and columns, in a row of 228
    /// points that shares its width. A fourth button comes at the front, so
    /// every button is narrower than its label; in the second case three labels
    /// get longer in the same change. On 341b9e0b the row was laid out without
    /// end after either change.
    func testAChangedRowOfWrappedButtonsEndsItsLayout() {
        let after = ["s4,,,Start route,column", "s3,destructive,,Start route,overlay",
                     "s1,secondary,,Save,overlay", "s2,,,Start route,column"]
        let rowsBefore = [Array(after.dropFirst()),
                          ["s3,destructive,,Save,overlay", "s1,secondary,,X,overlay", "s2,,,Save,column"]]
        for before in rowsBefore {
            within(seconds: 20, "a fourth button comes to \(before) in a row of 228 points") {
                let row = mount(before, width: 228, natural: false)
                change(to: after, width: 228, natural: false)
                XCTAssertEqual(row.arrangedSubviews.count, after.count)
                for view in row.arrangedSubviews {
                    XCTAssertGreaterThanOrEqual(view.frame.minX, -0.5, "\(view.frame)")
                    XCTAssertLessThanOrEqual(view.frame.maxX, 228.5, "\(view.frame)")
                }
                row.removeFromSuperview()
            }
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

    func testAButtonInAScrollView() { checkAButtonInside("inscroll") }

    func testATextField() { checkAButtonInside("field") }

    /// The same views inside a plain inner row, fresh and updated alike. An
    /// overlay is held to that in a row with room; #307 has the narrow ones.
    func testOtherViewsInsideANestedRow() {
        for kind in viewsAroundAButton {
            let widths: [CGFloat] = kind == "overlay" ? [354] : [354, 240, 200, 150]
            for rows in changesOfAButton(inside: "\(kind)+nest") { withIdsAndWithout(rows) { checkAtAnyDepth($0, widths: widths) } }
        }
    }

    private let viewsAroundAButton = ["column", "fillcolumn", "overlay", "card", "nest", "inscroll", "field"]

    /// The button's label gets shorter and longer, and a neighbor leaves.
    private func changesOfAButton(inside kinds: String) -> [[[String]]] {
        let long = "route,secondary,,Start route,\(kinds)", short = "route,secondary,,Go,\(kinds)"
        return [[[long, save], [short, save]], [[short, save], [long, save]], [[long, save, share], [long, share]]]
    }

    // MARK: A natural row inside another one (#307 has its width)

    /// The hosted views and scroll views at any depth below *view*, in the
    /// order in which they stand in their rows.
    private func contents(of view: UIView) -> [UIView] {
        let children = (view as? UIStackView)?.arrangedSubviews ?? view.subviews
        return children.flatMap { (isHosted($0) || $0 is UIScrollView ? [$0] : []) + contents(of: $0) }
    }

    /// The width each view needs: the one it has in the same row with plain
    /// inner rows, or the one it asks for by itself when that is smaller. A
    /// plain row can stretch a button beyond its label.
    private func widthsInPlainInnerRows(_ children: [String], width: CGFloat) -> [CGFloat] {
        let row = mount(children.map { $0.replacingOccurrences(of: "natnest", with: "nest") }, width: width)
        defer { row.removeFromSuperview() }
        return contents(of: row).map { view in
            guard isHosted(view) else { return view.frame.width }
            return min(view.frame.width, view.sizeThatFits(UIView.layoutFittingExpandedSize).width)
        }
    }

    /// Every view of the last row is at least as wide as it needs to be, in a
    /// fresh row and after the changes in *rows*, in an outer row of 354
    /// points, which has room for all of them.
    private func checkShowsItsContent(_ rows: [[String]], line: UInt = #line) {
        let needed = widthsInPlainInnerRows(rows.last!, width: 354)
        for (state, list) in [("fresh", [rows.last!]), ("updated", rows)] {
            let row = mount(list[0], width: 354)
            for children in list.dropFirst() { change(to: children, width: 354) }
            let views = contents(of: row), place = "\(state), \(buttons), \(rows)"
            XCTAssertEqual(views.count, needed.count, "number of views, \(place)", line: line)
            for (index, (view, least)) in zip(views, needed).enumerated() {
                XCTAssertGreaterThanOrEqual(view.frame.width, least - 0.5, "view \(index), \(place)", line: line)
            }
            row.removeFromSuperview()
        }
    }

    /// The nested row stands first, in the middle and last.
    func testAButtonInANestedNaturalRow() {
        let long = "route,secondary,,Start route,natnest", short = "route,secondary,,Go,natnest"
        let changes = changesOfAButton(inside: "natnest") + [
            [[long, save], [long, share]], [[long, save], [long, save]], [[save, long], [save, long, share]],
            [[long, save, share], [share, long, save]], [[long, save, share], [short, save]],
            [[save, short, share], [save, long, share]], [[save, long], [share, short]]]
        for rows in changes { withIdsAndWithout(rows) { checkShowsItsContent($0) } }
    }

    /// Three natural rows deep, and a natural row in a column, an overlay or a
    /// card.
    func testANaturalRowInsideOtherViews() {
        for kind in ["natnest", "column", "fillcolumn", "overlay", "card"] {
            for rows in changesOfAButton(inside: "natnest+\(kind)") { withIdsAndWithout(rows) { checkShowsItsContent($0) } }
        }
    }

    /// Other views inside a natural row that stands in a natural row. A text
    /// field has no content to be as wide as; #307 has its width.
    func testOtherViewsInsideANestedNaturalRow() {
        for kind in viewsAroundAButton where kind != "field" {
            for rows in changesOfAButton(inside: "\(kind)+natnest") { withIdsAndWithout(rows) { checkShowsItsContent($0) } }
        }
    }

    private let close = "close,,bordered,X"

    /// A natural row inside another one keeps all its content, fresh and
    /// updated: while the outer row has room, each of its buttons is as wide
    /// as its own label, and "Save" is whole, one spacing after the nested row
    /// and inside the outer row. The nested row may be wider than its children.
    func testANestedNaturalRowKeepsAllItsContent() {
        let saved = ownWidths([save])[0], x = ownWidths([close])[0]
        withIdsAndWithout([["route,secondary,,Start route,natnest", save], ["route,secondary,,Go,natnest", save]]) { rows in
            for (before, last, label) in [(rows[0], rows[0], "Start route"), (rows[1], rows[1], "Go"),
                                          (rows[0], rows[1], "Go"), (rows[1], rows[0], "Start route")] {
                let own = ownWidths(["a,secondary,,\(label)"])[0]
                for width in [354, 240] as [CGFloat] {
                    XCTAssertLessThanOrEqual(own + 4 + x + 12 + saved, width, "the outer row has room")
                    let row = mount(before, width: width)
                    change(to: last, width: width)
                    let nested = row.arrangedSubviews[0] as! UIStackView, place = "in \(width), \(buttons), \(before) to \(last)"
                    let kept = row.arrangedSubviews[1].frame
                    XCTAssertEqual(nested.arrangedSubviews[0].frame.width, own, accuracy: 0.5, "\(label) \(place)")
                    XCTAssertEqual(nested.arrangedSubviews[1].frame.width, x, accuracy: 0.5, "X \(place)")
                    XCTAssertEqual(nested.arrangedSubviews[1].frame.minX, own + 4, accuracy: 0.5, "place of X \(place)")
                    XCTAssertGreaterThanOrEqual(nested.frame.width, own + 4 + x - 0.5, "nested row \(place)")
                    XCTAssertEqual(kept.minX, nested.frame.maxX + 12, accuracy: 0.5, "Save \(place)")
                    XCTAssertEqual(kept.width, saved, accuracy: 0.5, "width of Save \(place)")
                    XCTAssertLessThanOrEqual(kept.maxX, width + 0.5, "inside the row \(place)")
                    row.removeFromSuperview()
                }
            }
        }
    }

    // MARK: Views inside a nested natural row (fourth review of #304)

    private func firstView(in view: UIView, where isWanted: (UIView) -> Bool) -> UIView? {
        if isWanted(view) { return view }
        for subview in view.subviews {
            if let found = firstView(in: subview, where: isWanted) { return found }
        }
        return nil
    }

    private func firstView(of kind: AnyClass, in view: UIView) -> UIView? {
        firstView(in: view) { $0.isKind(of: kind) }
    }

    private func isHosted(_ view: UIView) -> Bool { String(describing: type(of: view)).contains("HostingView") }

    /// How wide the first wanted view is in a 354 point natural row of
    /// *child* and "Save"; -1 when the row has no such view.
    private func width(in child: String, where isWanted: (UIView) -> Bool) -> CGFloat {
        let row = mount([child, save], width: 354)
        defer { row.removeFromSuperview() }
        return firstView(in: row, where: isWanted)?.frame.width ?? -1
    }

    /// *leaf* in each of *places* inside a nested natural row: at least as wide
    /// as in a plain inner row, and as by itself unless it *wraps*: a column
    /// makes a long text narrower in both rows.
    private func checkIsDrawnAsInAPlainRow(_ leaf: String, _ kind: AnyClass, wraps: Bool = false, line: UInt = #line) {
        checkIsDrawnAsInAPlainRow(leaf, wraps: wraps, line: line) { $0.isKind(of: kind) }
    }

    private func checkIsDrawnAsInAPlainRow(_ leaf: String, in places: [String] = ["column", "fillcolumn", "overlay"],
                                           wraps: Bool = false, line: UInt = #line, where isWanted: (UIView) -> Bool) {
        let own = ownWidths([leaf])[0]
        XCTAssertGreaterThan(own, 0, "\(leaf) has a width of its own", line: line)
        for around in places {
            let plain = width(in: "\(leaf)+\(around)+nest", where: isWanted)
            let natural = width(in: "\(leaf)+\(around)+natnest", where: isWanted)
            if !wraps || around == "overlay" {
                XCTAssertGreaterThanOrEqual(natural, own - 0.5, "\(leaf) in \(around): its own width", line: line)
            }
            XCTAssertGreaterThanOrEqual(natural, plain - 0.5, "\(leaf) in \(around): as in a plain inner row", line: line)
        }
    }

    func testAButtonAndALabelInANestedNaturalRowAreDrawnAsInAPlainRow() {
        checkIsDrawnAsInAPlainRow("b,secondary,,Go", where: isHosted)
        checkIsDrawnAsInAPlainRow("t,,,A long caption below,text", in: ["column", "fillcolumn"], wraps: true, where: isHosted)
    }

    /// A long label in an overlay takes two lines in a nested natural row and
    /// one in a plain inner row (#307). Its whole text is drawn.
    func testALabelInAnOverlayInANestedNaturalRowShowsItsWholeText() {
        let row = mount(["t,,,A long caption below,text+overlay+natnest", save], width: 354)
        defer { row.removeFromSuperview() }
        guard let label = firstView(in: row, where: isHosted) else { return XCTFail("the row has no label") }
        let whole = label.sizeThatFits(CGSize(width: label.bounds.width, height: 10_000))
        XCTAssertGreaterThan(whole.height, 0, "the label has a height of its own")
        XCTAssertGreaterThanOrEqual(label.frame.height, whole.height - 0.5)
        XCTAssertGreaterThanOrEqual(label.frame.width, whole.width - 0.5)
    }

    func testARichTextInANestedNaturalRowIsDrawnAsInAPlainRow() {
        checkIsDrawnAsInAPlainRow("r,,,Some rich text,rich", UITextView.self, wraps: true)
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
