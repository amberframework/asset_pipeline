// AppKitFloatingLabelField — the floating label text field (effect survey
// row 11) a `UI::TextField` with `style: FloatingLabel` mounts on macOS.
// The default text field stays the SwiftUI facade.
//
// The field is an inset box with a soft tonal fill, rounded top corners and
// a 1-point bottom rule. A borderless, background-free NSTextField holds the
// text; the label is a CATextLayer resting inside the box at body size. On
// focus the label floats up and scales to 75 % (its `transform`, never its
// font size) while a 2-point accent underline grows out from the center
// (`transform.scale.x` from 0 to 1). The label stays up while the field
// holds text. In error the underline and the label take the error color
// and the message shows under the box; the text is never touched.
//
// The focus change runs once on the main thread (the text field becoming
// first responder, or its editing ending) and only starts layer
// animations, with the curves and durations Crystal passes in from the
// motion tokens; Core Animation's render server runs every frame. The
// view's frame never changes. Under Reduce Motion the label and the
// underline reach their places through the 100 ms cross-fade (section 1.6).

#if os(macOS)
import AppKit
import Foundation
import QuartzCore

/// The timings a floating label field animates with: one duration and
/// curve per change (focus in, focus out, error, disabled), plus the Reduce
/// Motion cross-fade. Crystal passes them from the motion tokens
/// (`UI::Motion`), so an app's token override reaches the field.
struct APSKFloatingLabelTiming: Equatable {
    var focusIn: CFTimeInterval
    var focusInCurve: APSKMotionCurve
    var focusOut: CFTimeInterval
    var focusOutCurve: APSKMotionCurve
    var error: CFTimeInterval
    var errorCurve: APSKMotionCurve
    var disabled: CFTimeInterval
    var disabledCurve: APSKMotionCurve
    var reducedMotion: CFTimeInterval

    /// How many numbers the C array form holds.
    static let valueCount = 21

    /// The library's default tokens, the same values Crystal passes for
    /// `UI::Motion.default`: focus in on `ease-out` over `duration-fast`,
    /// focus out on `ease-standard` over `duration-instant`, the error
    /// colors on `ease-out` over `duration-fast`, the disabled fade on
    /// `ease-standard` over `duration-fast`. Only a NULL timing array (and
    /// the tests) read it.
    static let tokens = APSKFloatingLabelTiming(
        focusIn: AssetPipelineMotion.durationFast, focusInCurve: AssetPipelineMotion.easeOut,
        focusOut: AssetPipelineMotion.durationInstant, focusOutCurve: AssetPipelineMotion.easeStandard,
        error: AssetPipelineMotion.durationFast, errorCurve: AssetPipelineMotion.easeOut,
        disabled: AssetPipelineMotion.durationFast, disabledCurve: AssetPipelineMotion.easeStandard,
        reducedMotion: APSKEffectEnvironment.reducedMotionCrossFadeDuration)

    /// Reads the C array form: focus in (seconds, x1, y1, x2, y2), focus out
    /// (the same five), error (the same five), disabled (the same five),
    /// then the Reduce Motion fade in seconds. A NULL pointer reads as the library tokens.
    init(values: UnsafePointer<Double>?) {
        guard let values else {
            self = Self.tokens
            return
        }
        func curve(at index: Int) -> APSKMotionCurve {
            APSKMotionCurve(x1: values[index], y1: values[index + 1], x2: values[index + 2], y2: values[index + 3])
        }
        self.init(focusIn: values[0], focusInCurve: curve(at: 1),
                  focusOut: values[5], focusOutCurve: curve(at: 6),
                  error: values[10], errorCurve: curve(at: 11),
                  disabled: values[15], disabledCurve: curve(at: 16),
                  reducedMotion: values[20])
    }

    init(focusIn: CFTimeInterval, focusInCurve: APSKMotionCurve, focusOut: CFTimeInterval,
         focusOutCurve: APSKMotionCurve, error: CFTimeInterval, errorCurve: APSKMotionCurve,
         disabled: CFTimeInterval, disabledCurve: APSKMotionCurve, reducedMotion: CFTimeInterval) {
        self.focusIn = focusIn
        self.focusInCurve = focusInCurve
        self.focusOut = focusOut
        self.focusOutCurve = focusOutCurve
        self.error = error
        self.errorCurve = errorCurve
        self.disabled = disabled
        self.disabledCurve = disabledCurve
        self.reducedMotion = reducedMotion
    }

