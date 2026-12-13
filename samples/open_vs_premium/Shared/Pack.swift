struct Pack: Equatable {
    enum Item: Int, CaseIterable, Identifiable {
        case map, jacket, snack, water

        var id: Int { rawValue }

        var title: String {
            switch self {
            case .map: "Trail map"
            case .jacket: "Rain jacket"
            case .snack: "Trail mix"
            case .water: "Water bottle"
            }
        }

        var symbol: String {
            switch self {
            case .map: "map"
            case .jacket: "cloud.rain"
            case .snack: "leaf"
            case .water: "drop"
            }
        }
    }

    static let destination = "Pine Ridge"
    private(set) var packed: Set<Item> = [.map, .jacket, .snack]
    private(set) var reviewing = false
    var complete: Bool { packed.count == Item.allCases.count }
    var progress: Double { Double(packed.count) / Double(Item.allCases.count) }

    mutating func set(_ item: Item, packed selected: Bool) {
        guard !reviewing else { return }
        if selected {
            packed.insert(item)
        } else {
            packed.remove(item)
        }
    }

    mutating func review() {
        guard complete else { return }
        reviewing = true
    }

    mutating func edit() {
        reviewing = false
    }
}
