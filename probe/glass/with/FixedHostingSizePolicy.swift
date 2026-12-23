import SwiftUI

#if os(macOS)
import AppKit

/// Switches a SwiftUI hosting leaf whose width and height are both fixed by
/// its caller to intrinsic sizing only, and puts its earlier sizing back.
///
/// An `NSHostingView` adds minimum, intrinsic and maximum size constraints by
/// default. When the caller already pins both axes, the minimum and maximum
/// constraints only add work to every layout pass and can fight the pinned
/// frame; intrinsic sizing alone keeps the leaf at its declared size.
///
/// Only a plain `NSHostingView<AnyView>` (what `APSKHostingHelpers.host`
/// builds for pickers, images and the other SwiftUI leaves) is changed. Any
/// other view is left alone and reported as unsupported. Main thread only.
@objc(APSKFixedHostingSizePolicy)
public final class FixedHostingSizePolicy: NSObject {
    /// Applies intrinsic sizing. Returns the earlier `sizingOptions` raw
    /// value, for `restore(view:options:)`, or -1 when the view is not a
    /// plain hosting leaf or a size is not a positive finite number.
    @objc(applyToView:width:height:)
    public static func apply(to view: NSView, width: Double, height: Double) -> Int {
        dispatchPrecondition(condition: .onQueue(.main))
        guard width.isFinite, height.isFinite, width > 0, height > 0,
              let host = plainHost(view) else { return -1 }
        let previous = Int(host.sizingOptions.rawValue)
        host.sizingOptions = [.intrinsicContentSize]
        return previous
    }

    /// Puts back the sizing options `apply(to:width:height:)` returned.
    /// Returns false for a view that is not a plain hosting leaf or an
    /// options value outside the three defined bits.
    @objc(restoreView:options:)
    public static func restore(view: NSView, options: Int) -> Bool {
        dispatchPrecondition(condition: .onQueue(.main))
        guard options >= 0, options <= 7, let host = plainHost(view) else { return false }
        host.sizingOptions = NSHostingSizingOptions(rawValue: options)
        return true
    }

    private static func plainHost(_ view: NSView) -> NSHostingView<AnyView>? {
        guard let host = view as? NSHostingView<AnyView>,
              !(host is APSKTextInputHostingView) else { return nil }
        return host
    }
}
#endif