    /// The C array form, in the order `init(values:)` reads.
    var values: [Double] {
        func parts(_ curve: APSKMotionCurve) -> [Double] { [curve.x1, curve.y1, curve.x2, curve.y2] }
        return [focusIn] + parts(focusInCurve) + [focusOut] + parts(focusOutCurve)
            + [error] + parts(errorCurve) + [disabled] + parts(disabledCurve) + [reducedMotion]
    }
}

/// The text field inside a floating label field: it tells the field when
/// it takes the focus and when its editing ends.
final class APSKFloatingLabelTextField: NSTextField {
    var onFocusChange: ((Bool) -> Void)?

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { onFocusChange?(true) }
        return became
    }

    override func textDidEndEditing(_ notification: Notification) {
        super.textDidEndEditing(notification)
        onFocusChange?(false)
    }
}

/// The secure form of `APSKFloatingLabelTextField`, for password entry.
final class APSKFloatingLabelSecureTextField: NSSecureTextField {
    var onFocusChange: ((Bool) -> Void)?

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { onFocusChange?(true) }
        return became
    }

    override func textDidEndEditing(_ notification: Notification) {
        super.textDidEndEditing(notification)
        onFocusChange?(false)
    }
}

/// What a floating label field holds, as Crystal declares it
/// (`UI::TextField#keyboard_type`). AppKit reads it as the text field's
/// `contentType`. A field with no content type makes AppKit's AutoFill
/// heuristic build a new suggestion window on every focus-in (about 8 ms
/// more main-thread work each time on macOS 27, and the windows are kept);
/// a declared type skips the heuristic.
enum APSKTextContentKind: Int32, CaseIterable {
    case undeclared = 0
    case emailAddress = 1
    case url = 2
    case telephoneNumber = 3

    /// The AppKit content type; nil leaves the field to the heuristic.
    /// These types arrived in macOS 14; on macOS 13 every kind is nil.
    var contentType: NSTextContentType? {
        guard #available(macOS 14.0, *) else { return nil }
        switch self {
        case .undeclared: return nil
        case .emailAddress: return .emailAddress
        case .url: return .URL
        case .telephoneNumber: return .telephoneNumber
        }
    }

    /// The kind a content type declares, `.undeclared` for nil or a type
    /// this list does not name.
    init(contentType: NSTextContentType?) {
        // nil is no kind, also on macOS 13, where every kind's type is nil.
        guard let contentType else {
            self = .undeclared
            return
        }
        self = Self.allCases.first { kind in kind.contentType == contentType } ?? .undeclared
    }
}

/// The floating label field: an NSView holding the text field and the
/// layers that draw the box, the label and the underline.
final class APSKFloatingLabelField: NSView, NSTextFieldDelegate {
    /// The box's height; the message line sits under it.
    static let boxHeight: CGFloat = 56
    static let messageGap: CGFloat = 4
    static let messageHeight: CGFloat = 16
    static let preferredWidth: CGFloat = 240
    static let horizontalInset: CGFloat = 16
    static let cornerRadius: CGFloat = 4
    /// Body size, as the web field's 16-pixel-plus label.
    static let bodyFontSize: CGFloat = 16
    static let messageFontSize: CGFloat = 12
    /// Where the resting label's top sits in the box.
    static let restingLabelTop: CGFloat = 18
    /// How far the floated label moves up, and its scale.
    static let floatedLift: CGFloat = 11
    static let floatedScale: CGFloat = 0.75
    static let underlineHeight: CGFloat = 2
    static let ruleHeight: CGFloat = 1
    static let disabledOpacity: Float = 0.5
    /// The `name` of the label and underline layers, for test harnesses.
    static let labelLayerName = "apsk.floating-label.label"
    static let underlineLayerName = "apsk.floating-label.underline"

    let timing: APSKFloatingLabelTiming
    /// Whether Reduce Motion is on now; read at each change.
    var reducesMotion: () -> Bool = { APSKEffectEnvironment.isReduceMotionOn }
    /// Fires with the new text on every edit.
    var onTextChange: ((String) -> Void)?

    let label: String
    let textField: NSTextField
    /// Holds the fill, the rule, the underline and the label; the Reduce
    /// Motion cross-fade goes on it.
    let contentLayer = CALayer()
    let fillLayer = CALayer()
    let ruleLayer = CALayer()
    let underlineLayer = CALayer()
    let labelLayer = CATextLayer()
    let messageField = NSTextField(labelWithString: "")

    private(set) var isFocused = false
    private(set) var errorMessage: String?
    private var storedIsEnabled = true

