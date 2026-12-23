import AppKit

// Four process launches share an isolated home under the job temporary folder.
// An in-memory host is sufficient. Skip the check unless Application Support
// is inside that home. Read only the records written by this probe.
@MainActor @main struct Relaunch {
    struct Item: Decodable {
        let id: UInt32
        let name, species, notes: String
        let group: UInt8
        let adopted: Bool
    }
    static func main() {
        do { try launch() } catch {
            print("Unable to check records: \(error.localizedDescription)")
            exit(1)
        }
    }
    static func launch() throws {
        let step = CommandLine.arguments[1]
        if step == "route" || step == "shell", let home = getenv("PET_TEST_HOME") {
            setenv("PET_CAPTURE", String(cString: home) + "/" + step, 1)
        }
        if CommandLine.arguments[1] == "loading" { setenv("PET_CHAPTER", "07b", 1) }
        startCrystal(receive)
        let frame = BrandSurface()
        frame.frame = CGRect(x: 0, y: 0, width: 1280, height: 820)
        let host = Host(frame)
        Host.active = host
        guard let temp = ProcessInfo.processInfo.environment["PET_TEST_HOME"],
            host.disk.resolvingSymlinksInPath().path.hasPrefix(
                URL(fileURLWithPath: temp).resolvingSymlinksInPath().path + "/")
        else {
            print("No isolated home. No application data touched.")
            exit(2)
        }
        func verify(_ condition: Bool, _ text: String) {
            if !condition {
                print("FAIL " + text)
                exit(1)
            }
            print("pass " + text)
        }
        func records() throws -> [Item] {
            try JSONDecoder().decode([Item].self, from: Data(contentsOf: host.disk))
        }
        func waitUntil(_ ready: () -> Bool) {
            let deadline = Date().addingTimeInterval(4)
            while !ready() && Date() < deadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.001))
            }
        }
        if step == "route" || step == "shell", let target = host.target {
            try FileManager.default.createDirectory(at: target, withIntermediateDirectories: false)
            let mount = host.mount
            var chapter = 0
            host.mount = { compact, width, shell in
                if !shell { chapter += 1 }
                if chapter == 2 && shell == (step == "shell") { return nil }
                return mount(compact, width, shell)
            }
            host.start()
            let files = try FileManager.default.contentsOfDirectory(atPath: target.path)
            verify(chapter == 2 && files.sorted() == ["03-list-mac.png", "failure.txt"],
                "Refused \(step) stops after the first image, before the next image or report")
            let reason = try String(contentsOf: target.appendingPathComponent("failure.txt"), encoding: .utf8)
            verify(reason == "Could not render 06-full-form", "Capture names the refused chapter")
            return
        }
        if step == "mount" {
            let mount = host.mount
            host.mount = { _, _, _ in nil }
            host.render("start07a")
            let message = "Could not display this screen. Try again."
            verify((frame.findComponent("problem") as? NSTextField)?.stringValue == message, "Rejected first mount reports the exact error")
            host.mount = mount
            (frame.findComponent("retry") as? BrandButton)?.fire()
            let first = host.content
            verify(first != nil && host.page == "signin" && frame.findComponent("problem") == nil, "Next mount succeeds")
            host.mount = { compact, width, shell in shell ? nil : mount(compact, width, shell) }
            host.render("signin")
            verify(host.content === first && host.page == "signin", "Rejected shell preserves the previous screen")
            verify((frame.findComponent("problem") as? NSTextField)?.stringValue == message, "Shell refusal is visible")
            host.mount = mount
            (frame.findComponent("retry") as? BrandButton)?.fire()
            verify(host.page == "loading" && frame.findComponent("problem") == nil, "Shell retry displays the pending route")
            RunLoop.main.run(until: Date().addingTimeInterval(1.5))
            verify(host.page == "list", "A retried sign-in mount completes loading")
            return
        }
        let files = FileManager.default
        let directory = host.disk.deletingLastPathComponent()
        func problem() -> String? { (frame.findComponent("problem") as? NSTextField)?.stringValue }
        if CommandLine.arguments[1] == "read" {
            try files.createDirectory(at: directory, withIntermediateDirectories: true)
            for bytes in [Data(), Data([0xff]), Data("[".utf8), Data("[]\0bad".utf8)] {
                try bytes.write(to: host.disk)
                host.start()
                verify(problem() == "Could not read your records. Restore the file and try again.", "Unreadable archive is visible")
                host.send("signin")
                host.render("loaded")
                host.render("add")
                host.render("name", "Scout")
                host.render("save")
                let unchanged = try Data(contentsOf: host.disk)
                verify(unchanged == bytes && host.revision == 0, "Damaged archive stays byte-for-byte intact")
            }
            try files.removeItem(at: host.disk)
            try files.createDirectory(at: host.disk, withIntermediateDirectories: false)
            host.start()
            verify(problem() == "Could not read your records. Restore the file and try again.", "Disk read error blocks writes")
            try files.removeItem(at: host.disk)
            try Data("[]".utf8).write(to: host.disk)
            (frame.findComponent("retry") as? BrandButton)?.fire()
            verify(host.page == "signin" && problem() == nil, "Explicit retry reads the repaired archive")
            host.render("signin")
            host.render("loaded")
            verify(host.content.findComponent("open:1") == nil, "An empty saved list stays empty")
            try files.removeItem(at: host.disk)
            return
        }
        host.start()
        if CommandLine.arguments[1] == "loading" {
            verify(host.page == "loading", "Direct 07b launch starts loading")
            RunLoop.main.run(until: Date().addingTimeInterval(1.1))
            verify(host.page == "loading", "Direct launch waits for the loading deadline")
            RunLoop.main.run(until: Date().addingTimeInterval(0.4))
            verify(host.page == "list" && host.content.findComponent("open:1") != nil, "Direct launch completes after 1.25 seconds")
            host.preview = true
            host.render("start07b")
            RunLoop.main.run(until: Date().addingTimeInterval(1.5))
            verify(host.page == "loading", "Checkpoint stays on 07b through the same deadline")
            return
        }
        verify(host.page == "signin", "Local sign-in required on launch")
        host.render("signin")
        verify(host.page == "loading", "Valid account starts load")
        host.render("loaded")
        verify(host.page == "list", "List ready")
        switch CommandLine.arguments[1] {
        case "failure":
            try files.createDirectory(at: host.disk, withIntermediateDirectories: true)
            host.render("add")
            host.render("name", "  Scout  ")
            host.render("notes", "Keep my draft")
            host.send("save")
            waitUntil { !host.inFlight }
            verify(host.page == "add" && host.revision == 0, "Failed rename keeps the editor and revision")
            verify(problem() == "Could not save your changes. Check available storage and try again.", "Exact save error is visible")
            let name = host.content.findComponent("name") as? BrandEditor
            let notes = host.content.findComponent("notes") as? BrandEditor
            verify((name?.editor as? NSTextField)?.stringValue == "  Scout  " &&
                (notes?.editor as? NSTextView)?.string == "Keep my draft", "Failed save preserves untrimmed input")
            try files.removeItem(at: host.disk)
            host.send("save")
            waitUntil { !host.inFlight }
            let saved = try records()
            verify(host.page == "list" && host.revision == 1 && problem() == nil, "Retry acknowledges one revision")
            verify(saved.count == 3 && saved.last?.name == "Scout", "Retry saves one copy")
        case "recovered":
            let saved = try records()
            verify(host.content.findComponent("open:3") != nil && saved.last?.notes == "Keep my draft", "Retried save survives restart")
            try files.removeItem(at: host.disk)
        case "write":
            verify(!FileManager.default.fileExists(atPath: host.disk.path), "Fresh profile has no file")
            let originalList = host.content
            func settleChrome() {
                RunLoop.main.run(until: Date().addingTimeInterval(0.08))
            }
            guard let sideAll = host.chrome?.findComponent("filter:0") as? BrandButton,
                  let sideAdopted = host.chrome?.findComponent("filter:2") as? BrandButton,
                  let segments = host.content.findComponent("filter"),
                  let all = segments.findComponent("segment:0") as? BrandButton,
                  let adopted = segments.findComponent("segment:2") as? BrandButton,
                  let selection = segments.findComponent("selection") else {
                verify(false, "Missing mounted filter controls")
                return
            }
            verify(all.chosen && !adopted.chosen, "All starts selected")
            verify(sideAll.chosen && !sideAdopted.chosen && host.content.findComponent("open:1") != nil,
                "The sidebar and list start with all pets")
            host.render("filter", "2")
            frame.layoutSubtreeIfNeeded()
            verify(host.content.findComponent("filter") === segments && !all.chosen && adopted.chosen,
                "The last filter reuses the same buttons and transfers selection")
            verify(host.content.findComponent("open:1") == nil && sideAll.chosen && !sideAdopted.chosen,
                "Filtering removes Mochi before the sidebar changes")
            func waitForSidebar(_ button: BrandButton, status: BrandButton? = nil, _ ready: () -> Bool) {
                waitUntil(ready)
                if !ready() {
                    verify(false, "Sidebar timeout, badge=\(button.badge), caption=\(status?.caption ?? button.caption), chosen=\(button.chosen)")
                }
            }
            waitForSidebar(sideAdopted) { sideAdopted.chosen }
            settleChrome()
            verify(adopted.chosen && sideAdopted.chosen && !sideAll.chosen,
                "The sidebar catches up with the adopted list")
            let center = adopted.convert(adopted.bounds, to: selection.superview).midX
            verify(abs(selection.frame.midX - center) < 0.5, "Indicator lands on the selected button")
            host.render("filter", "3")
            host.render("filter")
            verify(!all.chosen && adopted.chosen, "Missing and out-of-range indices preserve selection")
            host.render("filter", "1")
            // Observe the main queue between the two sidebar deadlines.
            var keptSelection = false
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { keptSelection = sideAdopted.chosen }
            host.render("filter", "0")
            verify(sideAdopted.chosen && all.chosen, "The newest filter updates only the list on input")
            waitForSidebar(sideAll) { sideAll.chosen }
            settleChrome()
            verify(keptSelection && sideAll.chosen, "Only the latest filter can sync the sidebar")
            verify(all.chosen && !adopted.chosen, "The first filter reclaims the same indicator")
            host.preview = true
            host.render("filter", "1")
            verify((host.chrome?.findComponent("filter:1") as? BrandButton)?.chosen == true,
                "Preview updates the sidebar immediately")
            host.preview = false
            host.busy = true
            host.render("filter", "2")
            verify(sideAdopted.chosen && adopted.chosen, "Route preparation renders both selections together")
            host.busy = false
            host.render("filter", "0")
            host.render("add")
            verify(sideAll.chosen, "Navigation synchronizes the sidebar immediately")
            verify(!host.validateSubmission("save"), "Missing name cannot prepare a list insertion")
            host.render("save")
            verify(
                !FileManager.default.fileExists(atPath: host.disk.path), "Missing name made no disk change")
            host.render("name", "Pip")
            host.render("species", "Rabbit")
            host.render("group", "2")
            host.render("notes", "Indoor pen")
            verify(originalList?.findComponent("open:3") == nil, "The live draft has no card")
            verify(host.validateSubmission("save"), "A valid save starts the success state")
            verify(host.revision == 0 && originalList?.findComponent("open:3") == nil, "Validation is read-only")
            verify(all.caption == "All pets (2)", "Validation left the list totals unchanged")
            host.prepareCounts()
            verify(all.caption == "All pets (3)" && host.revision == 0, "Totals fit before card construction")
            host.prepareSavedCard()
            verify(host.revision == 0 && originalList?.findComponent("open:3") == nil, "Preparation is detached")
            host.saveDraft()
            verify(host.page == "add" && host.revision == 1, "Commit precedes dismissal")
            verify(originalList?.findComponent("open:3") == nil, "Persistence leaves layout for the next turn")
            host.saveDraft()
            verify(host.revision == 1, "Repeated persistence does not duplicate the draft")
            host.fitSavedCard()
            let inserted = originalList?.findComponent("open:3")
            verify(inserted != nil && host.page == "add", "The prepared card fits behind the form")
            verify(inserted?.translatesAutoresizingMaskIntoConstraints == true, "The occupied slot supplies the first frame")
            verify(inserted?.findComponent("edit:3") == nil, "Fitting leaves the final actions for a separate layout")
            host.finishSavedCard()
            verify(inserted?.findComponent("edit:3") != nil, "The same cell receives its actions before dismissal")
            verify(inserted?.translatesAutoresizingMaskIntoConstraints == false, "The next turn connects row constraints")
            host.render()
            verify(host.page == "add", "Resize preserves the pending dismissal")
            host.render("save")
            verify(host.revision == 1 && host.page == "list" && inserted === host.content.findComponent("open:3"),
                "Dismissal reuses the prepared card without a second commit")
            let items = try records()
            verify(
                items.count == 3 && items.last?.name == "Pip" && items.last?.species == "Rabbit",
                "Commit created the new record")
            let status = host.content.findComponent("toggle:3") as? BrandButton
            verify(status?.caption == "Looking for a home" && sideAdopted.badge == "1",
                "Pip starts out looking for a home")
            host.render("toggle", "3")
            verify(status?.caption == "Adopted" && adopted.caption == "Adopted (2)" && sideAdopted.badge == "1",
                "Toggling Pip updates the card and list count before the sidebar badge")
            waitForSidebar(sideAdopted, status: status) { sideAdopted.badge == "2" }
            settleChrome()
            verify(sideAdopted.badge == "2" && status?.caption == "Adopted",
                "The sidebar catches up with Pip's adoption")
            host.render("toggle", "3")
            host.render("signout")
            settleChrome()
            verify(host.page == "signin" && sideAdopted.badge == "2",
                "Sign-out cancels the pending update to the hidden sidebar")
        case "edit":
            verify(host.content.findComponent("open:3") != nil, "New record survived restart")
            let sidebar = host.chrome?.findComponent("sidebar")
            let list = host.content
            let pip = list?.findComponent("open:3")
            let search = list?.findComponent("search")
            host.render("search", "pip")
            verify(host.content === list, "Search patches the mounted list")
            verify(pip != nil && pip === host.content.findComponent("open:3"), "Pip survives a move to first place")
            verify(search != nil && search === host.content.findComponent("search"), "Search keeps its editor")
            host.render("filter", "3")
            verify(pip === host.content.findComponent("open:3"), "Invalid filter preserves the matching card")
            verify(
                host.content.findComponent("open:3") != nil && host.content.findComponent("open:1") == nil,
                "Search matches Pip alone")
            host.render("open", "3")
            verify(sidebar != nil && sidebar === host.chrome?.findComponent("sidebar"), "Sidebar remains mounted on edit")
            let edit = host.content
            let name = edit?.findComponent("name")
            let notes = (edit?.findComponent("notes") as? BrandEditor)?.editor as? NSTextView
            let initialText = notes?.string
            let selection = notes?.selectedRange()
            host.render("adopt")
            verify(name != nil && name === host.content.findComponent("name"), "Adopt preserves the name editor")
            verify(try records().last?.adopted == false, "Adoption remains a draft before save")
            host.render("back")
            verify(sidebar === host.chrome?.findComponent("sidebar"), "Sidebar remains mounted after return")
            verify(host.content === list && pip === host.content.findComponent("open:3"), "Back restores the original list and record")
            host.render("open", "3")
            verify(host.content === edit && name === host.content.findComponent("name"), "Reopening reuses the mounted edit route")
            func dark(_ view: NSView?) -> Bool {
                view?.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            }
            guard let chrome = host.chrome, let container = chrome.findComponent("route"),
                  edit?.superview === container, list?.superview === container else {
                verify(false, "Missing cached route container")
                return
            }
            let routes = frame.subviews.filter { $0 !== chrome } + container.subviews
            func painted(_ view: NSView, _ look: NSAppearance.Name) -> Bool {
                guard view.appearance?.name == look else { return false }
                // AppKit can replace private text layout views after painting.
                if view is NSTextField || view is NSTextView { return true }
                return view.subviews.allSatisfy { painted($0, look) }
            }
            func waitForPalette(_ look: NSAppearance.Name, from previous: NSAppearance.Name) {
                waitUntil { chrome.appearance?.name == look }
                verify(chrome.appearance?.name == look && container.appearance?.name == previous
                    && frame.appearance?.name == previous,
                    "The route container and frame keep their palette while chrome changes")
                waitUntil { routes.allSatisfy { $0.appearance?.name == look } || container.appearance?.name != previous }
                verify(routes.allSatisfy { painted($0, look) } && chrome.appearance?.name == look
                    && container.appearance?.name == previous && frame.appearance?.name == previous,
                    "All cached trees and chrome paint before the route container")
                waitUntil { container.appearance?.name == look }
                verify(routes.allSatisfy { $0.appearance?.name == look }
                    && container.appearance?.name == look && frame.appearance?.name == previous,
                    "The route container paints before the frame")
                waitUntil { frame.appearance?.name == look }
            }
            verify(!dark(frame) && !dark(search) && !dark(name) && container.appearance?.name == .aqua,
                "Active and cached editors and their container start light")
            let cachedColor = list?.componentLayer.backgroundColor
            host.send("theme")
            verify(host.content === edit && list?.componentLayer.backgroundColor == cachedColor,
                "A palette switch leaves the cached list untouched on the input turn")
            let deadline = Date().addingTimeInterval(1)
            while !dark(name) && Date() < deadline {
                RunLoop.main.run(until: Date().addingTimeInterval(0.005))
            }
            verify(dark(name) && !dark(search) && list?.componentLayer.backgroundColor == cachedColor,
                "The visible form changes before the cached list")
            waitForPalette(.darkAqua, from: .aqua)
            verify(dark(frame) && dark(search) && dark(name), "The frame and both routes adopt the dark palette")
            func hasInk(_ night: Bool) -> Bool {
                guard let notes else { return false }
                return notes.textColor?.usingColorSpace(.sRGB) == ComponentStyle.resolve("ink", dark: night).usingColorSpace(.sRGB)
                    && notes.insertionPointColor.usingColorSpace(.sRGB) == ComponentStyle.resolve("link", dark: night).usingColorSpace(.sRGB)
                    && notes.string == initialText && notes.selectedRange() == selection
            }
            verify(hasInk(true), "Notes and caret use the dark colors without changing text or selection")
            verify(painted(frame, .darkAqua), "The frame, chrome and every route explicitly use dark mode")
            host.send("theme")
            host.send("theme")
            host.send("theme")
            waitForPalette(.aqua, from: .darkAqua)
            verify(!dark(frame) && !dark(search) && !dark(name), "Only the last appearance change survives")
            verify(hasInk(false), "Light mode restores both editor colors without moving the selection")
            verify(painted(frame, .aqua), "The final switch restores light mode throughout the tree")
            host.preview = true
            host.send("theme")
            verify(painted(frame, .darkAqua) && hasInk(true), "Preview paints all routes and notes synchronously")
            host.send("theme")
            host.preview = false
            host.render("adopt")
            host.render("name", "Pippin")
            host.render("save")
            let pet = try records().last
            verify(
                pet?.adopted == true && pet?.name == "Pippin" && pet?.id == 3,
                "Save keeps the adopted pet's ID")
        case "remove":
            host.render("filter", "2")
            verify(
                host.content.findComponent("open:3") != nil && host.content.findComponent("open:1") == nil,
                "Adopted filter survived new launch with edited data")
            let pet = try records().last
            verify(
                pet?.group == 2 && pet?.notes == "Indoor pen" && pet?.name == "Pippin",
                "Relaunch kept group, notes and changed name")
            host.render("open", "3")
            host.render("remove")
            host.render("cancel")
            verify(try records().count == 3, "Cancel preserved all records")
            host.render("remove")
            host.render("confirm")
            verify(try records().map(\.id) == [1, 2], "Confirmation removed only Pippin")
        case "verify":
            verify(
                host.content.findComponent("open:3") == nil && host.content.findComponent("open:2") != nil,
                "Deletion survived a fourth launch")
            let files = try FileManager.default.contentsOfDirectory(
                atPath: host.disk.deletingLastPathComponent().path)
            verify(files == ["records.json"], "A successful replacement leaves no staging files")
            host.render("signout")
            guard let button = host.content.findComponent("signin") as? BrandButton else {
                verify(false, "Missing sign-in button")
                return
            }
            verify(!host.inFlight && button.phase.isEmpty, "The sign-in button starts idle")
            button.submit({ true }) {}
            host.submit("signin") { verify(false, "A refused press cannot commit") }
            verify(!host.inFlight && button.phase == "press", "A busy button cannot claim a second submission")
            button.cancelSubmission()
            verify(!host.inFlight && button.phase.isEmpty, "Canceling the original press leaves the host idle")
            host.commit("signin", "")
            verify(host.page == "loading", "The first load is pending")
            RunLoop.main.run(until: Date().addingTimeInterval(0.6))
            host.render("loaded")
            host.render("signout")
            verify(host.page == "signin", "Leaving the first load returns to sign-in")
            host.commit("signin", "")
            RunLoop.main.run(until: Date().addingTimeInterval(0.9))
            verify(host.page == "loading", "The older timer cannot finish a newer load")
            host.send("theme")
            verify(host.page == "loading", "Changing appearance preserves the pending load")
            RunLoop.main.run(until: Date().addingTimeInterval(0.6))
            verify(host.page == "list", "The original deadline survives an in-page action")
            waitUntil { frame.appearance?.name == .darkAqua }
            let search = host.content.findComponent("search") as? BrandEditor
            verify(search?.appearance?.name == .darkAqua, "The editor uses the dark palette before a scale change")
            let sidebar = host.chrome
            host.render("filter", "2")
            verify((sidebar?.findComponent("filter:0") as? BrandButton)?.chosen == true,
                "The original sidebar has a pending selection before rescaling")
            host.flags ^= 2
            host.render()
            verify(host.chrome !== sidebar && (host.chrome?.findComponent("filter:2") as? BrandButton)?.chosen == true,
                "A scale change mounts the current selection immediately")
            let replacement = host.content.findComponent("search") as? BrandEditor
            verify(replacement !== search && replacement?.appearance?.name == .darkAqua,
                   "A scale change reapplies the dark palette to the new editor")
        default:
            exit(2)
        }
    }
}
