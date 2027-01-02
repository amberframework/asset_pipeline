import UIKit
import XCTest

/// Buttons made by the facade that is linked into the app, in a real window:
/// the height their background is drawn at.
final class CascadeButtonTests: CascadeWindowTestCase {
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
            for height in [34, 35, 40, 44, 60] as [Double] {
                let view = button("Save", role: role, minimum: height, maximum: height)
                show(view)
                XCTAssertEqual(view.frame.height, height, accuracy: 0.5, role ?? "none")
                XCTAssertEqual(paintedHeight(view), height, accuracy: 0.5, role ?? "none")
                view.removeFromSuperview()
            }
        }
    }

    /// 34 points is the smallest exact height. Below it the button takes the
    /// height it is given and its background keeps 34 to 35 points.
    func testTheBackgroundIsNeverLowerThan34Points() {
        for role in [nil, "primary", "secondary"] as [String?] {
            let view = button("Save", role: role, minimum: 33, maximum: 33)
            show(view)
            XCTAssertEqual(view.frame.height, 33, accuracy: 0.5, role ?? "none")
            XCTAssertEqual(paintedHeight(view), 34.5, accuracy: 0.5, role ?? "none")
            view.removeFromSuperview()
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
}
