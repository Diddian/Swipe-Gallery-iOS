import Foundation

struct ReviewLedger: Codable {
    enum Action: String, Codable {
        case kept, queued, deleted, unavailable, returned, cropped

        var isReturnableDecision: Bool { self == .kept || self == .queued }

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

    struct DecisionGroup: Equatable, Codable {
        let id: UUID
        let count: Int
    }

    struct Entry: Identifiable, Codable, Equatable {
        var id = UUID()
        let assetID: String
        let date: Date
        let action: Action
        let thumbnail: Data?
        var group: DecisionGroup? = nil
    }

    private(set) var decisions: [String: Action] = [:]
    private(set) var ratings: [String: Int] = [:]
    private(set) var history: [Entry] = []

    private(set) var keptReviewResumeID: String? = nil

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
            // Photos import/deletion is not a local Return operation. A
            // Recently Deleted entry must not shadow a still-live decision.
            entry.action.isReturnableDecision && decisions[entry.assetID] == entry.action
        }
    }

    /// Only roll back a whole Best Shot decision if every item still has that exact decision event.
    func intactBestShotUndoIDs(for target: Entry) -> [String]? {
        guard let group = target.group, (2...13).contains(group.count) else { return nil }
        let groupEntries = history.filter { $0.group == group }
        guard groupEntries.count == group.count,
              groupEntries.first?.action == .kept,
              groupEntries.dropFirst().allSatisfy({ $0.action == .queued }),
              Set(groupEntries.map(\.assetID)).count == group.count,
              groupEntries.allSatisfy({ entry in
                  decisions[entry.assetID] == entry.action && history.last {
                      $0.assetID == entry.assetID && $0.action != .cropped
                  }?.id == entry.id
              }) else { return nil }
        return groupEntries.map(\.assetID)
    }

    /// A bookmark-only save cannot replace any newer on-disk review contents.
    func matchesReviewContent(_ other: Self) -> Bool {
        decisions == other.decisions && ratings == other.ratings && history == other.history
    }

    /// A UI bookmark only. Updating it cannot add a rating, decision or history entry.
    @discardableResult
    mutating func setKeptReviewResumeID(_ candidate: String?) -> Bool {
        let eligible = candidate.flatMap { decisions[$0] == .kept ? $0 : nil }
        guard keptReviewResumeID != eligible else { return false }
        keptReviewResumeID = eligible
        return true
    }

    mutating func record(_ action: Action, for id: String, thumbnail: Data? = nil, group: DecisionGroup? = nil) {
        switch action {
        case .kept, .queued:
            decisions[id] = action
        case .deleted, .unavailable, .returned:
            decisions.removeValue(forKey: id)
        case .cropped:
            break
        }
        if keptReviewResumeID == id, decisions[id] != .kept {
            keptReviewResumeID = nil
        }
        let preview = thumbnail ?? history.last { $0.assetID == id }?.thumbnail
        history.append(Entry(assetID: id, date: .now, action: action,
                             thumbnail: preview.flatMap { $0.count <= 10_000 ? $0 : nil },
                             group: group))
        if history.count > 32 { history.removeFirst(history.count - 32) }
    }

    mutating func recordBestShot(_ decision: BestShotDecision, resolvedIDs: [String],
                                 thumbnails: [String: Data]) -> Bool {
        guard decision.matches(resolvedIDs), decision.ids.allSatisfy({ decisions[$0] == nil }) else { return false }
        let group = DecisionGroup(id: UUID(), count: decision.ids.count)
        record(.kept, for: decision.keeperID, thumbnail: thumbnails[decision.keeperID], group: group)
        for id in decision.queueIDs { record(.queued, for: id, thumbnail: thumbnails[id], group: group) }
        return true
    }

    mutating func rate(_ id: String, stars: Int) {
        ratings[id] = (1...5).contains(stars) ? stars : nil
    }
}
