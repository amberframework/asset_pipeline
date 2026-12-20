#if os(macOS)
import AppKit
#else
import UIKit
#endif

@_silgen_name("paper_start") func startCrystal()
@_silgen_name("paper_event") func eventCrystal(_ action:UnsafePointer<CChar>,_ value:UnsafePointer<CChar>,_ w:Double,_ h:Double,_ top:Double,_ bottom:Double,_ flags:UInt8)->UnsafePointer<CChar>

struct Snapshot:Decodable {
    let root:PaperNode
    let page,archive,error:String
    let revision:UInt64
    let palette:[String:String]
    let motion:[String:Double]
}

@MainActor final class Host {
    let style = PaperStyle()
    var content:PaperView!
    let frame:PaperBase
    var page = ""
    var revision:UInt64 = 0
    var top:CGFloat = 0,bottom:CGFloat = 0
    var flags:UInt8 = 0
    var preview = false, busy = false
    let environment = ProcessInfo.processInfo.environment
    var target:URL? {
        guard let directory = environment["PET_CAPTURE"] else { return nil }
        #if os(macOS)
        return URL(fileURLWithPath:directory)
        #else
        return FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0]
        #endif
    }
    var disk:URL {
        FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0].appendingPathComponent("PetTracker/records.json")
    }
    init(_ frame:PaperBase) {
        self.frame = frame
        #if os(iOS)
        flags = 1
        style.reduced = UIAccessibility.isReduceMotionEnabled
        #else
        style.reduced = target == nil && NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        #endif
        style.event = { [weak self] key,value in self?.send(key,value) }
    }
    var film:Film?
    func start() {
        if let path = environment["PET_FILM"] {
            #if os(macOS)
            let directory = URL(fileURLWithPath:path)
            frame.wantsLayer = true
            #else
            let directory = FileManager.default.urls(for:.documentDirectory,in:.userDomainMask)[0]
            #endif
            flags &= 1
            render("start07a")
            do {film = try Film(self,folder:directory)}
            catch {NSLog("Could not initialize recorder %@",error.localizedDescription)}
            return
        }

        preview = target != nil
        if preview {
            do {try captures()} catch { write("failure.txt","\(error)") }
            return
        }
        let archive = (try? String(contentsOf:disk,encoding:.utf8)) ?? ""
        let chapter = environment["PET_CHAPTER"] ?? "07a"
        render("start"+chapter,archive)
    }
    var inFlight = false
    func submit(_ action:String,completion:@escaping ()->Void) {
        guard !inFlight,let button = content.find("button",action:action) else { completion();return }
        inFlight = true
        let press = style.duration("press")
        button.highlight(true)
        DispatchQueue.main.asyncAfter(deadline:.now()+press) {
            button.highlight(false)
            button.phase = "busy"
            button.refresh(self.style.duration("fast"))
            button.indicator()
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+press+style.timing["busy",default:0]) {
            let success = self.checkSubmission(action)
            button.phase = success ? "success" : "error"
            button.backing.sublayers?.filter{$0.name == "phase"}.forEach{$0.removeFromSuperlayer()}
            button.refresh(self.style.duration("fast"))
            button.indicator()
            let duration = success ? self.style.timing["success",default:0] : self.style.duration("smooth")
            DispatchQueue.main.asyncAfter(deadline:.now()+duration) {
                self.inFlight = false
                completion()
            }
        }
    }

    func checkSubmission(_ action:String) -> Bool {
        let result = eventCrystal("validate",action,frame.bounds.width,frame.bounds.height,top,bottom,flags)
        return String(cString:result) == "valid"
    }
    func send(_ action:String,_ value:String = "") {
        guard !busy && !inFlight else {return}
        if action == "save" || action == "signin" {
            submit(action) { self.commit(action,value) }
        } else {
            commit(action,value)
        }
    }
    func commit(_ action:String,_ value:String) {
        render(action,value)

        if page == "loading" {
            DispatchQueue.main.asyncAfter(deadline:.now()+1.25) { self.render("loaded") }
        }
    }
    func render(_ action:String = "",_ value:String = "") {
        let size = frame.bounds.size
        guard size.width > 0 && size.height > 0 else {return}
        let ptr = eventCrystal(action,value,size.width,size.height,top,bottom,flags)
        let data = Data(bytes:ptr,count:strlen(ptr))
        let snap:Snapshot
        do { snap = try JSONDecoder().decode(Snapshot.self,from:data) }
        catch { fatalError("Could not decode the Crystal view tree: \(error)") }
        if film == nil && !preview && snap.revision != revision {
            do {
                try FileManager.default.createDirectory(at:disk.deletingLastPathComponent(),withIntermediateDirectories:true)
                try snap.archive.write(to:disk,atomically:true,encoding:.utf8)
            } catch { NSLog("Unable to save foster records: %@",error.localizedDescription) }
        }
        revision = snap.revision
        if ["email","password","name","notes"].contains(action) { return }
        style.configure(snap.palette)
        style.dark = flags & 4 != 0
        style.timing = snap.motion
        style.scale = flags & 2 == 0 ? 1 : 1.35
        let next = PaperView(snap.root,style)
        let old = content
        content = next
        let previous = page
        page = snap.page
        if action == "search",let fresh = next.find("list"),let prior = old?.find("list") {
            for view in prior.subviews where view !== prior.find("search") && !view.subviews.contains(where:{($0 as? PaperView)?.item.kind == "search"}) { view.removeFromSuperview() }
            for view in fresh.subviews where view !== fresh.find("search") && !view.subviews.contains(where:{($0 as? PaperView)?.item.kind == "search"}) { prior.addSubview(view) }
            content = old
            return
        }
        frame.addSubview(next)
        guard let old else {return}
        guard !preview && !action.isEmpty && !action.hasPrefix("start") else {old.removeFromSuperview();return}
        let change:PaperView.Change
        switch (previous,page) {
        case ("signin","loading"): change = .reveal
        case ("loading","list"): change = .resolve
        case ("list","edit"): change = .push("open:"+value)
        case ("edit","list"): change = .pop
        case ("list","add"): change = .present
        case ("add","list"): change = .dismiss
        default:
            if action == "theme" {change = .theme}
            else if action == "filter" {change = .filter}
            else {change = .control}
        }
        next.transition(from:old,change:change)

    }
    func write(_ filename:String,_ text:String) {
        guard let target else {return}
        do { try Data(text.utf8).write(to:target.appendingPathComponent(filename)) } catch { NSLog("Could not write report %@",error.localizedDescription) }
    }
}