    init(label: String, text: String, isSecure: Bool, errorMessage: String?, timing: APSKFloatingLabelTiming,
         contentKind: APSKTextContentKind = .undeclared) {
        self.label = label
        self.timing = timing
        self.errorMessage = (errorMessage?.isEmpty ?? true) ? nil : errorMessage
        if isSecure {
            textField = APSKFloatingLabelSecureTextField(string: text)
        } else {
            textField = APSKFloatingLabelTextField(string: text)
        }
        super.init(frame: NSRect(x: 0, y: 0, width: Self.preferredWidth, height: Self.totalHeight))
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
        for layer in [contentLayer, fillLayer, ruleLayer, underlineLayer, labelLayer] as [CALayer] {
            APSKEffectLayers.disableImplicitAnimations(on: layer)
        }
        fillLayer.cornerRadius = Self.cornerRadius
        fillLayer.cornerCurve = .continuous
        fillLayer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        underlineLayer.name = Self.underlineLayerName
        labelLayer.name = Self.labelLayerName
        labelLayer.string = label
        labelLayer.font = NSFont.systemFont(ofSize: Self.bodyFontSize)
        labelLayer.fontSize = Self.bodyFontSize
        labelLayer.truncationMode = .end
        labelLayer.anchorPoint = .zero
        labelLayer.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
        contentLayer.addSublayer(fillLayer)
        contentLayer.addSublayer(ruleLayer)
        contentLayer.addSublayer(underlineLayer)
        contentLayer.addSublayer(labelLayer)
        layer?.addSublayer(contentLayer)

        Self.setUpEditingLook(of: textField)
        textField.delegate = self
        textField.setAccessibilityLabel(label)
        // A secure field holds a password; any other field holds what
        // Crystal declared (APSKTextContentKind).
        textField.contentType = isSecure ? .password : contentKind.contentType
        let focusChange: (Bool) -> Void = { [weak self] focused in self?.focusDidChange(focused) }
        if let plain = textField as? APSKFloatingLabelTextField { plain.onFocusChange = focusChange }
        if let secure = textField as? APSKFloatingLabelSecureTextField { secure.onFocusChange = focusChange }
        addSubview(textField)

        messageField.font = NSFont.systemFont(ofSize: Self.messageFontSize)
        messageField.lineBreakMode = .byTruncatingTail
        messageField.setAccessibilityElement(false)
        addSubview(messageField)

        layoutContent()
        show(animated: false)
        applyMessage()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// The text field's own look: borderless, no background or focus ring,
    /// one scrolling line of body text. The editing warm-up's stand-in
    /// (`prepareFirstEditingSession`) takes the same look.
    static func setUpEditingLook(of textField: NSTextField) {
        textField.isBordered = false
        textField.isBezeled = false
        textField.drawsBackground = false
        textField.focusRingType = .none
        textField.font = NSFont.systemFont(ofSize: bodyFontSize)
        textField.usesSingleLineMode = true
        textField.cell?.isScrollable = true
        textField.cell?.wraps = false
    }

    static var totalHeight: CGFloat { boxHeight + messageGap + messageHeight }

    override var isFlipped: Bool { true }
    override var intrinsicContentSize: NSSize { NSSize(width: Self.preferredWidth, height: Self.totalHeight) }
    override var wantsUpdateLayer: Bool { true }

    /// The text the field holds now.
    var text: String { textField.stringValue }

    /// Whether the field holds text.
    var hasText: Bool { !textField.stringValue.isEmpty }

    /// The label floats while the field has the focus or holds text.
    var isLabelFloated: Bool { isFocused || hasText }

    /// The underline shows while the field has the focus or an error.
    var isUnderlineShown: Bool { isFocused || errorMessage != nil }

    /// The underline's model scale along x: 0 at rest, 1 when shown.
    var underlineScale: CGFloat { underlineLayer.transform.m11 }

    /// A disabled field refuses input and draws at half opacity. In a
    /// window the change cross-fades on the disabled timing (`ease-standard`
    /// over `duration-fast`, section 1.3); under Reduce Motion it is a fade
    /// already, so it keeps that timing.
    var isEnabled: Bool {
        get { storedIsEnabled }
        set {
            guard newValue != storedIsEnabled else { return }
            storedIsEnabled = newValue
            textField.isEnabled = newValue
            let opacity: Float = newValue ? 1 : Self.disabledOpacity
            let from = layer.map { ($0.presentation() ?? $0).opacity } ?? opacity
            withoutActions { alphaValue = CGFloat(opacity) }
            if window != nil || animatesWithoutWindow, let layer {
                add(on: layer, "opacity", from: from, to: opacity, duration: timing.disabled, curve: timing.disabledCurve)
            }
        }
    }

    // MARK: - Geometry

    private var boxFrame: CGRect { CGRect(x: 0, y: 0, width: bounds.width, height: Self.boxHeight) }

    /// The label's transform when it floats: up and scaled to 75 % about
    /// its leading top corner (its anchor point).
    static var floatedTransform: CATransform3D {
        CATransform3DConcat(CATransform3DMakeScale(floatedScale, floatedScale, 1),
                            CATransform3DMakeTranslation(0, -floatedLift, 0))
    }

    /// The size the content was last placed for; layout places it again
    /// only on a real size change.
    private var laidOutSize: NSSize?

    override func layout() {
        super.layout()
        guard bounds.size != laidOutSize else { return }
        layoutContent()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        labelLayer.contentsScale = window?.backingScaleFactor ?? labelLayer.contentsScale
    }

    /// Places every layer and subview; the view's frame never animates, and
    /// the label and the underline keep their transforms.
    private func layoutContent() {
        laidOutSize = bounds.size
        let box = boxFrame
        let inset = Self.horizontalInset
        let lineHeight = ceil(Self.bodyFontSize * 1.25)
        withoutActions {
            contentLayer.frame = bounds
            fillLayer.frame = box
            ruleLayer.frame = CGRect(x: 0, y: box.maxY - Self.ruleHeight, width: box.width, height: Self.ruleHeight)
            underlineLayer.bounds = CGRect(x: 0, y: 0, width: box.width, height: Self.underlineHeight)
            underlineLayer.position = CGPoint(x: box.midX, y: box.maxY - Self.underlineHeight / 2)
            labelLayer.bounds = CGRect(x: 0, y: 0, width: max(box.width - inset * 2, 0), height: lineHeight)
            labelLayer.position = CGPoint(x: inset, y: Self.restingLabelTop)
        }
        textField.frame = NSRect(x: inset - 2, y: 26, width: max(box.width - inset * 2 + 4, 0), height: lineHeight + 2)
        messageField.frame = NSRect(x: inset, y: box.maxY + Self.messageGap,
                                    width: max(box.width - inset * 2, 0), height: Self.messageHeight)
    }

    // MARK: - Colors

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        withoutActions { applyColors() }
    }

