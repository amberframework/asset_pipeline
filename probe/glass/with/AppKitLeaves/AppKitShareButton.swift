// AppKitShareButton — `UI::ShareButton` as an AppKit button with the
// shipped `share` icon and its label (wave C6a, survey row 19). A click
// shows `NSSharingServicePicker` from the button; while the picker is open
// the button is busy (disabled, "<name>, busy" to VoiceOver). When the
// person picks a service the button shows `shared_label` for
// `hold-success`, then rest; dismissing the picker returns it to rest with
// no error look. The icon is the button's image (drawn from the icon set's
// paths), placed before the title by AppKit.
//
// Mount cost: on macOS 26 an `NSButton` with an image measures itself
// through its SwiftUI bezel each time Auto Layout asks, about 1 ms. The
// button's intrinsic size is instead the bezel and icon measured once
// (`APSKShareButtonMetrics`) plus the title's text width, as the plain
// AppKit button does, and each appearance draws the icon image once
// (C6a-evidence/mount-cost).

#if os(macOS)
import AppKit
import Foundation

/// The share button's bezel and icon size, measured once: a stock push
/// button with the icon's image less its title's text width.
enum APSKShareButtonMetrics {
    private static var chromeByFont: [NSFont: NSSize] = [:]

    static func chrome(font: NSFont) -> NSSize {
        if let size = chromeByFont[font] { return size }
        let probe = NSButton(frame: .zero)
        probe.bezelStyle = .push
        probe.font = font
        probe.imagePosition = .imageLeading
        probe.imageHugsTitle = true
        let side = APSKAppKitShareButton.iconSize
        probe.image = NSImage(size: NSSize(width: side, height: side))
        probe.title = "Xy"
        let full = probe.intrinsicContentSize
        let size = NSSize(width: full.width - APSKAppKitButtonMetrics.textWidth("Xy", font: font), height: full.height)
        chromeByFont[font] = size
        return size
    }
}

final class APSKAppKitShareButton: NSButton, NSSharingServicePickerDelegate {
    static let iconSize: CGFloat = 15

    let restLabel: String
    let sharedLabel: String
    /// What the picker shares: the link (with the share sheet's title when
    /// one was given) and the optional text.
    let items: [Any]
    private(set) var phase: APSKSharePhase = .rest
    private var restWork: DispatchWorkItem?
    /// The accessibility label at rest, as the host set it (the view's
    /// `accessibility_label`) or the button's label; read when the button
    /// leaves rest, so a label set after init is kept.
    private var restAccessibilityLabel: String?
    /// Called when the phase changes (tests).
    var onPhaseChange: ((APSKSharePhase) -> Void)?

    init(label: String, sharedLabel: String, items: [Any]) {
        self.restLabel = label
        self.sharedLabel = sharedLabel
        self.items = items
        super.init(frame: .zero)
        bezelStyle = .push
        font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        title = label
        imagePosition = .imageLeading
        imageHugsTitle = true
        alignment = .center
        target = self
        action = #selector(showPicker)
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityLabel(label)
        applyLook()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyLook()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        applyLook()
    }

    override var intrinsicContentSize: NSSize {
        // An icon-only button keeps AppKit's own size: the chrome is measured
        // with a title, which adds the title's padding.
        guard let font, !title.isEmpty else { return super.intrinsicContentSize }
        let chrome = APSKShareButtonMetrics.chrome(font: font)
        return NSSize(width: chrome.width + APSKAppKitButtonMetrics.textWidth(title, font: font), height: chrome.height)
    }

    /// The icon image in this appearance's label and accent colors, and the
    /// title for the phase. Each is set only when it changed, since every
    /// set makes AppKit measure and draw the button again.
    private func applyLook() {
        var icon: NSImage?
        effectiveAppearance.performAsCurrentDrawingAppearance {
            icon = APSKAppKitShareButton.iconImage(tint: NSColor.labelColor.cgColor,
                                                   accent: NSColor.controlAccentColor.cgColor)
        }
        if let icon, icon !== image { image = icon }
        let next = phase == .shared ? sharedLabel : restLabel
        if title != next {
            title = next
            invalidateIntrinsicContentSize()
        }
    }

    /// One icon image per pair of colors, shared by every share button (an
    /// image draws its paths once, then shows its cached bitmap).
    private static var iconImageByColors: [String: NSImage] = [:]

    static func iconImage(tint: CGColor, accent: CGColor) -> NSImage {
        let key = [tint, accent].map { color in
            let space = color.colorSpace?.name.map { $0 as String } ?? ""
            return space + ":" + (color.components ?? []).map { String(format: "%.4f", Double($0)) }.joined(separator: ",")
        }.joined(separator: "|")
        if let image = iconImageByColors[key] { return image }
        let image = drawIconImage(tint: tint, accent: accent)
        iconImageByColors[key] = image
        return image
    }

