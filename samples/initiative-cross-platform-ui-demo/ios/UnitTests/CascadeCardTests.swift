import UIKit
import XCTest

/// Cards as the app builds them: a stack of the library's own labels, made
/// by the facades that are linked into the app, laid out in a real window.
final class CascadeCardTests: XCTestCase {
    private var window: UIWindow!
    /// A card's padding, above and below its content.
    private let padding: CGFloat = 42

    override func setUp() {
        super.setUp()
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        window = scene.map { UIWindow(windowScene: $0) } ?? UIWindow(frame: UIScreen.main.bounds)
        window.rootViewController = UIViewController()
        window.isHidden = false
    }

    override func tearDown() {
        window.isHidden = true
        window = nil
        super.tearDown()
    }

    private func make(_ facade: String, _ selector: String, _ first: Any, _ overrides: NSObject) -> UIView {
        let type = NSClassFromString(facade) as! NSObject.Type
        return type.perform(NSSelectorFromString(selector), with: first, with: overrides)
            .takeUnretainedValue() as! UIView
    }

    private func object(_ name: String) -> NSObject { (NSClassFromString(name) as! NSObject.Type).init() }

    private func label(_ text: String, size: CGFloat? = nil) -> UIView {
        let overrides = object("APSKLabelOverrides")
        if let size { overrides.setValue(NSNumber(value: Double(size)), forKey: "fontSize") }
        return make("APSKLabelFacade", "makeLabelWithText:overrides:", text, overrides)
    }

    private func function<T>(_ name: String, as type: T.Type) -> T {
        unsafeBitCast(dlsym(UnsafeMutableRawPointer(bitPattern: -2), name)!, to: type)
    }

    private func reactiveLabel(_ text: String, state: inout UnsafeMutableRawPointer?) -> UIView {
        let type: AnyClass = NSClassFromString("APSKLabelFacade")!
        let selector = NSSelectorFromString("makeReactiveLabelWithText:overrides:outState:")
        typealias Make = @convention(c) (AnyClass, Selector, NSString, NSObject, UnsafeMutableRawPointer) -> Unmanaged<UIView>
        let make = unsafeBitCast(method_getImplementation(class_getClassMethod(type, selector)!), to: Make.self)
        return withUnsafeMutablePointer(to: &state) {
            make(type, selector, text as NSString, object("APSKLabelOverrides"), UnsafeMutableRawPointer($0)).takeUnretainedValue()
        }
    }

    private func setText(_ state: UnsafeMutableRawPointer?, _ text: String) {
        typealias SetText = @convention(c) (UnsafeMutableRawPointer?, UnsafePointer<CChar>) -> Void
        text.withCString { function("apsk_label_set_text", as: SetText.self)(state, $0) }
    }

    private func card(_ content: UIView?, minHeight: Double? = nil) -> UIView {
        let overrides = object("APSKCardOverrides")
        if let minHeight {
            overrides.setValue(NSNumber(value: minHeight), forKey: "minHeight")
            overrides.setValue(NSNumber(value: minHeight), forKey: "maxHeight")
        }
        return make("APSKCardFacade", "makeCardWithChildViews:overrides:", content.map { [$0] } ?? [], overrides)
    }

    private func stack(_ axis: NSLayoutConstraint.Axis, _ views: [UIView]) -> UIStackView {
        let stack = UIStackView(arrangedSubviews: views)
        stack.axis = axis
        stack.spacing = 8
        stack.alignment = axis == .vertical ? .leading : .top
        return stack
    }

    /// Puts *view* at the top of the window, *width* wide, as tall as it asks.
    @discardableResult
    private func show(_ view: UIView, width: CGFloat) -> NSLayoutConstraint {
        let root = window.rootViewController!.view!
        root.addSubview(view)
        view.translatesAutoresizingMaskIntoConstraints = false
        let wide = view.widthAnchor.constraint(equalToConstant: width)
        NSLayoutConstraint.activate([
            view.topAnchor.constraint(equalTo: root.safeAreaLayoutGuide.topAnchor),
            view.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            wide,
        ])
        settle()
        return wide
    }

    private func settle() {
        for _ in 0..<4 {
            window.layoutIfNeeded()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        }
    }

    /// The height of *views* one above the other in the window, without a card.
    private func plainHeight(_ view: UIView, width: CGFloat) -> CGFloat {
        show(view, width: width)
        defer { view.removeFromSuperview() }
        return view.frame.height
    }

    private let long = "A long line of text that needs more than one line in a card on a phone"

