import Foundation

struct SwipeTourProgress {
    static let persistenceKey = "SwipeGallery.didFinishGestureTour.v1"
    private(set) var hasQueued = false
    private(set) var hasKept = false
    private var choices: [ReviewSwipePolicy.Direction] = []

    static func shouldPresent(hasFinished: Bool) -> Bool { !hasFinished }

    static func blocksLiveAction(startedInPractice: Bool, coachActive: Bool) -> Bool {
        startedInPractice || coachActive
    }
    var isComplete: Bool { hasQueued && hasKept }

    mutating func record(_ direction: ReviewSwipePolicy.Direction) {
        choices.removeAll { $0 == direction }
        choices.append(direction)
        update()
    }

    mutating func undoLast() {
        _ = choices.popLast()
        update()
    }

    private mutating func update() {
        hasQueued = choices.contains(.left)
        hasKept = choices.contains(.right)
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

/// A mounted, exact review source is the only owner of its visible-media receipt.
struct ReviewPresentationReceipt {
    private var key: String?
    private var owner: UUID?
    private var visible = false

    mutating func begin(presentationKey: String, token: UUID, visible: Bool) {
        key = presentationKey
        owner = token
        self.visible = visible
    }

    mutating func publish(presentationKey: String, token: UUID, visible: Bool) {
        guard key == presentationKey, owner == token else { return }
        self.visible = visible
    }

    mutating func end(token: UUID) {
        guard owner == token else { return }
        key = nil
        owner = nil
        visible = false
    }

    func isVisible(presentationKey: String) -> Bool { key == presentationKey && visible }
}

/// A held carousel freezes its authoritative, bounded route window. Current
/// changes may replace the displayed media immediately without shifting the
/// items beneath the finger, re-enumerating the route, or touching the ledger.
struct ReviewCarouselWindow<Item> {
    static var maximumCount: Int { 15 }
    private var frozen: (scope: String, items: [Item], byID: [String: Item])?
    var isActive: Bool { frozen != nil }

    static func indices(center: Int, count: Int, radius: Int = 7) -> Range<Int> {
        guard count > 0, (0..<count).contains(center) else { return 0..<0 }
        let boundedRadius = min(7, max(0, radius))
        let before = min(center, boundedRadius)
        let after = min(count - center - 1, boundedRadius)
        return (center - before)..<(center + after + 1)
    }

    private static func normalized(_ items: [Item], currentID: String,
                                   identity: (Item) -> String) -> [Item] {
        guard let center = items.firstIndex(where: { identity($0) == currentID }) else { return [] }
        // Callers already supply <=15 nearby route items. If one supplies a
        // larger collection, retain the current item rather than prefixing it out.
        let bounded = items.count <= maximumCount ? items : Array(items[indices(center: center, count: items.count)])
        guard Set(bounded.map(identity)).count == bounded.count else { return [] }
        return bounded
    }

    @discardableResult
    mutating func begin(scope: String, currentID: String, items: [Item],
                        identity: (Item) -> String) -> Bool {
        if let frozen { return frozen.scope == scope && frozen.byID[currentID] != nil }
        let bounded = Self.normalized(items, currentID: currentID, identity: identity)
        guard !scope.isEmpty, !bounded.isEmpty else { return false }
        frozen = (scope, bounded, Dictionary(uniqueKeysWithValues: bounded.map { (identity($0), $0) }))
        return true
    }

    /// The provider is lazy: active scrub never recalculates PhotoKit indices
    /// or walks the review pass just because the current photo changed.
    func items(scope: String, currentID: String, live: () -> [Item],
               identity: (Item) -> String) -> [Item] {
        if let frozen {
            guard frozen.scope == scope, frozen.byID[currentID] != nil else { return [] }
            return frozen.items
        }
        return Self.normalized(live(), currentID: currentID, identity: identity)
    }

    /// The returned snapshot is an identity proof, not authorization to write.
    /// Real routes revalidate source fingerprint/availability before browsing.
    func target(id: String, scope: String, currentID: String, live: () -> [Item],
                identity: (Item) -> String) -> Item? {
        guard id != currentID else { return nil }
        if let frozen {
            guard frozen.scope == scope, frozen.byID[currentID] != nil else { return nil }
            return frozen.byID[id]
        }
        return Self.normalized(live(), currentID: currentID, identity: identity).first { identity($0) == id }
    }

    mutating func end() { frozen = nil }
}

/// A second pass holds only positions in an ephemeral, already-filtered snapshot.
/// Advancing, replacing stale display data or leaving does not touch the ledger.
struct KeptReviewPass<Item> {
    private var items: [Item]
    private(set) var position = 0

    init(_ items: [Item], resumeMatching: ((Item) -> Bool)? = nil) {
        self.items = items
        if let resumeMatching, let index = items.firstIndex(where: resumeMatching) { position = index }
    }

    var count: Int { items.count }
    var current: Item? { items.indices.contains(position) ? items[position] : nil }
    func nearby(radius: Int = 7) -> [Item] {
        guard current != nil else { return [] }
        let radius = min(7, max(0, radius))
        return Array(items[max(0, position - radius)..<min(items.count, position + radius + 1)])
    }
    mutating func select(matching: (Item) -> Bool) -> Bool {
        guard let index = items.firstIndex(where: matching) else { return false }
        position = index
        return true
    }

    /// Keep a second-pass Return separate from historical decision undo.
    func canBrowse(_ direction: ReviewBrowseDirection) -> Bool {
        current != nil && direction.destination(from: position, count: count) != nil
    }

    mutating func advance() {
        if current != nil { position += 1 }
    }

    /// A reclassified or inaccessible item leaves this pass, not the underlying library.
    mutating func removeCurrent() {
        guard items.indices.contains(position) else { return }
        items.remove(at: position)
    }

    @discardableResult mutating func browse(_ direction: ReviewBrowseDirection,
                                           retaining isAvailable: (Item) -> Bool = { _ in true }) -> Bool {
        while let destination = direction.destination(from: position, count: count) {
            if isAvailable(items[destination]) {
                position = destination
                return true
            }
            // Removing a stale preceding row moves our existing item one slot left.
            items.remove(at: destination)
            if destination < position { position -= 1 }
        }
        return false
    }

    mutating func replaceCurrent(with item: Item) {
        guard items.indices.contains(position) else { return }
        items[position] = item
    }
}

/// Presentation may drop revoked tiles; a write may never silently subset.
enum ReviewSelectionAccess {
    static func retaining(_ selected: Set<String>, accessible: [String]) -> Set<String> {
        selected.intersection(accessible)
    }

    static func matches(requested: [String], accessible: [String]) -> Bool {
        let expected = Set(requested)
        return !requested.isEmpty && expected.count == requested.count
            && accessible.count == expected.count && Set(accessible) == expected
    }
}

/// Two adjacent scan boundaries in a newest-first live Photos snapshot.
struct ReviewLibraryWindow {
    private let count: Int
    private var nextEarlier: Int
    private var nextLater: Int

    init(anchor: Int = 0, count: Int = 0) {
        self.count = max(0, count)
        let start = min(max(0, anchor), max(0, count))
        nextEarlier = start - 1
        nextLater = start
    }

    mutating func take(_ direction: ReviewBrowseDirection) -> Int? {
        switch direction {
        case .previous:
            guard nextEarlier >= 0 else { return nil }
            let value = nextEarlier
            nextEarlier -= 1
            return value
        case .next:
            guard nextLater < count else { return nil }
            let value = nextLater
            nextLater += 1
            return value
        }
    }
}

enum ReviewBrowseDirection {
    case previous, next

    static func at(x: CGFloat, width: CGFloat) -> Self? {
        guard x.isFinite, width.isFinite, width > 0, (0...width).contains(x) else { return nil }
        if x < width * 0.25 { return .previous }
        if x > width * 0.75 { return .next }
        return nil
    }

    func destination(from position: Int, count: Int) -> Int? {
        guard count > 0, (0..<count).contains(position) else { return nil }
        let index = position + (self == .previous ? -1 : 1)
        return (0..<count).contains(index) ? index : nil
    }
}

/// Serializes decoder work, but keeps only the newest target while a seek is running.
struct ReviewVideoSeekQueue {
    enum Precision: Equatable { case preview, exact }

    struct Target: Equatable {
        let seconds: Double
        let precision: Precision
    }

    struct Dispatch: Equatable {
        let target: Target
        fileprivate let token = UUID()
    }

    private var inFlight: Dispatch?
    private var latest: Target?

    var isSeeking: Bool { inFlight != nil }
    var targetSeconds: Double? { latest?.seconds ?? inFlight?.target.seconds }

    static func clampedTime(_ seconds: Double, duration: Double) -> Double {
        guard seconds.isFinite, duration.isFinite, duration > 0 else { return 0 }
        return min(duration, max(0, seconds))
    }

    mutating func request(_ seconds: Double, precision: Precision) -> Dispatch? {
        guard seconds.isFinite, seconds >= 0 else { return nil }
        let target = Target(seconds: seconds, precision: precision)
        if let current = inFlight?.target {
            // Moving back to the current target obsoletes any queued target.
            // An exact seek also satisfies a preview request for the same time.
            latest = current == target || (current.seconds == seconds && current.precision == .exact)
                ? nil : target
            return nil
        }
        let dispatch = Dispatch(target: target)
        inFlight = dispatch
        return dispatch
    }

    func acceptsCompletion(_ dispatch: Dispatch) -> Bool { dispatch == inFlight }

    mutating func finish(_ dispatch: Dispatch) -> Dispatch? {
        guard acceptsCompletion(dispatch) else { return nil }
        let next = latest.map { Dispatch(target: $0) }
        inFlight = next
        latest = nil
        return next
    }

    mutating func reset() {
        inFlight = nil
        latest = nil
    }
}

struct QueueDeletionIntent: Identifiable {
    let id = UUID()
    let ids: Set<String>

    init?(ids: [String]) {
        guard !ids.isEmpty else { return nil }
        self.ids = Set(ids)
    }

    /// One policy for both completion and the explicit queue review. A partial
    /// authorized view must never present an actionable deletion confirmation.
    static func accessible(pending: [String], accessible: [String]) -> Self? {
        let requested = Set(pending), visible = Set(accessible)
        guard !requested.isEmpty, requested.count == pending.count,
              visible.count == accessible.count, requested == visible else { return nil }
        return Self(ids: pending)
    }

    static func matches(_ requested: Set<String>, current: [String]) -> Bool {
        !requested.isEmpty && requested == Set(current)
    }
}

/// Local queue cleanup is not PhotoKit deletion. Limited access cannot
/// identify absent photos; capture and recheck the full confirmation scope.
struct QueueUnavailableIntent: Identifiable {
    let id = UUID()
    let pendingIDs: Set<String>
    let unavailableIDs: Set<String>

    init?(pendingIDs: [String], accessibleIDs: [String], fullAccess: Bool) {
        let queued = Set(pendingIDs)
        let visible = Set(accessibleIDs)
        guard fullAccess, !queued.isEmpty, queued.count == pendingIDs.count,
              visible.count == accessibleIDs.count, visible.isSubset(of: queued) else { return nil }
        let missing = queued.subtracting(visible)
        guard !missing.isEmpty else { return nil }
        self.pendingIDs = queued
        unavailableIDs = missing
    }

    func matches(_ current: Self) -> Bool {
        pendingIDs == current.pendingIDs && unavailableIDs == current.unavailableIDs
    }
}

/// A preview attempt never expands the immutable comparison group.
struct BestShotPreviewPlan {
    let ids: [String]
    let missing: [String]

    init(ids: [String], loaded: Set<String>) {
        self.ids = ids
        missing = ids.filter { !loaded.contains($0) }
    }
}

/// Only the inspected suggestion group can be compared or entered into a decision.
struct BestShotSelection {
    let ids: [String]
    private(set) var currentID: String
    private(set) var keeperID: String?

    init?(ids: [String]) {
        guard (2...13).contains(ids.count), Set(ids).count == ids.count, let first = ids.first else { return nil }
        self.ids = ids
        currentID = first
    }

    mutating func browse(to id: String) {
        if ids.contains(id) { currentID = id }
    }

    mutating func chooseCurrent() { keeperID = currentID }

    var decision: BestShotDecision? {
        keeperID.map { BestShotDecision(keeperID: $0, queueIDs: ids.filter { $0 != keeperID }) }
    }
}

struct BestShotDecision: Equatable {
    let keeperID: String
    let queueIDs: [String]
    var ids: [String] { [keeperID] + queueIDs }

    func matches(_ resolved: [String]) -> Bool {
        (2...13).contains(ids.count) && Set(ids).count == ids.count
            && resolved.count == ids.count && Set(resolved) == Set(ids)
    }
}

/// Common timing for ordinary review swaps and short interface fades.
enum GalleryMotion {
    static let quickFadeSeconds = 0.14

    static func arrivalOffset(for direction: ReviewBrowseDirection?, reduceMotion: Bool) -> CGFloat {
        guard !reduceMotion, let direction else { return 0 }
        return direction == .previous ? -12 : 12
    }
}

enum ReviewReturnFeedback {
    static let nothingToReturn = "Nothing to return."
    static let inaccessibleItem = "This item isn’t available in your Photos library."
    static let inaccessibleGroup = "Some items in this Best Shot group aren’t available. Nothing was returned."
}
