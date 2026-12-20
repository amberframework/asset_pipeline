import AppKit

@MainActor
@_cdecl("check_cascade_layout")
func checkLayout(_ raw: UnsafeMutableRawPointer, _ width: Double, _ height: Double,
                 _ title: UnsafePointer<CChar>) -> Bool {
    _ = NSApplication.shared
    let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: width, height: height),
                          styleMask: .borderless, backing: .buffered, defer: false)
    window.isReleasedWhenClosed = false
    defer { window.close() }
    let view = Unmanaged<NSView>.fromOpaque(raw).takeUnretainedValue()
    let root = window.contentView!
    view.frame = root.bounds
    view.autoresizingMask = [.width, .height]
    view.translatesAutoresizingMaskIntoConstraints = true
    root.addSubview(view)
    root.layoutSubtreeIfNeeded()
    RunLoop.current.run(until: Date().addingTimeInterval(0.25))
    root.layoutSubtreeIfNeeded()
    var audit = NativeLayout(root: root)
    print(audit.report(String(cString: title)), terminator: "")
    return audit.failures.isEmpty
}