    override func updateLayer() {
        withoutActions { applyColors() }
    }

    /// The colors of the current state, in the view's own appearance.
    struct Palette: Equatable {
        let fill: CGColor
        let rule: CGColor
        let underline: CGColor
        let label: CGColor
    }

    func palette() -> Palette {
        var result: Palette?
        effectiveAppearance.performAsCurrentDrawingAppearance {
            let accent = NSColor.controlAccentColor.cgColor
            let error = NSColor.systemRed.cgColor
            let secondary = NSColor.secondaryLabelColor.cgColor
            let underline = errorMessage != nil ? error : accent
            let labelColor: CGColor
            if errorMessage != nil {
                labelColor = error
            } else {
                labelColor = isFocused ? accent : secondary
            }
            result = Palette(fill: NSColor.labelColor.withAlphaComponent(0.06).cgColor, rule: secondary,
                             underline: underline, label: labelColor)
        }
        return result!
    }

    private func applyColors() {
        let colors = palette()
        fillLayer.backgroundColor = colors.fill
        ruleLayer.backgroundColor = colors.rule
        underlineLayer.backgroundColor = colors.underline
        labelLayer.foregroundColor = colors.label
        messageField.textColor = NSColor.systemRed
    }

    // MARK: - Showing a state

    /// What a state change animates with.
    private enum Change {
        case focusIn, focusOut, error
    }

