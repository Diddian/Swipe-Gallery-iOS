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

        var presentation = ReviewPresentationReceipt()
        let first = UUID(), second = UUID(), third = UUID()
        check(!presentation.isVisible(presentationKey: "card:a"), "unmounted source cannot be reviewed")
        presentation.begin(presentationKey: "card:a", token: first, visible: false)
        check(!presentation.isVisible(presentationKey: "card:a"), "blank source blocked")
        presentation.publish(presentationKey: "card:a", token: first, visible: true)
        check(presentation.isVisible(presentationKey: "card:a"), "real source poster allows decisions")
        check(!presentation.isVisible(presentationKey: "review:a"), "same asset different route cannot reuse receipt")
        presentation.begin(presentationKey: "card:b", token: second, visible: false)
        presentation.publish(presentationKey: "card:a", token: first, visible: true)
        check(!presentation.isVisible(presentationKey: "card:b"), "old thumbnail cannot authorize next blank source")
        presentation.begin(presentationKey: "card:b", token: third, visible: true)
        presentation.end(token: second)
        check(presentation.isVisible(presentationKey: "card:b"), "stale teardown cannot disable replacement")
        presentation.publish(presentationKey: "card:b", token: second, visible: false)
        check(presentation.isVisible(presentationKey: "card:b"), "stale same-key update cannot disable replacement")
        presentation.end(token: third)
        check(!presentation.isVisible(presentationKey: "card:b"), "leaving stage invalidates exact receipt")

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
        check(!live.canAdvanceKeptWithoutWrite(.kept, for: "a"), "returning to a now-queued asset requires an explicit Keep write")
        check(live.canAdvanceKeptWithoutWrite(.kept, for: "b"), "already-kept traversal remains write-free")
        check(!live.canAdvanceKeptWithoutWrite(.queued, for: "b"), "explicit Queue never silently advances")
        let reloaded = try JSONDecoder().decode(ReviewLedger.self, from: encoder.encode(live))
        check(reloaded.keptIDs == ["b"] && reloaded.ratings["a"] == 4, "ledger codec reloads decisions and ratings")
        check(QueueDeletionIntent.accessible(pending: ["one", "two"], accessible: ["two", "one"])?.ids == ["one", "two"], "exact full group opens confirmation")
        check(QueueDeletionIntent.accessible(pending: ["one", "two"], accessible: ["one"]) == nil, "hidden photo routes to recovery instead")
        check(QueueDeletionIntent.accessible(pending: ["one", "two"], accessible: ["one", "other"]) == nil, "same count different photo cannot open confirmation")
        check(QueueDeletionIntent.accessible(pending: ["one"], accessible: ["one", "one"]) == nil, "duplicate resolution rejected")
        check(QueueDeletionIntent.accessible(pending: [], accessible: []) == nil, "no confirmation for an empty queue")
        let original = QueueDeletionIntent(ids: ["one", "two"])
        check(original?.ids == ["one", "two"], "an explicit intent snapshots exactly the queued IDs")
        check(QueueDeletionIntent(ids: []) == nil, "empty queue never presents a confirm action")
        check(QueueDeletionIntent.matches(["one", "two"], current: ["two", "one"]), "order does not change confirmation")
        check(!QueueDeletionIntent.matches(["one", "two"], current: ["one"]), "stale confirmation rejects a shortened queue")
        check(!QueueDeletionIntent.matches(["one"], current: ["one", "extra"]), "stale confirmation rejects new items")
        check(!QueueDeletionIntent.matches([], current: []), "empty implicit confirmation is invalid")
        check(ReviewBrowseDirection.at(x: 35, width: 400) == .previous, "left-side tap only browses previous")
        check(ReviewBrowseDirection.at(x: 365, width: 400) == .next, "right-side tap only browses next")
        check(ReviewBrowseDirection.at(x: 200, width: 400) == nil, "center tap is deliberately inert")
        check(ReviewBrowseDirection.at(x: -1, width: 400) == nil, "outside stage stays inert")
        check(ReviewBrowseDirection.previous.destination(from: 0, count: 2) == nil, "previous cannot wrap before first item")
        check(ReviewBrowseDirection.next.destination(from: 1, count: 2) == nil, "next cannot wrap past last item")
        var secondPass = KeptReviewPass(["a", "b"])
        secondPass.browse(.next)
        secondPass.browse(.previous)
        check(secondPass.current == "a", "kept side taps can move both ways without advancing decisions")
        practice.undoLast()
        check(!practice.isComplete, "demo Return only removes last practice state")
        check(SwipeTourProgress.blocksLiveAction(startedInPractice: true, coachActive: false),
              "a practice gesture finishing after Skip cannot become a real decision")
        check(SwipeTourProgress.blocksLiveAction(startedInPractice: false, coachActive: true),
              "an active coach always intercepts decision requests")
        check(!SwipeTourProgress.blocksLiveAction(startedInPractice: false, coachActive: false),
              "normal post-practice gestures reach the existing decision handler")
        var curated = KeptReviewPass(["a", "removed", "b", "c"], resumeMatching: { $0 == "b" })
        check(curated.current == "b" && curated.position == 2, "resume exact last viewed kept source")
        check(curated.browse(.previous, retaining: { $0 != "removed" }) && curated.current == "a",
              "previous skips a removed item without jumping forward")
        check(curated.count == 3 && curated.position == 0, "discarded neighbor no longer contributes to progress")
        check(curated.browse(.next) && curated.current == "b", "next cannot revisit a discarded item")
        curated.removeCurrent()
        check(curated.current == "c" && curated.count == 2 && curated.position == 1,
              "queueing current keeps its successor in frame and removes it from kept")
        check(curated.browse(.previous) && curated.current == "a", "back never revisits the now-queued asset")
        var sole = KeptReviewPass(["gone", "current"], resumeMatching: { $0 == "current" })
        check(!sole.browse(.previous, retaining: { _ in false }) && sole.current == "current" && sole.position == 0,
              "no valid previous item retains the current card")
        sole.removeCurrent()
        check(sole.current == nil && sole.count == 0, "last queued item ends the pass")
        let missing = KeptReviewPass(["a", "c"], resumeMatching: { $0 == "b" })
        check(missing.current == "a", "a missing resume target falls back safely")
        let completeAgain = KeptReviewPass(["a", "c"])
        check(completeAgain.current == "a", "a fresh pass starts at the beginning")

        var keptReturnLedger = ReviewLedger()
        for id in ["one", "two", "three"] { keptReturnLedger.record(.kept, for: id) }
        keptReturnLedger.record(.queued, for: "unrelated")
        keptReturnLedger.rate("two", stars: 4)
        let keptReturnBefore = try encoder.encode(keptReturnLedger)
        var secondReview = KeptReviewPass(["one", "two", "three"])
        check(!secondReview.canBrowse(.previous), "Return is disabled at the first kept item, not enabled by unrelated global undo")
        secondReview.advance()
        check(secondReview.canBrowse(.previous) && secondReview.current == "two", "Return enabled after keep-advance")
        check(secondReview.browse(.previous) && secondReview.current == "one", "Return selects exact prior kept item")
        let keptReturnAfter = try encoder.encode(keptReturnLedger); check(keptReturnAfter == keptReturnBefore && keptReturnLedger.undoTarget?.assetID == "unrelated", "Return does not undo another item, lose rating, change queue or add history")
        secondReview.advance(); secondReview.advance(); secondReview.advance()
        check(secondReview.current == nil && !secondReview.canBrowse(.previous), "second pass ends, does not wrap")
        let continuation = KeptReviewPass(["one", "two", "three"], resumeMatching: { $0 == "two" })
        check(continuation.current == "two" && continuation.canBrowse(.previous), "resume existing pass exact position retains previous control")
        var stalePrevious = KeptReviewPass(["one", "two"], resumeMatching: { $0 == "two" })
        check(!stalePrevious.browse(.previous, retaining: { _ in false }) && stalePrevious.current == "two" && !stalePrevious.canBrowse(.previous), "stale prior item clears previous eligibility without mutation or wrong move")

        var deepWindow = ReviewLibraryWindow(anchor: 671, count: 1000)
        check(deepWindow.take(.next) == 671, "refresh includes the exact focus rather than item zero")
        check(deepWindow.take(.previous) == 670, "previous yields the actual adjacent newer media")
        check(deepWindow.take(.next) == 672, "next yields older neighbor after refresh")
        check(deepWindow.take(.previous) == 669, "continued backward paging remains monotonic")
        check(deepWindow.take(.next) == 673, "alternating requests do not consume the opposite boundary")
        var endpoints = ReviewLibraryWindow(anchor: 0, count: 2)
        check(endpoints.take(.previous) == nil && endpoints.take(.next) == 0, "newest has no backward wrap")
        check(endpoints.take(.next) == 1 && endpoints.take(.next) == nil, "oldest has no forward wrap")
        var empty = ReviewLibraryWindow(anchor: 100, count: 0)
        check(empty.take(.next) == nil && empty.take(.previous) == nil, "no read attempted in empty library")
        var all = ReviewLibraryWindow(anchor: 2, count: 5)
        let left = [all.take(.previous), all.take(.previous), all.take(.previous)]
        let right = [all.take(.next), all.take(.next), all.take(.next), all.take(.next)]
        check(left == [1, 0, nil] && right == [2, 3, 4, nil], "two independent pages cover every source once")

        let chosen: Set<String> = ["photo-A", "video-B", "photo-C"]
        check(ReviewSelectionAccess.retaining(chosen, accessible: ["photo-C", "photo-A", "new-photo"]) == ["photo-A", "photo-C"],
              "passive permission reconciliation removes unavailable items and never selects a new one")
        check(ReviewSelectionAccess.retaining(chosen, accessible: []).isEmpty,
              "loss of access can leave the grid in an explicit empty-selection state")
        check(ReviewSelectionAccess.matches(requested: ["A", "B"], accessible: ["B", "A"]),
              "exact IDs may be returned in any order")
        check(!ReviewSelectionAccess.matches(requested: ["A", "B"], accessible: ["A"]),
              "blocked because Photos removed one selected target")
        check(!ReviewSelectionAccess.matches(requested: ["A", "B"], accessible: ["A", "C"]),
              "substitution cannot pass a count-only check")
        check(!ReviewSelectionAccess.matches(requested: ["A", "B"], accessible: ["A", "B", "fresh"]),
              "additional targets may not be written implicitly")
        check(!ReviewSelectionAccess.matches(requested: ["A", "A"], accessible: ["A", "A"]),
              "the same item may not be written twice")
        check(!ReviewSelectionAccess.matches(requested: ["A", "B"], accessible: ["A", "A"]),
              "duplicate returned identities cannot stand in for the missing photo")
        check(!ReviewSelectionAccess.matches(requested: [], accessible: []), "empty actions never save")
        let stable = ["A", "B"]
        check(ReviewSelectionAccess.matches(requested: stable, accessible: stable)
              && !ReviewSelectionAccess.matches(requested: stable, accessible: ["B"]),
              "an async thumbnail result must be checked again against the captured IDs")

        var returns = ReviewLedger()
        returns.record(.queued, for: "deleted-only")
        returns.record(.deleted, for: "deleted-only")
        check(returns.undoTarget == nil, "only an OS deletion in history must not offer Return")
        check(returns.history.last?.action.label == "Moved to Recently Deleted", "history keeps Photos recovery explanation")
        returns.record(.kept, for: "past-keep")
        returns.rate("past-keep", stars: 4)
        returns.record(.queued, for: "older-queue")
        returns.record(.queued, for: "second-deletion")
        returns.record(.deleted, for: "second-deletion")
        returns.record(.cropped, for: "past-keep")
        returns.record(.unavailable, for: "gone")
        check(returns.undoTarget?.assetID == "older-queue", "deletion, crop and unavailable records cannot hide a valid queue decision")
        let pastDeletionIDs = returns.history.filter { $0.action == .deleted }.map(\.id)
        returns.record(.returned, for: "older-queue")
        check(returns.undoTarget?.assetID == "past-keep", "Return can still navigate earlier reversible Keep after a real deletion event")
        check(returns.ratings["past-keep"] == 4, "return targeting does not change ratings")
        check(returns.history.filter { $0.action == .deleted }.map(\.id) == pastDeletionIDs, "return doesn't rewrite prior Photos history")
        returns.record(.returned, for: "past-keep")
        check(returns.undoTarget == nil && returns.history.count > 0, "no remaining reversible actions stays empty with a real history")
        let historyReloaded = try JSONDecoder().decode(ReviewLedger.self, from: encoder.encode(returns))
        check(historyReloaded.undoTarget == nil && historyReloaded.history.filter { $0.action == .deleted }.map(\.id) == pastDeletionIDs,
              "codec reload leaves deletion history but not a phantom target")

        var groupChoice = BestShotSelection(ids: ["group-a", "group-b"])!
        groupChoice.chooseCurrent()
        var groupedReturn = ReviewLedger()
        check(groupedReturn.recordBestShot(groupChoice.decision!, resolvedIDs: ["group-a", "group-b"], thumbnails: [:]), "build an exact synthetic Best Shot group")
        groupedReturn.record(.deleted, for: "not-in-group")
        check(groupedReturn.undoTarget.flatMap(groupedReturn.intactBestShotUndoIDs(for:)) == ["group-a", "group-b"],
              "a Photos deletion outside Best Shot must not hide an intact reversible group")

        let historical = Data(#"{"decisions":{"old":"kept"},"ratings":{},"history":[]}"#.utf8)
        let oldReviewFile = try JSONDecoder().decode(ReviewLedger.self, from: historical)
        check(oldReviewFile.keptReviewResumeID == nil && oldReviewFile.keptIDs == ["old"],
              "older reviews.json without the optional checkpoint keeps all decisions")
        var savedReview = ReviewLedger()
        savedReview.record(.kept, for: "first")
        savedReview.record(.kept, for: "second")
        savedReview.rate("second", stars: 4)
        let originalKeptDecisions = savedReview.decisions
        let originalKeptHistory = savedReview.history.map(\.id)
        check(savedReview.setKeptReviewResumeID("second"), "background/exit can save the exact current kept ID")
        check(!savedReview.setKeptReviewResumeID("second"), "an identical background/close request does not write again")
        check(savedReview.decisions == originalKeptDecisions && savedReview.history.map(\.id) == originalKeptHistory
              && savedReview.ratings["second"] == 4, "checkpoint does not append or rewind decisions, ratings or audit history")
        var concurrentReview = savedReview
        concurrentReview.record(.kept, for: "concurrent-review")
        check(!savedReview.matchesReviewContent(concurrentReview), "a bookmark cannot replace a newer persisted history")
        concurrentReview = savedReview
        concurrentReview.setKeptReviewResumeID("first")
        check(savedReview.matchesReviewContent(concurrentReview), "another window changing only its bookmark does not alter review content")

        let bytes = try encoder.encode(savedReview)
        var restoredReview = try JSONDecoder().decode(ReviewLedger.self, from: bytes)
        let resumed = KeptReviewPass(restoredReview.keptIDs, resumeMatching: { $0 == restoredReview.keptReviewResumeID })
        check(resumed.current == "second", "app relaunch restores a real known kept item, not an array index")
        let inaccessible = KeptReviewPass(["first"], resumeMatching: { $0 == restoredReview.keptReviewResumeID })
        check(inaccessible.current == "first", "a hidden Photos item cannot reappear in the kept pass")
        restoredReview.record(.queued, for: "second")
        check(restoredReview.keptReviewResumeID == nil && restoredReview.pending == ["second"], "queueing the bookmarked item and clearing its marker is one ledger update")
        check(!restoredReview.setKeptReviewResumeID("second"), "a stale queued checkpoint cannot resurrect an item after an in-flight decision")
        check(restoredReview.setKeptReviewResumeID("first"), "another valid kept item can checkpoint")
        check(restoredReview.setKeptReviewResumeID(nil), "reaching the end deliberately clears the bookmark")
        check(!restoredReview.setKeptReviewResumeID(nil), "an already-cleared checkpoint is a no-op")
        check(!restoredReview.setKeptReviewResumeID("deleted-or-unavailable"), "an unknown asset can never become the resume ID")
        let completed = try JSONDecoder().decode(ReviewLedger.self, from: encoder.encode(restoredReview))
        check(completed.keptReviewResumeID == nil && completed.keptIDs == ["first"], "explicit completion remains cleared after restart without losing kept entries")

        let cleanup = QueueUnavailableIntent(pendingIDs: ["keep-queued", "gone"], accessibleIDs: ["keep-queued"], fullAccess: true)
        check(cleanup?.pendingIDs == ["keep-queued", "gone"] && cleanup?.unavailableIDs == ["gone"],
              "full permission captures exactly the missing ID and full queue")
        check(QueueUnavailableIntent(pendingIDs: ["keep-queued", "gone"], accessibleIDs: ["keep-queued"], fullAccess: false) == nil,
              "limited or denied access cannot offer cleanup")
        check(QueueUnavailableIntent(pendingIDs: ["keep-queued"], accessibleIDs: ["keep-queued"], fullAccess: true) == nil,
              "no missing IDs cannot open a confirm action")
        check(QueueUnavailableIntent(pendingIDs: ["same", "same"], accessibleIDs: [], fullAccess: true) == nil,
              "a corrupt duplicated queue does not authorize clearing")
        check(QueueUnavailableIntent(pendingIDs: ["gone"], accessibleIDs: ["new-foreign"], fullAccess: true) == nil,
              "a foreign resolved ID cannot authorize cleaning the whole queue")
        let sameSet = QueueUnavailableIntent(pendingIDs: ["gone", "keep-queued"], accessibleIDs: ["keep-queued"], fullAccess: true)!
        check(cleanup?.matches(sameSet) == true, "same exact scope can be reordered without changing consent")
        let formerMissingReturned = QueueUnavailableIntent(pendingIDs: ["keep-queued", "gone"], accessibleIDs: ["gone"], fullAccess: true)!
        check(cleanup?.matches(formerMissingReturned) == false, "same count different missing photo is not consent")
        let newlyQueued = QueueUnavailableIntent(pendingIDs: ["keep-queued", "gone", "new"], accessibleIDs: ["keep-queued", "new"], fullAccess: true)!
        check(cleanup?.matches(newlyQueued) == false, "even an accessible new queue entry needs a fresh review")
        var safeCleanupLedger = ReviewLedger()
        safeCleanupLedger.record(.queued, for: "keep-queued")
        safeCleanupLedger.record(.queued, for: "gone")
        for id in cleanup!.unavailableIDs { safeCleanupLedger.record(.unavailable, for: id) }
        check(safeCleanupLedger.pending == ["keep-queued"], "local cleanup leaves other queued IDs untouched")
        check(safeCleanupLedger.history.map(\.action) == [.queued, .queued, .unavailable],
              "cleanup adds one distinct history entry and never a Photos-deleted event")

        print("PASS: \(passed) review experience fixtures")
    }
}
