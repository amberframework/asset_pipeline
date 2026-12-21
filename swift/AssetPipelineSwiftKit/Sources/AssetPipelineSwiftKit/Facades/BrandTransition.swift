#if os(macOS)
    import AppKit
#else
    import UIKit
#endif

extension BrandButton {
    /// Runs a press, busy and result cycle. On success, `completion` runs
    /// while the button still shows its success face. When `completion`
    /// starts a transition that takes the button's page away, the face stays
    /// until that page is hidden. Otherwise it resets as `completion` returns.
    func submit(_ success: @escaping () -> Bool, completion: @escaping () -> Void) {
        guard phase.isEmpty else { return }
        phase = "press"
        submissionGeneration &+= 1
        let generation = submissionGeneration
        let press = S.time("press")
        #if os(macOS)
            highlight(true)
        #else
            isHighlighted = true
        #endif
        DispatchQueue.main.asyncAfter(deadline: .now() + press) { [weak self] in
            guard let self, generation == self.submissionGeneration else { return }
            #if os(macOS)
                self.highlight(false)
            #else
                self.isHighlighted = false
            #endif
            self.phase = "busy"
            self.redrawComponent()
            self.indicator()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + press + S.time("busy")) { [weak self] in
            guard let self, generation == self.submissionGeneration else { return }
            let ok = success()
            guard generation == self.submissionGeneration else { return }
            self.phase = ok ? "success" : "error"
            self.componentLayer.sublayers?.filter { $0.name == "phase" }.forEach { $0.removeFromSuperlayer() }
            self.redrawComponent()
            self.indicator()
            DispatchQueue.main.asyncAfter(deadline: .now() + S.time(ok ? "success" : "smooth")) { [weak self] in
                guard let self, generation == self.submissionGeneration else { return }
                self.onSubmissionCanceled = nil
                completion()
                guard generation == self.submissionGeneration, !self.holdsFace else { return }
                self.resetFace()
            }
        }
    }
    /// Returns the button to its resting face after a submission.
    func resetFace() {
        holdsFace = false
        guard !phase.isEmpty else { return }
        phase = ""
        componentLayer.sublayers?.filter { $0.name == "phase" }.forEach { $0.removeFromSuperlayer() }
        redrawComponent()
    }
    func cancelSubmission() {
        holdsFace = false
        guard !phase.isEmpty else { return }
        submissionGeneration &+= 1
        phase = ""
        #if os(macOS)
            highlight(false)
        #else
            isHighlighted = false
        #endif
        componentLayer.removeAnimation(forKey: "press")
        componentLayer.removeAnimation(forKey: "error")
        componentLayer.sublayers?.filter { $0.name == "phase" }.forEach { $0.removeFromSuperlayer() }
        redrawComponent()
        let cancel = onSubmissionCanceled
        onSubmissionCanceled = nil
        cancel?()
    }
    func indicator() {
        let shape = CAShapeLayer()
        shape.name = "phase"
        shape.frame = CGRect(x: bounds.midX - 9, y: bounds.midY - 9, width: 18, height: 18)
        let path = CGMutablePath()
        if phase == "success" {
            path.move(to: CGPoint(x: 2, y: 9))
            path.addLine(to: CGPoint(x: 7, y: 14))
            path.addLine(to: CGPoint(x: 16, y: 4))
        } else if phase == "busy" {
            path.addArc(
                center: CGPoint(x: 9, y: 9), radius: 7, startAngle: 0, endAngle: CGFloat.pi * 1.5,
                clockwise: false)
        } else if !S.reduced {
            let shake = CAKeyframeAnimation(keyPath: "transform.translation.x")
            shake.values = [0, -4, 4, -2, 2, 0]
            shake.duration = S.time("smooth")
            componentLayer.add(shake, forKey: "error")
            return
        }
        shape.path = path
        shape.strokeColor = S.color(tint).cgColor
        shape.lineWidth = 2
        shape.lineCap = .round
        shape.fillColor = nil
        componentLayer.addSublayer(shape)
        guard !S.reduced else { return }
        let a = CABasicAnimation(keyPath: phase == "busy" ? "transform.rotation" : "strokeEnd")
        a.fromValue = 0
        a.toValue = phase == "busy" ? 2 * Double.pi : 1
        a.duration = S.time(phase == "busy" ? "spin" : "smooth")
        if phase == "busy" { a.repeatCount = .infinity }
        shape.add(a, forKey: "phase")
    }
}

