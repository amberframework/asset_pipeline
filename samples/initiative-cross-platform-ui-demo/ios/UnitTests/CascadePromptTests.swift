import UIKit
import XCTest

/// Prompts of the library's text fields, drawn by the facades that are linked
/// into the app, in a real window.
final class CascadePromptTests: XCTestCase {
    private let size = CGSize(width: 240, height: 44)

    /// The three ways to a field: `UI::TextField`, the same with
    /// `secure_entry`, and `UI::SecureField`, which has no plain style.
    private enum Kind: CaseIterable { case text, secureEntry, secureField }

    /// A prompt starts where the text a person types starts.
    func testPromptsStartWhereTypedTextStarts() throws {
        let typed = try XCTUnwrap(firstInk(text: "Password"))
        XCTAssertGreaterThan(typed, 5, "a rounded field keeps its text off the border")
        for kind in Kind.allCases {
            let prompt = try XCTUnwrap(firstInk(prompt: "Password", kind: kind))
            XCTAssertEqual(prompt, typed, accuracy: 0.7, "\(kind)")
        }
        let plainText = try XCTUnwrap(firstInk(text: "Password", plain: true))
        for kind in [Kind.text, .secureEntry] {
            let prompt = try XCTUnwrap(firstInk(prompt: "Password", kind: kind, plain: true))
            XCTAssertEqual(prompt, plainText, accuracy: 0.7, "plain \(kind)")
            XCTAssertLessThan(prompt, 3, "plain \(kind)")
        }
    }

    func testEnteredTextHidesThePrompt() throws {
        for kind in Kind.allCases {
            XCTAssertNil(try firstInk(prompt: "Password", text: "x", over: "x", kind: kind), "\(kind)")
        }
    }

    /// The left edge, in points, of what *prompt* and *text* add to a field
    /// with no prompt that holds *over*. Nil when they add nothing.
    private func firstInk(prompt: String = "", text: String = "", over: String = "",
                          kind: Kind = .text, plain: Bool = false) throws -> CGFloat? {
        let drawn = try picture(prompt: prompt, text: text, kind: kind, plain: plain)
        let blank = try picture(prompt: "", text: over, kind: kind, plain: plain)
        XCTAssertEqual(drawn.pixels.count, blank.pixels.count)
        var first: Int?
        for index in drawn.pixels.indices where abs(Int(drawn.pixels[index]) - Int(blank.pixels[index])) > 8 {
            let x = index / 4 % drawn.width
            first = min(first ?? x, x)
        }
        return first.map { CGFloat($0) * size.width / CGFloat(drawn.width) }
    }

    private func picture(prompt: String, text: String, kind: Kind, plain: Bool) throws -> (pixels: [UInt8], width: Int) {
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIViewController()
        window.overrideUserInterfaceStyle = .light
        window.isHidden = false
        defer { window.isHidden = true }
        let root = window.rootViewController!.view!
        root.backgroundColor = .white
        let field = try field(prompt: prompt, text: text, kind: kind, plain: plain)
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
        try pixels.withUnsafeMutableBytes { bytes in
            let context = try XCTUnwrap(CGContext(
                data: bytes.baseAddress, width: picture.width, height: picture.height, bitsPerComponent: 8,
                bytesPerRow: picture.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(picture, in: CGRect(x: 0, y: 0, width: picture.width, height: picture.height))
        }
        return (pixels, picture.width)
    }

    private func field(prompt: String, text: String, kind: Kind, plain: Bool) throws -> UIView {
        let name = kind == .secureField ? "Secure" : "Text"
        let facade: AnyClass = try XCTUnwrap(NSClassFromString("APSK\(name)FieldFacade"))
        let type = try XCTUnwrap(NSClassFromString("APSK\(name)FieldOverrides") as? NSObject.Type)
        let overrides = type.init()
        if kind == .secureEntry { overrides.setValue(true, forKey: "secureEntry") }
        if plain { overrides.setValue(true, forKey: "plainStyle") }
        let selector = NSSelectorFromString("make\(name)FieldWithPlaceholder:initialText:overrides:actionToken:")
        let method = try XCTUnwrap(class_getClassMethod(facade, selector))
        typealias Make = @convention(c) (AnyClass, Selector, NSString, NSString, NSObject, UInt64) -> Unmanaged<UIView>
        let make = unsafeBitCast(method_getImplementation(method), to: Make.self)
        return make(facade, selector, prompt as NSString, text as NSString, overrides, 0).takeUnretainedValue()
    }
}
