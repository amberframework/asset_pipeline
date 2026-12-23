#if os(macOS)
    import AppKit
    typealias PlatformClick = NSClickGestureRecognizer
#else
    import UIKit
    typealias PlatformClick = UITapGestureRecognizer
#endif

// A single passive recognizer belongs to the window. Inspect the hit and
// every enclosing control so a label inside a button still belongs to it.
@MainActor final class BackgroundClick: PlatformClick {
    static func install(on root: APSKPlatformView) {
        #if os(macOS)
            let installed = root.gestureRecognizers
        #else
            let installed = root.gestureRecognizers ?? []
        #endif
        guard !installed.contains(where: { $0 is BackgroundClick }) else { return }
        let click = BackgroundClick()
        #if os(macOS)
            click.target = click
            click.action = #selector(clicked)
            click.delaysPrimaryMouseButtonEvents = false
        #else
            click.addTarget(click, action: #selector(clicked))
            click.cancelsTouchesInView = false
            click.delaysTouchesEnded = false
        #endif
        root.addGestureRecognizer(click)
    }

    @objc private func clicked() {
        if state == .ended { dismiss(at: location(in: view)) }
    }

    func dismiss(at point: CGPoint) {
        guard let root = view, root.bounds.contains(point) else { return }
        #if os(macOS)
            var hit = root.hitTest(root.convert(point, to: root.superview))
        #else
            var hit = root.hitTest(point, with: nil)
        #endif
        guard hit != nil else { return }
        while let target = hit {
            if target is BrandEditor || (target as? BrandSurface)?.onPress != nil { return }
            #if os(macOS)
                if let field = target as? NSTextField {
                    if field.isEditable || field.isSelectable { return }
                } else if target is NSControl || target is NSTextView { return }
            #else
                if target is UIControl || target is UITextView { return }
            #endif
            if target === root { break }
            hit = target.superview
        }
        #if os(macOS)
            if let window = root.window, window.firstResponder is NSTextView {
                window.makeFirstResponder(nil)
            }
        #else
            root.endEditing(false)
        #endif
    }
}
