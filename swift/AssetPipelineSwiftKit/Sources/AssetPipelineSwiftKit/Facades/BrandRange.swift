#if os(macOS)
    import AppKit
    typealias BrandNativeSlider = APSKCellDrawnSlider
#else
    import UIKit
    typealias BrandNativeSlider = UISlider
#endif

/// A system toggle button retains keyboard focus and accessibility activation.
/// The switch track and its thumb are the only custom parts.
final class BrandSwitch: NativeButton {
    typealias S = ComponentStyle
    var token: UInt64 = 0
    var active = false
    let thumb = CALayer()
    init(active: Bool) {
        self.active = active
        super.init(frame: .zero)
        #if os(macOS)
            isBordered = false
            setButtonType(.switch)
            title = ""
            target = self
            action = #selector(changed)
            setAccessibilityRole(.checkBox)
        #else
            isOpaque = false
            if #available(iOS 17.0, *) { accessibilityTraits.insert(.toggleButton) }
            addTarget(self, action: #selector(changed), for: .primaryActionTriggered)
        #endif
        thumb.cornerRadius = 9
        componentLayer.addSublayer(thumb)
        sizeToContent()
        sizeToContent(false)
        update(false)
    }
    required init?(coder: NSCoder) { nil }
    override var intrinsicContentSize: CGSize { CGSize(width: 46, height: 26) }
    #if os(macOS)
        override var isFlipped: Bool { true }
        override func layout() {
            super.layout()
            positionThumb()
        }
    #else
        override func layoutSubviews() {
            super.layoutSubviews()
            positionThumb()
        }
        override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
            bounds.insetBy(dx: 0, dy: min(0, (bounds.height - 44) / 2)).contains(point)
        }
    #endif
    private func positionThumb() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        thumb.frame = CGRect(x: active ? bounds.width - 22 : 4, y: bounds.midY - 9, width: 18, height: 18)
        thumb.backgroundColor = S.color(active ? "thumb" : "idleThumb").cgColor
        CATransaction.commit()
    }
    func update(_ animated: Bool) {
        #if os(macOS)
            state = active ? .on : .off
            setAccessibilityValue(active ? 1 : 0)
        #else
            isSelected = active
            accessibilityValue = active ? "On" : "Off"
        #endif
        let previous = thumb.position.x
        positionThumb()
        if animated {
            if !S.reduced {
                let move = CABasicAnimation(keyPath: "position.x")
                move.fromValue = previous
                move.toValue = thumb.position.x
                move.duration = S.time("smooth")
                thumb.add(move, forKey: "switch")
            }
            let cross = CATransition()
            cross.type = .fade
            cross.duration = S.time("fast")
            componentLayer.add(cross, forKey: "tint")
        }
        redrawComponent()
    }
    override func draw(_ rect: CGRect) {
        S.shape(bounds, fill: active ? "on" : "off", radius: bounds.midY, line: "strong")
        // AppKit's print and bitmap contexts omit view-owned sublayers.
        #if os(macOS)
            if NSGraphicsContext.current?.isDrawingToScreen != true {
                S.shape(thumb.frame, fill: active ? "thumb" : "idleThumb", radius: 9)
            }
        #endif
    }
    @objc func changed() {
        active.toggle()
        update(true)
        CallbackBridge.fire(token: token, value: active ? 1 : 0)
    }
}

