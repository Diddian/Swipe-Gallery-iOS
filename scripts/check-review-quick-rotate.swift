import Foundation

@main
struct QuickRotationRegression {
    struct Source: Equatable { let id: String; let revision: Int }

    static func main() {
        var passed = 0
        func check(_ actual: @autoclosure () -> Bool, _ subject: String) {
            guard actual() else { fatalError("FAIL: \(subject)") }
            passed += 1
        }
        let a = Source(id: "A", revision: 1)
        let b = Source(id: "B", revision: 1)
        let aUpdated = Source(id: "A", revision: 2)
        var q = ReviewQuickRotation<Source>()

        q.tap("A:1", snapshot: a, at: .zero)
        check(q.previewTurns(for: "A:1") == 1, "one tap previews clockwise rotation immediately")
        check(q.nextDeadline == .milliseconds(1500), "first exact deadline")
        check(q.takeDue(at: .milliseconds(1499)) == nil, "no early copy")
        q.tap("A:1", snapshot: a, at: .milliseconds(1200))
        check(q.previewTurns(for: "A:1") == 2, "repeat before deadline rotates again immediately")
        check(q.takeDue(at: .milliseconds(1500)) == nil, "old deadline cannot export after another tap")

        q.tap("B:1", snapshot: b, at: .milliseconds(1300))
        check(q.previewTurns(for: "B:1") == 1 && q.previewTurns(for: "A:1") == 2, "asset switch doesn't share preview angle")
        let first = q.takeDue(at: .milliseconds(2700))
        check(first?.snapshot == a && first?.turns == 2, "A's source survives browsing B until settle")
        check(q.takeDue(at: .milliseconds(2700)) == nil, "a claimed intent is not claimed twice")
        let second = q.takeDue(at: .milliseconds(2800))
        check(second?.snapshot == b && second?.turns == 1, "B remains separately queued and intact")
        check(q.nextDeadline == nil, "drained queue has no hidden timer")

        q.tap("A:1", snapshot: a, at: .seconds(7))
        let repeatIntent = q.takeDue(at: .milliseconds(8500))
        check(repeatIntent?.turns == 3 && repeatIntent?.snapshot == a, "a later burst uses the existing preview angle, not a duplicate")
        q.tap("A:1", snapshot: a, at: .seconds(9))
        check(q.previewTurns(for: "A:1") == 0 && q.nextDeadline == nil, "original orientation needs no copy")
        q.tap("A:1", snapshot: a, at: .milliseconds(9100))
        q.tap("A:1", snapshot: a, at: .milliseconds(9200))
        q.tap("A:1", snapshot: a, at: .milliseconds(9300))
        check(q.nextDeadline == nil, "returning all the way to an already claimed angle doesn't duplicate it")

        var full = ReviewQuickRotation<Source>()
        for time in [0, 40, 100, 160] { full.tap("A:1", snapshot: a, at: .milliseconds(time)) }
        check(full.previewTurns(for: "A:1") == 0, "fresh full turn resets the rendered angle")
        check(full.takeDue(at: .seconds(30)) == nil && full.nextDeadline == nil, "fresh full turn writes no copy")

        var retained = ReviewQuickRotation<Source>()
        retained.tap("A:1", snapshot: a, at: .zero)
        retained.tap("A:1", snapshot: aUpdated, at: .milliseconds(100))
        retained.tap("A:2", snapshot: aUpdated, at: .milliseconds(100))
        let old = retained.takeDue(at: .milliseconds(1600))
        let new = retained.takeDue(at: .milliseconds(1600))
        check(old?.snapshot == a && old?.turns == 2, "pending intent cannot take a later object's version under same fingerprint")
        check(new?.snapshot == aUpdated && new?.turns == 1, "changed fingerprint starts its own queue")

        var waiting = ReviewQuickRotation<Source>()
        waiting.tap("A:1", snapshot: a, at: .zero)
        waiting.tap("B:1", snapshot: b, at: .milliseconds(10))
        // Simulate the shared worker staying busy for a minute: no intent is taken while busy.
        waiting.tap("B:1", snapshot: b, at: .seconds(59))
        check(waiting.takeDue(at: .seconds(60))?.snapshot == a, "busy period does not lose earliest waiting source")
        check(waiting.takeDue(at: .seconds(60)) == nil, "worker release does not bypass B's restarted settle")
        check(waiting.takeDue(at: .milliseconds(60500))?.turns == 2, "waiting burst submits latest angle exactly once")
        check(waiting.takeDue(at: .seconds(61)) == nil, "repeat wake has no duplicate side effect")
        print("PASS \(passed) deterministic quick-rotation ledger cases")
    }
}
