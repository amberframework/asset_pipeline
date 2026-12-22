#if os(macOS)
    import AppKit
#else
    import UIKit
#endif

// Normalize only inputs the setter below actually implements. Any other
// change asks MountedScreen to replace this subtree.
extension ComponentOptions {
    func accepts(_ next: Self) -> Bool {
        var updated = self
        switch kind {
        case "Button", "IconButton":
            updated.name = next.name
            updated.text = next.text
            updated.badge = next.badge
            updated.disabled = next.disabled
            updated.role = next.role
        case "Card":
            if ["Automatic", "Selected"].contains(role) && ["Automatic", "Selected"].contains(next.role) {
                updated.role = next.role
            }
            updated.name = next.name
        case "Label":
            if let icon, !icon.isEmpty, let replacement = next.icon, !replacement.isEmpty {
                updated.icon = replacement
            } else {
                guard icon == nil && emphasis == nil else { return false }
                updated.text = next.text
            }
        case "TextField", "SecureField", "SearchField", "TextArea":
            updated.text = next.text
        case "Stepper", "Slider": updated.value = next.value
        case "Toggle": updated.checked = next.checked
        case "SegmentedControl", "TabView":
            if kind == "SegmentedControl", labels?.count == next.labels?.count {
                updated.labels = next.labels
            }
            updated.index = next.index
        default: return false
        }
        return updated == next
    }
}

@MainActor extension NativeLabel {
    func replaceText(_ text: String) {
        #if os(macOS)
            let previous = attributedStringValue
        #else
            guard let previous = attributedText else { self.text = text; return }
        #endif
        guard previous.string != text else { return }
        let attributes = previous.length > 0 ? previous.attributes(at: 0, effectiveRange: nil) : [:]
        let value = NSAttributedString(string: text, attributes: attributes)
        #if os(macOS)
            attributedStringValue = value
        #else
            attributedText = value
        #endif
        invalidateIntrinsicContentSize()
    }
}

@MainActor extension APSKPlatformView {
    func refreshBrandColors() {
        // Inactive routes may be hidden or transparent while the palette changes.
        if self is BrandSurface || self is BrandButton || self is BrandImage || self is BrandSwitch {
            redrawComponent()
        }
        for view in subviews { view.refreshBrandColors() }
    }

    func firstControl<T: APSKPlatformView>(_ type: T.Type) -> T? {
        if let match = self as? T { return match }
        for child in subviews {
            if let match = child.firstControl(type) { return match }
        }
        return nil
    }

    func applyBrandUpdate(_ options: ComponentOptions) -> Bool {
        let text = options.text ?? ""
        switch options.kind {
        case "Button", "IconButton":
            guard let button = self as? BrandButton else { return false }
            let role = BrandButton.role(for: options)
            let needsSize = button.caption != text || button.faceRole != role
            if button.caption != text { button.caption = text }
            if button.faceRole != role {
                button.faceRole = role
                button.syncShadow()
            }
            if button.badge != options.badge { button.badge = options.badge ?? "" }
            button.chosen = options.role == "Selected"
            let enabled = options.disabled != true
            if button.isEnabled != enabled { button.isEnabled = enabled }
            button.accessible(options.name ?? (text.isEmpty ? button.symbol : text), hint: options.hint)
            if needsSize { button.invalidateIntrinsicContentSize() }
            button.redrawComponent()
        case "Card":
            guard let card = self as? BrandSurface else { return false }
            card.accessible(options.name, hint: options.hint)
            card.focusActive = options.role == "Selected"
            card.effects()
            card.redrawComponent()
        case "Label":
            if let icon = options.icon, !icon.isEmpty {
                guard let image = firstControl(BrandImage.self), image.glyph else { return false }
                image.resource = icon
                image.redrawComponent()
                return true
            }
            guard let label = self as? NativeLabel else { return false }
            #if os(macOS)
                let value = NSMutableAttributedString(attributedString: label.attributedStringValue)
            #else
                guard let attributed = label.attributedText else { return false }
                let value = NSMutableAttributedString(attributedString: attributed)
            #endif
            guard value.length > 0, options.role != "Eyebrow" else { return false }
            value.replaceCharacters(in: NSRange(location: 0, length: value.length), with: text)
            #if os(macOS)
                label.attributedStringValue = value
                for constraint in label.constraints where constraint.firstAttribute == .width
                    && constraint.secondItem == nil && constraint.priority.rawValue == 560 {
                    constraint.constant = ceil(value.size().width) + 8
                }
            #else
                label.attributedText = value
            #endif
            label.invalidateIntrinsicContentSize()
        case "TextField", "SecureField", "SearchField", "TextArea":
            guard let field = firstControl(BrandEditor.self) else { return false }
            _ = field.setText(text)
        case "Slider":
            guard let slider = firstControl(BrandSlider.self), let value = options.value else { return false }
            slider.setCurrent(value)
        case "Toggle":
            guard let toggle = firstControl(BrandSwitch.self) else { return false }
            if let checked = options.checked, toggle.active != checked {
                toggle.active = checked
                // The dispatched patch event owns the transition and its cancellation.
                toggle.update(false)
            }
        case "Stepper", "SegmentedControl":
            guard let apply = (self as? BrandSurface)?.applyOptions else { return false }
            return apply(options)
        case "TabView":
            guard let bar = findComponent("TabBar") else { return false }
            for index in (options.labels ?? []).indices {
                guard let button = bar.findComponent("tab:\(index)") as? BrandButton else { return false }
                button.chosen = index == options.index.map(Int.init)
                button.redrawComponent()
            }
        default: return false
        }
        return true
    }
}

