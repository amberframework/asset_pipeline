#if os(macOS)
    import AppKit
#else
    import UIKit
#endif

typealias PetEvent = @convention(c) (UnsafePointer<CChar>, UnsafePointer<CChar>) -> Void
@_silgen_name("pet_start") func startCrystal(_ callback: PetEvent)
@_silgen_name("pet_event") func eventCrystal(_ action: UnsafePointer<CChar>, _ value: UnsafePointer<CChar>)
    -> UnsafePointer<CChar>
@_silgen_name("pet_mount") func mountCrystal(_ compact: Bool, _ measure: Double) -> UnsafeMutableRawPointer

struct Snapshot: Decodable {
    let page, archive, error: String
    let revision: UInt64
}

func receive(_ event: UnsafePointer<CChar>, _ payload: UnsafePointer<CChar>) {
    let action = String(cString: event)
    let value = String(cString: payload)
    DispatchQueue.main.async { Host.active?.send(action, value) }
}

@MainActor final class Host {
    static weak var active: Host?
    typealias S = ComponentStyle
    var content: APSKPlatformView!
    let frame: APSKPlatformView
    var page = ""

    var revision: UInt64 = 0
    var top: CGFloat = 0, bottom: CGFloat = 0
    var flags: UInt8 = 0
    var preview = false, busy = false
    let environment = ProcessInfo.processInfo.environment
    var target: URL? {
        guard let directory = environment["PET_CAPTURE"] else { return nil }
        #if os(macOS)
            return URL(fileURLWithPath: directory)
        #else
            return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        #endif
    }
    var disk: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PetTracker/records.json")
    }
    // Keep both names in Application Support. Foundation can stage an
    // atomic write outside the container's writable directory.
    func saveRecords(_ archive: String) throws {
        let file = disk
        let directory = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let staged = directory.appendingPathComponent(UUID().uuidString)
        try Data(archive.utf8).write(to: staged, options: .withoutOverwriting)
        if rename(staged.path, file.path) != 0 {
            let failure = POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            try? FileManager.default.removeItem(at: staged)
            throw failure
        }
    }
    init(_ frame: APSKPlatformView) {
        self.frame = frame
        Host.active = self
        #if os(iOS)
            flags = 1
        #endif
    }
    var film: Film?
    var sizeConstraints = [NSLayoutConstraint]()
    func start() {
        if let path = environment["PET_FILM"] {
            #if os(macOS)
                let directory = URL(fileURLWithPath: path)
                frame.wantsLayer = true
            #else
                var directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                if environment["PET_PROFILE"] != nil {
                    directory.appendPathComponent("profile")
                    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                }
            #endif
            flags &= 1
            for chapter in ["03", "04", "06", "07a"] { render("start" + chapter) }
            do { film = try Film(self, folder: directory) } catch {
                NSLog("Could not initialize recorder %@", error.localizedDescription)
            }
            return
        }

        preview = target != nil
        if preview {
            do { try captures() } catch { write("failure.txt", "\(error)") }
            return
        }
        let archive = (try? String(contentsOf: disk, encoding: .utf8)) ?? ""
        let chapter = environment["PET_CHAPTER"] ?? "07a"
        render("start" + chapter, archive)
    }
    #if os(iOS)
        let interactive = InteractiveReturn()
    #endif
    var inFlight = false
    func submit(_ action: String, completion: @escaping () -> Void) {
        guard !inFlight, let button = content.findComponent(action) as? BrandButton else {
            completion()
            return
        }
        inFlight = true
        button.submit({ String(cString: eventCrystal("validate", action)) == "valid" }) {
            self.inFlight = false
            completion()
        }
    }
    func send(_ action: String, _ value: String = "") {
        guard !busy && !inFlight else { return }
        if action == "save" || action == "signin" {
            submit(action) { self.commit(action, value) }
        } else {
            commit(action, value)
        }
    }
    func commit(_ action: String, _ value: String) {
        render(action, value)

        if page == "loading" {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.25) { self.render("loaded") }
        }
    }
    func render(_ action: String = "", _ value: String = "", interactiveFinish: Bool = false) {
        let size = frame.bounds.size
        guard size.width > 0 && size.height > 0 else { return }
        let ptr = eventCrystal(action, value)
        let data = Data(bytes: ptr, count: strlen(ptr))
        let snap: Snapshot
        do { snap = try JSONDecoder().decode(Snapshot.self, from: data) } catch {
            fatalError("Could not decode the Crystal view tree: \(error)")
        }
        if film == nil && !preview && snap.revision != revision {
            do { try saveRecords(snap.archive) }
            catch { NSLog("Unable to save foster records: %@", error.localizedDescription) }
        }
        revision = snap.revision
        if ["email", "password", "name", "notes"].contains(action) { return }
        S.appearance = flags & 4 != 0
        S.typeScale = flags & 2 != 0 ? 1.35 : preview ? 1 : nil
        let next = Unmanaged<APSKPlatformView>.fromOpaque(mountCrystal(S.compact, size.width / S.scale))
            .takeUnretainedValue()
        let old = content
        content = next
        let previous = page
        page = snap.page
        if preview { old?.removeFromSuperview() }
        #if os(iOS)
            frame.overrideUserInterfaceStyle = S.dark ? .dark : .light
            next.backgroundColor = S.color("canvas")
            frame.backgroundColor = S.color("bar")
        #else
            frame.appearance = NSAppearance(named: S.dark ? .darkAqua : .aqua)
            (frame as? BrandSurface)?.fill = "bar"
            frame.redrawComponent()
        #endif
        frame.componentLayer.backgroundColor = S.color("bar").cgColor
        next.componentLayer.backgroundColor = S.color("canvas").cgColor
        frame.addSubview(next)
        next.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            next.leadingAnchor.constraint(equalTo: frame.leadingAnchor),
            next.trailingAnchor.constraint(equalTo: frame.trailingAnchor),
            next.topAnchor.constraint(equalTo: frame.topAnchor, constant: top),
            next.bottomAnchor.constraint(equalTo: frame.bottomAnchor, constant: -bottom),
        ])
        #if os(macOS)
            NSLayoutConstraint.deactivate(sizeConstraints)
            sizeConstraints = [
                next.widthAnchor.constraint(equalToConstant: size.width),
                next.heightAnchor.constraint(equalToConstant: size.height - top - bottom),
            ]
            NSLayoutConstraint.activate(sizeConstraints)
            frame.layoutSubtreeIfNeeded()
        #else
            frame.layoutIfNeeded()
        #endif
        if action == "search", let field = next.findComponent("search") as? BrandEditor {
            #if os(macOS)
                frame.window?.makeFirstResponder(field.editor)
                (field.editor as? NSTextField)?.currentEditor()?.selectedRange = NSRange(
                    location: value.utf16.count, length: 0)
            #else
                field.editor.becomeFirstResponder()
            #endif
        }
        guard let old else { return }
        guard !preview && !action.isEmpty && !action.hasPrefix("start") else {
            old.removeFromSuperview()
            return
        }
        let change: BrandTransition
        switch (previous, page) {
        case ("signin", "loading"): change = .reveal
        case ("loading", "list"): change = .resolve
        case ("list", "edit"): change = .push
        case ("edit", "list"): change = .pop
        case ("list", "add"): change = .present
        case ("add", "list"): change = .dismiss
        default: change = action == "theme" ? .theme : .control
        }
        #if os(iOS)
            if change == .push || change == .present {
                interactive.install(in: frame, behind: old, sheet: change == .present) { [weak self] in
                    self?.render("cancel", interactiveFinish: true)
                }
            } else if page == "list" || page == "signin" || page == "confirm" {
                interactive.uninstall()
            }
        #endif
        if interactiveFinish {
            old.removeFromSuperview()
            return
        }
        change.run(from: old, to: next, source: action == "open" ? "open:" + value : nil)
    }
    func write(_ filename: String, _ text: String) {
        guard let target else { return }
        do { try Data(text.utf8).write(to: target.appendingPathComponent(filename)) } catch {
            NSLog("Could not write report %@", error.localizedDescription)
        }
    }
}