extension APSKPlatformView {
    func centerScaleAnchor() {
        #if os(macOS)
            let layer = componentLayer
            let center = CGPoint(x: 0.5, y: 0.5)
            guard layer.anchorPoint != center else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            layer.position.x += (center.x - layer.anchorPoint.x) * layer.bounds.width
            layer.position.y += (center.y - layer.anchorPoint.y) * layer.bounds.height
            layer.anchorPoint = center
            CATransaction.commit()
        #endif
    }
    /// A held animation keeps its final value after it ends, until the
    /// caller removes the animation under `key`.
    func interpolate(
        _ path: String, _ from: Double, _ to: Double, _ seconds: Double, delay: Double = 0,
        key: String? = nil, hold: Bool = false
    ) {
        guard seconds > 0 else { return }
        if path == "transform.scale" { centerScaleAnchor() }
        let a = CABasicAnimation(keyPath: path)
        a.fromValue = from
        a.toValue = to
        a.duration = seconds
        a.beginTime = componentLayer.convertTime(CACurrentMediaTime(), from: nil) + delay
        a.fillMode = .both
        a.isRemovedOnCompletion = !hold
        a.timingFunction = CAMediaTimingFunction(controlPoints: 0.22, 1, 0.36, 1)
        componentLayer.add(a, forKey: key ?? path)
    }
    func actionCards() -> [APSKPlatformView] {
        if let surface = self as? BrandSurface, surface.onPress != nil { return [self] }
        return subviews.flatMap { $0.actionCards() }
    }
    func components(_ key: String) -> [APSKPlatformView] {
        (componentID == key ? [self] : []) + subviews.flatMap { $0.components(key) }
    }
    /// Buttons in this subtree that are showing a submission result.
    func submittedButtons() -> [BrandButton] {
        if let button = self as? BrandButton { return button.phase.isEmpty ? [] : [button] }
        return subviews.flatMap { $0.submittedButtons() }
    }
}

