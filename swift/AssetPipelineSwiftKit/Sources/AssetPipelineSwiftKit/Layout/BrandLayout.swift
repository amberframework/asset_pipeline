#if os(macOS)
    import AppKit
#else
    import UIKit
#endif

// Only constraints created by this arrangement belong to the stack. A
// reused child may also have its own intrinsic sizing and content rules.
final class BrandStack: NativeStack {
    private var arrangement = [NSLayoutConstraint]()

    func constrain(_ rule: NSLayoutConstraint, priority: Float = 1000) {
        rule.priority = .init(rawValue: priority)
        rule.isActive = true
        arrangement.append(rule)
    }

    func resetArrangement() {
        NSLayoutConstraint.deactivate(arrangement)
        arrangement.removeAll(keepingCapacity: true)
    }
}

@MainActor enum BrandLayout {
    typealias V = APSKPlatformView
    typealias S = ComponentStyle
    static func stack(
        _ children: [V], vertical: Bool = false, gap: CGFloat = 0, alignment: String = "Center",
        equal: Bool = false
    ) -> BrandStack {
        let group = BrandStack()
        #if os(macOS)
            group.orientation = vertical ? .vertical : .horizontal
            group.alignment =
                vertical
                ? (alignment == "Leading" ? .leading : alignment == "Fill" ? .width : .centerX)
                : (alignment == "Top"
                    ? .top : alignment == "Bottom" ? .bottom : alignment == "Fill" ? .height : .centerY)
            group.detachesHiddenViews = false
            group.setHuggingPriority(.init(rawValue: 1), for: vertical ? .vertical : .horizontal)
        #else
            group.axis = vertical ? .vertical : .horizontal
            group.alignment =
                vertical
                ? (alignment == "Leading" ? .leading : alignment == "Fill" ? .fill : .center)
                : (alignment == "Top"
                    ? .top : alignment == "Bottom" ? .bottom : alignment == "Fill" ? .fill : .center)
        #endif
        group.spacing = gap
        group.distribution = .fill
        arrange(group, children, vertical: vertical, alignment: alignment, equal: equal)
        return group
    }

    static func arrange(_ group: BrandStack, _ children: [V], vertical: Bool, alignment: String, equal: Bool) {
        group.resetArrangement()
        let survivors = Set(children.map(ObjectIdentifier.init))
        for child in group.arrangedSubviews where !survivors.contains(ObjectIdentifier(child)) {
            group.removeArrangedSubview(child)
            child.removeFromSuperview()
        }
        for (index, child) in children.enumerated() {
            if index >= group.arrangedSubviews.count || group.arrangedSubviews[index] !== child {
                if child.superview === group {
                    group.removeArrangedSubview(child)
                    child.removeFromSuperview()
                }
                child.translatesAutoresizingMaskIntoConstraints = false
                group.insertArrangedSubview(child, at: index)
            }
            if equal, let first = children.first, child !== first {
                group.constrain(vertical ? child.heightAnchor.constraint(equalTo: first.heightAnchor)
                                         : child.widthAnchor.constraint(equalTo: first.widthAnchor))
            }
            if alignment == "Fill" {
                group.constrain(vertical ? child.widthAnchor.constraint(equalTo: group.widthAnchor)
                                         : child.heightAnchor.constraint(equalTo: group.heightAnchor))
            }
            if child.componentID == "Spacer" || child.componentID == "flex" {
                let axis = vertical ? child.heightAnchor : child.widthAnchor
                group.constrain(axis.constraint(equalToConstant: 0), priority: 10)
            }
        }
        let springs = children.filter { $0.componentID == "Spacer" }
        if let first = springs.first {
            for item in springs.dropFirst() {
                group.constrain(vertical ? item.heightAnchor.constraint(equalTo: first.heightAnchor)
                                         : item.widthAnchor.constraint(equalTo: first.widthAnchor))
            }
        }
    }

    static func applyGroupRules(_ spec: ComponentOptions, _ body: BrandStack, _ children: [V]) {
        if spec.kind == "HStack", children.contains(where: { $0.componentID == "Spacer" }) {
            for case let label as NativeLabel in children {
                label.setContentCompressionResistancePriority(.init(rawValue: 720), for: .horizontal)
                if label.intrinsicContentSize.width > 0 {
                    body.constrain(label.widthAnchor.constraint(equalToConstant: ceil(label.intrinsicContentSize.width)), priority: 695)
                }
            }
        }
        if spec.role == "Sidebar" {
            for (index, child) in children.enumerated() {
                body.setCustomSpacing(children.count > 2 && index < 2 ? S.inset : body.spacing, after: child)
            }
        }
        if spec.role == "Navigation", children.count == 5, let bar = body.superview {
            body.constrain(children[2].centerXAnchor.constraint(equalTo: bar.centerXAnchor))
            body.constrain(children[4].widthAnchor.constraint(equalTo: children[0].widthAnchor))
        }
    }

