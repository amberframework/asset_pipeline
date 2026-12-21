#if os(macOS)
    import AppKit
#else
    import UIKit
#endif

// The system button remains responsible for focus, key equivalents, target
// dispatch and VoiceOver activation. Only its face changes with the brand.
final class BrandButton: NativeButton {
    typealias S = ComponentStyle
    var caption: String, symbol: String, faceRole: String, badge: String
    var activate: () -> Void
    var hovering = false, chosen = false
    var phase = ""
    var submissionGeneration: UInt64 = 0
    var onSubmissionCanceled: (() -> Void)?
    /// True while a transition carries this button's page away with its
    /// success face showing. The transition resets the face when it ends.
    var holdsFace = false
    var response: CGFloat = 0
    var tint: String {
        // The hover orange is an icon color. Small text needs the higher
        // contrast link color on the selected and segmented backgrounds.
        iconTint == "hover" ? "link" : iconTint
    }
    var iconTint: String {
        if !isEnabled { return "muted" }
        if phase == "success" { return "done" }
        if phase == "error" { return "white" }
        switch faceRole {
        case "primary": return "terminal"
        case "danger": return "white"
        case "positive": return "adopted"
        case "status": return "waiting"
        case "secondary": return "ink"
        default:
            return isHighlighted
                ? "press" : hovering ? "hover" : (chosen || faceRole == "quiet" ? "link" : "soft")
        }
    }
    init(
        _ caption: String, icon: String = "", role faceRole: String = "secondary", badge: String = "",
        activate: @escaping () -> Void
    ) {
        self.caption = caption
        symbol = icon
        self.faceRole = faceRole
        self.badge = badge
        self.activate = activate
        super.init(frame: .zero)
        #if os(macOS)
            isBordered = false
            setButtonType(.momentaryChange)
            setAccessibilityRole(.button)
            target = self
            action = #selector(fire)
            wantsLayer = true
            addTrackingArea(
                NSTrackingArea(
                    rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                    owner: self, userInfo: nil))
        #else
            isOpaque = false
            addTarget(self, action: #selector(fire), for: .primaryActionTriggered)
            addGestureRecognizer(UIHoverGestureRecognizer(target: self, action: #selector(hover(_:))))
        #endif
        accessible(caption.isEmpty ? symbol : caption)
        sizeToContent()
        sizeToContent(false)
    }
    required init?(coder: NSCoder) { nil }
    @objc func fire() { if isEnabled { activate() } }
    #if os(macOS)
        override var isFlipped: Bool { true }
        override func mouseEntered(with event: NSEvent) { setHover(true) }
        override func mouseExited(with event: NSEvent) { setHover(false) }
        override func highlight(_ flag: Bool) {
            super.highlight(flag)
            press(flag)
        }
    #else
        override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
            bounds.insetBy(dx: min(0, (bounds.width - 44) / 2), dy: min(0, (bounds.height - 44) / 2))
                .contains(point)
        }
        @objc func hover(_ sender: UIHoverGestureRecognizer) { setHover(sender.state != .ended) }
        override var isHighlighted: Bool { didSet { press(isHighlighted) } }
    #endif
    #if os(macOS)
        override func viewWillMove(toSuperview parent: NSView?) {
            if parent == nil { cancelSubmission() }
            super.viewWillMove(toSuperview: parent)
        }
        override func viewWillMove(toWindow window: NSWindow?) {
            if window == nil { cancelSubmission() }
            super.viewWillMove(toWindow: window)
        }
    #else
        override func willMove(toSuperview parent: UIView?) {
            if parent == nil { cancelSubmission() }
            super.willMove(toSuperview: parent)
        }
        override func willMove(toWindow window: UIWindow?) {
            if window == nil { cancelSubmission() }
            super.willMove(toWindow: window)
        }
    #endif
    private func setHover(_ active: Bool) {
        hovering = active
        let a = CATransition()
        a.type = .fade
        a.duration = S.time("fast")
        componentLayer.add(a, forKey: "tint")
        redrawComponent()
    }
    private func press(_ down: Bool) {
        if !S.reduced {
            centerScaleAnchor()
            let a = CABasicAnimation(keyPath: "transform.scale")
            a.duration = S.time("press")
            a.fromValue = down ? 1 : 0.975
            a.toValue = down ? 0.975 : 1
            a.fillMode = .forwards
            a.isRemovedOnCompletion = !down
            componentLayer.add(a, forKey: "press")
        }
        redrawComponent()
    }
    var point: CGFloat {
        switch faceRole {
        case "tab", "status", "positive": return 11
        case "quiet", "compact", "segment": return 13
        default: return 14
        }
    }
    var inset: CGFloat {
        switch faceRole {
        case "quiet", "tab", "step": return 0
        case "secondary", "primary", "danger": return S.space(5)
        default: return S.panel
        }
    }
    var iconSize: CGFloat { symbol.isEmpty ? 0 : caption.isEmpty || faceRole == "tab" ? 18 : point + 1 }
    var prefix: CGFloat { iconSize + (iconSize > 0 && !caption.isEmpty ? S.small : 0) }
    func attributed(_ font: CGFloat) -> NSAttributedString {
        let text = faceRole == "status" || faceRole == "positive" ? "●  " + caption : caption
        return NSAttributedString(
            string: text, attributes: [.font: S.font(font, weight: 700), .foregroundColor: S.color(tint)])
    }
    override var intrinsicContentSize: CGSize {
        let measured = attributed(point).size()
        let w = ceil(measured.width + prefix + 2 * inset)
        let h = S.fieldHeight
        switch faceRole {
        case "status", "positive": return CGSize(width: w, height: max(24, measured.height + 8))
        case "tab": return CGSize(width: measured.width, height: max(50, measured.height + 30))
        case "step": return CGSize(width: 44, height: S.compact ? h : h - 6)
        case "compact": return CGSize(width: w, height: S.compact ? h : 32)
        case "sidebar": return CGSize(width: w + 35, height: max(38, measured.height + 14))
        case "quiet":
            return CGSize(
                width: w, height: S.compact && !caption.hasSuffix("→") ? h : max(20, measured.height))
        case "segment": return CGSize(width: w, height: S.compact ? h : max(32, measured.height + 12))
        default:
            return CGSize(
                width: caption.isEmpty ? h : w,
                height: S.compact && !caption.isEmpty && faceRole == "primary" ? h + 4 : h)
        }
    }
    override func draw(_ rect: CGRect) {
        guard let ctx = S.context else { return }
        let r = S.radius
        if !isEnabled {
            S.shape(bounds, fill: "subtle", radius: r)
        } else if phase == "success" {
            S.shape(bounds, fill: "success", radius: r)
        } else if phase == "error" {
            S.shape(bounds, fill: "danger", radius: r)
        } else {
            switch faceRole {
            case "primary": S.shape(bounds, fill: "primary", radius: r, line: "buttonLine")
            case "danger": S.shape(bounds, fill: "danger", radius: r)
            case "positive", "status":
                S.shape(
                    bounds, fill: faceRole == "positive" ? "green" : "amber", radius: bounds.midY,
                    line: faceRole == "positive" ? "greenLine" : "amberLine")
            case "step": S.shape(bounds, fill: "second", radius: r - 1)
            case "secondary", "compact": S.shape(bounds, fill: "second", radius: r, line: "secondLine")
            case "sidebar" where chosen:
                S.shape(bounds, fill: "active", radius: r, line: "amberLine")
                S.shape(CGRect(x: 0, y: 8, width: 3, height: bounds.height - 16), fill: "accent", radius: 1.5)
            default: break
            }
        }
        guard phase.isEmpty || phase == "error" || phase == "press" else { return }
        let vertical = faceRole == "tab"
        var run = attributed(point)
        let available =
            bounds.width - (vertical ? 0 : prefix) - (badge.isEmpty ? 0 : 56)
            - (faceRole == "segment" ? 8 : 0)
        if run.size().width > available && available > 0 {
            let scaled = point * available / run.size().width
            run = attributed(max(0.5, floor(scaled * 2) / 2))
        }
        let size = run.size()
        let left = faceRole == "sidebar" ? inset : (bounds.width - size.width - (vertical ? 0 : prefix)) / 2
        if iconSize > 0 {
            let loc = CGRect(
                x: vertical ? (bounds.width - iconSize) / 2 : left,
                y: vertical ? 6 : bounds.midY - iconSize / 2, width: iconSize, height: iconSize)
            S.drawGlyph(symbol, in: loc, tint: S.color(iconTint), context: ctx)
        }
        run.draw(
            at: CGPoint(x: left + (vertical ? 0 : prefix), y: vertical ? 27 : bounds.midY - size.height / 2))
        if !badge.isEmpty {
            let box = CGRect(x: bounds.width - 35, y: bounds.midY - 10, width: 22, height: 20)
            S.shape(box, fill: chosen ? "accent" : "subtle", radius: 10)
            let num = NSAttributedString(
                string: badge,
                attributes: [.font: S.font(11), .foregroundColor: S.color(chosen ? "terminal" : "ink")])
            num.draw(at: CGPoint(x: box.midX - num.size().width / 2, y: box.midY - num.size().height / 2))
        }
        if isEnabled && (isHighlighted || hovering) {
            // Keep the gradient endpoints and foreground contrast intact.
            let edge = bounds.insetBy(dx: 0.5, dy: 0.5)
            ctx.setStrokeColor(S.color(isHighlighted ? "press" : "hover").withAlphaComponent(0.45).cgColor)
            ctx.setLineWidth(1)
            ctx.addPath(CGPath(roundedRect: edge, cornerWidth: r, cornerHeight: r, transform: nil))
            ctx.strokePath()
        }
    }
}

@MainActor extension BrandButton {
    static func role(for options: ComponentOptions) -> String {
        let role: String
        switch options.role {
        case "Status": role = "status"
        case "PositiveStatus": role = "positive"
        case "Compact": role = "compact"
        default:
            if options.destructive == true {
                role = "danger"
            } else if options.badge != nil {
                role = "sidebar"
            } else if options.style == "Borderless" || options.icon == "chevron-down" {
                role = "quiet"
            } else {
                role = options.style == "Prominent" || options.kind == "IconButton" ? "primary" : "secondary"
            }
        }
        return role
    }
    static func make(_ options: ComponentOptions, token: UInt64) -> BrandButton {
        let role = role(for: options)
        let button = BrandButton(
            options.text ?? "", icon: options.icon ?? "", role: role, badge: options.badge ?? ""
        ) { CallbackBridge.fire(token: token, value: 0) }
        button.chosen = options.role == "Selected"
        button.isEnabled = options.disabled != true
        if options.fill { button.setContentHuggingPriority(.init(rawValue: 1), for: .horizontal) }
        button.syncShadow()
        return button
    }

    func syncShadow() {
        let l = componentLayer
        if faceRole == "primary" || faceRole == "danger" {
            l.shadowColor = S.color("primaryEnd").cgColor
            l.shadowOffset = CGSize(width: 0, height: 4)
            l.shadowOpacity = 0.2
            l.shadowRadius = 7
        } else {
            l.shadowOpacity = 0
        }
    }
}
