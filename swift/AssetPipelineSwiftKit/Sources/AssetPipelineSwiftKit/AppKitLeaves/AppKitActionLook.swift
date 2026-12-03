// AppKitActionLook — the action contract (ActionPhase.swift) drawn with
// AppKit views, for the plain AppKit button and switch (phase 3 of the
// view-layer plan).
//
// The phases, their timer and their announcements stay in
// `APSKActionPhaseState`; this file only draws them, as the SwiftUI
// facades do:
//
//   busy     a small spinner over the control's title (the title keeps its
//            width, drawn clear), the control disabled, "<name>, busy" as
//            its accessibility label; a thin bar along the bottom edge when
//            the action reports progress
//   success  a check mark over the title for a moment
//   error    the title back, and the message under the control in red
//            with an exclamation mark, the control enabled again; a
//            control that runs actions outside a row keeps the line's
//            room at rest, so the line never moves the views after it
//
// Main thread only.

#if os(macOS)
import AppKit
import Combine
import Foundation

/// The error line under a control: an SF Symbol and the message, in the
/// caption font and the system red, as the SwiftUI facades draw it.
final class APSKAppKitErrorLine: NSView {
    private let icon = NSImageView()
    private let message = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        let font = NSFont.preferredFont(forTextStyle: .caption1)
        let configuration = NSImage.SymbolConfiguration(pointSize: font.pointSize, weight: .regular)
        icon.image = NSImage(systemSymbolName: "exclamationmark.circle", accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration)
        icon.contentTintColor = .systemRed
        icon.imageScaling = .scaleNone
        message.font = font
        message.textColor = .systemRed
        // One line (the setter below turns line breaks into spaces), so the
        // line never outgrows the room a control keeps.
        message.maximumNumberOfLines = 1
        message.lineBreakMode = .byTruncatingTail
        message.setAccessibilityRole(.staticText)
        addSubview(icon)
        addSubview(message)
        isHidden = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    var text: String {
        get { message.stringValue }
        set { message.stringValue = newValue.components(separatedBy: .newlines).joined(separator: " ") }
    }

    override var isFlipped: Bool { true }

    override var intrinsicContentSize: NSSize {
        guard !isHidden else { return .zero }
        let iconSize = self.iconSize
        let textSize = messageSize
        return NSSize(width: iconSize.width + APSKAppKitErrorLine.iconSpacing + textSize.width, height: max(iconSize.height, textSize.height))
    }

    /// The message's drawn size: on macOS 26 a label's intrinsic width
    /// leaves out the cell's padding, which cut off the last letter.
    private var messageSize: NSSize {
        let cell = message.cell?.cellSize ?? message.intrinsicContentSize
        return NSSize(width: ceil(cell.width), height: ceil(cell.height))
    }

    /// The symbol's own size (an `NSImageView` reports a shorter
    /// intrinsic height for SF Symbols).
    private var iconSize: NSSize { icon.image?.size ?? .zero }

    /// The line's height whatever its message says: the symbol or one line
    /// of the caption font, whichever is taller. Measured once per line.
    private(set) lazy var lineHeight: CGFloat = {
        let sample = NSTextFieldCell(textCell: "Ag")
        sample.font = message.font
        return max(iconSize.height, ceil(sample.cellSize.height))
    }()
    static let iconSpacing: CGFloat = 5

    override func layout() {
        super.layout()
        let iconSize = self.iconSize
        let textSize = messageSize
        let height = bounds.height
        icon.frame = NSRect(x: 0, y: (height - iconSize.height) / 2, width: iconSize.width, height: iconSize.height)
        let textX = iconSize.width + APSKAppKitErrorLine.iconSpacing
        message.frame = NSRect(x: textX, y: (height - textSize.height) / 2,
                               width: max(bounds.width - textX, 0), height: textSize.height)
    }
}

extension NSView {
    /// Whether the view is laid out in a row (a horizontal stack).
    var apskSitsInRow: Bool { (superview as? NSStackView)?.orientation == .horizontal }
}

