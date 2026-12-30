import UIKit
import XCTest

/// Buttons made by the facade that is linked into the app, in a real window:
/// the height their background is drawn at, and rows of short and long labels.
final class CascadeButtonTests: XCTestCase {
    private var window: UIWindow!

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

    private func button(_ title: String, role: String?, minimum: Double? = nil, maximum: Double? = nil) -> UIView {
        let overrides = (NSClassFromString("APSKButtonOverrides") as! NSObject.Type).init()
        overrides.setValue(role, forKey: "role")
        overrides.setValue(minimum.map { NSNumber(value: $0) }, forKey: "minHeight")
        overrides.setValue(maximum.map { NSNumber(value: $0) }, forKey: "maxHeight")
        let type: AnyClass = NSClassFromString("APSKButtonFacade")!
        let selector = NSSelectorFromString("makeButtonWithLabel:overrides:actionToken:")
        typealias Make = @convention(c) (AnyClass, Selector, NSString, NSObject, UInt64) -> Unmanaged<UIView>
        let make = unsafeBitCast(method_getImplementation(class_getClassMethod(type, selector)!), to: Make.self)
        return make(type, selector, title as NSString, overrides, 0).takeUnretainedValue()
    }

    private func show(_ view: UIView, width: CGFloat? = nil) {
        let root = window.rootViewController!.view!
        root.addSubview(view)
        view.translatesAutoresizingMaskIntoConstraints = false
        view.topAnchor.constraint(equalTo: root.safeAreaLayoutGuide.topAnchor, constant: 40).isActive = true
        view.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 24).isActive = true
        if let width { view.widthAnchor.constraint(equalToConstant: width).isActive = true }
        for _ in 0..<4 {
            window.layoutIfNeeded()
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        }
    }

    /// The height of what *view* paints in its middle column, in points.
    private func paintedHeight(_ view: UIView) -> CGFloat {
        let scale: CGFloat = 2
        let area = view.bounds.insetBy(dx: 0, dy: -30)
        let rows = Int(area.height * scale)
        var pixels = [UInt8](repeating: 0, count: rows * 4)
        let context = CGContext(data: &pixels, width: 1, height: rows, bitsPerComponent: 8, bytesPerRow: 4,
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.translateBy(x: 0, y: CGFloat(rows))
        context.scaleBy(x: scale, y: -scale)
        context.translateBy(x: -view.bounds.midX, y: -area.minY)
        view.layer.render(in: context)
        let painted = (0..<rows).filter { pixels[$0 * 4 + 3] > 8 }
        guard let first = painted.first, let last = painted.last else { return 0 }
        return CGFloat(last - first + 1) / scale
    }

    func testTheBackgroundIsDrawnAtTheExactHeight() {
        for role in [nil, "primary", "secondary"] as [String?] {
            for height in [40, 44, 60] as [Double] {
                let view = button("Save", role: role, minimum: height, maximum: height)
                show(view)
                XCTAssertEqual(view.frame.height, height, accuracy: 0.5, role ?? "none")
                XCTAssertEqual(paintedHeight(view), height, accuracy: 1, role ?? "none")
                view.removeFromSuperview()
            }
        }
    }

    /// A minimum alone grows the touch target and leaves the background.
    func testAMinimumAloneKeepsTheBackground() {
        let plain = button("Save", role: "secondary")
        show(plain)
        let tall = button("Save", role: "secondary", minimum: 44)
        show(tall)
        XCTAssertEqual(tall.frame.height, 44, accuracy: 0.5)
        XCTAssertGreaterThan(paintedHeight(plain), 0)
        XCTAssertLessThan(paintedHeight(plain), 40)
        XCTAssertEqual(paintedHeight(tall), paintedHeight(plain), accuracy: 1)
    }

    /// The option behind `UI::HStack#natural_widths`, as the renderer calls it.
    private func keepNaturalWidths(_ row: UIStackView) {
        typealias Keep = @convention(c) (UnsafeMutableRawPointer, Int32) -> Void
        let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "ap_stack_keep_natural_widths")!
        unsafeBitCast(symbol, to: Keep.self)(Unmanaged.passUnretained(row).toOpaque(), 1)
    }

    /// The frames of the buttons in a row *width* wide, or as wide as it likes.
    private func frames(_ titles: [String], row width: CGFloat?, natural: Bool = true) -> [CGRect] {
        let views = titles.map { button($0, role: $0 == titles[0] ? "primary" : "secondary", minimum: 44, maximum: 44) }
        let row = UIStackView(arrangedSubviews: views)
        row.spacing = 12
        row.alignment = .center
        if natural { keepNaturalWidths(row) }
        show(row, width: width)
        defer { row.removeFromSuperview() }
        return views.map(\.frame)
    }

    private let rows = [["Go", "Save"], ["Start route", "Save", "Share"], ["Go", "Download the map"],
                        ["Download the map", "Go"], ["Save"]]

    private func ownWidths(_ titles: [String]) -> [CGFloat] {
        titles.map { title in
            let view = button(title, role: "secondary", minimum: 44, maximum: 44)
            show(view)
            defer { view.removeFromSuperview() }
            return view.frame.width
        }
    }

    /// Every button keeps the width of its own label for as long as the row
    /// fits, down to the last point, 12 points apart from the leading edge.
    func testButtonsKeepTheirLabelWidthWhileTheRowFits() {
        for titles in rows {
            let own = ownWidths(titles)
            let needed = own.reduce(0, +) + 12 * CGFloat(titles.count - 1)
            for width in [nil, needed.rounded(.up), needed + 8, 354] as [CGFloat?] {
                let got = frames(titles, row: width)
                var edge: CGFloat = 0
                for (frame, wanted) in zip(got, own) {
                    XCTAssertEqual(frame.width, wanted, accuracy: 0.5, "\(titles) in \(String(describing: width))")
                    XCTAssertEqual(frame.minX, edge, accuracy: 0.5, "\(titles) in \(String(describing: width))")
                    edge = frame.maxX + 12
                }
            }
        }
    }

    /// A row too narrow for its labels keeps every button inside it, in order.
    func testARowTooNarrowKeepsItsButtonsInside() {
        for titles in rows {
            let needed = ownWidths(titles).reduce(0, +) + 12 * CGFloat(titles.count - 1)
            for missing in [1, 10, 40] as [CGFloat] {
                let got = frames(titles, row: needed - missing)
                print("TOO NARROW by \(missing): \(titles) \(got.map(\.width))")
                var edge: CGFloat = 0
                for frame in got {
                    XCTAssertGreaterThan(frame.width, 0, "\(titles)")
                    XCTAssertEqual(frame.minX, edge, accuracy: 0.5, "\(titles)")
                    XCTAssertEqual(frame.height, 44, accuracy: 0.5, "\(titles)")
                    edge = frame.maxX + 12
                }
                XCTAssertLessThanOrEqual(edge - 12, needed - missing + 0.5, "\(titles)")
            }
        }
    }

    /// A row that does not ask shares its width, as before.
    func testARowThatDoesNotAskHasEqualWidths() {
        let widths = frames(["Go", "Save"], row: 354, natural: false).map(\.width)
        XCTAssertEqual(widths[0], 171, accuracy: 0.5)
        XCTAssertEqual(widths[1], 171, accuracy: 0.5)
    }
}