    private func checkCard(_ build: () -> UIView, width: CGFloat = 300, _ name: String) {
        let plain = plainHeight(build(), width: width - padding)
        let whole = card(build())
        show(whole, width: width)
        XCTAssertGreaterThan(plain, 0, name)
        XCTAssertEqual(whole.frame.height, plain + padding, accuracy: 1, name)
        whole.removeFromSuperview()
    }

    func testVerticalStack() { checkCard({ self.stack(.vertical, [self.label("Nature"), self.label("Trails")]) }, "vertical") }

    func testHorizontalStack() { checkCard({ self.stack(.horizontal, [self.label("Nature"), self.label("Trails")]) }, "horizontal") }

    func testTextThatWraps() {
        for width in [300, 200, 120] as [CGFloat] {
            checkCard({ self.stack(.vertical, [self.label("Nature"), self.label(self.long)]) }, width: width, "wrap")
        }
    }

    func testStackInsideAStack() {
        checkCard({
            self.stack(.vertical, [self.label("Nature"), self.stack(.vertical, [self.label(self.long), self.label("Trails")])])
        }, width: 200, "nested")
        checkCard({
            self.stack(.vertical, [self.label("Nature"), self.stack(.horizontal, [self.label("A"), self.label("B", size: 40)])])
        }, width: 200, "nested row")
    }

    func testEmptyStack() {
        let whole = card(stack(.vertical, []))
        show(whole, width: 200)
        XCTAssertEqual(whole.frame.height, padding, accuracy: 1)
    }

    func testContentThatChanges() {
        let content = stack(.vertical, [label("Nature")])
        let whole = card(content)
        show(whole, width: 200)
        let one = whole.frame.height
        content.addArrangedSubview(label(long))
        settle()
        let two = whole.frame.height
        content.arrangedSubviews[1].isHidden = true
        settle()
        XCTAssertGreaterThan(two, one + 30)
        XCTAssertEqual(whole.frame.height, one, accuracy: 1)
    }

    /// Narrower and wide again, as an iPhone turns or an iPad window moves.
    func testNewWidth() {
        for (name, build) in [
            ("vertical", { self.stack(.vertical, [self.label("Nature"), self.label(self.long)]) }),
            ("horizontal", { self.stack(.horizontal, [self.label(self.long)]) }),
            ("nested", { self.stack(.vertical, [self.stack(.vertical, [self.label(self.long)]), self.label("Trails")]) }),
            ("two in a row", { self.stack(.horizontal, [self.label(self.long), self.label(self.long)]) }),
        ] as [(String, () -> UIView)] {
            let whole = card(build())
            let wide = show(whole, width: 350)
            let first = whole.frame.height
            wide.constant = 150
            settle()
            let narrow = whole.frame.height
            wide.constant = 350
            settle()
            XCTAssertGreaterThan(narrow, first + 30, name)
            XCTAssertEqual(whole.frame.height, first, accuracy: 1, name)
            whole.removeFromSuperview()
        }
    }

    func testLargestAccessibilityText() {
        let whole = card(stack(.vertical, [label("Nature"), label("Trails")]))
        show(whole, width: 300)
        let first = whole.frame.height
        window.rootViewController!.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        settle()
        XCTAssertGreaterThan(whole.frame.height, first + 30)
        let large = plainHeight(stack(.vertical, [label("Nature"), label("Trails")]), width: 300 - padding)
        XCTAssertEqual(whole.frame.height, large + padding, accuracy: 1)
        window.rootViewController!.traitOverrides.preferredContentSizeCategory = .large
        settle()
        XCTAssertEqual(whole.frame.height, first, accuracy: 1)
    }

    func testInsideAScrollView() {
        let content = stack(.vertical, [label("Nature")])
        let cards = stack(.vertical, [card(content), card(stack(.vertical, [label(long)]))])
        cards.alignment = .fill
        cards.translatesAutoresizingMaskIntoConstraints = false
        let scroll = UIScrollView()
        scroll.addSubview(cards)
        NSLayoutConstraint.activate([
            cards.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            cards.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            cards.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            cards.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            cards.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
            scroll.heightAnchor.constraint(equalToConstant: 200),
        ])
        show(scroll, width: 200)
        let first = scroll.contentSize.height
        content.addArrangedSubview(label(long))
        settle()
        XCTAssertGreaterThan(first, 2 * padding + 40)
        XCTAssertGreaterThan(scroll.contentSize.height, first + 30)
        content.arrangedSubviews[1].isHidden = true
        settle()
        XCTAssertEqual(scroll.contentSize.height, first, accuracy: 1)
    }

