// The look a button gets from its style and its role: every pair, on iOS and
// on macOS, and the buttons the facade draws from it.

import SwiftUI
import XCTest
@testable import AssetPipelineSwiftKit

final class ButtonLookTests: XCTestCase {

    private let styles: [String?] = [nil, "default", "prominent", "tinted", "bordered", "borderless"]
    // "sparkle" stands for a role name the library does not know.
    private let roles: [String?] = [nil, "default", "primary", "secondary", "cancel", "destructive", "sparkle"]

    // One row per style, one column per role, in the order above.
    private let looksOnIOS: [[APSKButtonLook]] = [
        [.bordered, .bordered, .prominent, .bordered, .bordered, .bordered, .bordered],
        [.bordered, .bordered, .bordered, .bordered, .bordered, .bordered, .bordered],
        [.prominent, .prominent, .prominent, .prominent, .prominent, .prominent, .prominent],
        [.tinted, .tinted, .tinted, .tinted, .tinted, .tinted, .tinted],
        [.bordered, .bordered, .bordered, .bordered, .bordered, .bordered, .bordered],
        [.borderless, .borderless, .borderless, .borderless, .borderless, .borderless, .borderless],
    ]
    private let looksOnMacOS: [[APSKButtonLook]] = [
        [.automatic, .automatic, .automatic, .bordered, .automatic, .automatic, .automatic],
        [.automatic, .automatic, .automatic, .automatic, .automatic, .automatic, .automatic],
        [.prominent, .prominent, .prominent, .prominent, .prominent, .prominent, .prominent],
        [.tinted, .tinted, .tinted, .tinted, .tinted, .tinted, .tinted],
        [.bordered, .bordered, .bordered, .bordered, .bordered, .bordered, .bordered],
        [.borderless, .borderless, .borderless, .borderless, .borderless, .borderless, .borderless],
    ]

    func testEveryStyleAndRoleOnBothPlatforms() {
        var pairs = 0
        for platform in APSKButtonPlatform.allCases {
            let looks = platform == .iOS ? looksOnIOS : looksOnMacOS
            for (row, style) in styles.enumerated() {
                for (column, role) in roles.enumerated() {
                    XCTAssertEqual(
                        APSKButtonLook.resolve(style: style, role: role, platform: platform),
                        looks[row][column],
                        "style \(style ?? "none"), role \(role ?? "none") on \(platform)")
                    pairs += 1
                }
            }
        }
        XCTAssertEqual(pairs, 84)
    }

    func testOnlyEqualLimitsOnIOSGiveAnExactHeight() {
        let cases: [(minimum: NSNumber?, maximum: NSNumber?, height: CGFloat?)] = [
            (nil, nil, nil), (44, nil, nil), (nil, 44, nil),
            (43, 44, nil), (44, 43, nil), (44, 44, 44),
        ]
        for (minimum, maximum, height) in cases {
            XCTAssertEqual(APSKButtonLook.exactHeight(minimum: minimum, maximum: maximum, platform: .iOS), height)
            XCTAssertNil(APSKButtonLook.exactHeight(minimum: minimum, maximum: maximum, platform: .macOS))
        }
    }

    func testTheRunningPlatformIsTheOneBuiltFor() {
        #if os(macOS)
        XCTAssertEqual(APSKButtonPlatform.current, .macOS)
        #else
        XCTAssertEqual(APSKButtonPlatform.current, .iOS)
        #endif
    }

    /// The facade draws the look the decision names: a button without a style
    /// is the same picture as one with that look set as its style.
    @MainActor
    func testTheFacadeDrawsTheLookOfTheRole() throws {
        let bordered = try picture(style: "bordered", role: nil)
        let prominent = try picture(style: "prominent", role: nil)
        let system = try picture(style: "default", role: nil)
        XCTAssertNotEqual(bordered, prominent)
        // The documented default. On macOS the system draws the same button,
        // so a chosen Default beside `secondary` looks as it did before.
        XCTAssertEqual(system, bordered)

        XCTAssertEqual(try picture(style: nil, role: nil), system)
        XCTAssertEqual(try picture(style: nil, role: "sparkle"), system)
        XCTAssertEqual(try picture(style: nil, role: "secondary"), bordered)
        XCTAssertEqual(try picture(style: "default", role: "primary"), system)
        #if os(macOS)
        XCTAssertEqual(try picture(style: nil, role: "primary"), system)
        #else
        XCTAssertEqual(try picture(style: nil, role: "primary"), prominent)
        #endif
    }

    /// The pixels of a facade button on its own.
    @MainActor
    private func picture(style: String?, role: String?) throws -> Data {
        let overrides = ButtonOverrides()
        overrides.style = style
        overrides.role = role
        let view = ButtonFacade.makeButton(label: "Start route", overrides: overrides, actionToken: 0)
        #if os(macOS)
        view.frame = NSRect(origin: .zero, size: view.fittingSize)
        view.layoutSubtreeIfNeeded()
        let image = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: image)
        return try XCTUnwrap(image.tiffRepresentation)
        #else
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 240, height: 120))
        view.frame = CGRect(origin: .zero, size: view.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize))
        window.addSubview(view)
        window.isHidden = false
        window.layoutIfNeeded()
        let image = UIGraphicsImageRenderer(bounds: view.bounds).image { context in
            view.layer.render(in: context.cgContext)
        }
        return try XCTUnwrap(image.pngData())
        #endif
    }
}
