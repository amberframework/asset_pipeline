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
    view.translatesAutoresizingMaskIntoConstraints = false
    root.addSubview(view)
    // A fixed-width scene must not pull the audit window down to the
    // width of its column. Keep the requested viewport and center it.
    let fillWidth = view.widthAnchor.constraint(equalTo: root.widthAnchor)
    let fillHeight = view.heightAnchor.constraint(equalTo: root.heightAnchor)
    fillWidth.priority = .defaultLow
    fillHeight.priority = .defaultLow
    NSLayoutConstraint.activate([
        root.widthAnchor.constraint(equalToConstant: width),
        root.heightAnchor.constraint(equalToConstant: height),
        view.centerXAnchor.constraint(equalTo: root.centerXAnchor),
        view.centerYAnchor.constraint(equalTo: root.centerYAnchor), fillWidth, fillHeight
    ])
    root.layoutSubtreeIfNeeded()
    RunLoop.current.run(until: Date().addingTimeInterval(0.25))
    root.layoutSubtreeIfNeeded()
    guard root.bounds.size == CGSize(width: width, height: height) else {
        print("FAIL", String(cString: title), "changed viewport", root.bounds)
        return false
    }
    var audit = NativeLayout(root: root)
    print(audit.report(String(cString: title)), terminator: "")
    return audit.failures.isEmpty
}
