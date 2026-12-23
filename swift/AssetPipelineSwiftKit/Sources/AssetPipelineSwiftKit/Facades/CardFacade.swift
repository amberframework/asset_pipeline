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
/// A card's child. A `UIStackView` has no size of its own to report, so
/// SwiftUI would give it no height and close the card over it: a stack is
/// measured here at the width the card offers. Any other view keeps
/// SwiftUI's own sizing.
struct APSKCardChild: View {
    let view: APSKPlatformView

    var body: some View {
        if let stack = view as? UIStackView {
            APSKMeasuredStack(stack: stack)
        } else {
            APSKHostedChild(view: view)
        }
    }
}

struct APSKMeasuredStack: UIViewRepresentable {
    let stack: UIStackView

    func makeUIView(context: Context) -> APSKStackMeasure { APSKStackMeasure(stack) }
    func updateUIView(_: APSKStackMeasure, context: Context) {}

    /// The size the card offers. Where it leaves a side open, the content's
    /// own: a card without a height of its own is as tall as its stack.
    func sizeThatFits(_ proposal: ProposedViewSize, uiView: APSKStackMeasure, context: Context) -> CGSize? {
        let content = uiView.contentSize(width: proposal.width)
        return CGSize(width: proposal.width ?? content.width, height: proposal.height ?? content.height)
    }
}

/// Holds a card's stack, and has the card measured again when the stack's
/// content needs another height.
final class APSKStackMeasure: UIView {
    let stack: UIStackView
    private var measured: CGSize = .zero
    /// Stretches the stack over a card that is taller than its content. It
    /// yields to content that outgrows the card: that content moves the
    /// stack's own bottom edge, and UIKit calls `layoutSubviews`.
    private lazy var fill = stack.bottomAnchor.constraint(equalTo: bottomAnchor)

    init(_ stack: UIStackView) {
        self.stack = stack
        super.init(frame: .zero)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        fill.priority = UILayoutPriority(500)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The size the stack's content needs at *width*, or its natural size
    /// when the width is not a finite one above 0.
    func contentSize(width: CGFloat?) -> CGSize {
        guard let width, width.isFinite, width > 0 else {
            return stack.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        }
        return stack.systemLayoutSizeFitting(
            CGSize(width: width, height: 0),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        )
    }

    override func layoutSubviews() {
        if measured.width > 0, bounds.width != measured.width { offer(bounds.width, to: stack) }
        let content = CGSize(width: bounds.width, height: contentSize(width: bounds.width).height)
        fill.isActive = bounds.height > content.height + 0.5
        // A card of a fixed height cuts off what does not fit in it.
        clipsToBounds = bounds.height < content.height - 0.5
        super.layoutSubviews()
        if content.width != measured.width || abs(content.height - measured.height) >= 0.5 {
            measured = content
            measureCardAgain()
        }
    }

    /// Text in a stack keeps the line breaks of its last width, so a stack
    /// that gets wider would stay as tall as before. This offers each hosted
    /// view inside *view* the new *width* to wrap at.
    private func offer(_ width: CGFloat, to view: UIView) {
        for child in view.subviews {
            if Self.isHost(child) {
                child.bounds.size.width = width
                child.invalidateIntrinsicContentSize()
            } else {
                offer(width, to: child)
            }
        }
    }

    /// SwiftUI keeps a card's size while the card still fits its content, so
    /// the view that hosts the card is told as well.
    private func measureCardAgain() {
        invalidateIntrinsicContentSize()
        var view = superview
        while let host = view, !Self.isHost(host) { view = host.superview }
        view?.invalidateIntrinsicContentSize()
    }

    /// Whether *view* shows SwiftUI content that `HostingHelpers.host` made.
    private static func isHost(_ view: UIView) -> Bool {
        view.subviews.contains { $0 is APSKHostingWindowSentinel }
    }
}
#else
/// An `NSStackView` reports its own size.
typealias APSKCardChild = APSKHostedChild
#endif