/// Draws one control's action phase. The owner (button or toggle view)
/// adds the parts to its view in `onPartsMade` and reacts to `onChange` to
/// lay itself out again.
///
/// Mount cost: the spinner, check mark, progress bar and error line show
/// only once the control runs actions or leaves idle, so they are made then
/// (`hasParts`), not at mount. A control with no action never makes them:
/// they were most of each button's build, and without them the lane's
/// 40-row screen mounts about 30% faster (C6a-evidence/mount-cost).
final class APSKAppKitActionLook {
    let actionPhase: APSKActionPhaseState
    /// Whether the parts below exist. Read it before touching them: each
    /// is made on first use.
    private(set) var hasParts = false
    /// Called once, when the parts are made: the owner adds them to its view.
    var onPartsMade: () -> Void = {}
    /// The spinner shown while busy (owned by the control's view).
    private(set) lazy var spinner: NSProgressIndicator = {
        let spinner = NSProgressIndicator()
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        spinner.setAccessibilityElement(false)
        return spinner
    }()
    /// The check mark shown on success.
    private(set) lazy var checkMark: NSImageView = {
        let view = NSImageView()
        let configuration = NSImage.SymbolConfiguration(pointSize: NSFont.systemFontSize, weight: .semibold)
        view.image = NSImage(systemSymbolName: "checkmark", accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration)
        view.contentTintColor = .labelColor
        view.imageScaling = .scaleNone
        view.isHidden = true
        view.setAccessibilityElement(false)
        return view
    }()
    /// The progress bar along the control's bottom edge.
    private(set) lazy var progressBar: NSProgressIndicator = {
        let bar = NSProgressIndicator()
        bar.style = .bar
        bar.controlSize = .mini
        bar.isIndeterminate = false
        bar.minValue = 0
        bar.maxValue = 1
        bar.isHidden = true
        bar.setAccessibilityLabel("Progress")
        return bar
    }()
    private(set) lazy var errorLine = APSKAppKitErrorLine()

    private(set) var phase: APSKActionPhaseKind = .idle
    private(set) var message: String? = nil
    private(set) var progress: Double? = nil
    private(set) var runsActions = false
    /// Called after any phase change, on the main thread.
    var onChange: () -> Void = {}
    private var subscriptions: [AnyCancellable] = []

    init(_ actionPhase: APSKActionPhaseState) {
        self.actionPhase = actionPhase
        // `@Published` sends the new value before it is stored, so each
        // sink keeps the value it was sent.
        subscriptions.append(actionPhase.$phase.dropFirst().sink { [weak self] value in
            self?.phase = value
            self?.apply()
        })
        subscriptions.append(actionPhase.$message.dropFirst().sink { [weak self] value in
            self?.message = value
            self?.apply()
        })
        subscriptions.append(actionPhase.$progress.dropFirst().sink { [weak self] value in
            self?.progress = value
            self?.apply()
        })
        subscriptions.append(actionPhase.$runsActions.dropFirst().sink { [weak self] value in
            self?.runsActions = value
            self?.apply()
        })
    }

    var isBusy: Bool { phase == .busy }
    /// Busy and success cover the title.
    var coversTitle: Bool { phase == .busy || phase == .success }
    var showsError: Bool { phase == .error && message != nil }

    /// The room *control* keeps under itself for the error line, or nil when
    /// it keeps none. A control that runs actions and stands alone (not in a
    /// row) keeps the room from the moment it runs actions, whether the line
    /// shows or not, so the line comes and goes inside the control's own
    /// frame and the views after it never move. (Moving a list makes AppKit
    /// lay out and redraw every visible row: about 13 ms on the lane's 40-row
    /// screen, at each error and at the busy look that hides it again;
    /// fix79-78/effect79 in the lane evidence.) A control in a row keeps no
    /// room, so it stays centered on the row's other views at rest and grows
    /// only while the line shows. The width grows only while the line shows.
    func errorSlot(in control: NSView) -> NSSize? {
        guard hasParts else { return nil }
        let keepsRoom = runsActions && !control.apskSitsInRow
        guard keepsRoom || !errorLine.isHidden else { return nil }
        let shown = errorLine.isHidden ? NSSize.zero : errorLine.intrinsicContentSize
        return NSSize(width: shown.width, height: keepsRoom ? max(errorLine.lineHeight, shown.height) : shown.height)
    }

    /// Whether anything the parts draw can show: the control runs actions,
    /// or a phase, message or progress arrived.
    private var needsParts: Bool {
        runsActions || phase != .idle || message != nil || progress != nil
    }

    private func apply() {
        if !hasParts {
            guard needsParts else {
                onChange()
                return
            }
            hasParts = true
            onPartsMade()
        }
        if isBusy { spinner.startAnimation(nil) } else { spinner.stopAnimation(nil) }
        checkMark.isHidden = phase != .success
        if isBusy, let fraction = progress {
            progressBar.doubleValue = fraction
            progressBar.isHidden = false
        } else {
            progressBar.isHidden = true
        }
        errorLine.text = message ?? ""
        let hidesError = !showsError
        if errorLine.isHidden != hidesError {
            errorLine.isHidden = hidesError
            errorLine.invalidateIntrinsicContentSize()
        }
        onChange()
    }
}
#endif