    /// A label changes its text, longer and shorter, as `text=` does.
    func testLabelThatChangesItsText() {
        var state: UnsafeMutableRawPointer?
        let words = reactiveLabel("Nature", state: &state)
        let whole = card(stack(.vertical, [label("Trails"), words]))
        show(whole, width: 200)
        let first = whole.frame.height
        setText(state, long)
        settle()
        let grown = whole.frame.height
        setText(state, "Nature")
        settle()
        XCTAssertGreaterThan(grown, first + 30)
        XCTAssertEqual(whole.frame.height, first, accuracy: 1)
    }

    /// Cards of one row share the tallest one's height, and give it back.
    func testRowOfCards() {
        let tall = stack(.vertical, [label("Nature"), label(long)])
        let low = stack(.vertical, [label("Trails")])
        let row = stack(.horizontal, [card(tall), card(low)])
        row.alignment = .fill
        row.distribution = .fillEqually
        show(row, width: 340)
        let first = row.frame.height
        let stretched = low.frame.height
        tall.arrangedSubviews[1].isHidden = true
        settle()
        XCTAssertEqual(stretched, first - padding, accuracy: 1)
        XCTAssertEqual(row.frame.height, 62.3, accuracy: 1)

        tall.arrangedSubviews[1].isHidden = false
        settle()
        XCTAssertEqual(row.frame.height, first, accuracy: 1)
        low.addArrangedSubview(label(long))
        low.addArrangedSubview(label(long))
        settle()
        XCTAssertGreaterThan(row.frame.height, first + 30, "a stretched stack outgrows its card")
        XCTAssertEqual(low.frame.height, row.frame.height - padding, accuracy: 1)
    }

    /// A card of a fixed height keeps it. Content that is taller is cut off
    /// inside the card's padding.
    func testContentAroundAFixedHeight() {
        let plain = plainHeight(stack(.vertical, [label("Nature"), label(long)]), width: 200 - padding)
        for (difference, cut) in [(-20, true), (-1, true), (0, false), (1, false), (20, false)] as [(CGFloat, Bool)] {
            let content = stack(.vertical, [label("Nature"), label(long)])
            let whole = card(content, minHeight: Double(plain + padding + difference))
            show(whole, width: 200)
            XCTAssertEqual(whole.frame.height, plain + padding + difference, accuracy: 0.5, "\(difference)")
            XCTAssertEqual(content.superview!.frame.height, plain + difference, accuracy: 0.5, "\(difference)")
            XCTAssertEqual(content.superview!.clipsToBounds, cut, "\(difference)")
            whole.removeFromSuperview()
        }
    }

    /// A card 42 pt wide leaves its stack nothing, one of 43 pt leaves 1 pt.
    func testNarrowestCards() {
        for width in [padding, padding + 1] {
            let whole = card(stack(.vertical, [label("Nature")]))
            show(whole, width: width)
            XCTAssertEqual(whole.frame.width, width, accuracy: 0.5)
            XCTAssertGreaterThanOrEqual(whole.frame.height, 62, "\(width)")
            XCTAssertLessThan(whole.frame.height, 1000, "\(width)")
            whole.removeFromSuperview()
        }
    }

    func testCardInsideACard() {
        let content = stack(.vertical, [label("Nature")])
        let inner = card(content)
        let outer = card(stack(.vertical, [inner]))
        show(outer, width: 250)
        let first = outer.frame.height
        XCTAssertEqual(first, inner.frame.height + padding, accuracy: 1)
        content.addArrangedSubview(label(long))
        settle()
        XCTAssertGreaterThan(outer.frame.height, first + 30)
        XCTAssertEqual(outer.frame.height, inner.frame.height + padding, accuracy: 1)
        content.arrangedSubviews[1].isHidden = true
        settle()
        XCTAssertEqual(outer.frame.height, first, accuracy: 1)
    }

    /// The sizes these cards had before a card measured its stack.
    func testOtherCardsKeepTheirSize() {
        let line = label("Nature")
        let filling = stack(.vertical, [label("Nature")])
        for (name, view, height) in [
            ("one label", card(line), 62.3),
            ("no content", card(nil), 42),
            ("a stack in a card of 200 pt", card(filling, minHeight: 200), 200),
        ] as [(String, UIView, CGFloat)] {
            show(view, width: 200)
            XCTAssertEqual(view.frame.width, 200, name)
            XCTAssertEqual(view.frame.height, height, accuracy: 0.5, name)
        }
        XCTAssertEqual(filling.frame.height, 200 - padding, accuracy: 0.5, "the stack fills the card")
    }
}