#if os(macOS)
@main @MainActor final class PetApp:NSObject,NSApplicationDelegate,NSWindowDelegate {
    var window:NSWindow!
    var host:Host!
    static func main() {
        startCrystal()
        let delegate = PetApp()
        let app = NSApplication.shared
        if ProcessInfo.processInfo.environment["PET_CAPTURE"] != nil {
            delegate.setup()
            return
        }
        app.delegate = delegate
        app.setActivationPolicy(.regular)
        withExtendedLifetime(delegate) {app.run()}
    }
    func applicationDidFinishLaunching(_ notification: Notification) {setup()}
    func setup() {
        let bounds = NSRect(x:0,y:0,width:1280,height:820)
        let root = FlippedPaperDocument(frame:bounds)
        host = Host(root)
        if host.target == nil {
            window = NSWindow(contentRect:bounds,styleMask:[.titled,.closable,.miniaturizable,.resizable,.fullSizeContentView],backing:.buffered,defer:false)
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.title = "Pet Tracker"
            window.contentMinSize = NSSize(width:900,height:640)
            window.contentView = root
            window.delegate = self
            window.center()
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps:true)
            if root.effectiveAppearance.bestMatch(from:[.darkAqua,.aqua]) == .darkAqua {host.flags |= 4}
        }
        host.start()
    }
    func windowDidResize(_ notification:Notification){ if host?.content != nil {host.render()} }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool {true}
}
#else
@main @MainActor final class PetApp:UIResponder,UIApplicationDelegate {
    var window:UIWindow?
    func application(_ app:UIApplication,didFinishLaunchingWithOptions options:[UIApplication.LaunchOptionsKey:Any]? = nil)->Bool {
        startCrystal()
        let window = UIWindow(frame:UIScreen.main.bounds)
        window.rootViewController = Controller()
        window.makeKeyAndVisible()
        self.window = window
        return true
    }
}
final class Controller:UIViewController {
    var host:Host!
    override func viewDidAppear(_ animated:Bool) {
        super.viewDidAppear(animated)
        guard host == nil else {return}
        let root = UIView(frame:view.bounds)
        view.addSubview(root)
        host = Host(root)
        host.top = view.safeAreaInsets.top
        host.bottom = view.safeAreaInsets.bottom
        if traitCollection.userInterfaceStyle == .dark {host.flags |= 4}
        host.start()
    }
    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard let host,!host.preview,host.frame.frame != view.bounds else {return}
        host.frame.frame = view.bounds
        host.top = view.safeAreaInsets.top
        host.bottom = view.safeAreaInsets.bottom
        host.render()
    }
}
#endif
