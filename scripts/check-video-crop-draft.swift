import Foundation

@main
struct ReviewTransformDraftRegression {
    static func main() {
        var passed = 0
        func check(_ actual: @autoclosure () -> Bool, _ subject: String) {
            guard actual() else { fatalError("FAIL: \(subject)") }
            passed += 1
        }
        let first = UUID(), reopened = UUID()
        var edit = ReviewMediaTransform()
        edit.cycleFraming()
        edit.rotateClockwise()
        let attempt = ReviewTransformDraftLifecycle.Attempt(session: first, edit: edit)
        let sameEditReopened = ReviewTransformDraftLifecycle.Attempt(session: reopened, edit: edit)
        let noOp = ReviewTransformDraftLifecycle.Attempt(session: first, edit: .init())
        var lifecycle = ReviewTransformDraftLifecycle()
        check(!lifecycle.begin(noOp), "an unchanged crop cannot be submitted")
        check(lifecycle.begin(attempt), "begin a rotated 1:1 crop")
        check(!lifecycle.begin(attempt), "duplicate tap must not start another worker")
        check(lifecycle.complete(attempt, currentSession: first, saved: false, submitted: false) == .keep,
              "early failure or Stop keeps the exact current editor")
        check(!lifecycle.isBlocked(attempt), "pre-import failure explicitly permits a retry")
        check(lifecycle.begin(attempt), "user may retry the exact draft after early failure")
        check(lifecycle.complete(attempt, currentSession: first, saved: false, submitted: true) == .uncertain,
              "Photos handoff without success is a separate outcome")
        check(lifecycle.isBlocked(attempt) && !lifecycle.begin(attempt), "same uncertain edit will not submit twice")
        var changed = edit
        changed.cycleFraming()
        let otherAngle = ReviewTransformDraftLifecycle.Attempt(session: first, edit: changed)
        check(lifecycle.begin(otherAngle), "a deliberate different edit is not the previous Photos request")
        check(lifecycle.complete(otherAngle, currentSession: reopened, saved: true, submitted: true) == .stale,
              "a late save on a previous editor cannot close the reopened editor")
        check(lifecycle.begin(sameEditReopened), "new editor has its own identity and request")
        check(lifecycle.complete(sameEditReopened, currentSession: reopened, saved: true, submitted: true) == .close,
              "only the active editor's confirmed copy closes its draft")
        lifecycle.discard(session: first)
        check(!lifecycle.isBlocked(attempt), "closing the old editor releases only its duplicate protection")
        let firstItem = NSObject(), nextItem = NSObject()
        let demand = ReviewTransformPreviewDemand(sessionID: first, itemID: ObjectIdentifier(firstItem), attempt: 0, foreground: true)
        let reopenedDemand = ReviewTransformPreviewDemand(sessionID: reopened, itemID: ObjectIdentifier(firstItem), attempt: 0, foreground: true)
        let nextMedia = ReviewTransformPreviewDemand(sessionID: first, itemID: ObjectIdentifier(nextItem), attempt: 0, foreground: true)
        let retry = ReviewTransformPreviewDemand(sessionID: first, itemID: ObjectIdentifier(firstItem), attempt: 1, foreground: true)
        let background = ReviewTransformPreviewDemand(sessionID: first, itemID: ObjectIdentifier(firstItem), attempt: 0, foreground: false)
        let closed = ReviewTransformPreviewDemand(sessionID: nil, itemID: ObjectIdentifier(firstItem), attempt: 0, foreground: true)
        check(demand.owns(demand, cancelled: false), "exact active request may publish once to its editor")
        check(!demand.owns(reopenedDemand, cancelled: false), "same asset and item newly opened is a different editor")
        check(!demand.owns(nextMedia, cancelled: false), "replaced player item cannot receive old geometry")
        check(!demand.owns(retry, cancelled: false) && retry.owns(retry, cancelled: false), "Retry invalidates the first attempt")
        check(!demand.owns(background, cancelled: false) && !background.owns(background, cancelled: false),
              "background never receives new inline preview readiness")
        check(!demand.owns(demand, cancelled: true), "task cancellation wins an otherwise identical return to foreground")
        check(!demand.owns(nil, cancelled: false) && !closed.owns(closed, cancelled: false), "cancel or close rejects success and error alike")
        check(demand == ReviewTransformPreviewDemand(sessionID: first, itemID: ObjectIdentifier(firstItem), attempt: 0, foreground: true),
              "returning with the same already prepared item doesn't require a new asset read")
        print("PASS \(passed) inline video crop lifecycle and preview ownership fixtures")
    }
}
