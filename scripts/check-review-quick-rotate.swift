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
        if let first { q.complete(first, saved: true) }
        let second = q.takeDue(at: .milliseconds(2800))
        check(second?.snapshot == b && second?.turns == 1, "B remains separately queued and intact")
        check(q.nextDeadline == nil, "drained queue has no hidden timer")
        if let second { q.complete(second, saved: true) }

        q.tap("A:1", snapshot: a, at: .seconds(7))
        let repeatIntent = q.takeDue(at: .milliseconds(8500))
        check(repeatIntent?.turns == 3 && repeatIntent?.snapshot == a, "a later burst uses the existing preview angle, not a duplicate")
        if let repeatIntent { q.complete(repeatIntent, saved: true) }
        q.tap("A:1", snapshot: a, at: .seconds(9))
        check(q.previewTurns(for: "A:1") == 0 && q.nextDeadline == nil, "original orientation needs no copy")
        q.tap("A:1", snapshot: a, at: .milliseconds(9100))
        q.tap("A:1", snapshot: a, at: .milliseconds(9200))
        q.tap("A:1", snapshot: a, at: .milliseconds(9300))
        check(q.nextDeadline == nil, "returning all the way to an already saved angle doesn't duplicate it")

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
        var failure = ReviewQuickRotation<Source>()
        failure.tap("A:1", snapshot: a, at: .zero)
        let failedCopy = failure.takeDue(at: .seconds(2))!
        failure.complete(failedCopy, saved: false)
        check(failure.previewTurns(for: "A:1") == 0, "failed 90 degree copy restores the original preview")
        check(failure.takeDue(at: .seconds(8)) == nil, "failed copy does not retry in the background without a tap")
        failure.tap("A:1", snapshot: a, at: .seconds(9))
        let retry = failure.takeDue(at: .seconds(11))!
        check(retry.turns == 1, "same 90 degree copy can be explicitly retried")
        failure.complete(failedCopy, saved: false)
        check(failure.previewTurns(for: "A:1") == 1, "stale failure cannot end a newer claim")
        failure.complete(retry, saved: true)
        failure.tap("A:1", snapshot: a, at: .seconds(12))
        let inFlight = failure.takeDue(at: .seconds(14))!
        failure.tap("A:1", snapshot: a, at: .seconds(15))
        check(failure.takeDue(at: .seconds(17)) == nil, "same asset cannot take another claim while the export is active")
        failure.complete(inFlight, saved: false)
        let newer = failure.takeDue(at: .seconds(18))!
        check(failure.previewTurns(for: "A:1") == 3 && newer.turns == 3, "newer angle survives an earlier failed copy")
        failure.complete(newer, saved: false)
        check(failure.previewTurns(for: "A:1") == 1, "repeated copy failure restores the last confirmed angle")
        failure.tap("A:1", snapshot: a, at: .seconds(20))
        let restored = failure.takeDue(at: .seconds(22))!
        check(restored.turns == 2, "next tap starts from the actual confirmed orientation")
        failure.complete(restored, saved: true)
        var again = ReviewQuickRotation<Source>()
        again.tap("A:1", snapshot: a, at: .zero)
        let firstNinety = again.takeDue(at: .seconds(2))!
        for ms in [2100, 2200, 2300, 2400] { again.tap("A:1", snapshot: a, at: .milliseconds(ms)) }
        again.complete(firstNinety, saved: false)
        check(again.previewTurns(for: "A:1") == 1, "an explicit newer burst ending at the same angle is preserved")
        let sameAngle = again.takeDue(at: .seconds(4))!
        check(sameAngle.turns == 1, "a repeated user burst retries only after its own settle deadline")
        for ms in [4100, 4200, 4300, 4400] { again.tap("A:1", snapshot: a, at: .milliseconds(ms)) }
        again.complete(sameAngle, saved: true)
        check(again.nextDeadline == nil, "successful completion drops a duplicate angle from the newer burst")

        var directRetry = ReviewQuickRotation<Source>()
        directRetry.tap("A:1", snapshot: a, at: .zero)
        directRetry.tap("A:1", snapshot: a, at: .milliseconds(50))
        let failedHalf = directRetry.takeDue(at: .seconds(2))!
        check(!directRetry.canRetry(failedHalf), "cannot duplicate an in-flight copy")
        directRetry.complete(failedHalf, saved: false)
        check(directRetry.canRetry(failedHalf), "isolated failed 180 degree intent can be offered")
        check(directRetry.takeDue(at: .seconds(3)) == nil, "offering retry does not schedule another export")
        check(directRetry.retry(failedHalf, at: .seconds(4)), "one deliberate press retries that exact angle")
        check(!directRetry.retry(failedHalf, at: .seconds(4)), "duplicate tap is rejected")
        let retriedHalf = directRetry.takeDue(at: .seconds(4))!
        check(retriedHalf.turns == 2 && retriedHalf.snapshot == a, "same asset and 180 degrees are claimed immediately")
        directRetry.complete(retriedHalf, saved: true)
        check(!directRetry.canRetry(failedHalf) && !directRetry.canRetry(retriedHalf), "successful angle cannot be retried")
        var advanced = ReviewQuickRotation<Source>()
        advanced.tap("A:1", snapshot: a, at: .zero)
        let superseded = advanced.takeDue(at: .seconds(2))!
        advanced.tap("A:1", snapshot: a, at: .seconds(3))
        advanced.complete(superseded, saved: false)
        check(!advanced.canRetry(superseded), "a newer burst owns its own preview and cannot be overwritten by retry")
        check(ReviewCopyFailure.Stage.preparing.allowsExplicitRetry && ReviewCopyFailure.Stage.exporting.allowsExplicitRetry,
              "before-import failures may retry deliberately")
        check(!ReviewCopyFailure.Stage.addingToPhotos.allowsExplicitRetry, "PhotoKit submission has no duplicate retry button")

        var stopped = ReviewQuickRotation<Source>()
        stopped.tap("A:1", snapshot: a, at: .zero)
        let confirmed = stopped.takeDue(at: .seconds(2))!
        stopped.complete(confirmed, saved: true)
        stopped.tap("A:1", snapshot: a, at: .seconds(3))
        let cancelled = stopped.takeDue(at: .seconds(5))!
        stopped.tap("A:1", snapshot: a, at: .seconds(6))
        stopped.tap("B:1", snapshot: b, at: .seconds(6))
        stopped.cancel(confirmed)
        check(stopped.previewTurns(for: "A:1") == 3, "stale Stop can't cancel a newer active claim")
        stopped.cancel(cancelled)
        check(stopped.previewTurns(for: "A:1") == 1, "stop drops that asset's newer pending angle and restores confirmed orientation")
        check(!stopped.canRetry(cancelled), "stopped jobs cannot become retry offers")
        let preserved = stopped.takeDue(at: .seconds(8))
        check(preserved?.snapshot == b && preserved?.turns == 1, "stop never drops another asset")
        check(stopped.takeDue(at: .seconds(9)) == nil, "no automatic second export of stopped source")
        stopped.tap("A:1", snapshot: a, at: .seconds(10))
        check(stopped.takeDue(at: .seconds(12))?.turns == 2, "a later explicit tap can start a new rotation")

        // The failure belongs to the source rather than the most recent copy job.
        var sourceFailures = ReviewQuickRotation<Source>()
        sourceFailures.tap("A:1", snapshot: a, at: .zero)
        sourceFailures.tap("B:1", snapshot: b, at: .milliseconds(50))
        let failedA = sourceFailures.takeDue(at: .seconds(2))!
        sourceFailures.complete(failedA, saved: false, failure: .init(intent: failedA, message: "Disk full", retryable: true))
        let completedB = sourceFailures.takeDue(at: .seconds(2))!
        sourceFailures.complete(completedB, saved: true)
        check(sourceFailures.failure(for: "B:1") == nil && sourceFailures.failure(for: "A:1")?.message == "Disk full",
              "B completion cannot erase a failed 4K A receipt")
        check(sourceFailures.failure(for: "A:1")?.intent.matches(failedA) == true &&
              sourceFailures.canRetry(failedA), "A's source and exact failed angle remain retryable")
        check(sourceFailures.takeDue(at: .seconds(3)) == nil, "retained failure never retries automatically")
        check(sourceFailures.retry(failedA, at: .seconds(4)), "explicit retry claims the same A")
        check(sourceFailures.failure(for: "A:1") == nil, "retry removes just its own old receipt")
        let sameA = sourceFailures.takeDue(at: .seconds(4))!
        check(sameA.snapshot == a && sameA.turns == failedA.turns, "retry angle and snapshot unchanged")
        sourceFailures.complete(sameA, saved: true)

        var uncertain = ReviewQuickRotation<Source>()
        uncertain.tap("A:1", snapshot: a, at: .zero)
        let unclear = uncertain.takeDue(at: .seconds(2))!
        uncertain.tap("A:1", snapshot: a, at: .seconds(3))
        uncertain.tap("B:1", snapshot: b, at: .seconds(3))
        uncertain.complete(unclear, saved: false, failure: .init(intent: unclear, message: "Check Photos", retryable: false))
        check(!uncertain.canRetry(unclear), "uncertain PhotoKit receipt cannot retry")
        check(uncertain.previewTurns(for: "A:1") == 0, "newer automatic A burst is discarded on uncertain import")
        uncertain.tap("A:1", snapshot: a, at: .seconds(4))
        uncertain.dismissFailure(for: "A:1")
        check(uncertain.failure(for: "A:1")?.intent.matches(unclear) == true, "ordinary tap/dismiss cannot clear uncertainty")
        let independent = uncertain.takeDue(at: .seconds(5))!
        check(independent.snapshot == b, "uncertain A does not block B")
        uncertain.complete(independent, saved: true)
        check(uncertain.takeDue(at: .seconds(7)) == nil, "no automatic second submission of uncertain A")
        for index in 0..<40 {
            let key = "retained-\(index)"
            uncertain.tap(key, snapshot: b, at: .seconds(8))
            let other = uncertain.takeDue(at: .seconds(10))!
            uncertain.complete(other, saved: true)
        }
        check(uncertain.failure(for: "A:1") != nil, "settled preview cache limit cannot evict uncertainty")
        uncertain.resolveUncertain(unclear, copyFound: false)
        check(uncertain.failure(for: "A:1") == nil && uncertain.nextDeadline == nil,
              "checking Photos only removes the guard; it never schedules a copy")
        uncertain.tap("A:1", snapshot: a, at: .seconds(12))
        check(uncertain.takeDue(at: .seconds(14))?.snapshot == a, "a later explicit tap starts a new intent")

        var found = ReviewQuickRotation<Source>()
        found.tap("A:1", snapshot: a, at: .zero)
        let foundIntent = found.takeDue(at: .seconds(2))!
        found.complete(foundIntent, saved: false, failure: .init(intent: foundIntent, message: "Check Photos", retryable: false))
        found.resolveUncertain(foundIntent, copyFound: true)
        check(found.previewTurns(for: "A:1") == foundIntent.turns && found.nextDeadline == nil &&
              found.failure(for: "A:1") == nil, "user-observed existing copy restores confirmed angle without resubmission")
        found.tap("A:1", snapshot: a, at: .seconds(3))
        check(found.takeDue(at: .seconds(5))?.turns == 2, "subsequent deliberate rotation starts at user-confirmed angle")

        var supersededFailure = ReviewQuickRotation<Source>()
        supersededFailure.tap("A:1", snapshot: a, at: .zero)
        let oldA = supersededFailure.takeDue(at: .seconds(2))!
        supersededFailure.tap("A:1", snapshot: a, at: .seconds(3))
        supersededFailure.complete(oldA, saved: false, failure: .init(intent: oldA, message: "Old failure", retryable: true))
        check(supersededFailure.failure(for: "A:1") == nil &&
              supersededFailure.previewTurns(for: "A:1") == 2, "stale pre-import failure cannot replace newer A")
        check(supersededFailure.takeDue(at: .seconds(5))?.turns == 2, "the newer deliberate A burst still executes")

        print("PASS \(passed) deterministic quick-rotation ledger cases")
    }
}