    /// The `share` icon as an image: each element's path from the icon set,
    /// stroked and filled as `APSKIconLayer` paints its role.
    private static func drawIconImage(tint: CGColor, accent: CGColor) -> NSImage {
        let side = iconSize
        let image = NSImage(size: NSSize(width: side, height: side), flipped: true) { rect in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            let scale = rect.width / APSKIcons.gridSize
            context.scaleBy(x: scale, y: scale)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            context.setLineWidth(APSKIcons.strokeWidth)
            for element in APSKIcons.glyph(.share).elements {
                context.addPath(element.path)
                switch element.role {
                case .dot:
                    context.setFillColor(accent)
                    context.fillPath()
                case .innerDot, .solid:
                    context.setFillColor(tint)
                    context.setStrokeColor(tint)
                    context.drawPath(using: element.role == .solid ? .fillStroke : .fill)
                case .ring:
                    context.setFillColor(accent)
                    context.setStrokeColor(tint)
                    context.drawPath(using: .fillStroke)
                case .line, .body, .inner:
                    context.setStrokeColor(tint)
                    context.strokePath()
                }
            }
            return true
        }
        return image
    }

    @objc func showPicker() {
        guard phase != .busy else { return }
        let picker = NSSharingServicePicker(items: items)
        picker.delegate = self
        beginSharing()
        picker.show(relativeTo: bounds, of: self, preferredEdge: .minY)
    }

    /// Busy from the click until the picker reports a choice or a dismiss.
    func beginSharing() {
        restWork?.cancel()
        setPhase(.busy)
    }

    func sharingServicePicker(_ sharingServicePicker: NSSharingServicePicker, didChoose service: NSSharingService?) {
        // A nil service is the picker dismissed: back to rest, no error look.
        guard service != nil else {
            if phase == .busy { setPhase(.rest) }
            return
        }
        showShared()
    }

    /// Shows `shared_label` for `hold-success`, then rest.
    func showShared() {
        restWork?.cancel()
        setPhase(.shared)
        let work = DispatchWorkItem { [weak self] in self?.setPhase(.rest) }
        restWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + APSKSharePhase.successHold, execute: work)
    }

    private func setPhase(_ next: APSKSharePhase) {
        guard next != phase else { return }
        if phase == .rest { restAccessibilityLabel = accessibilityLabel() ?? restLabel }
        phase = next
        let name = restAccessibilityLabel ?? restLabel
        switch next {
        case .rest: setAccessibilityLabel(name)
        case .busy: setAccessibilityLabel("\(name), busy")
        case .shared: setAccessibilityLabel(sharedLabel)
        }
        isEnabled = next != .busy
        applyLook()
        onPhaseChange?(next)
    }
}

/// The items the picker shares: the link as a URL when it parses (else as
/// text), carrying `title` as the share sheet's title when one is given, and
/// `text` beside it.
func apskShareItems(address: String, title: String?, text: String?) -> [Any] {
    let link: Any = URL(string: address).map { $0 as Any } ?? address as Any
    var items: [Any] = []
    if let title, !title.isEmpty {
        items.append(NSPreviewRepresentingActivityItem(item: link, title: title, image: nil, icon: nil))
    } else {
        items.append(link)
    }
    if let text { items.append(text) }
    return items
}

/// Builds the share button. `url` is shared as a URL when it parses, else
/// as text; `title` (optional) is the share sheet's title; `text`
/// (optional) is shared beside it. Returns a +1 retained view.
@_cdecl("apsk_make_share_button")
public func apskMakeShareButton(
    _ cLabel: UnsafePointer<CChar>?,
    _ cSharedLabel: UnsafePointer<CChar>?,
    _ cURL: UnsafePointer<CChar>?,
    _ cTitle: UnsafePointer<CChar>?,
    _ cText: UnsafePointer<CChar>?
) -> UnsafeMutableRawPointer {
    let items = apskShareItems(address: cURL.map { String(cString: $0) } ?? "",
                               title: cTitle.map { String(cString: $0) },
                               text: cText.map { String(cString: $0) })
    let button = APSKAppKitShareButton(
        label: cLabel.map { String(cString: $0) } ?? "Share",
        sharedLabel: cSharedLabel.map { String(cString: $0) } ?? "Shared",
        items: items)
    return Unmanaged.passRetained(button).toOpaque()
}

/// Shows the shared phase as if a service was picked (captures, specs).
@_cdecl("apsk_share_button_show_shared")
public func apskShareButtonShowShared(_ viewPointer: UnsafeMutableRawPointer) {
    (Unmanaged<NSView>.fromOpaque(viewPointer).takeUnretainedValue() as? APSKAppKitShareButton)?.showShared()
}
#endif
