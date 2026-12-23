#if os(macOS)
import AppKit
import XCTest
@testable import AssetPipelineSwiftKit

final class PromptInsetTests: XCTestCase {
    func testRoundedPromptsStartInsideTheBezel() throws {
        for secure in [false, true] {
            let start = try XCTUnwrap(firstPromptPixel(secure: secure))
            XCTAssertEqual(start, 7, accuracy: 1, "secure = \(secure)")
        }
        let plain = try XCTUnwrap(firstPromptPixel(secure: false, plain: true))
        XCTAssertLessThan(plain, 3)
        XCTAssertNil(try firstPromptPixel(secure: true, text: "x"))
    }

    // Subtract the same field with no prompt so the bezel and any entered
    // text cannot count as a placeholder. Report points at either scale.
    private func firstPromptPixel(secure: Bool, plain: Bool = false, text: String = "") throws -> CGFloat? {
        func render(_ prompt: String) throws -> NSBitmapImageRep {
            let field: NSView
            if secure {
                field = SecureFieldFacade.makeSecureField(placeholder: prompt, initialText: text,
                                                          overrides: SecureFieldOverrides(), actionToken: 0)
            } else {
                let overrides = TextFieldOverrides()
                overrides.plainStyle = NSNumber(value: plain)
                field = TextFieldFacade.makeTextField(placeholder: prompt, initialText: text,
                                                      overrides: overrides, actionToken: 0)
            }
            field.frame = NSRect(x: 0, y: 0, width: 160, height: 24)
            field.appearance = NSAppearance(named: .aqua)
            field.layoutSubtreeIfNeeded()
            let image = try XCTUnwrap(field.bitmapImageRepForCachingDisplay(in: field.bounds))
            field.cacheDisplay(in: field.bounds, to: image)
            return image
        }

        let prompt = try render("Password")
        let blank = try render("")
        for x in 0..<prompt.pixelsWide {
            for y in 0..<prompt.pixelsHigh {
                if prompt.colorAt(x: x, y: y) != blank.colorAt(x: x, y: y) {
                    return CGFloat(x) * 160 / CGFloat(prompt.pixelsWide)
                }
            }
        }
        return nil
    }
}
#endif
