import Foundation

struct SwipeTourProgress {
    static let persistenceKey = "SwipeGallery.didFinishGestureTour.v1"
    private(set) var hasQueued = false
    private(set) var hasKept = false

    static func shouldPresent(hasFinished: Bool) -> Bool { !hasFinished }
    var isComplete: Bool { hasQueued && hasKept }

    mutating func record(_ direction: ReviewSwipePolicy.Direction) {
        switch direction {
        case .left: hasQueued = true
        case .right: hasKept = true
        }
    }
}

struct QueueDeletionReceipt: Equatable, Identifiable {
    let id = UUID()
    let count: Int

    private init(count: Int) { self.count = count }

    static func cleared(requested: Int, photosConfirmed: Bool, journalSaved: Bool,
                        remaining: Int) -> Self? {
        guard requested > 0, photosConfirmed, journalSaved, remaining == 0 else { return nil }
        return Self(count: requested)
    }
}

/// A second pass holds only positions in an ephemeral, already-filtered snapshot.
/// Advancing, replacing stale display data or leaving does not touch the ledger.
struct KeptReviewPass<Item> {
    private var items: [Item]
    private(set) var position = 0

    init(_ items: [Item]) { self.items = items }

    var count: Int { items.count }
    var current: Item? { items.indices.contains(position) ? items[position] : nil }

    mutating func advance() {
        if current != nil { position += 1 }
    }

    mutating func replaceCurrent(with item: Item) {
        guard items.indices.contains(position) else { return }
        items[position] = item
    }
}
