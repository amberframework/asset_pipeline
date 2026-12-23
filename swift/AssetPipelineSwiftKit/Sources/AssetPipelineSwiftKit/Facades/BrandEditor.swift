#if os(macOS)
    import AppKit
#else
    import UIKit
#endif

// Preserve system editing, keyboard commands, secure entry and accessibility.
// The enclosing view owns the field border and its focus animation.
final class BrandEditor: APSKPlatformView {
    typealias S = ComponentStyle
    let border: BrandSurface
    let editor: APSKPlatformView
    let token: UInt64
    let limit: UInt16?
    let multiline: Bool
    var countLabel: NativeLabel?
    init(_ options: ComponentOptions, _ token: UInt64) {
        self.token = token
        let search = options.kind == "SearchField"
        let secure = options.kind == "SecureField" || options.secure == true
        multiline = options.kind == "TextArea"
        limit = options.limit
        let text = options.text ?? ""
        let value = options.limit.map { String(text.prefix(Int($0))) } ?? text
        let prompt = options.placeholder ?? ""
        let error = !(options.error ?? "").isEmpty
        border = BrandSurface("field", radius: S.radius, line: error ? "error" : "fieldLine")
        #if os(macOS)
            if multiline {
                let text = NSTextView()
                text.drawsBackground = false
                text.isRichText = false
                text.string = value
                text.font = S.font(12.5, weight: 410)
                text.textColor = S.adaptiveColor("ink")
                text.insertionPointColor = S.adaptiveColor("link")
                editor = text
            } else {
                let field: NSTextField = secure ? ComponentSecret() : ComponentInput()
                field.isBordered = false
                field.drawsBackground = false
                field.focusRingType = .none
                field.cell?.usesSingleLineMode = true
                field.stringValue = value
                field.font = S.font(14, weight: 440)
                field.textColor = S.adaptiveColor("ink")
                field.placeholderAttributedString = NSAttributedString(
                    string: prompt,
                    attributes: [.font: S.font(14, weight: 440), .foregroundColor: S.adaptiveColor("muted")])
                editor = field
            }
        #else
            if multiline {
                let text = UITextView()
                text.backgroundColor = .clear
                text.font = S.font(13, weight: 440)
                text.textColor = S.adaptiveColor("ink")
                text.text = value
                text.textContainerInset = .zero
                text.textContainer.lineFragmentPadding = 0
                text.adjustsFontForContentSizeCategory = true
                text.layoutManager.ensureLayout(for: text.textContainer)
                editor = text
            } else {
                let field = UITextField()
                field.isSecureTextEntry = secure
                field.text = value
                field.attributedPlaceholder = NSAttributedString(
                    string: prompt, attributes: [.foregroundColor: S.adaptiveColor("muted")])
                field.textColor = S.adaptiveColor("ink")
                field.font = S.font(15, weight: 500)
                field.adjustsFontForContentSizeCategory = true
                field.returnKeyType = search ? .search : .done
                editor = field
            }
            editor.tintColor = S.adaptiveColor("link")
        #endif
        super.init(frame: .zero)
        applyPermissions(options)
        pin(border)
        border.focusActive = error
        editor.componentID = "input"
        editor.accessible(options.name ?? options.placeholder, hint: options.hint)
        #if os(macOS)
            (editor as? NSTextField)?.delegate = self
            (editor as? NSTextView)?.delegate = self
        #else
            (editor as? UITextView)?.delegate = self
            if let field = editor as? UITextField {
                field.delegate = self
                field.addTarget(self, action: #selector(edited(_:)), for: .editingChanged)
            }
        #endif
        func searchIcon() -> BrandImage { BrandImage("search", CGSize(width: 15, height: 15), glyph: true, tone: "muted") }
        let content: APSKPlatformView
        if error {
            let warning = BrandImage("warning", CGSize(width: 16, height: 16), glyph: true, tone: "error")
            content = BrandLayout.stack([editor, warning], gap: S.small)
        } else if search && !S.compact {
            let key = BrandTypography.label("⌘K", role: "Footnote", center: true)
            let shortcut = BrandLayout.wrap(key, fill: "amber", x: 3, y: 3, radius: 6, line: "strong")
            key.sizeToContent()
            shortcut.widthAnchor.constraint(equalToConstant: ceil(S.font(11).pointSize * 3.0)).isActive = true
            content = BrandLayout.stack([searchIcon(), editor, shortcut], gap: S.small)
        } else if search {
            content = BrandLayout.stack([searchIcon(), editor], gap: S.small)
        } else if multiline, let context = options.message, let limit {
            let count = BrandTypography.label("\(value.count) / \(limit)", role: "Identifier")
            countLabel = count as? NativeLabel
            let helper = BrandTypography.label(context, role: "Identifier")
            let gap = BrandSurface()
            gap.componentID = "Spacer"
            let footer = BrandLayout.stack([helper, gap, count], gap: S.small)
            content = BrandLayout.stack([editor, footer], vertical: true, gap: S.small, alignment: "Fill")
        } else {
            content = editor
        }

        content.translatesAutoresizingMaskIntoConstraints = false
        border.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: border.leadingAnchor, constant: S.panel),
            content.trailingAnchor.constraint(equalTo: border.trailingAnchor, constant: -S.panel),
            content.centerYAnchor.constraint(equalTo: border.centerYAnchor),
        ])
        editor.setContentCompressionResistancePriority(.init(rawValue: 200), for: .horizontal)
        if multiline {
            content.topAnchor.constraint(equalTo: border.topAnchor, constant: S.panel).isActive = true
            heightAnchor.constraint(greaterThanOrEqualToConstant: 100).isActive = true
        } else {
            heightAnchor.constraint(equalToConstant: search && !S.compact ? S.fieldHeight - 4 : S.fieldHeight)
                .isActive = true
            if search && !S.compact { prefer(widthAnchor.constraint(equalToConstant: 260), 650) }
        }
    }
    required init?(coder: NSCoder) { nil }
    #if os(macOS)
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            if let root = window?.contentView { BackgroundClick.install(on: root) }
        }
    #else
        override func didMoveToWindow() {
            super.didMoveToWindow()
            if let window { BackgroundClick.install(on: window) }
        }
    #endif
    func applyPermissions(_ options: ComponentOptions) {
        let enabled = options.disabled != true
        #if os(macOS)
            (editor as? NSTextField)?.isEnabled = enabled
            (editor as? NSTextView)?.isEditable = options.editable != false
            alphaValue = enabled ? 1 : 0.5
        #else
            (editor as? UITextField)?.isEnabled = enabled
            (editor as? UITextView)?.isEditable = options.editable != false
            alpha = enabled ? 1 : 0.5
        #endif
    }
    func focus(_ active: Bool) {
        let focused = active || border.line == "error"
        guard border.focusActive != focused else { return }
        let fade = CATransition()
        fade.duration = S.time("fast")
        fade.type = .fade
        border.componentLayer.add(fade, forKey: "focus")
        border.focusActive = focused
        border.effects()
        border.redrawComponent()
    }
    func setText(_ string: String) -> String {
        let clipped = limit.map { String(string.prefix(Int($0))) } ?? string
        // Avoid resetting the insertion point or marked text on a native echo.
        #if os(macOS)
            if let input = editor as? NSTextField, input.stringValue != clipped {
                input.stringValue = clipped
                if let active = input.currentEditor(), active.string != clipped { active.string = clipped }
            }
            if let input = editor as? NSTextView, input.string != clipped { input.string = clipped }
        #else
            if let input = editor as? UITextField, input.text != clipped { input.text = clipped }
            if let input = editor as? UITextView, input.text != clipped { input.text = clipped }
        #endif
        if let limit { countLabel?.replaceText("\(clipped.count) / \(limit)") }
        return clipped
    }

    func updated(_ string: String) {
        CallbackBridge.fireString(token: token, value: setText(string))
    }
}
#if os(macOS)
    extension BrandEditor: NSTextFieldDelegate, NSTextViewDelegate {
        func controlTextDidBeginEditing(_ obj: Notification) { focus(true) }
        func controlTextDidChange(_ obj: Notification) {
            if let field = obj.object as? NSTextField { updated(field.stringValue) }
        }
        func controlTextDidEndEditing(_ obj: Notification) { focus(false) }
        func textDidBeginEditing(_ notification: Notification) { focus(true) }
        func textDidEndEditing(_ notification: Notification) { focus(false) }
        func textDidChange(_ notification: Notification) {
            if let text = notification.object as? NSTextView { updated(text.string) }
        }
    }
#else
    extension BrandEditor: UITextFieldDelegate, UITextViewDelegate {
        @objc func edited(_ field: UITextField) { updated(field.text ?? "") }
        func textFieldDidBeginEditing(_ textField: UITextField) { focus(true) }
        func textFieldDidEndEditing(_ textField: UITextField) { focus(false) }
        func textFieldShouldReturn(_ textField: UITextField) -> Bool { textField.resignFirstResponder() }
        func textViewDidBeginEditing(_ textView: UITextView) { focus(true) }
        func textViewDidChange(_ textView: UITextView) { updated(textView.text) }
        func textViewDidEndEditing(_ textView: UITextView) { focus(false) }
    }
#endif