    /// Moves the label and the underline to the current state. The model
    /// values are set first with implicit animations off; the explicit
    /// animations start from what is on screen now, so an interrupted move
    /// continues from where it is.
    private func show(animated: Bool, change: Change = .focusIn) {
        let shownLabel = labelLayer.presentation() ?? labelLayer
        let shownUnderline = underlineLayer.presentation() ?? underlineLayer
        let fromTransform = shownLabel.transform
        let fromScaleX = shownUnderline.transform.m11
        let fromLabelColor = shownLabel.foregroundColor
        let fromUnderlineColor = shownUnderline.backgroundColor
        let toTransform = isLabelFloated ? Self.floatedTransform : CATransform3DIdentity
        let toScaleX: CGFloat = isUnderlineShown ? 1 : 0

        withoutActions {
            labelLayer.transform = toTransform
            underlineLayer.transform = CATransform3DMakeScale(toScaleX, 1, 1)
            applyColors()
        }
        guard animated else {
            for layer in [labelLayer, underlineLayer] as [CALayer] { layer.removeAllAnimations() }
            return
        }
        if reducesMotion() {
            for layer in [labelLayer, underlineLayer] as [CALayer] { layer.removeAllAnimations() }
            let fade = APSKEffectEnvironment.reducedMotionCrossFade()
            fade.duration = timing.reducedMotion
            contentLayer.add(fade, forKey: kCATransition)
            return
        }

        let duration: CFTimeInterval
        let curve: APSKMotionCurve
        switch change {
        case .focusIn: (duration, curve) = (timing.focusIn, timing.focusInCurve)
        case .focusOut: (duration, curve) = (timing.focusOut, timing.focusOutCurve)
        case .error: (duration, curve) = (timing.error, timing.errorCurve)
        }
        if !CATransform3DEqualToTransform(fromTransform, toTransform) {
            add(on: labelLayer, "transform", from: NSValue(caTransform3D: fromTransform),
                to: NSValue(caTransform3D: toTransform), duration: duration, curve: curve)
        }
        if fromScaleX != toScaleX {
            add(on: underlineLayer, "transform.scale.x", from: fromScaleX, to: toScaleX, duration: duration, curve: curve)
        }
        // Colors change with the change's own timing: the accent in on the
        // focus-in timing, back out on the focus-out timing, the error
        // color on the error timing.
        let colors = palette()
        if let fromLabelColor, fromLabelColor != colors.label {
            add(on: labelLayer, "foregroundColor", from: fromLabelColor, to: colors.label,
                duration: duration, curve: curve)
        }
        if let fromUnderlineColor, fromUnderlineColor != colors.underline {
            add(on: underlineLayer, "backgroundColor", from: fromUnderlineColor, to: colors.underline,
                duration: duration, curve: curve)
        }
    }

    private func add(on layer: CALayer, _ keyPath: String, from: Any, to: Any,
                     duration: CFTimeInterval, curve: APSKMotionCurve) {
        let animation = CABasicAnimation(keyPath: keyPath)
        animation.fromValue = from
        animation.toValue = to
        animation.duration = duration
        animation.timingFunction = curve.timingFunction
        layer.add(animation, forKey: keyPath)
    }

    private func withoutActions(_ body: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        body()
        CATransaction.commit()
    }

    // MARK: - Preparing the first focus

