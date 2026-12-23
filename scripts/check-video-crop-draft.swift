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
        print("PASS \(passed) inline video crop lifecycle fixtures")
    }
}
