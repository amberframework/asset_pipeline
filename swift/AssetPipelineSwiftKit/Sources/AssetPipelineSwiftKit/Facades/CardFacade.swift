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
        let theme = NativeTheme.current
        var body: AnyView = AnyView(
            VStack(alignment: .leading, spacing: theme?.gap ?? 8) {
                if let title = overrides.title {
                    Text(title).font(theme?.font().weight(.bold) ?? .headline)
                }
                ForEach(0..<childViews.count, id: \.self) { idx in
                    APSKHostedChild(view: childViews[idx])
                }
            }
            .padding(theme?.inset ?? 21)
        )

        if let theme {
            let shape = RoundedRectangle(cornerRadius: theme.cardRadius, style: APSKCornerShape.style)
            let fill = overrides.backgroundColor.map(APSKThemeMountColors.swiftColor) ?? theme.color(\.raised)
            let line = overrides.isOutlined?.boolValue == true ? theme.color(\.border) : theme.color(\.line)
            let plate = shape.fill(fill).overlay(shape.strokeBorder(line))
                .nativeElevation(theme.shadows(overrides.elevation?.doubleValue ?? 1))
            body = AnyView(body.background(plate))
            return HostingHelpers.host(CommonModifiers.apply(body, overrides: overrides, appliesBackground: false))
        }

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