    static func gridWidth(_ columns: UInt8) -> UInt8 {
        min(16, max(1, columns))
    }

    static func grid(_ cells: [V], columns: UInt8, horizontal: CGFloat, vertical: CGFloat) -> V {
        let columns = gridWidth(columns)
        if columns == 1 { return stack(cells, vertical: true, gap: vertical, alignment: "Fill") }
        if cells.count <= columns {
            return BrandGridRow(cells: cells, columns: columns, gap: horizontal)
        }
        let rows = gridRows(cells, columns: columns, horizontal: horizontal)
        return stack(rows, vertical: true, gap: vertical, alignment: "Fill")
    }
    static func gridRows(_ cells: [V], columns: UInt8, horizontal: CGFloat) -> [V] {
        let columns = Int(gridWidth(columns))
        return stride(from: 0, to: cells.count, by: columns).map { start -> V in
            var row = Array(cells[start..<min(cells.count, start + columns)])
            while row.count < columns { row.append(BrandSurface()) }
            return stack(row, gap: horizontal, alignment: "Fill", equal: true)
        }
    }
    static func wrap(
        _ view: V, fill: String = "", x: CGFloat, y: CGFloat, radius: CGFloat = 0, line: String = ""
    ) -> BrandSurface {
        let box = BrandSurface(fill, radius: radius, line: line)
        box.pin(view, horizontal: x, vertical: y)
        return box
    }
    static func group(_ spec: ComponentOptions, _ children: [V]) -> V {
        let vertical = spec.kind == "VStack"
        let gap = spec.gap.map { S.space($0) } ?? spec.spacing ?? S.panel
        let body = stack(
            children, vertical: vertical, gap: gap, alignment: spec.alignment ?? "Center",
            equal: spec.equal == true)
        defer { applyGroupRules(spec, body, children) }
        switch spec.role {

        case "Success":
            return wrap(body, fill: "green", x: S.inset, y: S.panel, radius: S.radius, line: "greenLine")
        case "Sidebar":
            return wrap(body, fill: "sidebar", x: S.inset, y: S.space(5))
        case "Hero": return wrap(body, fill: "sidebar", x: S.section, y: S.section)
        case "Content": return wrap(body, x: S.section, y: S.section)
        case "Navigation", "Toolbar":
            let bar = wrap(
                body, fill: "bar", x: S.inset + 1, y: spec.role == "Navigation" ? S.space(1) : S.panel)
            let rule = separator(false)
            rule.translatesAutoresizingMaskIntoConstraints = false
            bar.addSubview(rule)
            NSLayoutConstraint.activate([
                rule.widthAnchor.constraint(equalTo: bar.widthAnchor),
                rule.leadingAnchor.constraint(equalTo: bar.leadingAnchor),
                spec.role == "Navigation"
                    ? rule.bottomAnchor.constraint(equalTo: bar.bottomAnchor)
                    : rule.topAnchor.constraint(equalTo: bar.topAnchor),
            ])
            if spec.role == "Toolbar" && !S.compact { bar.fill = "" }
            return bar
        case "Field":
            let holder = wrap(body, fill: "field", x: S.panel, y: 0, radius: S.radius, line: "fieldLine")
            holder.heightAnchor.constraint(greaterThanOrEqualToConstant: S.fieldHeight + 2).isActive = true
            return holder
        default: return body
        }
    }
    static func separator(_ vertical: Bool) -> V {
        let line = BrandSurface("line")
        if vertical {
            line.widthAnchor.constraint(equalToConstant: 1).isActive = true
        } else {
            line.heightAnchor.constraint(equalToConstant: 1).isActive = true
        }
        return line
    }
    static func card(_ spec: ComponentOptions, _ content: V, token: UInt64) -> V {
        let sheet = spec.role == "Sheet"
        let panel = spec.role == "Panel" || spec.role == "Summary"
        let profile = spec.role == "Profile"
        let sign = spec.role == "SignIn"
        let empty = spec.role == "Empty"
        let x = sheet ? S.section + 1 : sign ? (S.compact ? S.space(5) : 1) : profile ? S.panel : S.inset + 1
        let y = sheet ? S.space(5) + 1 : profile ? S.small : panel ? S.panel + 1 : S.compact ? S.panel : x
        let radius = sheet || sign ? S.inset : panel || profile ? S.panel : S.panel + 2
        let surface = wrap(
            content, fill: sheet || sign ? "sheet" : panel || empty ? "panel" : "card", x: x, y: y,
            radius: radius, line: panel || profile ? "line" : "border")
        if empty, let group = content as? NativeStack {
            for child in group.arrangedSubviews {
                if child is NativeLabel {
                    child.widthAnchor.constraint(lessThanOrEqualTo: group.widthAnchor).isActive = true
                }
                if let button = child as? BrandButton, S.compact {
                    button.widthAnchor.constraint(equalTo: group.widthAnchor).isActive = true
                }
            }
        }
        surface.folded = spec.folded == true
        // Keep the first row clear of the crease without narrowing the
        // separator and actions below it.
        if surface.folded, let column = content as? NativeStack,
            let row = column.arrangedSubviews.first as? NativeStack
        {
            #if os(macOS)
                if column.orientation == .vertical && row.orientation == .horizontal {
                    row.edgeInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: S.inset)
                }
            #else
                if column.axis == .vertical && row.axis == .horizontal {
                    row.layoutMargins = UIEdgeInsets(top: 0, left: 0, bottom: 0, right: S.inset)
                    row.isLayoutMarginsRelativeArrangement = true
                }
            #endif
        }
        surface.focusActive = spec.role == "Selected"
        surface.dashed = empty && !S.compact
        surface.elevation = profile || panel || empty ? 0 : S.panel
        if token != 0 { surface.primaryAction { CallbackBridge.fire(token: token, value: 0) } }
        if sign && !S.compact {
            let center = BrandSurface("canvas")
            center.addSubview(surface)
            surface.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate([
                surface.centerXAnchor.constraint(equalTo: center.centerXAnchor),
                surface.centerYAnchor.constraint(equalTo: center.centerYAnchor),
                surface.widthAnchor.constraint(lessThanOrEqualTo: center.widthAnchor, constant: -2 * S.inset),
            ])
            center.prefer(surface.widthAnchor.constraint(equalToConstant: 760), 880)
            center.prefer(surface.heightAnchor.constraint(equalToConstant: 460), 670)
            return center
        }
        return surface
    }
    static func scroll(_ spec: ComponentOptions, _ view: V) -> V {
        let scroll = NativeScroll()
        let sign = spec.role == "SignIn"
        let inset = S.compact ? (sign ? S.space(5) + 5 : S.inset + 1) : 0
        let document = BrandSurface(S.compact ? "canvas" : "")
        document.componentID = "ScrollContent"
        document.translatesAutoresizingMaskIntoConstraints = false
        view.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: document.leadingAnchor, constant: inset),
            view.trailingAnchor.constraint(equalTo: document.trailingAnchor, constant: -inset),
            view.topAnchor.constraint(greaterThanOrEqualTo: document.topAnchor, constant: inset),
            view.bottomAnchor.constraint(lessThanOrEqualTo: document.bottomAnchor, constant: -inset),
        ])
        if sign {
            view.centerYAnchor.constraint(equalTo: document.centerYAnchor).isActive = true
        } else {
            view.topAnchor.constraint(equalTo: document.topAnchor, constant: inset).isActive = true
            if view.subviews.contains(where: { $0.componentID == "Spacer" || $0.componentID == "flex" })
                || view.componentID == "flex"
            {
                view.bottomAnchor.constraint(equalTo: document.bottomAnchor, constant: -inset).isActive = true
            }
        }
        #if os(macOS)
            scroll.drawsBackground = false
            scroll.hasVerticalScroller = true
            scroll.autohidesScrollers = true
            scroll.scrollerStyle = .overlay
            scroll.documentView = document
            let clip = scroll.contentView
            document.leadingAnchor.constraint(equalTo: clip.leadingAnchor).isActive = true
            document.topAnchor.constraint(equalTo: clip.topAnchor).isActive = true
            let width = clip.widthAnchor
            let height = clip.heightAnchor
        #else
            scroll.showsHorizontalScrollIndicator = false
            scroll.contentInsetAdjustmentBehavior = .never
            scroll.keyboardDismissMode = .interactive
            scroll.addSubview(document)
            let guide = scroll.contentLayoutGuide
            NSLayoutConstraint.activate([
                document.leadingAnchor.constraint(equalTo: guide.leadingAnchor),
                document.topAnchor.constraint(equalTo: guide.topAnchor),
                document.bottomAnchor.constraint(equalTo: guide.bottomAnchor),
                document.trailingAnchor.constraint(equalTo: guide.trailingAnchor),
            ])
            let width = scroll.frameLayoutGuide.widthAnchor
            let height = scroll.frameLayoutGuide.heightAnchor
        #endif
        document.widthAnchor.constraint(equalTo: width).isActive = true
        document.heightAnchor.constraint(greaterThanOrEqualTo: height).isActive = true
        document.prefer(document.heightAnchor.constraint(equalTo: height), 100)
        scroll.setContentHuggingPriority(.init(rawValue: 1), for: .vertical)
        return scroll
    }
    static func split(_ options: ComponentOptions, _ children: [V]) -> V {
        guard let side = children.first, let content = children.last, children.count >= 2 else {
            return children.first ?? BrandSurface()
        }
        let wrapper = wrap(content, fill: "canvas", x: S.section, y: S.space(5))
        side.prefer(side.widthAnchor.constraint(equalToConstant: (options.minimum ?? 250) - 2), 920)
        let split = stack([side, separator(true), wrapper], alignment: "Fill")
        return split
    }
    static func tabs(_ options: ComponentOptions, _ body: V, token: UInt64) -> V {
        let items = (options.labels ?? []).enumerated().map { i, title -> V in
            let button = BrandButton(title, icon: options.icons.flatMap { $0.indices.contains(i) ? $0[i] : nil } ?? "", role: "tab") {
                CallbackBridge.fire(token: token, value: Double(i))
            }
            button.chosen = i == options.index.map(Int.init)
            button.componentID = "tab:\(i)"
            return button
        }
        let bar = wrap(stack(items, equal: true), fill: "bar", x: S.small, y: S.space(1))
        bar.componentID = "TabBar"
        return stack([body, separator(false), bar], vertical: true, alignment: "Fill")
    }
}