#if os(macOS)
    #if !PET_RESTART_SPEC
    @main
    #endif
    @MainActor final class PetApp: NSObject, NSApplicationDelegate, NSWindowDelegate {
        var window: NSWindow!
        var host: Host!
        static func main() {
            startCrystal(receive)
            let delegate = PetApp()
            let app = NSApplication.shared
            if ProcessInfo.processInfo.environment["PET_CAPTURE"] != nil {
                delegate.setup()
                return
            }
            app.delegate = delegate
            app.setActivationPolicy(.regular)
            withExtendedLifetime(delegate) { app.run() }
        }
        func applicationDidFinishLaunching(_ notification: Notification) { setup() }
        func setup() {
            let bounds = NSRect(x: 0, y: 0, width: 1280, height: 820)
            let root = BrandSurface()
            root.frame = bounds
            host = Host(root)
            host.top = 44
            if host.target == nil {
                // The hosted display may constrain a titled window to 1024×674.
                // Keep the recording surface at its actual content size.
                let recording = host.environment["PET_FILM"] != nil
                window = NSWindow(
                    contentRect: bounds,
                    styleMask: recording ? .borderless : [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                    backing: .buffered, defer: false)
                window.titlebarAppearsTransparent = true
                window.titleVisibility = .visible
                window.title = "Pet Tracker"
                window.contentMinSize = NSSize(width: 900, height: 640)
                window.contentView = root
                window.delegate = self
                window.center()
                window.makeKeyAndOrderFront(nil)
                NSApp.activate(ignoringOtherApps: true)
                if root.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua {
                    host.flags |= 4
                }
            }
            host.start()
        }
        func windowDidResize(_ notification: Notification) { if host?.content != nil { host.render() } }
        func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
    }
#else
    @main @MainActor final class PetApp: UIResponder, UIApplicationDelegate {
        var window: UIWindow?
        func application(
            _ app: UIApplication,
            didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil
        ) -> Bool {
            startCrystal(receive)
            let window = UIWindow(frame: UIScreen.main.bounds)
            window.rootViewController = Controller()
            window.makeKeyAndVisible()
            self.window = window
            return true
        }
    }
    final class Controller: UIViewController {
        var host: Host!
        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard host == nil else { return }
            let root = UIView(frame: view.bounds)
            view.addSubview(root)
            host = Host(root)
            host.top = view.safeAreaInsets.top
            host.bottom = view.safeAreaInsets.bottom
            if traitCollection.userInterfaceStyle == .dark { host.flags |= 4 }
            host.start()
        }
        override func viewDidLayoutSubviews() {
            super.viewDidLayoutSubviews()
            guard let host, !host.preview, host.frame.frame != view.bounds else { return }
            host.frame.frame = view.bounds
            host.top = view.safeAreaInsets.top
            host.bottom = view.safeAreaInsets.bottom
            host.render()
        }
    }
#endif