private func options(_ bytes: UnsafePointer<CChar>) -> ComponentOptions? {
    try? JSONDecoder().decode(ComponentOptions.self, from: Data(bytes: bytes, count: strlen(bytes)))
}

@MainActor @_cdecl("apsk_brand_patch")
func apsk_brand_patch(_ ptr: UnsafeMutableRawPointer, _ before: UnsafePointer<CChar>,
                      _ after: UnsafePointer<CChar>) -> Bool {
    guard let previous = options(before), let next = options(after), previous.accepts(next) else { return false }
    return Unmanaged<APSKPlatformView>.fromOpaque(ptr).takeUnretainedValue().applyBrandUpdate(next)
}

@MainActor @_cdecl("apsk_brand_arrange")
func apsk_brand_arrange(_ ptr: UnsafeMutableRawPointer, _ data: UnsafePointer<CChar>,
                        _ children: UnsafePointer<UnsafeMutableRawPointer?>?, _ count: UInt32) -> Bool {
    guard let spec = options(data), ["Grid", "VStack", "HStack"].contains(spec.kind) else { return false }
    let view = Unmanaged<APSKPlatformView>.fromOpaque(ptr).takeUnretainedValue()
    var items = [APSKPlatformView]()
    for index in 0..<Int(count) {
        guard let child = children?[index] else { return false }
        items.append(Unmanaged<APSKPlatformView>.fromOpaque(child).takeUnretainedValue())
    }
    let columns = BrandLayout.gridWidth(spec.columns ?? 1)
    if let row = view as? BrandGridRow {
        // A different slot count requires a new row from the visitor.
        return spec.kind == "Grid" && row.columnCount == columns && row.arrange(items)
    }
    guard let stack = view.firstControl(BrandStack.self) else { return false }
    if spec.kind == "Grid" {
        let gap = spec.gap.map { ComponentStyle.space($0) } ?? spec.spacing ?? ComponentStyle.panel
        let rows = columns == 1 ? items : BrandLayout.gridRows(items, columns: columns, horizontal: gap)
        BrandLayout.arrange(stack, rows, vertical: true, alignment: "Fill", equal: false)
    } else {
        BrandLayout.arrange(stack, items, vertical: spec.kind == "VStack",
                            alignment: spec.alignment ?? "Center", equal: spec.equal == true)
        BrandLayout.applyGroupRules(spec, stack, items)
    }
    return true
}

@MainActor @_cdecl("apsk_patch_reduced")
func apsk_patch_reduced() -> Bool { ComponentStyle.reduced }

// Capture geometry before arrangement. A detached or offscreen row has
// nothing visible to animate and can retire on the next main queue turn.
@MainActor @_cdecl("apsk_patch_frame")
func apsk_patch_frame(_ rootPtr: UnsafeMutableRawPointer, _ ptr: UnsafeMutableRawPointer,
                      _ output: UnsafeMutablePointer<Double>) -> Bool {
    let root = Unmanaged<APSKPlatformView>.fromOpaque(rootPtr).takeUnretainedValue()
    let view = Unmanaged<APSKPlatformView>.fromOpaque(ptr).takeUnretainedValue()
    guard view.window != nil, view.isDescendant(of: root), !view.bounds.isEmpty else { return false }
    let rect = view.convert(view.bounds, to: root)
    output[0] = rect.minX
    output[1] = rect.minY
    output[2] = rect.width
    output[3] = rect.height
    return true
}

@MainActor @_cdecl("apsk_patch_transition")
func apsk_patch_transition(_ rootPtr: UnsafeMutableRawPointer, _ ptr: UnsafeMutableRawPointer,
                           _ raw: UInt8, _ frame: UnsafePointer<Double>, _ seconds: Double,
                           _ reduced: Bool, _ token: UInt64, _ finish: @convention(c) (UInt64) -> Void) {
    guard let motion = PatchMotion(rawValue: raw) else { if token != 0 { finish(token) }; return }
    let root = Unmanaged<APSKPlatformView>.fromOpaque(rootPtr).takeUnretainedValue()
    let view = Unmanaged<APSKPlatformView>.fromOpaque(ptr).takeUnretainedValue()
    let previous = CGRect(x: frame[0], y: frame[1], width: frame[2], height: frame[3])
    if motion == .moved && !reduced {
        // Flush pending constraints once, after all edits to this tree.
        #if os(macOS)
            root.layoutSubtreeIfNeeded()
        #else
            root.layoutIfNeeded()
        #endif
    }
    motion.animate(view, in: root, from: previous, seconds: seconds, reduced: reduced) {
        if token != 0 { finish(token) }
    }
}
