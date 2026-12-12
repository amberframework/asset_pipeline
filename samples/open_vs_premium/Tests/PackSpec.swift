@main
enum PackSpec {
    static func main() {
        var pack = Pack()
        precondition(pack.packed == [.map, .snack, .jacket] && pack.progress == 0.75)
        for item in Pack.Item.allCases { pack.set(item, packed: false) }
        pack.review()
        precondition(pack.progress == 0 && !pack.reviewing, "empty pack reached review")

        for missing in Pack.Item.allCases {
            for item in Pack.Item.allCases { pack.set(item, packed: item != missing) }
            pack.review()
            precondition(!pack.reviewing, "incomplete pack reached review")
            pack.set(missing, packed: true)
            pack.set(missing, packed: true)
            pack.review()
            precondition(pack.reviewing && pack.progress == 1, "full pack refused")
            pack.set(missing, packed: false)
            precondition(pack.complete, "review changed under the user")
            pack.edit()
            pack.set(missing, packed: false)
            precondition(!pack.reviewing && !pack.complete, "edit failed")
        }
        print("PASS empty, each of four single omissions, exact completion, duplicate check, review lock and edit")
    }
}
