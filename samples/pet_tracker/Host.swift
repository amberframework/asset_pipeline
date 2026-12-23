#if os(macOS)
    import AppKit
#else
    import UIKit
#endif

typealias PetEvent = @convention(c) (UnsafePointer<CChar>, UnsafePointer<CChar>) -> Void
@_silgen_name("pet_start") func startCrystal(_ callback: PetEvent)
@_silgen_name("pet_event") func eventCrystal(_ action: UnsafePointer<CChar>, _ value: UnsafePointer<CChar>)
    -> UnsafePointer<CChar>
@_silgen_name("pet_mount") func mountCrystal(_ compact: Bool, _ measure: Double, _ chrome: Bool) -> UnsafeMutableRawPointer?
@_silgen_name("pet_reset") func resetCrystal()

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
    var mount: (Bool, Double, Bool) -> UnsafeMutableRawPointer? = { mountCrystal($0, $1, $2) }
    private var problem: APSKPlatformView?

    private func showProblem(_ message: String, retry: (() -> Void)? = nil) {
        problem?.removeFromSuperview()
        let label = BrandTypography.label(message, role: "Destructive")
        label.componentID = "problem"
        var body = label
        if let retry {
            let button = BrandButton("Try again", activate: retry)
            button.componentID = "retry"
            body = BrandLayout.stack([label, button], gap: S.small)
        }
        let banner = BrandLayout.wrap(body, fill: "panel", x: S.panel, y: S.small, radius: S.radius, line: "error")
        banner.translatesAutoresizingMaskIntoConstraints = false
        banner.componentLayer.zPosition = 10
        frame.addSubview(banner)
        NSLayoutConstraint.activate([
            banner.centerXAnchor.constraint(equalTo: frame.centerXAnchor),
            banner.widthAnchor.constraint(lessThanOrEqualTo: frame.widthAnchor, constant: -24),
            banner.topAnchor.constraint(equalTo: frame.topAnchor, constant: top + S.small),
        ])
        problem = banner
    }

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
    private(set) var chrome: APSKPlatformView?
    private var chromeGeneration: UInt64 = 0
    private var mountedScale: CGFloat?
    private var appearance: Bool?
    private var edgeConstraints = [NSLayoutConstraint]()
    private var routeContainer: APSKPlatformView?
    private var roots = [String: APSKPlatformView]()
    func start() {
        #if os(macOS)
            // The first scheduled check otherwise initializes the system
            // spelling service on the main thread while the notes are live.
            _ = NSSpellChecker.shared
            // Load the two system palettes before the first appearance change.
            for style in [NSAppearance.Name.darkAqua, .aqua] {
                NSAppearance(named: style)?.performAsCurrentDrawingAppearance {
                    _ = NSColor.labelColor.cgColor
                    _ = NSColor.textBackgroundColor.cgColor
                }
            }
        #endif
        for resource in ["cat", "dog", "rabbit", "cat-dark", "dog-dark", "rabbit-dark", "mark", "knob"] {
            _ = S.load(resource)
        }
        #if PET_FOCUS_SPEC
            if environment["PET_FOCUS"] != nil {
                preview = true
                flags &= 1
                render("start07a")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { FocusSpec(self).run() }
                return
            }
        #endif
        if let path = environment["PET_FILM"] {
            #if os(macOS)
                let directory = URL(fileURLWithPath: path)
                frame.wantsLayer = true
            #else
                var directory = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                directory.appendPathComponent(URL(fileURLWithPath: path).lastPathComponent)
                try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            #endif
            flags &= 1
            prepareRoutes()
            render("start07a")
            film = Film(self, folder: directory)
            return
        }

        preview = target != nil
        if preview {
            do { try captures() } catch { write("failure.txt", "\(error)") }
            return
        }
        loadProfile()
    }

    private var archiveBlocked = false

    private func blockArchive() {
        archiveBlocked = true
        showProblem("Could not read your records. Restore the file and try again.") { [weak self] in
            self?.loadProfile()
        }
    }

    private func loadProfile() {
        let archive: String
        do {
            archive = try String(contentsOf: disk, encoding: .utf8)
            // Empty strings signal fresh profiles. An embedded NUL would
            // truncate the archive at the C boundary.
            guard !archive.isEmpty, !archive.utf8.contains(0) else { return blockArchive() }
        } catch CocoaError.fileReadNoSuchFile {
            archive = ""
        } catch {
            return blockArchive()
        }
        archiveBlocked = false
        let chapter = environment["PET_CHAPTER"] ?? "07a"
        if chapter == "07a" { prepareRoutes() }
        commit("start" + chapter, archive)
    }

    // Prime common route layouts and the native multiline text engine
    // before the first interaction. Only read-only chapter fixtures are
    // mounted here. The host loads the real archive after preparation.
    private func prepareRoutes() {
        busy = true
        defer { busy = false }
        render("start06")
        render("start07b")
        render("loaded")
        render("open", "1")
        render("back")
        render("add")
        render("cancel")
        render("signout")
        #if os(macOS)
            // Resolve both appearances of the native fields and scrollers
            // during the same launch transaction, before showing a route.
            // Giving each route an explicit appearance also isolates its
            // redraw from later changes to the surrounding chrome.
            let initial = S.appearance
            S.appearance = !S.dark
            applyAppearance(staged: false)
            layout()
            frame.displayIfNeeded()
            S.appearance = initial
            applyAppearance(staged: false)
            frame.displayIfNeeded()
        #endif
    }
    #if os(iOS)
        let interactive = InteractiveReturn()
    #endif
    var inFlight = false
    private var savedSnapshot: Snapshot?

    private var loadingGeneration: UInt64 = 0

    func validateSubmission(_ action: String) -> Bool {
        String(cString: eventCrystal("validate", action)) == "valid"
    }

    func prepareCounts() {
        guard page == "add", savedSnapshot == nil else { return }
        _ = eventCrystal("prepare_counts", "")
    }

    func prepareSavedCard() {
        guard page == "add", savedSnapshot == nil else { return }
        _ = eventCrystal("prepare_child", "")
    }

    func saveDraft() {
        guard savedSnapshot == nil, page == "add" || page == "edit" else { return }
        savedSnapshot = dispatch("save", "")
    }

    // Leave an idle interval between insertion and final layout.
    // Each turn belongs to this press and runs during the success hold.
    private func stageSave(for button: BrandButton) {
        let generation = button.submissionGeneration
        let steps = [fitSavedCard, finishSavedCard]
        let interval = S.time("success") / Double(steps.count + 1)
        for (index, step) in steps.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + interval * Double(index + 1)) { [weak button] in
                guard let button, button.submissionGeneration == generation, button.phase == "success" else { return }
                step()
            }
        }
    }

    private weak var stagedRow: BrandGridRow?

    func fitSavedCard() {
        guard savedSnapshot != nil, let list = roots["list"] else { return }
        if page == "add", let row = list.findComponent("cards") as? BrandGridRow {
            stagedRow = row
            row.stageInsertion { _ = eventCrystal("insert_card", "") }
        } else {
            _ = mountCrystal(S.compact, frame.bounds.width / S.scale, false)
        }
    }

    func finishSavedCard() {
        guard let row = stagedRow else { return }
        stagedRow = nil
        _ = mountCrystal(S.compact, frame.bounds.width / S.scale, false)
        row.finishInsertion()
    }

    func submit(_ action: String, completion: @escaping () -> Void) {
        guard !inFlight else { return }
        guard let button = content?.findComponent(action) as? BrandButton else {
            completion()
            return
        }
        guard button.phase.isEmpty else { return }
        inFlight = true
        button.onSubmissionCanceled = { [weak self] in
            guard let self else { return }
            self.inFlight = false
            if self.savedSnapshot != nil { self.commit("save", "") }
        }
        var failedWrite = false
        button.submit({
            guard self.validateSubmission(action) else { return false }
            if action == "save" {
                self.saveDraft()
                guard self.savedSnapshot != nil else {
                    failedWrite = true
                    return false
                }
                self.stageSave(for: button)
            }
            return true
        }) {
            self.inFlight = false
            if !failedWrite { completion() }
        }
        // Prepare the covered list during the press. A success indicator
        // now means the atomic rename has already succeeded.
        if action == "save" {
            let generation = button.submissionGeneration
            for (index, step) in [prepareCounts, prepareSavedCard].enumerated() {
                let delay = S.time("press") + S.time("busy") * Double(index + 1) / 3
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak button] in
                    guard let button, button.submissionGeneration == generation, button.phase == "busy" else { return }
                    step()
                }
            }
        }
    }
    func send(_ action: String, _ value: String = "") {
        guard !archiveBlocked && !busy && !inFlight else { return }
        if action == "theme" {
            flags ^= 4
            #if os(macOS)
                // A palette change leaves the store and mounted controls intact.
                if !preview, content != nil, mountedScale == S.scale {
                    S.appearance = flags & 4 != 0
                    appearance = S.dark
                    applyAppearance(staged: true)
                    return
                }
            #endif
        }
        if action == "save" || action == "signin" {
            submit(action) { self.commit(action, value) }
        } else {
            commit(action, value)
        }
    }
    func commit(_ action: String, _ value: String) {
        let previous = page
        render(action, value)

        if page == "loading" && (previous != "loading" || action.hasPrefix("start")) {
            let generation = loadingGeneration
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.25) { [weak self] in
                guard let self, self.page == "loading", self.loadingGeneration == generation else { return }
                self.render("loaded")
            }
        }
    }
    private func dispatch(_ action: String, _ value: String) -> Snapshot? {
        guard !archiveBlocked else { return nil }
        let ptr = eventCrystal(action, value)
        let data = Data(bytes: ptr, count: strlen(ptr))
        let snap: Snapshot
        do { snap = try JSONDecoder().decode(Snapshot.self, from: data) } catch {
            fatalError("Could not decode the Crystal view tree: \(error)")
        }
        if action.hasPrefix("start") {
            guard snap.error != "Invalid archive" && snap.error != "Invalid event" else {
                blockArchive()
                return nil
            }
        } else if film == nil && !preview && !busy && snap.revision != revision {
            do {
                try saveRecords(snap.archive)
            } catch {
                _ = eventCrystal("rollback", "")
                showProblem("Could not save your changes. Check available storage and try again.")
                return nil
            }
        }
        revision = snap.revision
        return snap
    }

    @discardableResult
    func render(_ action: String = "", _ value: String = "", interactiveFinish: Bool = false) -> Bool {
        chromeGeneration &+= 1
        let size = frame.bounds.size
        guard size.width > 0 && size.height > 0 else { return false }
        let snap: Snapshot
        if let savedSnapshot {
            guard action == "save" else { return false }
            finishSavedCard()
            snap = savedSnapshot
            self.savedSnapshot = nil
        } else {
            guard let result = dispatch(action, value) else { return false }
            snap = result
        }
        S.appearance = flags & 4 != 0
        S.typeScale = flags & 2 != 0 ? 1.35 : preview ? 1 : nil
        if let mountedScale, mountedScale != S.scale {
            for root in roots.values { root.removeFromSuperview() }
            roots.removeAll()
            chrome?.removeFromSuperview()
            content = nil
            chrome = nil
            routeContainer = nil
            appearance = nil
            resetCrystal()
        }
        mountedScale = S.scale
        let previous = page
        let old = content
        let width = size.width / S.scale
        func mounted(_ shell: Bool) -> APSKPlatformView? {
            guard let pointer = mount(S.compact, width, shell) else {
                showProblem("Could not display this screen. Try again.") { [weak self] in self?.commit("", "") }
                return nil
            }
            return Unmanaged<APSKPlatformView>.fromOpaque(pointer).takeUnretainedValue()
        }
        func syncChrome() -> Bool {
            guard let shell = mounted(true) else { return false }
            if chrome !== shell {
                chrome?.removeFromSuperview()
                chrome = shell
                attach(shell)
                routeContainer = shell.findComponent("route")
            }
            #if os(iOS)
                if let tabs = shell.findComponent("tabs") as? NativeStack {
                    for child in tabs.arrangedSubviews.dropFirst() { child.isHidden = snap.page == "add" }
                }
            #endif
            return true
        }
        let signingIn = snap.page == "signin"
        let deferChrome = !preview && !busy && chrome != nil && previous == "list" && snap.page == "list"
            && (action == "filter" || action == "toggle")
        guard let next = mounted(false), signingIn || deferChrome || syncChrome() else { return false }
        problem?.removeFromSuperview()
        problem = nil
        if previous != snap.page || action.hasPrefix("start") { loadingGeneration &+= 1 }
        page = snap.page
        if let chrome { setVisible(chrome, !signingIn) }
        if deferChrome {
            // Let the grid settle before patching the sidebar or tabs.
            let generation = chromeGeneration
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) {
                guard self.chromeGeneration == generation else { return }
                _ = syncChrome()
            }
        }
        content = next
        if roots[page] !== next {
            roots[page]?.removeFromSuperview()
            roots[page] = next
        }
        setVisible(next, true)
        guard let parent = signingIn ? frame : routeContainer else { return false }
        if next.superview !== parent {
            if signingIn {
                attach(next)
            } else {
                // An inactive page's form constraints should not participate
                // in fitting every new card. Let the outlet size each root.
                layout()
                next.frame = parent.bounds
                next.translatesAutoresizingMaskIntoConstraints = true
                #if os(macOS)
                    next.autoresizingMask = [.width, .height]
                #else
                    next.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                #endif
                parent.addSubview(next)
            }
        }
        for (index, constraint) in edgeConstraints.enumerated() {
            constraint.constant = index.isMultiple(of: 2) ? top : -bottom
        }
        if appearance != S.dark {
            let switching = appearance != nil && !preview
            appearance = S.dark
            #if os(iOS)
                frame.overrideUserInterfaceStyle = S.dark ? .dark : .light
                frame.backgroundColor = S.color("bar")
                frame.componentLayer.backgroundColor = S.resolve("bar", dark: S.dark).cgColor
                for (route, root) in roots {
                    let role = route == "signin" || S.compact ? "canvas" : "sheet"
                    root.componentLayer.backgroundColor = S.resolve(role, dark: S.dark).cgColor
                }
                frame.refreshBrandColors()
            #else
                (frame as? BrandSurface)?.fill = "bar"
                applyAppearance(staged: switching)
            #endif
        }
        #if os(macOS)
            // Promote a cached route if navigation interrupts a palette change.
            if palettePending && next !== old { applyAppearance(staged: true) }
        #endif
        if next !== old || action == "theme" {
            next.componentLayer.backgroundColor = S.resolve(signingIn || S.compact ? "canvas" : "sheet", dark: S.dark).cgColor
        }
        if next === old && !preview && !action.isEmpty { return true }
        if preview || busy || action.isEmpty || action.hasPrefix("start") {
            if let old, next !== old { setVisible(old, false) }
            layout()
            if busy {
                #if os(macOS)
                    frame.displayIfNeeded()
                #else
                    frame.layer.displayIfNeeded()
                #endif
            }
            return true
        }
        guard let old, old !== next else { return true }
        next.componentLayer.removeAllAnimations()
        #if os(iOS)
            parent.bringSubviewToFront(next)
        #else
            old.componentLayer.zPosition = 0
            next.componentLayer.zPosition = 1
        #endif
        if next.bounds.isEmpty { layout() }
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
                interactive.install(in: parent, behind: old, sheet: change == .present) { [weak self] in
                    self?.render("cancel", interactiveFinish: true)
                }
            } else if page == "list" || page == "signin" || page == "confirm" {
                interactive.uninstall()
            }
        #endif
        if interactiveFinish {
            setVisible(old, false)
            #if os(iOS)
                old.transform = .identity
                old.alpha = 1
            #endif
            return true
        }
        change.run(from: old, to: next, source: action == "open" ? "open:" + value : nil) { [weak self, weak old] in
            if let old, self?.content !== old { self?.setVisible(old, false) }
        }
        return true
    }

    #if os(macOS)
        private var paletteGeneration: UInt64 = 0
        private var palettePending = false

        // Paint the active page and chrome before walking any cached route.
        // Give children explicit appearances first to isolate AppKit redraws.
        private func applyAppearance(staged: Bool) {
            paletteGeneration &+= 1
            let generation = paletteGeneration
            let look = NSAppearance(named: S.dark ? .darkAqua : .aqua)
            palettePending = staged
            frame.componentLayer.backgroundColor = S.color("bar").cgColor
            var pending = [NSView]()
            func collect(_ view: NSView) {
                // The outlet belongs to all routes. Finish it after the last root.
                if view === routeContainer { return }
                for child in view.subviews { collect(child) }
                pending.append(view)
            }
            func prepare(_ route: String, _ root: NSView) {
                root.componentLayer.backgroundColor = S.color(route == "signin" ? "canvas" : "sheet").cgColor
                collect(root)
            }
            func paint(_ view: NSView) {
                // The brand supplies both colors on the plain text canvas.
                if let notes = view as? NSTextView {
                    notes.usesAdaptiveColorMappingForDarkAppearance = false
                }
                view.appearance = look
                if let field = view as? BrandEditor, let notes = field.editor as? NSTextView {
                    notes.textColor = S.color("ink")
                    notes.insertionPointColor = S.color("link")
                }
                if view is BrandButton || view is BrandImage || view is BrandSwitch {
                    if let image = view as? BrandImage, image.wantsUpdateLayer {
                        image.updateLayer()
                    } else {
                        view.redrawComponent()
                    }
                    return
                }
                if let surface = view as? BrandSurface, surface.wantsUpdateLayer,
                   !surface.fill.isEmpty || !surface.line.isEmpty {
                    surface.updateLayer()
                }
            }
            prepare(page, content)
            if let chrome { collect(chrome) }
            var cached = roots.filter { $0.key != page }
            guard staged else {
                for (route, root) in cached { prepare(route, root) }
                for view in pending { paint(view) }
                if let routeContainer { paint(routeContainer) }
                paint(frame)
                return
            }
            // Schedule from the previous batch so a busy display cannot
            // deliver all the remaining work in a single catch-up pass.
            let interval = 0.018
            func schedule(_ turn: @escaping () -> Void) {
                DispatchQueue.main.asyncAfter(deadline: .now() + interval) {
                    guard self.paletteGeneration == generation else { return }
                    turn()
                }
            }
            func batch(_ start: Int) {
                var stop = start
                while stop < min(start + 8, pending.count) {
                    // Isolate text, scrolling and image updates from stack redraws.
                    let view = pending[stop]
                    let separate = view is NSScrollView || view is BrandEditor || view is BrandImage
                    if separate && stop > start { break }
                    paint(view)
                    stop += 1
                    if separate { break }
                }
                if stop < pending.count {
                    schedule { batch(stop) }
                } else if let (route, root) = cached.popFirst() {
                    schedule {
                        pending.removeAll(keepingCapacity: true)
                        prepare(route, root)
                        batch(0)
                    }
                } else {
                    schedule {
                        if let container = self.routeContainer { paint(container) }
                        schedule {
                            paint(self.frame)
                            self.palettePending = false
                        }
                    }
                }
            }
            batch(0)
        }
    #endif

    // AppKit invalidates every descendant's drawing and tracking state
    // when a hidden ancestor appears. Keep the laid-out layers resident.
    private func setVisible(_ view: APSKPlatformView, _ visible: Bool) {
        #if os(macOS)
            if !preview {
                let opacity: CGFloat = visible ? 1 : 0
                if view.alphaValue != opacity {
                    view.alphaValue = opacity
                    view.setAccessibilityHidden(!visible)
                }
                return
            }
        #endif
        if view.isHidden == visible { view.isHidden = !visible }
    }

    private func layout() {
        #if os(macOS)
            frame.layoutSubtreeIfNeeded()
        #else
            frame.layoutIfNeeded()
        #endif
    }

    private func attach(_ root: APSKPlatformView) {
        frame.addSubview(root)
        root.translatesAutoresizingMaskIntoConstraints = false
        let upper = root.topAnchor.constraint(equalTo: frame.topAnchor, constant: top)
        let lower = root.bottomAnchor.constraint(equalTo: frame.bottomAnchor, constant: -bottom)
        edgeConstraints.removeAll { !$0.isActive }
        edgeConstraints += [upper, lower]
        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: frame.leadingAnchor),
            root.trailingAnchor.constraint(equalTo: frame.trailingAnchor), upper, lower,
        ])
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
                window.contentMinSize = recording ? bounds.size : NSSize(width: 900, height: 640)
                window.contentView = root
                if recording {
                    window.isRestorable = false
                    NSLayoutConstraint.activate([
                        root.widthAnchor.constraint(equalToConstant: bounds.width),
                        root.heightAnchor.constraint(equalToConstant: bounds.height),
                    ])
                    window.setContentSize(bounds.size)
                }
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
