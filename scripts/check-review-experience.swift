import Foundation

@main
struct ReviewExperienceRegression {
    static func main() throws {
        var passed = 0
        func check(_ condition: @autoclosure () -> Bool, _ subject: String) {
            guard condition() else {
                FileHandle.standardError.write(Data("FAIL: \(subject)\n".utf8))
                exit(1)
            }
            passed += 1
        }

        check(SwipeTourProgress.shouldPresent(hasFinished: false), "new install shows tour")
        check(!SwipeTourProgress.shouldPresent(hasFinished: true), "skip or finish does not re-open tour")
        var practice = SwipeTourProgress()
        check(!practice.isComplete, "the completion control is gated initially")
        practice.record(.right)
        practice.record(.right)
        check(practice.hasKept && !practice.hasQueued && !practice.isComplete, "same-side practice cannot complete tutorial")
        practice.record(.left)
        check(practice.hasKept && practice.hasQueued && practice.isComplete, "both explicit directions complete demo")
        var reversePractice = SwipeTourProgress()
        reversePractice.record(.left)
        reversePractice.record(.right)
        check(reversePractice.isComplete, "practice directions can be learned in either order")

        func receipt(_ count: Int, _ confirmed: Bool, _ saved: Bool, _ remaining: Int) -> QueueDeletionReceipt? {
            QueueDeletionReceipt.cleared(requested: count, photosConfirmed: confirmed,
                                         journalSaved: saved, remaining: remaining)
        }
        let success = receipt(2, true, true, 0)
        check(success?.count == 2, "committed Photos deletion to an empty queue carries exact count")
        check(success?.id != receipt(2, true, true, 0)?.id, "same-sized successful runs still yield distinct cues")
        check(receipt(0, true, true, 0) == nil, "empty no-op is silent")
        check(receipt(2, false, false, 2) == nil, "Photos cancellation is silent")
        check(receipt(2, false, true, 0) == nil, "Photos error or no confirmation is silent")
        check(receipt(2, true, false, 0) == nil, "journal error suppresses celebration")
        check(receipt(2, true, true, 1) == nil, "partial queue suppresses celebration")

        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        var live = ReviewLedger()
        check(!live.hasKept, "no kept button for an empty ledger")
        live.record(.kept, for: "b")
        live.record(.queued, for: "queued")
        live.record(.kept, for: "a")
        live.rate("a", stars: 4)
        live.record(.unavailable, for: "no-access")
        let before = try encoder.encode(live)
        check(live.hasKept && live.keptIDs == ["a", "b"], "kept review only uses currently kept ledger decisions")
        var pass = KeptReviewPass(live.keptIDs)
        check(pass.current == "a" && pass.position == 0 && pass.count == 2, "first kept item selection")
        pass.replaceCurrent(with: "a refreshed")
        check(pass.current == "a refreshed" && pass.position == 0, "library refresh does not advance")
        pass.advance()
        check(pass.current == "b" && pass.position == 1, "kept progression is ephemeral")
        pass.advance()
        pass.advance()
        check(pass.current == nil && pass.position == 2, "finished pass cannot overshoot")
        let after = try encoder.encode(live)
        check(before == after, "enter/refresh/leave kept pass preserves serialized decisions and ratings")
        live.record(.queued, for: "a")
        check(live.keptIDs == ["b"] && Set(live.pending) == ["a", "queued"], "explicit revision queues just that item")
        check(live.ratings["a"] == 4 && live.decisions["b"] == .kept, "other kept data stays intact")
        let reloaded = try JSONDecoder().decode(ReviewLedger.self, from: encoder.encode(live))
        check(reloaded.keptIDs == ["b"] && reloaded.ratings["a"] == 4, "ledger codec reloads decisions and ratings")
        print("PASS: \(passed) review experience fixtures")
    }
}