// The incoming view has its own opaque canvas throughout a push.
@MainActor enum BrandTransition {
    case reveal, resolve, push, pop, present, dismiss, theme, control
    typealias S = ComponentStyle
    func run(from old: APSKPlatformView, to next: APSKPlatformView, source: String? = nil, completion: (() -> Void)? = nil) {
        var span = S.time("fast")
        // A departing page that slides or fades out stays at its final value
        // until the completion hides it. Core Animation removes a finished
        // animation in its own commit, which can come before the completion
        // and would show the page at rest above the destination.
        var departing = [(APSKPlatformView, String)]()
        // A submit button on the departing page keeps its success face until
        // the page is hidden, so the page never shows its resting button.
        let submitted = old.submittedButtons()
        for button in submitted { button.holdsFace = true }
        if S.reduced {
            next.interpolate("opacity", 0, 1, span)
        } else {
            switch self {
            case .theme:
                span = S.time("theme")
                next.interpolate("opacity", 0, 1, span)
            case .reveal:
                let time = S.time("resolve")
                span = time * 1.5
                old.interpolate(
                    "transform.translation.y", 0, -S.inset, time, key: Self.departure, hold: true)
                old.interpolate("opacity", 1, 0, time, key: Self.departureOpacity, hold: true)
                departing = [(old, Self.departure), (old, Self.departureOpacity)]
                next.interpolate("transform.translation.y", S.inset, 0, time, delay: time / 2)
                next.interpolate("opacity", 0, 1, time, delay: time / 2)
            case .resolve:
                let cards = next.actionCards()
                let time = S.time("resolve")
                span = time + Double(cards.count) * S.time("step")
                next.interpolate("opacity", 0, 1, time)
                for (index, card) in cards.enumerated() {
                    card.interpolate("opacity", 0, 1, time, delay: Double(index) * S.time("step"))
                }
            case .present, .dismiss, .push, .pop:
                let forward = self == .push || self == .present
                let sheet = self == .present || self == .dismiss
                span = S.time(sheet ? "sheet" : "push")
                #if os(iOS)
                    let front = forward ? next : old
                    let back = forward ? old : next
                    if !forward { front.superview?.bringSubviewToFront(front) }
                    front.layer.shadowColor = S.color("shadow").cgColor
                    front.layer.shadowOffset = CGSize(width: sheet ? 0 : -6, height: sheet ? -6 : 0)
                    front.layer.shadowRadius = S.panel
                    front.layer.shadowOpacity = 0.3
                    front.layer.shadowPath = UIBezierPath(rect: front.bounds).cgPath
                    DispatchQueue.main.asyncAfter(deadline: .now() + span) { front.layer.shadowOpacity = 0 }
                    let distance = sheet ? next.bounds.height : next.bounds.width
                    if !forward { departing = [(front, Self.departure)] }
                    front.interpolate(
                        sheet ? "transform.translation.y" : "transform.translation.x", forward ? distance : 0,
                        forward ? 0 : distance, span, key: forward ? nil : Self.departure, hold: !forward)
                    if !sheet {
                        // Counter the page translation so the bars stay still
                        // while their actions and titles are replaced.
                        for id in ["NavigationBar", "TabBar"] {
                            let incoming = next.findComponent(id)
                            let outgoing = old.findComponent(id)
                            incoming?.interpolate(
                                "transform.translation.x", forward ? -distance : distance * 0.3, 0, span)
                            outgoing?.interpolate(
                                "transform.translation.x", 0, forward ? distance * 0.3 : -distance, span)
                            if id == "NavigationBar" {
                                outgoing?.subviews.first?.interpolate("opacity", 1, 0, span / 2)
                                incoming?.subviews.first?.interpolate(
                                    "opacity", 0, 1, span / 2, delay: span / 2)
                            }
                        }
                    }
                    if sheet {
                        back.interpolate("transform.scale", forward ? 1 : 0.94, forward ? 0.94 : 1, span)
                    } else {
                        back.interpolate(
                            "transform.translation.x", forward ? 0 : -distance * 0.3,
                            forward ? -distance * 0.3 : 0, span)
                    }
                    back.interpolate("opacity", forward ? 1 : 0.9, forward ? 0.9 : 1, span)
                #else
                    let column = next.findComponent("ScrollView") ?? next
                    column.interpolate("transform.translation.x", forward ? 48 : -48, 0, span)
                    column.interpolate("opacity", 0, 1, S.time("resolve"))
                #endif
                if self == .push, let key = source, let origin = old.findComponent(key),
                    let parent = next.superview
                {
                    let area = origin.convert(origin.bounds, to: parent)
                    let target = next.findComponent("ScrollView") ?? next
                    let destination = target.convert(target.bounds, to: parent)
                    let grow = min(
                        area.width / max(1, destination.width), area.height / max(1, destination.height))
                    #if os(macOS)
                        target.interpolate("transform.scale", grow, 1, span)
                        target.interpolate("transform.translation.x", area.midX - destination.midX, 0, span)
                        target.interpolate("transform.translation.y", area.midY - destination.midY, 0, span)
                    #else
                        // Keep the page opaque. The tapped surface grows behind
                        // the incoming page and is covered at the end of travel.
                        origin.interpolate("transform.scale", 1, min(3, 1 / max(0.1, grow)), span)
                        origin.interpolate("transform.translation.y", 0, destination.midY - area.midY, span)
                    #endif
                }
            case .control:
                let smooth = S.time("smooth")
                span = max(span, smooth)
                if let a = old.findComponent("stepperValue") as? NativeLabel,
                    let b = next.findComponent("stepperValue") as? NativeLabel
                {
                    #if os(macOS)
                        let prior = a.doubleValue
                        let current = b.doubleValue
                    #else
                        let prior = Double(a.text ?? "") ?? 0
                        let current = Double(b.text ?? "") ?? 0
                    #endif
                    if prior != current {
                        let distance: CGFloat = (current > prior ? 1 : -1) * b.bounds.height
                        a.interpolate("transform.translation.y", 0, -distance, smooth)
                        b.interpolate("transform.translation.y", distance, 0, smooth)
                    }
                }
                for (before, after) in zip(old.components("selection"), next.components("selection")) {
                    after.interpolate(
                        "transform.translation.x", before.frame.midX - after.frame.midX, 0, smooth)
                }
                next.interpolate("opacity", 0, 1, S.time("fast"))
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + span) {
            if let completion { completion() } else { old.removeFromSuperview() }
            // The page is hidden or removed in this same commit.
            for (view, key) in departing { view.componentLayer.removeAnimation(forKey: key) }
            for button in submitted where button.holdsFace { button.resetFace() }
        }
    }

    /// Changes the colors of a whole window in one cross-fade. `repaint`
    /// gives every view its new colors in a single pass. The render server
    /// fades from the last displayed frame to the repainted one, so no
    /// surface shows its previous color after the change starts.
    static func changeAppearance(of root: APSKPlatformView, _ repaint: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        repaint()
        let fade = CATransition()
        fade.type = .fade
        fade.duration = S.time("theme")
        fade.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        root.componentLayer.add(fade, forKey: appearanceKey)
        CATransaction.commit()
    }

    static let appearanceKey = "appearance"
    static let departure = "departure"
    static let departureOpacity = "departure.opacity"
}
