// CornerShape — the app-wide corner shape (BUILD_PLAN C5, survey rows 14
// and 57) as the SwiftUI facades and layers read it. Crystal sets it from
// `UI::DesignTokens::Tokens#corner_shape` when a renderer renders; the
// default is the continuous (squircle) corner Apple platforms draw.

import Foundation
import QuartzCore
import SwiftUI

/// How rounded corners meet their edges. The raw values match Crystal's
/// `UI::CornerShape`, so they never change order.
@objc public enum APSKCornerShapeKind: Int32 {
    case round = 0
    case squircle = 1
}

/// The corner shape every facade draws rounded rectangles with. Main thread
/// only.
public enum APSKCornerShape {
    /// The app-wide shape. Set by `apsk_set_corner_shape`.
    public static var current: APSKCornerShapeKind = .squircle

    /// The SwiftUI corner style for `current`.
    public static var style: RoundedCornerStyle {
        current == .squircle ? .continuous : .circular
    }

    /// The `CALayer.cornerCurve` for `current`.
    public static var layerCornerCurve: CALayerCornerCurve {
        current == .squircle ? .continuous : .circular
    }
}

/// Sets the app-wide corner shape (a `UI::CornerShape` value). Main thread
/// only.
@_cdecl("apsk_set_corner_shape")
public func apskSetCornerShape(_ rawShape: Int32) {
    APSKCornerShape.current = APSKCornerShapeKind(rawValue: rawShape) ?? .squircle
}

/// The app-wide corner shape now (a `UI::CornerShape` value).
@_cdecl("apsk_corner_shape")
public func apskCornerShape() -> Int32 {
    APSKCornerShape.current.rawValue
}
