import Foundation

@main
struct ReviewCarouselWindowRegression {
    struct Item: Equatable { let id: String; let fingerprint: Int }
    static func main() {
        let all = (0..<100).map { Item(id: String($0), fingerprint: $0) }
        let identify: (Item) -> String = { $0.id }
        typealias Window = ReviewCarouselWindow<Item>
        var window = Window()
        var calls = 0
        func live(_ index: Int) -> [Item] {
            calls += 1
            return Array(all[Window.indices(center: index, count: all.count)])
        }
        precondition(Window.indices(center: 0, count: 100) == 0..<8)
        precondition(Window.indices(center: 99, count: 100) == 92..<100)
        precondition(Window.indices(center: 10, count: 100) == 3..<18)
        precondition(Window.indices(center: 9, count: 10, radius: 400) == 2..<10)
        precondition(Window.indices(center: 2, count: 2).isEmpty)
        precondition(Window.indices(center: 0, count: 0).isEmpty)
        precondition(Window.indices(center: Int.max - 1, count: Int.max).upperBound == Int.max)
        precondition(Window.indices(center: 5, count: 10, radius: -1) == 5..<6)
        let first = live(10)
        precondition(window.begin(scope: "Review", currentID: "10", items: first, identity: identify))
        precondition(window.isActive && calls == 1)
        let frozenIDs = first.map(identify)
        var current = "10"
        for index in 0..<10_000 {
            let id = frozenIDs[index % frozenIDs.count]
            let shown = window.items(scope: "Review", currentID: current, live: { live(Int(current)!) }, identity: identify)
            precondition(shown.map(identify) == frozenIDs)
            if let target = window.target(id: id, scope: "Review", currentID: current, live: { live(Int(current)!) }, identity: identify) {
                precondition(target.id == id && target.fingerprint == Int(id)!)
                current = target.id
            } else { precondition(id == current) }
        }
        precondition(calls == 1, "10,000 display/target samples must not recalculate the route")
        precondition(window.target(id: "99", scope: "Review", currentID: current, live: { live(99) }, identity: identify) == nil)
        precondition(window.target(id: "10", scope: "Library", currentID: current, live: { live(10) }, identity: identify) == nil)
        precondition(window.items(scope: "Review", currentID: "99", live: { live(99) }, identity: identify).isEmpty)
        precondition(calls == 1)
        // Repeated native phase callbacks cannot silently replace the frozen window.
        precondition(window.begin(scope: "Review", currentID: current, items: Array(all.suffix(15)), identity: identify))
        precondition(window.items(scope: "Review", currentID: current, live: { live(99) }, identity: identify).map(identify) == frozenIDs)
        window.end(); precondition(!window.isActive)
        let next = window.items(scope: "Review", currentID: "17", live: { live(17) }, identity: identify)
        precondition(next.map(identify) != frozenIDs && calls == 2)
        precondition(window.target(id: "18", scope: "Review", currentID: "17", live: { live(17) }, identity: identify)?.id == "18")
        precondition(calls == 3)
        precondition(!window.begin(scope: "Review", currentID: "missing", items: first, identity: identify))
        precondition(!window.begin(scope: "Review", currentID: "10", items: [all[10], all[10]], identity: identify))
        precondition(window.begin(scope: "Library", currentID: "99", items: all, identity: identify))
        precondition(window.items(scope: "Library", currentID: "99", live: { [] }, identity: identify).map(identify) == Array(all.suffix(8)).map(identify))
        print("PASS bounded/frozen route identity and 10,000 continuous samples; one live provider call while held")
    }
}