// Keep the row, column widths and surviving controls attached through
// inserts and filtering. A larger grid uses the usual vertical stack.
final class BrandGridRow: APSKPlatformView {
    private let slots: [BrandSurface]
    var columnCount: UInt8 { UInt8(slots.count) }
    private var placements = [ObjectIdentifier: (Int, NSLayoutConstraint)]()

    init(cells: [APSKPlatformView], columns: UInt8, gap: CGFloat) {
        slots = (0..<BrandLayout.gridWidth(columns)).map { _ in BrandSurface() }
        super.init(frame: .zero)
        let row = BrandLayout.stack(slots, gap: gap, alignment: "Fill", equal: true)
        pin(row)
        _ = arrange(cells)
    }
    required init?(coder: NSCoder) { nil }

    // A covered row can attach a cell at the measured slot size first.
    // Join the row's constraint system on the following layout turn.
    private var staging = false
    private var pending = [(APSKPlatformView, [NSLayoutConstraint])]()

    func stageInsertion(_ update: () -> Void) {
        staging = true
        defer { staging = false }
        update()
    }

    func finishInsertion() {
        for (view, anchors) in pending where view.superview === self {
            view.translatesAutoresizingMaskIntoConstraints = false
            NSLayoutConstraint.activate(anchors)
        }
        pending.removeAll()
    }