    /// The first focus in a window makes AppKit build that window's field
    /// editor (an NSTextView with its text storage, layout manager and text
    /// container), set it up for this text field and lay out its first line.
    /// Done inside a click, that one-time work held the main thread for about
    /// 90 ms (the tap-latency lane, row 11). With the editor built, the first
    /// focus still ran AppKit's editing path and made the caret for the first
    /// time in the process (17-19 ms passes in the lane against 16). So after
    /// the field enters a window it queues four preparations, outside any
    /// input event: the window's field editor (`prepareFieldEditor`), one
    /// editing session in it (`prepareFirstEditingSession`), the process's
    /// first caret (`prepareInsertionIndicator`) and the AutoFill library
    /// AppKit loads on the first focus (`prepareAutoFillSupport`).
    /// `APSKFirstFocusWarmUp` runs them for every field in the process, one
    /// costly step per main-queue turn, so no turn grows long however many
    /// fields mount.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard window != nil else { return }
        APSKFirstFocusWarmUp.enqueue([
            { [weak self] in self?.prepareFieldEditor() ?? false },
            { [weak self] in self?.prepareFirstEditingSession() ?? false },
            { [weak self] in self?.prepareInsertionIndicator() ?? false },
            { [weak self] in self?.prepareAutoFillSupport() ?? false },
        ])
    }

    /// Whether the window already holds a field editor; one per window
    /// serves every field in it.
    var windowHasFieldEditor: Bool {
        window?.fieldEditor(false, for: textField) != nil
    }

    /// Builds the window's field editor and lays out a line of this field's
    /// font in it, unless the field has the focus or the editor exists.
    /// Returns whether it built one.
    @discardableResult
    func prepareFieldEditor() -> Bool {
        guard let window, !isFocused, !windowHasFieldEditor,
              let editor = window.fieldEditor(true, for: textField) as? NSTextView else { return false }
        if let cell = textField.cell { _ = cell.setUpFieldEditorAttributes(editor) }
        editor.font = textField.font
        editor.string = label
        if let layoutManager = editor.layoutManager, let container = editor.textContainer {
            layoutManager.ensureLayout(for: container)
        }
        editor.string = ""
        _ = editor.inputContext
        return true
    }

    /// The field editors that have run their first editing session.
    private static let editorsWithAnEditingSession = NSHashTable<NSTextView>.weakObjects()

    /// Whether the window's field editor for this field has run its first
    /// editing session.
    var fieldEditorHasHadAnEditingSession: Bool {
        guard let editor = window?.fieldEditor(false, for: textField) as? NSTextView else { return false }
        return Self.editorsWithAnEditingSession.contains(editor)
    }

    /// With the editor built, the first focus still ran AppKit's editing
    /// path for the first time: the cell setting the editor up for a
    /// control, the clip view that holds the editor, and the Objective-C
    /// method lookups on that path (Time Profiler, m4-mini-01, macOS 26.5:
    /// `lookUpImpOrForward` under `_NSEditTextCellWithOptions` made up
    /// about half of the first focus's action). So one editing session runs
    /// in each field editor before its first focus, on a hidden stand-in of
    /// the text field's class with its look: the stand-in's cell selects
    /// into the editor and ends editing, and the stand-in leaves the view.
    /// The window's first responder never changes, so no focus or
    /// accessibility focus notification is sent, and the field's own text
    /// field is not touched. It runs once per field editor, and not while
    /// the editor is in use. Returns whether it ran one.
    @discardableResult
    func prepareFirstEditingSession() -> Bool {
        guard let window, !isFocused, let editor = window.fieldEditor(false, for: textField) as? NSTextView,
              !Self.editorsWithAnEditingSession.contains(editor), window.firstResponder !== editor else { return false }
        let standIn: NSTextField = textField is NSSecureTextField ? NSSecureTextField(string: "") : NSTextField(string: "")
        Self.setUpEditingLook(of: standIn)
        standIn.contentType = textField.contentType
        standIn.frame = textField.frame
        standIn.isHidden = true
        addSubview(standIn)
        defer { standIn.removeFromSuperview() }
        guard let cell = standIn.cell else { return false }
        Self.editorsWithAnEditingSession.add(editor)
        cell.select(withFrame: standIn.bounds, in: standIn, editor: editor, delegate: nil, start: 0, length: 0)
        if let layoutManager = editor.layoutManager, let container = editor.textContainer {
            layoutManager.ensureLayout(for: container)
        }
        cell.endEditing(editor)
        return true
    }

    /// How many times this process made its warm-up caret: 0, then 1.
    static var insertionIndicatorWarmUpCount = 0

    /// On macOS 14 and later the first focus in a process also makes the
    /// first `NSTextInsertionIndicator` (the caret view): it loads the class
    /// and reads the caret's accessibility preference (a non-blinking
    /// caret). With the editing path warm, that was the largest one-time
    /// part left (Time Profiler, m4-mini-01, macOS 26.5:
    /// `-[NSTextInsertionIndicator initWithFrame:]` under
    /// `updateInsertionPointStateAndRestartTimer:`). So the field makes one
    /// caret, hidden and never drawn, and lets it go; the focus then makes
    /// the editor's own caret with the class loaded. Once per process.
    /// Returns whether it made one.
    @discardableResult
    func prepareInsertionIndicator() -> Bool {
        guard #available(macOS 14.0, *) else { return false }
        guard Self.insertionIndicatorWarmUpCount == 0, !isFocused, window != nil else { return false }
        Self.insertionIndicatorWarmUpCount += 1
        let holder = NSView(frame: NSRect(x: 0, y: 0, width: 2, height: 20))
        holder.isHidden = true
        addSubview(holder)
        let indicator = NSTextInsertionIndicator(frame: holder.bounds)
        holder.addSubview(indicator)
        indicator.displayMode = .automatic
        holder.removeFromSuperview()
        return true
    }

    /// The library AppKit's AutoFill controller loads the first time a text
    /// field in the process takes the focus, declared content type or not.
    static let autoFillSupportPath =
        "/System/Library/PrivateFrameworks/SafariPlatformSupport.framework/SafariPlatformSupport"

    /// How many times this process tried to load the AutoFill library ahead
    /// of the first focus: 0, then 1 (a failed load counts and is not retried).
    static var autoFillSupportWarmUpCount = 0

    /// Opens the library at a path and returns whether it is loaded. Tests
    /// replace it to see which path the step asks for, and how often.
    static var openLibrary: (String) -> Bool = { path in
        dlopen(path, RTLD_LAZY | RTLD_LOCAL) != nil
    }

    /// With the editing path and the caret warm, the first focus on macOS
    /// 27 still loaded one library: a main-queue block of AppKit's AutoFill
    /// controller, which runs in the click's own pass, loads
    /// SafariPlatformSupport the first time (`dlopen` under
    /// `-[NSAutoFillHeuristicController _showPasswordAutoFillIfNecessaryForView:withCompletionHandler:]`;
    /// the only image the first focus loaded, m4-mini-02, macOS 27.2.1).
    /// That made the first focus's pass about 2.4 ms longer. AppKit on macOS
    /// 26.5 loads the same library on the first focus too (Time Profiler,
    /// m4-mini-01, PR #92's evidence), so the step is not gated by version.
    /// The field loads that library once per process, outside any input
    /// event, and keeps it loaded, as AppKit does after the first focus;
    /// AppKit's own load then finds it in place. Loading runs the library's
    /// load-time setup and registers its classes, which AppKit's first focus
    /// would do anyway; the field calls nothing in it. Returns whether the
    /// library is loaded (false where the system has no such library).
    @discardableResult
    func prepareAutoFillSupport() -> Bool {
        guard Self.autoFillSupportWarmUpCount == 0, !isFocused, window != nil else { return false }
        Self.autoFillSupportWarmUpCount += 1
        return Self.openLibrary(Self.autoFillSupportPath)
    }

    // MARK: - Focus, text and error

    /// The text field took the focus or ended its editing: the state
    /// changes once, here, and the layers animate on the render server.
    func focusDidChange(_ focused: Bool) {
        guard focused != isFocused else { return }
        isFocused = focused
        show(animated: window != nil || animatesWithoutWindow, change: focused ? .focusIn : .focusOut)
    }

    /// Tests set it to see the animations a field outside a window adds.
    var animatesWithoutWindow = false

    /// Shows *message* under the field (nil clears it); the underline and
    /// the label take the error color. The text is never touched.
    func setErrorMessage(_ message: String?) {
        let normalized = (message?.isEmpty ?? true) ? nil : message
        guard normalized != errorMessage else { return }
        errorMessage = normalized
        applyMessage()
        show(animated: window != nil || animatesWithoutWindow, change: .error)
        if let normalized {
            NSAccessibility.post(element: textField, notification: .announcementRequested,
                                 userInfo: [.announcement: normalized, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        }
    }

    /// The message line and the field's accessibility help (the native
    /// form of `aria-describedby`).
    private func applyMessage() {
        messageField.stringValue = errorMessage ?? ""
        textField.setAccessibilityHelp(errorMessage)
    }

    func controlTextDidChange(_ notification: Notification) {
        onTextChange?(textField.stringValue)
    }

    /// Moves the focus into the field (*focused*) or out of it, as the
    /// person would: through the window's first responder when the field is
    /// in a window, else straight to the focus state. Returns whether the
    /// focus state changed.
    @discardableResult
    func drive(focused: Bool) -> Bool {
        let before = isFocused
        if let window {
            if focused {
                window.makeFirstResponder(textField)
            } else {
                window.makeFirstResponder(nil)
            }
        }
        // A window that refuses the first responder change (or no window)
        // still shows the focus state the caller asked for.
        if isFocused == before {
            focusDidChange(focused)
        }
        return isFocused != before
    }

    // MARK: - Accessibility

    override func isAccessibilityElement() -> Bool { false }
}

/// Runs the floating label fields' first-focus preparations (see
/// `APSKFloatingLabelField.viewDidMoveToWindow`) for the whole process, in
/// the order they were queued, one costly step per main-queue turn: a step
/// returns whether it did work, and a step that did nothing (the editor
/// already exists, the caret was already made) lets the next one run in
/// the same turn. Main thread only.
enum APSKFirstFocusWarmUp {
    private static var listOfPendingSteps: [() -> Bool] = []
    private static var isTurnScheduled = false
    /// How many turns have run a step that did work (for tests).
    private(set) static var workingTurnCount = 0

    static func enqueue(_ steps: [() -> Bool]) {
        listOfPendingSteps += steps
        scheduleTurn()
    }

    private static func scheduleTurn() {
        guard !isTurnScheduled, !listOfPendingSteps.isEmpty else { return }
        isTurnScheduled = true
        DispatchQueue.main.async { runTurn() }
    }

    private static func runTurn() {
        isTurnScheduled = false
        while !listOfPendingSteps.isEmpty {
            let step = listOfPendingSteps.removeFirst()
            if step() {
                workingTurnCount += 1
                break
            }
        }
        scheduleTurn()
    }
}

// MARK: - C entry points

/// Makes a floating label field. *label* is the field's label (the text
/// field's placeholder), *text* its first text, *errorMessage* NULL or the
/// message under it; *timings* holds `APSKFloatingLabelTiming.valueCount`
/// numbers from the motion tokens (NULL reads the library tokens). Each
/// edit fires *actionToken* with the new text. *contentKind* is an
/// `APSKTextContentKind` raw value (0 for none). Returns a +1 retained view.
@_cdecl("apsk_make_appkit_floating_label_field")
public func apskMakeAppKitFloatingLabelField(
    _ cLabel: UnsafePointer<CChar>?, _ cText: UnsafePointer<CChar>?, _ cErrorMessage: UnsafePointer<CChar>?,
    _ isSecure: Int32, _ isDisabled: Int32, _ actionToken: UInt64,
    _ timings: UnsafePointer<Double>?, _ cAccessibilityLabel: UnsafePointer<CChar>?,
    _ contentKind: Int32
) -> UnsafeMutableRawPointer {
    let field = APSKFloatingLabelField(
        label: APSKCStrings.string(cLabel) ?? "",
        text: APSKCStrings.string(cText) ?? "",
        isSecure: isSecure != 0,
        errorMessage: APSKCStrings.string(cErrorMessage),
        timing: APSKFloatingLabelTiming(values: timings),
        contentKind: APSKTextContentKind(rawValue: contentKind) ?? .undeclared)
    if let name = APSKCStrings.string(cAccessibilityLabel), !name.isEmpty {
        field.textField.setAccessibilityLabel(name)
    }
    if isDisabled != 0 { field.isEnabled = false }
    if actionToken != 0 {
        field.onTextChange = { text in CallbackBridge.fireString(token: actionToken, value: text) }
    }
    return Unmanaged.passRetained(field).toOpaque()
}

private func floatingLabelField(_ pointer: UnsafeMutableRawPointer) -> APSKFloatingLabelField? {
    Unmanaged<NSView>.fromOpaque(pointer).takeUnretainedValue() as? APSKFloatingLabelField
}

/// Moves the focus into the field (*focused* 1) or out of it (0), as the
/// person would (native specs, the lane). Returns an `APSKDriveStatus`: 1
/// when the focus state changed, 0 when the view is not a floating label
/// field, -1 when it already had that focus state.
@_cdecl("apsk_floating_label_field_drive_focus")
public func apskFloatingLabelFieldDriveFocus(_ viewPointer: UnsafeMutableRawPointer, _ focused: Int32) -> Int32 {
    guard let field = floatingLabelField(viewPointer) else { return APSKDriveStatus.wrongView.rawValue }
    return APSKDriveStatus.of(changed: field.drive(focused: focused != 0)).rawValue
}

/// Shows *message* under the field, or clears it for NULL or "". Returns an
/// `APSKDriveStatus`.
@_cdecl("apsk_floating_label_field_set_error")
public func apskFloatingLabelFieldSetError(_ viewPointer: UnsafeMutableRawPointer,
                                           _ cMessage: UnsafePointer<CChar>?) -> Int32 {
    guard let field = floatingLabelField(viewPointer) else { return APSKDriveStatus.wrongView.rawValue }
    let before = field.errorMessage
    field.setErrorMessage(APSKCStrings.string(cMessage))
    return APSKDriveStatus.of(changed: field.errorMessage != before).rawValue
}

/// Reads the field's state into *out* (5 numbers): label floated (0 or 1),
/// the underline's model x scale, focused (0 or 1), in error (0 or 1), and
/// the label's model scale. Returns 1, or 0 when the view is not a floating
/// label field.
@_cdecl("apsk_floating_label_field_state")
public func apskFloatingLabelFieldState(_ viewPointer: UnsafeMutableRawPointer,
                                        _ out: UnsafeMutablePointer<Double>) -> Int32 {
    guard let field = floatingLabelField(viewPointer) else { return 0 }
    out[0] = field.isLabelFloated ? 1 : 0
    out[1] = Double(field.underlineScale)
    out[2] = field.isFocused ? 1 : 0
    out[3] = field.errorMessage != nil ? 1 : 0
    out[4] = Double(field.labelLayer.transform.m11)
    return 1
}

/// Reads back the timings the field was made with into *out*
/// (`APSKFloatingLabelTiming.valueCount` numbers, in the order the make
/// call takes them). Returns 1, or 0 when the view is not a floating label
/// field.
@_cdecl("apsk_floating_label_field_timing")
public func apskFloatingLabelFieldTiming(_ viewPointer: UnsafeMutableRawPointer,
                                         _ out: UnsafeMutablePointer<Double>) -> Int32 {
    guard let field = floatingLabelField(viewPointer) else { return 0 }
    for (index, value) in field.timing.values.enumerated() { out[index] = value }
    return 1
}

/// The `APSKTextContentKind` raw value the field's text field declares
/// (0 for none), or -1 when the view is not a floating label field. Specs
/// use it to check what Crystal passed.
@_cdecl("apsk_floating_label_field_content_kind")
public func apskFloatingLabelFieldContentKind(_ viewPointer: UnsafeMutableRawPointer) -> Int32 {
    guard let field = floatingLabelField(viewPointer) else { return -1 }
    return APSKTextContentKind(contentType: field.textField.contentType).rawValue
}
#endif
