#if os(macOS)
    import AppKit
#else
    import UIKit
#endif

@MainActor extension BrandLayout {
    static func component(_ o: ComponentOptions, _ children: [V], _ token: UInt64, _ secondary: UInt64) -> V?
    {
        let text = o.text ?? ""
        let first = children.first ?? BrandSurface()
        switch o.kind {
        case "HStack", "VStack": return group(o, children)
        case "ZStack":
            let layer = BrandSurface()
            for child in children { layer.pin(child) }
            return layer
        case "Grid":
            let gap = o.gap.map { S.space($0) }
            return grid(
                children, columns: o.columns ?? 1, horizontal: gap ?? o.spacing ?? S.panel,
                vertical: gap ?? o.rowSpacing ?? S.panel)
        case "Spacer":
            let gap = BrandSurface()
            gap.natural = .zero
            gap.setContentHuggingPriority(.init(rawValue: 1), for: .horizontal)
            gap.setContentHuggingPriority(.init(rawValue: 1), for: .vertical)
            return gap
        case "Divider": return separator(o.vertical == true)
        case "Label":
            return BrandTypography.label(
                text, role: o.role, emphasis: o.emphasis, icon: o.icon, center: o.alignment == "Center")
        case "Button", "IconButton": return BrandButton.make(o, token: token)
        case "Image", "Avatar":
            if o.kind == "Avatar" {
                let side: CGFloat = o.role == "Thumbnail" ? 52 : min(34, o.minimum ?? 36)
                if let image = o.image, !image.isEmpty {
                    return BrandImage(image, CGSize(width: side, height: side), round: true)
                }
                let badge = BrandSurface("amber", radius: side / 2, line: "amberLine")
                let initials = BrandTypography.label(text, role: "Accent", center: true)
                badge.addSubview(initials)
                initials.translatesAutoresizingMaskIntoConstraints = false
                initials.widthAnchor.constraint(equalTo: badge.widthAnchor).isActive = true
                initials.centerXAnchor.constraint(equalTo: badge.centerXAnchor).isActive = true
                initials.centerYAnchor.constraint(equalTo: badge.centerYAnchor).isActive = true
                badge.widthAnchor.constraint(equalToConstant: side).isActive = true
                badge.heightAnchor.constraint(equalToConstant: side).isActive = true
                return badge
            }
            let size: CGSize
            switch o.role {
            case "Emblem": size = CGSize(width: 28, height: 37)
            case "LargeEmblem": size = CGSize(width: 36, height: 48)
            case "Portrait": size = CGSize(width: -1, height: 143)
            case "Detail": size = CGSize(width: -1, height: S.compact ? 156 : 228)
            default: size = S.resource(o.image ?? "")?.size ?? .zero
            }
            return BrandImage(o.image ?? "", size)
        case "NavigationSplitView": return split(o, children)
        case "TabView": return tabs(o, first, token: token)
        case "NavigationStack":
            guard o.bar == true, !text.isEmpty else { return wrap(first, x: 0, y: 0) }
            let title = wrap(BrandTypography.label(text, role: "Title"), fill: "bar", x: S.inset, y: S.panel)
            return stack([title, first], vertical: true, alignment: "Fill")
        case "Sheet": return o.visible == true ? wrap(first, fill: "canvas", x: 0, y: 0) : BrandSurface()
        case "ScrollView": return scroll(o, first)
        case "Card":
            let body =
                text.isEmpty
                ? first
                : stack(
                    [BrandTypography.label(text, role: "Title"), first], vertical: true, gap: S.small,
                    alignment: "Fill")
            return card(o, body, token: token)
        case "TextField", "SecureField", "SearchField", "TextArea":
            let field = BrandEditor(o, token)
            guard let error = o.error, !error.isEmpty else { return field }
            return stack(
                [field, BrandTypography.label(error, role: "Destructive")], vertical: true, gap: S.space(1),
                alignment: "Fill")
        case "SegmentedControl": return segments(o, token)
        case "Slider":
            let slider = sliderControl(o, token)
            guard let ticks = o.labels, !ticks.isEmpty else { return slider }
            var row = [V]()
            for tick in ticks {
                if !row.isEmpty {
                    let spacer = BrandSurface()
                    spacer.componentID = "Spacer"
                    row.append(spacer)
                }
                row.append(BrandTypography.label(tick, role: "Footnote"))
            }
            let legend = stack(row)
            let spaces = row.filter { $0.componentID == "Spacer" }
            if let leading = spaces.first {
                for item in spaces.dropFirst() {
                    item.widthAnchor.constraint(equalTo: leading.widthAnchor).isActive = true
                }
            }
            return stack([slider, legend], vertical: true, gap: S.space(1), alignment: "Fill")

        case "Stepper": return stepper(o, token)
        case "Toggle": return toggle(o, token)
        case "Skeleton": return skeleton(o)
        case "ConfirmationDialog": return dialog(o, confirm: token, cancel: secondary)
        default: return nil
        }
    }
    static func skeleton(_ o: ComponentOptions) -> V {
        let circle = o.style == "Circle"
        let height =
            circle
            ? 52
            : o.role == "Portrait"
                ? 143 : o.role == "Heading" ? 24 : o.style == "Block" ? 38 : o.maximum ?? 14
        let item = BrandSurface("skeleton", radius: circle ? height / 2 : S.small)
        item.natural = CGSize(
            width: circle
                ? height
                : o.role == "Compact" ? 22 : o.role == "Caption" ? 64 : o.role == "Heading" ? 122 : 96,
            height: height)
        item.sizeToContent(false)
        item.shimmer()
        return item
    }
    static func dialog(_ o: ComponentOptions, confirm: UInt64, cancel: UInt64) -> V {
        let overlay = BrandSurface()
        guard o.visible == true else { return overlay }
        overlay.componentLayer.backgroundColor = S.color("terminal").withAlphaComponent(0.45).cgColor
        let dismiss = BrandButton(o.labels?.first ?? "Cancel") {
            CallbackBridge.fire(token: cancel, value: 0)
        }
        let remove = BrandButton(
            o.labels?.last ?? "OK", icon: !S.compact && o.destructive == true ? "trash" : "",
            role: o.destructive == true ? "danger" : "primary"
        ) { CallbackBridge.fire(token: confirm, value: 0) }
        let gap = BrandSurface()
        gap.componentID = "Spacer"
        let buttons = stack(
            S.compact ? [dismiss, remove] : [gap, dismiss, remove], gap: S.small, equal: S.compact)
        let title = BrandTypography.label(o.text ?? "", role: "Title")
        var titles = [title]
        if let detail = o.hint { titles.append(BrandTypography.label(detail, role: "Identifier")) }
        let column = stack(titles, vertical: true, gap: S.space(1), alignment: "Leading")
        let warning = BrandImage("warning", CGSize(width: 17, height: 17), glyph: true, tone: "error")
        let badge = wrap(warning, fill: "warning", x: S.panel, y: S.panel, radius: S.radius, line: "strong")
        let heading = stack([badge, column], gap: S.panel)
        let copy = BrandTypography.label(o.message ?? "", role: "Subtitle")
        let body = stack(
            [heading, copy, separator(false), buttons], vertical: true, gap: S.inset, alignment: "Fill")
        let card = wrap(body, fill: "sheet", x: S.space(5), y: S.space(5), radius: S.inset, line: "border")
        card.folded = true
        overlay.addSubview(card)
        card.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            card.centerYAnchor.constraint(equalTo: overlay.centerYAnchor),
            card.centerXAnchor.constraint(equalTo: overlay.centerXAnchor),
            card.widthAnchor.constraint(lessThanOrEqualTo: overlay.widthAnchor, constant: -2 * S.space(5)),
        ])
        overlay.prefer(card.widthAnchor.constraint(equalToConstant: 420), 950)
        #if os(iOS)
            overlay.accessibilityViewIsModal = true
        #endif
        return overlay
    }
}

@MainActor @_cdecl("apsk_brand_control")
func apsk_brand_control(
    _ data: UnsafePointer<CChar>, _ children: UnsafePointer<UnsafeMutableRawPointer?>?, _ count: UInt32,
    _ token: UInt64, _ secondary: UInt64
) -> UnsafeMutableRawPointer? {
    do {
        let spec = try JSONDecoder().decode(
            ComponentOptions.self, from: Data(bytes: data, count: strlen(data)))
        var mounted = [APSKPlatformView]()
        for i in 0..<Int(count) {
            guard let child = children?[i] else { return nil }
            mounted.append(Unmanaged<APSKPlatformView>.fromOpaque(child).takeUnretainedValue())
        }
        guard let v = BrandLayout.component(spec, mounted, token, secondary) else { return nil }
        v.componentID =
            spec.identity
            ?? (spec.flexible ? "flex" : spec.role == "Navigation" ? "NavigationBar" : spec.kind)
        v.accessible(spec.name, hint: spec.hint)
        if spec.flexible { v.setContentHuggingPriority(.init(rawValue: 1), for: .vertical) }
        return Unmanaged.passRetained(v).toOpaque()
    } catch {
        NSLog("Cannot decode native control options: %@", error.localizedDescription)
        return nil
    }
}
