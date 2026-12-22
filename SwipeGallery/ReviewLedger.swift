import Foundation

struct ReviewLedger: Codable {
    enum Action: String, Codable {
        case kept, queued, deleted, unavailable, returned, cropped

        var label: String {
            switch self {
            case .kept: "Kept"
            case .queued: "Queued for deletion"
            case .deleted: "Moved to Recently Deleted"
            case .unavailable: "No longer in the accessible library"
            case .returned: "Returned to review"
            case .cropped: "Cropped"
            }
        }
    }

    struct Entry: Identifiable, Codable {
        var id = UUID()
        let assetID: String
        let date: Date
        let action: Action
        let thumbnail: Data?
    }

    private(set) var decisions: [String: Action] = [:]
    private(set) var ratings: [String: Int] = [:]
    private(set) var history: [Entry] = []

    var pending: [String] {
        decisions.compactMap { $0.value == .queued ? $0.key : nil }
    }

    var hasKept: Bool { decisions.values.contains(.kept) }

    var keptIDs: [String] {
        decisions.compactMap { $0.value == .kept ? $0.key : nil }.sorted()
    }

    func canAdvanceKeptWithoutWrite(_ action: Action, for id: String) -> Bool {
        action == .kept && decisions[id] == .kept
    }

    var undoTarget: Entry? {
        history.reversed().first { entry in
            entry.action == .deleted
                || ((entry.action == .kept || entry.action == .queued) && decisions[entry.assetID] == entry.action)
        }
    }

    mutating func record(_ action: Action, for id: String, thumbnail: Data? = nil) {
        switch action {
        case .kept, .queued:
            decisions[id] = action
        case .deleted, .unavailable, .returned:
            decisions.removeValue(forKey: id)
        case .cropped:
            break
        }
        let preview = thumbnail ?? history.last { $0.assetID == id }?.thumbnail
        history.append(Entry(assetID: id, date: .now, action: action,
                             thumbnail: preview.flatMap { $0.count <= 10_000 ? $0 : nil }))
        if history.count > 32 { history.removeFirst(history.count - 32) }
    }

    mutating func rate(_ id: String, stars: Int) {
        ratings[id] = (1...5).contains(stars) ? stars : nil
    }
}
