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
            guard icon == nil && emphasis == nil else { return false }
            updated.text = next.text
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

@MainActor extension APSKPlatformView {
    func refreshBrandColors() {
        #if os(macOS)
            if isHidden || alphaValue == 0 { return }
        #else
            if isHidden { return }
        #endif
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
            if button.faceRole != role { button.faceRole = role }
            if button.badge != options.badge { button.badge = options.badge ?? "" }
            button.chosen = options.role == "Selected"
            let enabled = options.disabled != true
            if button.isEnabled != enabled { button.isEnabled = enabled }
            button.accessible(options.name ?? text, hint: options.hint)
            if needsSize { button.invalidateIntrinsicContentSize() }
            button.redrawComponent()
        case "Card":
            guard let card = self as? BrandSurface else { return false }
            card.accessible(options.name, hint: options.hint)
            card.focusActive = options.role == "Selected"
            card.effects()
            card.redrawComponent()
        case "Label":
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
            // Echoing a native keystroke must leave selection and IME composition intact.
            #if os(macOS)
                if let input = field.editor as? NSTextField, input.stringValue != text {
                    input.stringValue = text
                }
                if let input = field.editor as? NSTextView, input.string != text { input.string = text }
                if let limit = field.limit { field.countLabel?.stringValue = "\(text.count) / \(limit)" }
            #else
                if let input = field.editor as? UITextField, input.text != text { input.text = text }
                if let input = field.editor as? UITextView, input.text != text { input.text = text }
                if let limit = field.limit { field.countLabel?.text = "\(text.count) / \(limit)" }
            #endif
        case "Slider":
            guard let slider = firstControl(BrandSlider.self), let value = options.value else { return false }
            slider.current = value
            #if os(macOS)
                slider.doubleValue = value
            #else
                slider.value = Float(value)
            #endif
        case "Toggle":
            guard let toggle = firstControl(BrandSwitch.self) else { return false }
            if toggle.active != options.checked {
                toggle.active = options.checked == true
                toggle.update(true)
            }
        case "Stepper", "SegmentedControl":
            guard let apply = (self as? BrandSurface)?.applyOptions else { return false }
            apply(options)
        case "TabView":
            guard let bar = findComponent("TabBar") else { return false }
            for index in (options.labels ?? []).indices {
                guard let button = bar.findComponent("tab:\(index)") as? BrandButton else { return false }
                button.chosen = index == options.index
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
    guard let stack = view.firstControl(NativeStack.self) else { return false }
    var items = [APSKPlatformView]()
    for index in 0..<Int(count) {
        guard let child = children?[index] else { return false }
        items.append(Unmanaged<APSKPlatformView>.fromOpaque(child).takeUnretainedValue())
    }
    if let row = view as? BrandGridRow { return row.arrange(items) }
    if spec.kind == "Grid" && spec.columns == 1 {
        for child in stack.arrangedSubviews where !items.contains(child) {
            stack.removeArrangedSubview(child)
            child.removeFromSuperview()
        }
        for (index, child) in items.enumerated() {
            if index < stack.arrangedSubviews.count && stack.arrangedSubviews[index] === child { continue }
            if child.superview === stack { stack.removeArrangedSubview(child) }
            child.translatesAutoresizingMaskIntoConstraints = false
            stack.insertArrangedSubview(child, at: index)
            child.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        }
        return true
    }
    for child in stack.arrangedSubviews {
        stack.removeArrangedSubview(child)
        child.removeFromSuperview()
    }
    if spec.kind == "Grid" {
        guard let columns = spec.columns, columns > 0 else { return false }
        let gap = spec.gap.map { ComponentStyle.space($0) } ?? spec.spacing ?? ComponentStyle.panel
        let rows = BrandLayout.gridRows(items, columns: columns, horizontal: gap)
        BrandLayout.arrange(stack, rows, vertical: true, alignment: "Fill", equal: false)
    } else {
        BrandLayout.arrange(stack, items, vertical: spec.kind == "VStack",
                            alignment: spec.alignment ?? "Center", equal: spec.equal == true)
    }
    return true
}
