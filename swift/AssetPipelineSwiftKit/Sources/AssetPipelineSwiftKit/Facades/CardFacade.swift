// CardFacade — custom SwiftUI Card built from VStack + padding + material
// background + corner radius.
//
// "Card" is not a single SwiftUI primitive; this facade composes the
// HIG-correct grouped-card chrome the existing Crystal Card renders.
// Default behavior:
//   - 21pt padding (Lg token per HIG Boxes / Content)
//   - .regularMaterial background (Liquid Glass-friendly grouped card)
//   - Rounded corners at ~10pt (HIG card token)
//   - Optional headline title above content

import SwiftUI
import Foundation

@objc(APSKCardFacade)
public class CardFacade: NSObject {
    @objc public static func makeCard(
        childViews: [APSKPlatformView],
        overrides: CardOverrides
    ) -> APSKPlatformView {
        var body: AnyView = AnyView(
            VStack(alignment: .leading, spacing: 8) {
                if let title = overrides.title {
                    Text(title).font(.headline)
                }
                ForEach(0..<childViews.count, id: \.self) { idx in
                    APSKCardChild(view: childViews[idx])
                }
            }
            .padding(21)
        )

        // Background material vs outline:
        if overrides.isOutlined?.boolValue == true {
            body = AnyView(
                body
                    .background(Color.clear)
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: APSKCornerShape.style)
                            .stroke(Color.secondary.opacity(0.3), lineWidth: 1)
                    )
            )
        } else {
            body = AnyView(
                body
                    .background(materialFor(overrides.material))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: APSKCornerShape.style))
            )
        }

        if let elev = overrides.elevation {
            body = AnyView(
                body.shadow(
                    color: Color.black.opacity(0.12),
                    radius: CGFloat(elev.doubleValue),
                    x: 0, y: 1
                )
            )
        }

        let content = CommonModifiers.apply(body, overrides: overrides)
        return HostingHelpers.host(content)
    }

    private static func materialFor(_ s: String?) -> some ShapeStyle {
        switch s {
        case "thin":       return AnyShapeStyle(.thinMaterial)
        case "thick":      return AnyShapeStyle(.thickMaterial)
        case "ultra_thin": return AnyShapeStyle(.ultraThinMaterial)
        case "regular":    return AnyShapeStyle(.regularMaterial)
        case "tertiary":   return AnyShapeStyle(.thinMaterial)
        case "secondary":  return AnyShapeStyle(.regularMaterial)
        default:           return AnyShapeStyle(.regularMaterial)
        }
    }
}

#if canImport(UIKit)
/// A card's child. A `UIStackView` has no intrinsic size, so SwiftUI would
/// give it no height and close the card over it. This measures the stack at
/// the width the card offers; any other view keeps SwiftUI's own sizing.
struct APSKCardChild: UIViewRepresentable {
    let view: APSKPlatformView
    func makeUIView(context: Context) -> APSKPlatformView { view }
    func updateUIView(_: APSKPlatformView, context: Context) {}

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: APSKPlatformView, context: Context) -> CGSize? {
        guard uiView is UIStackView else { return nil }
        guard let width = proposal.width, width.isFinite, width > 0 else {
            return uiView.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        }
        let fitted = uiView.systemLayoutSizeFitting(
            CGSize(width: width, height: 0),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        )
        return CGSize(width: width, height: fitted.height)
    }
}
#else
/// An `NSStackView` reports its own size.
typealias APSKCardChild = APSKHostedChild
#endif
