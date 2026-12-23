// GlassPlacementTests — a glass effect belongs to the surface that shows it.
// Put on a container, it lays a capsule of glass over the whole content.

import SwiftUI
import XCTest
@testable import AssetPipelineSwiftKit

final class GlassPlacementTests: XCTestCase {
    private let content = AnyView(Text("Content"))

    /// SwiftUI's own description of *view*.
    private func described(_ view: AnyView) -> String {
        var description = ""
        dump(view, to: &description)
        return description
    }

    private func hasGlass(_ view: AnyView) -> Bool { described(view).contains("GlassEffect") }

    /// Shows that `hasGlass` sees the effect it looks for.
    func testTheCheckFindsAGlassEffect() {
        XCTAssertFalse(hasGlass(content))
        if #available(iOS 26.0, macOS 26.0, *) {
            XCTAssertTrue(hasGlass(AnyView(content.glassEffect())))
        }
    }

    private let keys: [String?] = [nil, "sidebar", "sheet", "popover", "header_view", "system_resolved", "no_such_key"]

    func testATabViewAndAToolbarStayClearOfGlass() {
        for key in keys {
            XCTAssertFalse(hasGlass(MaterialSemanticResolver.barBackground(content, key: key)), key ?? "none")
        }
    }

    func testASheetAndAPopoverStayClearOfGlass() {
        for key in keys.compactMap({ $0 }) {
            XCTAssertFalse(hasGlass(MaterialSemanticResolver.presentationBackground(content, key: key)), key)
        }
    }

    func testASidebarStaysClearOfGlass() {
        for key in keys.compactMap({ $0 }) {
            XCTAssertFalse(hasGlass(MaterialSemanticResolver.sidebarBackground(content, key: key)), key)
        }
    }

    func testOlderSystemsKeepTheirMaterials() throws {
        if #available(iOS 26.0, macOS 26.0, *) { throw XCTSkip("From 26 on the system draws these backgrounds.") }
        let plain = described(content)
        for key in keys {
            XCTAssertNotEqual(described(MaterialSemanticResolver.barBackground(content, key: key)), plain, key ?? "none")
        }
        for key in ["sidebar", "sheet", "popover", "header_view"] {
            XCTAssertNotEqual(described(MaterialSemanticResolver.presentationBackground(content, key: key)), plain, key)
            XCTAssertNotEqual(described(MaterialSemanticResolver.sidebarBackground(content, key: key)), plain, key)
        }
        for key in ["system_resolved", "no_such_key", ""] {
            XCTAssertEqual(described(MaterialSemanticResolver.presentationBackground(content, key: key)), plain, key)
            XCTAssertEqual(described(MaterialSemanticResolver.sidebarBackground(content, key: key)), plain, key)
        }
    }
}
