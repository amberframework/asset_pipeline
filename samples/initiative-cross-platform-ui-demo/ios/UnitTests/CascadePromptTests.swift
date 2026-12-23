import UIKit
import XCTest

/// Prompts of the library's text fields, drawn by the facades that are linked
/// into the app, in a real window.
final class CascadePromptTests: XCTestCase {
    private let size = CGSize(width: 240, height: 44)

    /// A prompt starts where the text a person types starts.
    func testPromptsStartWhereTypedTextStarts() throws {
        let typed = try XCTUnwrap(firstInk(text: "Password"))
        XCTAssertGreaterThan(typed, 5, "a rounded field keeps its text off the border")
        for secure in [false, true] {
            let prompt = try XCTUnwrap(firstInk(prompt: "Password", secure: secure))
            XCTAssertEqual(prompt, typed, accuracy: 0.7, "secure = \(secure)")
        }
        let plainText = try XCTUnwrap(firstInk(text: "Password", plain: true))
        let plainPrompt = try XCTUnwrap(firstInk(prompt: "Password", plain: true))
        XCTAssertEqual(plainPrompt, plainText, accuracy: 0.7)
        XCTAssertLessThan(plainPrompt, 3)
    }

    func testEnteredTextHidesThePrompt() throws {
        for secure in [false, true] {
            XCTAssertNil(try firstInk(prompt: "Password", text: "x", over: "x", secure: secure), "secure = \(secure)")
        }
    }

    /// The left edge, in points, of what *prompt* and *text* add to a field
    /// with no prompt that holds *over*. Nil when they add nothing.
    private func firstInk(prompt: String = "", text: String = "", over: String = "",
                          secure: Bool = false, plain: Bool = false) throws -> CGFloat? {
        let drawn = try picture(prompt: prompt, text: text, secure: secure, plain: plain)
        let blank = try picture(prompt: "", text: over, secure: secure, plain: plain)
        XCTAssertEqual(drawn.pixels.count, blank.pixels.count)
        var first: Int?
        for index in drawn.pixels.indices where abs(Int(drawn.pixels[index]) - Int(blank.pixels[index])) > 8 {
            let x = index / 4 % drawn.width
            first = min(first ?? x, x)
        }
        return first.map { CGFloat($0) * size.width / CGFloat(drawn.width) }
    }

    private func picture(prompt: String, text: String, secure: Bool, plain: Bool) throws -> (pixels: [UInt8], width: Int) {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIViewController()
        window.overrideUserInterfaceStyle = .light
        window.isHidden = false
        defer { window.isHidden = true }
        let root = window.rootViewController!.view!
        root.backgroundColor = .white
        let field = try field(prompt: prompt, text: text, secure: secure, plain: plain)
        field.translatesAutoresizingMaskIntoConstraints = true
        field.frame = CGRect(origin: CGPoint(x: 40, y: 200), size: size)
        root.addSubview(field)
        window.layoutIfNeeded()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.2))

        let image = UIGraphicsImageRenderer(size: size).image { _ in
            root.drawHierarchy(in: CGRect(origin: CGPoint(x: -40, y: -200), size: root.bounds.size), afterScreenUpdates: true)
        }
        let picture = try XCTUnwrap(image.cgImage)
        var pixels = [UInt8](repeating: 0, count: picture.width * picture.height * 4)
        let context = try XCTUnwrap(CGContext(
            data: &pixels, width: picture.width, height: picture.height, bitsPerComponent: 8,
            bytesPerRow: picture.width * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(picture, in: CGRect(x: 0, y: 0, width: picture.width, height: picture.height))
        return (pixels, picture.width)
    }

    private func field(prompt: String, text: String, secure: Bool, plain: Bool) throws -> UIView {
        let kind = secure ? "Secure" : "Text"
        let facade: AnyClass = try XCTUnwrap(NSClassFromString("APSK\(kind)FieldFacade"))
        let type = try XCTUnwrap(NSClassFromString("APSK\(kind)FieldOverrides") as? NSObject.Type)
        let overrides = type.init()
        if plain { overrides.setValue(true, forKey: "plainStyle") }
        let selector = NSSelectorFromString("make\(kind)FieldWithPlaceholder:initialText:overrides:actionToken:")
        let method = try XCTUnwrap(class_getClassMethod(facade, selector))
        typealias Make = @convention(c) (AnyClass, Selector, NSString, NSString, NSObject, UInt64) -> Unmanaged<UIView>
        let make = unsafeBitCast(method_getImplementation(method), to: Make.self)
        return make(facade, selector, prompt as NSString, text as NSString, overrides, 0).takeUnretainedValue()
    }
}
