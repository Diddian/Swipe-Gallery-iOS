import Foundation
import CoreGraphics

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
        // Mode is independent of remembered preset; freeform uses precisely
        // the normalized frame that the export consumes.
        let source = CGSize(width: 320, height: 240)
        var video = ReviewMediaTransform()
        check(video.frameMode == .original && video.templateControlLabel == "1:1" &&
              !video.hasChanges, "initial Original is a no-op and numeric rail previews the next lock")
        video.cycleFraming()
        check(video.frameMode == .locked && video.templateControlLabel == "1:1" &&
              video.cropRect(in: source, evenPixels: true) == CGRect(x: 40, y: 0, width: 240, height: 240),
              "top rail applies center square preset")
        video.cycleFrameMode(displaySize: source)
        check(video.frameMode == .freeform && video.templateControlLabel == "4:5" &&
              video.freeformRect == CGRect(x: 0.125, y: 0, width: 0.75, height: 1),
              "bottom Freeform preserves current crop, top rail previews next template")
        video.setFreeformRect(CGRect(x: 0.1, y: 0.2, width: 0.5, height: 0.4))
        check(video.cropRect(in: source, evenPixels: true) == CGRect(x: 32, y: 48, width: 160, height: 96),
              "freeform selection exports exact normalized rectangle in displayed coordinates")
        check(video.previewPresentation.frameMode == .original && !video.previewPresentation.hasChanges &&
              video.hasChanges && !video.isRotationOnly, "guide preview shows full source but actual free crop is an edit")
        let canonicalPreview = video.previewPresentation
        for index in 1...100 {
            let width = CGFloat(index) / 200 + 0.1
            video.setFreeformRect(CGRect(x: 0.1, y: 0.2, width: width, height: 0.4))
            check(video.previewPresentation == canonicalPreview,
                  "handle movement only changes guide, not player composition")
        }
        video.setFreeformRect(CGRect(x: 0.1, y: 0.2, width: 0.5, height: 0.4))
        video.rotateClockwise()
        let turned = video.freeformRect
        check(abs(turned.minX - 0.4) < 0.000001 && abs(turned.minY - 0.1) < 0.000001 &&
              abs(turned.width - 0.4) < 0.000001 && abs(turned.height - 0.5) < 0.000001,
              "rotation moves selected rectangle with image")
        check(video.videoGeometry(natural: source, preferred: .identity)?.renderedSize == CGSize(width: 96, height: 160),
              "rotated freeform output dimensions match the guide")
        check(video.cropRect(in: CGSize(width: 240, height: 320), evenPixels: true) ==
              CGRect(x: 96, y: 32, width: 96, height: 160),
              "rotated integral pixel origin must not drift left by an ULP")
        var cycle = ReviewMediaTransform()
        cycle.cycleFrameMode(displaySize: source)
        cycle.cycleFrameMode(displaySize: source)
        cycle.setFreeformRect(CGRect(x: 0.1, y: 0.2, width: 0.5, height: 0.4))
        let exactTurns = [
            CGRect(x: 32, y: 48, width: 160, height: 96),
            CGRect(x: 96, y: 32, width: 96, height: 160),
            CGRect(x: 128, y: 96, width: 160, height: 96),
            CGRect(x: 48, y: 128, width: 96, height: 160),
            CGRect(x: 32, y: 48, width: 160, height: 96)
        ]
        for (index, expected) in exactTurns.enumerated() {
            let display = index.isMultiple(of: 2) ? source : CGSize(width: 240, height: 320)
            check(cycle.cropRect(in: display, evenPixels: true) == expected,
                  "all four turns preserve exact intended pixel origin and size: turn \(index)")
            if index < 4 { cycle.rotateClockwise() }
        }
        check(cycle.quarterTurns == 0, "four turns recover the original orientation")
        cycle.setFreeformRect(CGRect(x: 0.3, y: 0.3, width: 0.4, height: 0.4))
        cycle.rotateClockwise()
        check(cycle.cropRect(in: CGSize(width: 240, height: 320), evenPixels: true) ==
              CGRect(x: 72, y: 96, width: 96, height: 128),
              "intersection arithmetic cannot shrink integral even output by two pixels")
        cycle = ReviewMediaTransform()
        cycle.cycleFrameMode(displaySize: source)
        cycle.cycleFrameMode(displaySize: source)
        cycle.setFreeformRect(CGRect(x: 0.1, y: 0.2, width: 0.5, height: 0.4))
        check(cycle.cropRect(in: CGSize(width: 321, height: 241), evenPixels: true) ==
              CGRect(x: 32, y: 48, width: 160, height: 96),
              "odd natural dimensions still produce bounded even pixels")
        cycle.rotateClockwise()
        check(cycle.cropRect(in: CGSize(width: 241, height: 321), evenPixels: true) ==
              CGRect(x: 96, y: 32, width: 96, height: 160),
              "odd rotated dimensions remain conservatively floored")
        cycle = ReviewMediaTransform()
        cycle.cycleFrameMode(displaySize: source)
        cycle.cycleFrameMode(displaySize: source)
        cycle.setFreeformRect(CGRect(x: (32 - 0.00000001) / 320, y: 0.2,
                                     width: (160 - 0.00000001) / 320, height: 0.4))
        check(cycle.cropRect(in: source, evenPixels: true) ==
              CGRect(x: 31, y: 48, width: 158, height: 96),
              "true subpixel values are not rounded up, even immediately below an integer")
        cycle.setFreeformRect(CGRect(x: 0.6, y: 0.6, width: 0.4000005, height: 0.4))
        let bounded = cycle.cropRect(in: source, evenPixels: true)
        check(cycle.freeformRect.maxX <= 1 &&
              bounded.map { $0.maxX <= source.width && $0.maxY <= source.height } == true,
              "only actual boundary overshoot is clamped, within the accepted tiny gesture tolerance")

        video.cycleFrameMode(displaySize: CGSize(width: 240, height: 320))
        check(video.frameMode == .original && video.isRotationOnly,
              "bottom Original removes crop but retains intentional turn and fast metadata route")
        video.cycleFrameMode(displaySize: CGSize(width: 240, height: 320))
        check(video.frameMode == .locked && video.templateControlLabel == "1:1",
              "mode toggle never advances remembered top template")
        video.cycleFrameMode(displaySize: CGSize(width: 240, height: 320))
        check(video.frameMode == .freeform && video.freeformRect == turned,
              "returning Freeform restores user's remembered selection")
        video.cycleFraming()
        check(video.frameMode == .locked && video.templateControlLabel == "4:5", "top preset locks the chosen ratio directly")
        let tiny = ReviewMediaTransform.resizedFreeform(.init(x: 0, y: 0, width: 1, height: 1),
            corner: .bottomRight, translation: CGSize(width: -3, height: -4))
        check(abs(tiny.width - 0.06) < 0.000001 && abs(tiny.height - 0.06) < 0.000001,
              "edge dragging cannot shrink below safe minimum")
        let moved = ReviewMediaTransform.movedFreeform(.init(x: 0.2, y: 0.2, width: 0.5, height: 0.5),
                                                       translation: CGSize(width: 5, height: -5))
        check(moved == CGRect(x: 0.5, y: 0, width: 0.5, height: 0.5),
              "dragging crop frame stays in the source")
        var fullFrame = ReviewMediaTransform()
        fullFrame.cycleFrameMode(displaySize: source)
        fullFrame.cycleFrameMode(displaySize: source)
        fullFrame.setFreeformRect(ReviewMediaTransform.unitFrame)
        check(!fullFrame.hasChanges, "full Freeform with no rotation is not a copy request")
        fullFrame.rotateClockwise()
        check(fullFrame.isRotationOnly, "full Freeform with a turn retains lossless rotate eligibility")
        fullFrame = ReviewMediaTransform()
        check(!fullFrame.hasChanges && fullFrame.frameMode == .original, "Reset clears rotations, crop and remembered mode")

        print("PASS \(passed) inline video crop lifecycle and preview ownership fixtures")
    }
}
