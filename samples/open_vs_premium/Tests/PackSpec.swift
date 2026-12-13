import Foundation

@main
enum PackSpec {
    static func main() throws {
        try checkLaunchMode()
        var pack = Pack()
        precondition(pack.packed == [.map, .snack, .jacket] && pack.progress == 0.75)
        for item in Pack.Item.allCases { pack.set(item, packed: false) }
        pack.review()
        precondition(pack.progress == 0 && !pack.reviewing, "empty pack reached review")

        for missing in Pack.Item.allCases {
            for item in Pack.Item.allCases { pack.set(item, packed: item != missing) }
            precondition(pack.progress == 0.75 && !pack.packed.contains(missing))
            pack.review()
            precondition(!pack.reviewing, "incomplete pack reached review")
            pack.set(missing, packed: true)
            precondition(pack.complete && !pack.reviewing && pack.packed.contains(missing))
            pack.set(missing, packed: true)
            precondition(pack.complete && !pack.reviewing, "duplicate changed the checklist")
            pack.review()
            precondition(pack.reviewing && pack.progress == 1, "full pack refused")
            pack.set(missing, packed: false)
            precondition(pack.complete, "review changed under the user")
            pack.edit()
            precondition(!pack.reviewing && pack.complete, "edit lost packed items")
            pack.set(missing, packed: false)
            precondition(!pack.reviewing && !pack.packed.contains(missing) && !pack.complete, "edit failed")
        }
        print("PASS empty, each of four single omissions, exact completion, duplicate check, review lock and edit")
    }

    private static func checkLaunchMode() throws {
        let interactive = try LaunchMode(arguments: ["TrailPack"])
        precondition(interactive == .interactive)

        let capture = ["TrailPack", "--capture"]
        let folder = "Trail Pack screens"
        for path in ["x", folder] {
            let mode = try LaunchMode(arguments: capture + [path])
            precondition(mode == .capture(URL(fileURLWithPath: path)), "wrong capture directory")
        }

        for arguments in [capture, capture + [""], capture + [folder, "extra"]] {
            do {
                _ = try LaunchMode(arguments: arguments)
                preconditionFailure("accepted invalid capture arguments: \(arguments)")
            } catch let error as CocoaError {
                precondition(error.code == .fileWriteInvalidFileName, "wrong capture error: \(error)")
            }
        }
        print("PASS interactive launch, single-character and spaced paths, exact Cocoa error for missing, empty and extra arguments")
    }
}
