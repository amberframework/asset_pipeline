// AppKitShareButton — `UI::ShareButton` as an AppKit button with the
// shipped `share` icon and its label (wave C6a, survey row 19). A click
// shows `NSSharingServicePicker` from the button. When the person picks a
// service the button shows `shared_label` for `hold-success`, then rest;
// dismissing the picker leaves it at rest with no error look.

#if os(macOS)
import AppKit
import Foundation

final class APSKAppKitShareButton: NSButton, NSSharingServicePickerDelegate {
    let icon = APSKIconLayer(iconName: .share)
    let restLabel: String
    let sharedLabel: String
    let items: [Any]
    private(set) var phase: APSKSharePhase = .rest
    private var restWork: DispatchWorkItem?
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
        imagePosition = .noImage
        alignment = .center
        wantsLayer = true
        layer?.addSublayer(icon)
        target = self
        action = #selector(showPicker)
        translatesAutoresizingMaskIntoConstraints = false
        setAccessibilityLabel(label)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layout() {
        super.layout()
        let titleWidth = ceil(attributedTitle.size().width)
        let iconSize: CGFloat = 15
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        icon.bounds = CGRect(x: 0, y: 0, width: iconSize, height: iconSize)
        icon.position = CGPoint(x: bounds.midX - titleWidth / 2 + iconSize / 2, y: bounds.midY)
        CATransaction.commit()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        applyColors()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        applyColors()
    }

    private func applyColors() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            icon.tintColor = NSColor.labelColor.cgColor
            icon.accentColor = NSColor.controlAccentColor.cgColor
        }
        attributedTitle = NSAttributedString(string: "      " + (phase == .shared ? sharedLabel : restLabel), attributes: [
            .font: font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize),
            .foregroundColor: NSColor.labelColor,
        ])
    }

    @objc func showPicker() {
        let picker = NSSharingServicePicker(items: items)
        picker.delegate = self
        picker.show(relativeTo: bounds, of: self, preferredEdge: .minY)
    }

    func sharingServicePicker(_ sharingServicePicker: NSSharingServicePicker, didChoose service: NSSharingService?) {
        // A nil service is the picker dismissed: stay at rest.
        guard service != nil else { return }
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
        phase = next
        setAccessibilityLabel(next == .shared ? sharedLabel : restLabel)
        applyColors()
        onPhaseChange?(next)
    }
}

/// Builds the share button. `url` is shared as a URL when it parses, else
/// as text; `text` (optional) is shared beside it. Returns a +1 retained
/// view.
@_cdecl("apsk_make_share_button")
public func apskMakeShareButton(
    _ cLabel: UnsafePointer<CChar>?,
    _ cSharedLabel: UnsafePointer<CChar>?,
    _ cURL: UnsafePointer<CChar>?,
    _ cText: UnsafePointer<CChar>?
) -> UnsafeMutableRawPointer {
    let address = cURL.map { String(cString: $0) } ?? ""
    var items: [Any] = [URL(string: address).map { $0 as Any } ?? address as Any]
    if let cText { items.append(String(cString: cText)) }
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