    func arrange(_ cells: [APSKPlatformView]) -> Bool {
        guard cells.count <= slots.count else { return false }
        finishInsertion()
        let survivors = Set(cells.lazy.filter { $0.superview === self }.map(ObjectIdentifier.init))
        for view in subviews where placements[ObjectIdentifier(view)] != nil && !survivors.contains(ObjectIdentifier(view)) {
            view.removeFromSuperview()
        }
        placements = placements.filter { survivors.contains($0.key) }
        for (index, view) in cells.enumerated() {
            let key = ObjectIdentifier(view)
            let slot = slots[index]
            let anchor = view.leadingAnchor.constraint(equalTo: slot.leadingAnchor)
            if let (position, previous) = placements[key] {
                if position == index { continue }
                previous.isActive = false
                anchor.isActive = true
            } else {
                let anchors = [
                    anchor, view.widthAnchor.constraint(equalTo: slots[0].widthAnchor),
                    view.topAnchor.constraint(equalTo: topAnchor),
                    view.bottomAnchor.constraint(equalTo: bottomAnchor),
                ]
                if staging && !slot.bounds.isEmpty {
                    view.translatesAutoresizingMaskIntoConstraints = true
                    view.frame = slot.convert(slot.bounds, to: self)
                    addSubview(view)
                    pending.append((view, anchors))
                } else {
                    view.translatesAutoresizingMaskIntoConstraints = false
                    addSubview(view)
                    NSLayoutConstraint.activate(anchors)
                }
            }
            placements[key] = (index, anchor)
        }
        return true
    }
}