final class BrandSlider: BrandNativeSlider {
    typealias S = ComponentStyle
    let token: UInt64
    let step: Double
    let glyph: String?
    private(set) var current: Double
    let minimum, maximum: Double
    init(_ options: ComponentOptions, _ token: UInt64) {
        self.token = token
        minimum = options.minimum ?? 0
        maximum = max(minimum, options.maximum ?? 1)
        step = max(0, options.step ?? 0)
        current = min(maximum, max(minimum, options.value ?? 0))
        glyph = options.icon
        super.init(frame: .zero)
        accessible(options.name ?? options.text)
        isContinuous = false
        #if os(macOS)
            setAccessibilityRole(.slider)
            minValue = minimum
            maxValue = maximum
            doubleValue = current
            trackFillColor = S.color("accent")
            target = self
            action = #selector(changed)
            if step > 0 { altIncrementValue = step }
        #else
            minimumValue = Float(minimum)
            maximumValue = Float(maximum)
            value = Float(current)
            minimumTrackTintColor = S.color("accent")
            maximumTrackTintColor = S.color("rail")
            addTarget(self, action: #selector(changed), for: .valueChanged)
            if let glyph {
                for state in [UIControl.State.normal, .highlighted] {
                    let d: CGFloat = state == .highlighted && !S.reduced ? 30 : 26
                    let size = CGSize(width: d, height: d)
                    let thumb = UIGraphicsImageRenderer(size: size).image { c in
                        let box = CGRect(origin: .zero, size: size)
                        if glyph == "crystal" {
                            S.resource("knob")?.draw(in: box)
                        } else {
                            S.drawGlyph(glyph, in: box, tint: S.color("link"), context: c.cgContext)
                        }
                    }
                    setThumbImage(thumb, for: state)
                }
            }
        #endif
    }
    required init?(coder: NSCoder) { nil }
    func setCurrent(_ proposed: Double) {
        current = min(maximum, max(minimum, proposed))
        #if os(macOS)
            doubleValue = current
        #else
            value = Float(current)
        #endif
    }
    override var intrinsicContentSize: CGSize { CGSize(width: 140, height: 32) }
    @objc func changed() {
        #if os(macOS)
            let raw = doubleValue
            let low = minValue
            let high = maxValue
        #else
            let raw = Double(value)
            let low = Double(minimumValue)
            let high = Double(maximumValue)
        #endif
        let next = step > 0 ? min(high, max(low, low + ((raw - low) / step).rounded() * step)) : raw
        #if os(macOS)
            doubleValue = next
        #else
            value = Float(next)
        #endif
        guard next != current else { return }
        current = next
        CallbackBridge.fire(token: token, value: next)
    }
    #if os(iOS)
        override func accessibilityIncrement() {
            guard step > 0 else {
                super.accessibilityIncrement()
                return
            }
            value += Float(step)
            changed()
        }
        override func accessibilityDecrement() {
            guard step > 0 else {
                super.accessibilityDecrement()
                return
            }
            value -= Float(step)
            changed()
        }
    #endif
}

@MainActor extension BrandLayout {
    // The short leading cap keeps a large custom thumb clear of the
    // edge. The native track still owns the entire selectable range.
    static func sliderControl(_ o: ComponentOptions, _ token: UInt64) -> V {
        let slider = BrandSlider(o, token)
        guard o.icon != nil else { return slider }
        let host = BrandSurface()
        let cap = BrandSurface("accent", radius: 3)
        let inset = S.section
        slider.translatesAutoresizingMaskIntoConstraints = false
        cap.translatesAutoresizingMaskIntoConstraints = false
        host.addSubview(cap)
        host.addSubview(slider)
        NSLayoutConstraint.activate([
            slider.leadingAnchor.constraint(equalTo: host.leadingAnchor, constant: inset),
            slider.trailingAnchor.constraint(equalTo: host.trailingAnchor),
            slider.topAnchor.constraint(equalTo: host.topAnchor),
            slider.bottomAnchor.constraint(equalTo: host.bottomAnchor),
            cap.leadingAnchor.constraint(equalTo: host.leadingAnchor),
            cap.centerYAnchor.constraint(equalTo: slider.centerYAnchor),
            cap.widthAnchor.constraint(equalToConstant: inset + S.panel),
            cap.heightAnchor.constraint(equalToConstant: 6),
        ])
        return host
    }
    static func toggle(_ o: ComponentOptions, _ token: UInt64) -> V {
        let control = BrandSwitch(active: o.checked == true)
        control.token = token
        control.isEnabled = o.disabled != true
        control.accessible(o.name ?? o.text)
        guard let label = o.text, !label.isEmpty else { return control }
        let text = BrandTypography.label(label)
        return stack([text, control], gap: S.small)
    }
    static func stepper(_ o: ComponentOptions, _ token: UInt64) -> V {
        let step = o.step ?? 1
        let low = o.minimum ?? 0
        let high = o.maximum ?? 1
        guard step > 0, low <= high else { return BrandSurface() }
        func snapped(_ proposed: CGFloat) -> CGFloat {
            if proposed <= low { return low }
            if proposed >= high { return high }
            return min(high, max(low, low + ((proposed - low) / step).rounded() * step))
        }
        var value = snapped(o.value ?? low)
        let label = BrandTypography.label(String(format: "%g", Double(value)), center: true)
        let minus = BrandButton("", icon: "remove", role: "step") {}
        let plus = BrandButton("", icon: "add", role: "step") {}
        plus.componentID = "increase"
        minus.componentID = "decrease"
        let title = o.name ?? o.text ?? "value"
        minus.accessible("Decrease " + title)
        plus.accessible("Increase " + title)
        minus.isEnabled = value > low
        plus.isEnabled = value < high
        let row = stack([minus, separator(true), label, separator(true), plus])
        let update = { [weak label, weak minus, weak plus] (proposed: CGFloat) -> Bool in
            let next = snapped(proposed)
            guard value != next else { return false }
            value = next
            minus?.isEnabled = value > low
            plus?.isEnabled = value < high
            (label as? NativeLabel)?.replaceText(String(format: "%g", Double(value)))
            return true
        }
        for (button, up) in [(minus, false), (plus, true)] {
            button.activate = { [weak label] in
                guard let label, update(value + (up ? step : -step)) else { return }
                CallbackBridge.fire(token: token, value: Double(value))
                label.interpolate("opacity", 0, 1, S.time("fast"))
                if !S.reduced {
                    label.interpolate(
                        "transform.translation.y", up ? label.bounds.height : -label.bounds.height, 0,
                        S.time("smooth"))
                }
            }
        }
        for rule in [row.arrangedSubviews[1], row.arrangedSubviews[3]] {
            rule.heightAnchor.constraint(equalTo: row.heightAnchor).isActive = true
        }
        label.componentID = "stepperValue"
        label.setContentHuggingPriority(.init(rawValue: 1), for: .horizontal)
        let box = wrap(row, fill: "field", x: 1, y: 1, radius: S.radius, line: "fieldLine")
        box.applyOptions = { options, checking in
            guard let newValue = options.value else { return false }
            if !checking { _ = update(newValue) }
            return true
        }
        return box
    }
    static func segments(_ o: ComponentOptions, _ token: UInt64) -> V {
        let choices = o.labels ?? []
        let selector = BrandSurface("track", radius: S.radius, line: "fieldLine")
        let active = BrandSurface("selected", radius: S.radius - 2, line: "strong")
        let buttons = choices.enumerated().map { i, title -> BrandButton in
            let icon = o.icons.flatMap { $0.indices.contains(i) ? $0[i] : nil } ?? ""
            return BrandButton(title, icon: icon, role: "segment") {}
        }
        active.translatesAutoresizingMaskIntoConstraints = false
        selector.addSubview(active)
        let row = stack(buttons, equal: S.compact || choices.allSatisfy { !$0.contains("(") })
        if !S.compact && choices.contains(where: { $0.contains("(") }) {
            selector.prefer(selector.widthAnchor.constraint(equalToConstant: 480), 800)
        }
        selector.pin(row, horizontal: 3, vertical: 3)
        active.componentID = "selection"
        var anchors = [NSLayoutConstraint]()
        func select(_ index: Int, _ row: NativeStack, _ active: BrandSurface, _ animate: Bool) {
            guard row.arrangedSubviews.indices.contains(index) else { return }
            let selected = row.arrangedSubviews[index]
            let old = active.frame.midX
            for (i, button) in row.arrangedSubviews.enumerated() {
                guard let key = button as? BrandButton else { continue }
                if animate && key.chosen == (i == index) { continue }
                key.chosen = i == index
                #if os(macOS)
                    key.setAccessibilitySelected(key.chosen)
                #else
                    if key.chosen {
                        key.accessibilityTraits.insert(.selected)
                    } else {
                        key.accessibilityTraits.remove(.selected)
                    }
                #endif
                key.redrawComponent()
            }
            NSLayoutConstraint.deactivate(anchors)
            anchors = [
                active.topAnchor.constraint(equalTo: selected.topAnchor),
                active.bottomAnchor.constraint(equalTo: selected.bottomAnchor),
                active.leadingAnchor.constraint(equalTo: selected.leadingAnchor),
                active.trailingAnchor.constraint(equalTo: selected.trailingAnchor),
            ]
            NSLayoutConstraint.activate(anchors)
            guard animate else { return }
            // The button already has the destination geometry. The next
            // layout pass can move the indicator along with the rest of
            // the patch, including any changed grid cells.
            let destination = selected.convert(selected.bounds, to: active.superview).midX
            if S.reduced {
                active.interpolate("opacity", 0, 1, S.time("fast"))
            } else {
                active.interpolate("transform.translation.x", old - destination, 0, S.time("smooth"))
            }
        }
        if let i = o.index { select(Int(i), row, active, false) }
        for (index, key) in buttons.enumerated() {
            key.componentID = "segment:\(index)"
            key.activate = { [weak row, weak active, weak key] in
                guard let row, let active, let key, !key.chosen else { return }
                select(index, row, active, true)
                CallbackBridge.fire(token: token, value: Double(index))
            }
        }
        selector.applyOptions = { [weak row, weak active] options, checking in
            guard let row, let active else { return false }
            if checking { return true }
            for (view, title) in zip(row.arrangedSubviews, options.labels ?? []) {
                guard let button = view as? BrandButton, button.caption != title else { continue }
                button.caption = title
                button.accessible(title)
                button.invalidateIntrinsicContentSize()
                button.redrawComponent()
            }
            if let selected = options.index {
                let index = Int(selected)
                if row.arrangedSubviews.indices.contains(index),
                   (row.arrangedSubviews[index] as? BrandButton)?.chosen == false {
                    select(index, row, active, true)
                }
            }
            return true
        }
        return selector

    }
}
