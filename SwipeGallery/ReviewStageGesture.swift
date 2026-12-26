import Foundation
import CoreGraphics

#if canImport(UIKit)
import SwiftUI
import UIKit
#endif

/// Keeps every single-finger action from publishing once the touch sequence includes a pinch.
struct ReviewTouchRun {
    private(set) var pinched = false
    private(set) var metadataHoldClaimed = false
    private(set) var reviewReadyAtStart = false
    private(set) var maximumContacts = 0

    mutating func begin(activeContacts: Int, newContacts: Int, reviewReady: Bool = true) {
        if activeContacts == 0 {
            pinched = false
            metadataHoldClaimed = false
            maximumContacts = 0
            reviewReadyAtStart = reviewReady
        }
        maximumContacts = max(maximumContacts, activeContacts + newContacts)
        if activeContacts + newContacts > 1 { pinched = true }
    }

    mutating func cancelReviewActions() { pinched = true }
    func acceptsSingleFingerAction(zoomed: Bool) -> Bool { !pinched && !metadataHoldClaimed && !zoomed }

    // A stationary hold opens compact information even while viewing a zoomed image.
    // The current press must still be a fresh, unambiguous single contact.
    var acceptsMetadataHold: Bool { !pinched && !metadataHoldClaimed }

    // Consume this contact run at recognition, not at lift. A held press
    // must not subsequently publish a tap, drag or another navigation.
    mutating func claimMetadataHold() -> Bool {
        guard acceptsMetadataHold else { return false }
        metadataHoldClaimed = true
        return true
    }
}

/// A fit-view downward dismissal and horizontal decision are mutually exclusive
/// for the lifetime of a single pan. Once locked, reversing across the other
/// axis can cancel the gesture, but can never publish that other action.
enum ReviewLibraryDismissEvent {
    case changed(translation: CGSize, progress: CGFloat)
    case cancelled
    case committed
}

struct ReviewLibraryDismissSession {
    enum Axis: Equatable { case undecided, horizontal, downward, blocked }
    private(set) var axis: Axis = .undecided
    private(set) var published = false

    mutating func classify(_ travel: CGSize, eligible: Bool) -> Axis {
        guard axis == .undecided, travel.width.isFinite, travel.height.isFinite,
              max(abs(travel.width), abs(travel.height)) >= 12 else { return axis }
        if abs(travel.width) > abs(travel.height) * 1.3 { axis = .horizontal }
        else if abs(travel.height) > abs(travel.width) * 1.25 {
            axis = travel.height > 0 && eligible ? .downward : .blocked
        }
        return axis
    }

    static func commitDistance(height: CGFloat) -> CGFloat { min(140, max(80, height * 0.18)) }

    mutating func changed(_ travel: CGSize, height: CGFloat) -> ReviewLibraryDismissEvent? {
        guard axis == .downward, travel.width.isFinite, travel.height.isFinite, height.isFinite, height > 0 else { return nil }
        published = true
        // The parent receives window-space travel even while its card is
        // transformed. A reversal returns to fit without switching action.
        let y = max(0, travel.height)
        let x = min(y * 0.45, max(-y * 0.45, travel.width))
        return .changed(translation: CGSize(width: x, height: y), progress: min(1, y / max(1, height * 0.65)))
    }

    func shouldCommit(_ travel: CGSize, prediction: CGSize, height: CGFloat) -> Bool {
        guard axis == .downward, height.isFinite, height > 0,
              travel.width.isFinite, travel.height.isFinite, prediction.width.isFinite, prediction.height.isFinite,
              travel.height > abs(travel.width) * 1.15 else { return false }
        let settle = Self.commitDistance(height: height)
        if travel.height >= settle { return true }
        return travel.height >= 40 && prediction.height > abs(prediction.width) * 1.15
            && prediction.height >= settle + 20 && prediction.height - travel.height >= 28
    }

    mutating func cancel() -> Bool {
        let wasPublished = published
        axis = .blocked; published = false
        return wasPublished
    }
    mutating func finish() { axis = .blocked; published = false }
}

/// A two-contact gesture owns viewing zoom only. Cancellation, changed
/// context, and additional contacts cannot revive the same gesture.
struct ReviewPinchSession {
    private(set) var active = false

    mutating func begin(eligible: Bool) { active = eligible }
    mutating func factor(_ value: CGFloat) -> CGFloat? {
        guard active else { return nil }
        guard value.isFinite, value > 0 else { invalidate(); return nil }
        return value
    }
    mutating func invalidate() { active = false }
    mutating func finish() -> Bool {
        let completed = active
        invalidate()
        return completed
    }
}

struct ReviewZoomViewport: Equatable {
    static let limits: ClosedRange<CGFloat> = 1...4
    var scale: CGFloat = 1
    var offset = CGSize.zero

    var isZoomed: Bool { scale > 1.01 }

    /// The video edit already has the crop/export composition applied. Review
    /// zoom is only a viewing aid and must not crop the composed preview again.
    func videoPresentation(isEditing: Bool) -> Self {
        isEditing ? Self() : self
    }

    /// An actual local poster may be interactive before its high-quality
    /// photo/player arrives. Never leak this viewing aid into crop mode.
    func previewPresentation(isEditing: Bool, media: CGSize, in viewport: CGSize) -> Self {
        return isEditing ? Self() : clamped(in: viewport, media: media)
    }

    static func fittedContent(media: CGSize, in viewport: CGSize) -> CGSize {
        guard media.width > 0, media.height > 0, viewport.width > 0, viewport.height > 0 else { return viewport }
        let ratio = min(viewport.width / media.width, viewport.height / media.height)
        return CGSize(width: media.width * ratio, height: media.height * ratio)
    }

    func magnified(by factor: CGFloat, around location: CGPoint, in viewport: CGSize, media: CGSize) -> Self {
        guard factor.isFinite, factor > 0 else { return self }
        let next = min(Self.limits.upperBound, max(Self.limits.lowerBound, scale * factor))
        if next <= 1.01 { return Self() }
        let anchor = CGPoint(x: location.x - viewport.width / 2, y: location.y - viewport.height / 2)
        let ratio = next / scale
        return Self(scale: next, offset: CGSize(width: (1 - ratio) * anchor.x + ratio * offset.width,
                                                 height: (1 - ratio) * anchor.y + ratio * offset.height))
            .clamped(in: viewport, media: media)
    }

    func panned(by translation: CGSize, in viewport: CGSize, media: CGSize) -> Self {
        guard isZoomed, translation.width.isFinite, translation.height.isFinite else { return self }
        return Self(scale: scale, offset: CGSize(width: offset.width + translation.width,
                                                  height: offset.height + translation.height))
            .clamped(in: viewport, media: media)
    }

    func clamped(in viewport: CGSize, media: CGSize) -> Self {
        if !isZoomed { return Self() }
        let fitted = Self.fittedContent(media: media, in: viewport)
        let x = max(0, (fitted.width * scale - viewport.width) / 2)
        let y = max(0, (fitted.height * scale - viewport.height) / 2)
        return Self(scale: scale, offset: CGSize(width: min(x, max(-x, offset.width)),
                                                  height: min(y, max(-y, offset.height))))
    }
}

#if canImport(UIKit)
/// A single transparent native recognizer surface over the media, behind the actual video controls.
/// Tap, hold, standard one-finger swipes and pinch all share one contact lifetime.
struct ReviewStageGesture: UIViewRepresentable {
    let disabled: Bool
    let zoomed: Bool
    let decisionAvailable: Bool
    let contextID: String
    let metadataAvailable: Bool
    let libraryDismissAvailable: Bool
    let libraryDismiss: (ReviewLibraryDismissEvent) -> Void
    let tap: (CGPoint) -> Void
    let hold: () -> Void
    let pinch: (CGFloat, CGPoint) -> Void
    let pan: (CGSize) -> Void
    let reviewDrag: (CGSize) -> Void
    let reviewEnd: (CGSize, CGSize) -> Void

    final class Surface: UIView {
        var touchesStarted: ((Int, Int) -> Void)?
        private var contacts = Set<ObjectIdentifier>()

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
            touchesStarted?(contacts.count, touches.count)
            contacts.formUnion(touches.map(ObjectIdentifier.init))
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
            contacts.subtract(touches.map(ObjectIdentifier.init))
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
            contacts.subtract(touches.map(ObjectIdentifier.init))
        }
    }

    func makeUIView(context: Context) -> Surface {
        let surface = Surface()
        surface.backgroundColor = .clear
        surface.isOpaque = false
        surface.isMultipleTouchEnabled = true
        surface.touchAction(context.coordinator)
        return surface
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func updateUIView(_ uiView: Surface, context: Context) {
        context.coordinator.updateParent(self)
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: ReviewStageGesture
        private var run = ReviewTouchRun()
        private var pinchSession = ReviewPinchSession()
        private var priorPan = CGPoint.zero
        private var panStartedZoomed = false
        private var libraryReadyAtStart = false
        private var dismissSession = ReviewLibraryDismissSession()

        init(_ parent: ReviewStageGesture) { self.parent = parent }

        func updateParent(_ next: ReviewStageGesture) {
            if next.contextID != parent.contextID || next.disabled {
                pinchSession.invalidate()
            }
            if dismissSession.axis == .downward && (next.contextID != parent.contextID || next.disabled || next.zoomed || !next.libraryDismissAvailable) {
                if dismissSession.cancel() {
                    let previous = parent.libraryDismiss
                    // updateUIView itself is not a user event. Let the old
                    // parent invalidate only its captured presentation.
                    Task { @MainActor in previous(.cancelled) }
                }
            }
            parent = next
        }

        func onTouchStart(_ existing: Int, _ joined: Int) {
            if existing == 0 { libraryReadyAtStart = parent.libraryDismissAvailable }
            run.begin(activeContacts: existing, newContacts: joined, reviewReady: parent.decisionAvailable)
            if run.pinched { parent.reviewDrag(.zero); cancelLibraryDismiss() }
            if run.maximumContacts > 2 { pinchSession.invalidate() }
        }

        @objc func didTap(_ recognizer: UITapGestureRecognizer) {
            guard !parent.disabled, run.acceptsSingleFingerAction(zoomed: parent.zoomed) else { return }
            parent.tap(recognizer.location(in: recognizer.view))
        }

        @objc func didHold(_ recognizer: UILongPressGestureRecognizer) {
            guard recognizer.state == .began, !parent.disabled,
                  recognizer.numberOfTouches == 1, parent.metadataAvailable, run.reviewReadyAtStart, run.claimMetadataHold() else { return }
            parent.reviewDrag(.zero)
            cancelLibraryDismiss()
            parent.hold()
            #if DEBUG && targetEnvironment(simulator)
            if ProcessInfo.processInfo.environment["SWIPE_GALLERY_TEST_DISPOSABLE_PHOTOS"] == "1" {
                GalleryDiagnostics.record("review.metadata-hold.began")
            }
            #endif
        }

        @objc func didPinch(_ recognizer: UIPinchGestureRecognizer) {
            guard !parent.disabled, !run.metadataHoldClaimed else {
                pinchSession.invalidate(); return
            }
            if recognizer.state == .began {
                pinchSession.begin(eligible: run.reviewReadyAtStart &&
                    run.maximumContacts <= 2 && recognizer.numberOfTouches == 2)
            }
            switch recognizer.state {
            case .began, .changed, .ended:
                run.cancelReviewActions()
                parent.reviewDrag(.zero)
                cancelLibraryDismiss()
                if run.maximumContacts > 2 { pinchSession.invalidate() }
                if let factor = pinchSession.factor(recognizer.scale) {
                    parent.pinch(factor, recognizer.location(in: recognizer.view))
                }
                recognizer.scale = 1
                if recognizer.state == .ended {
                    let completed = pinchSession.finish()
                    #if DEBUG && targetEnvironment(simulator)
                    if completed && ProcessInfo.processInfo.environment["SWIPE_GALLERY_TEST_DISPOSABLE_PHOTOS"] == "1" {
                        GalleryDiagnostics.record("review.pinch-zoom.ended")
                    }
                    #endif
                }
            case .cancelled, .failed:
                pinchSession.invalidate()
                parent.reviewDrag(.zero)
                cancelLibraryDismiss()
            default: break
            }
        }

        private func cancelLibraryDismiss() {
            if dismissSession.cancel() { parent.libraryDismiss(.cancelled) }
        }

        @objc func didPan(_ recognizer: UIPanGestureRecognizer) {
            // UIKit's local coordinates change when the parent photo follows
            // the finger. Use the fixed window coordinate space throughout.
            let translation = recognizer.translation(in: recognizer.view?.window)
            if recognizer.state == .began {
                priorPan = .zero
                panStartedZoomed = parent.zoomed
                dismissSession = ReviewLibraryDismissSession()
            }
            defer { priorPan = translation }
            guard !parent.disabled, !run.pinched, !run.metadataHoldClaimed, recognizer.numberOfTouches <= 1 else {
                parent.reviewDrag(.zero)
                cancelLibraryDismiss()
                return
            }
            let dragged = CGSize(width: translation.x, height: translation.y)
            let height = recognizer.view?.window?.bounds.height ?? recognizer.view?.bounds.height ?? 0
            switch recognizer.state {
            case .began, .changed:
                if panStartedZoomed {
                    parent.pan(CGSize(width: translation.x - priorPan.x, height: translation.y - priorPan.y))
                } else if run.acceptsSingleFingerAction(zoomed: parent.zoomed) {
                    let axis = dismissSession.classify(dragged, eligible: libraryReadyAtStart && parent.libraryDismissAvailable)
                    if axis == .downward, let change = dismissSession.changed(dragged, height: height) {
                        parent.reviewDrag(.zero)
                        parent.libraryDismiss(change)
                    } else if axis == .horizontal, run.reviewReadyAtStart, parent.decisionAvailable {
                        parent.reviewDrag(dragged)
                    }
                }
            case .ended:
                if !panStartedZoomed, run.acceptsSingleFingerAction(zoomed: parent.zoomed) {
                    let velocity = recognizer.velocity(in: recognizer.view?.window)
                    let prediction = CGSize(width: dragged.width + velocity.x * 0.16,
                                            height: dragged.height + velocity.y * 0.16)
                    let axis = dismissSession.classify(dragged, eligible: libraryReadyAtStart && parent.libraryDismissAvailable)
                    if axis == .downward, libraryReadyAtStart, parent.libraryDismissAvailable,
                       dismissSession.shouldCommit(dragged, prediction: prediction, height: height) {
                        dismissSession.finish()
                        parent.libraryDismiss(.committed)
                        #if DEBUG && targetEnvironment(simulator)
                        if ProcessInfo.processInfo.environment["SWIPE_GALLERY_TEST_DISPOSABLE_PHOTOS"] == "1" {
                            GalleryDiagnostics.record("review.library-dismiss.committed")
                        }
                        #endif
                    } else if axis == .horizontal, run.reviewReadyAtStart, parent.decisionAvailable {
                        parent.reviewEnd(dragged, prediction)
                    } else { cancelLibraryDismiss() }
                } else { cancelLibraryDismiss() }
                parent.reviewDrag(.zero)
            case .cancelled, .failed:
                parent.reviewDrag(.zero)
                cancelLibraryDismiss()
            default: break
            }
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            gestureRecognizer is UIPinchGestureRecognizer || otherGestureRecognizer is UIPinchGestureRecognizer
        }
    }
}

private extension ReviewStageGesture.Surface {
    func touchAction(_ target: ReviewStageGesture.Coordinator) {
        touchesStarted = { [weak target] in target?.onTouchStart($0, $1) }
        let pinch = UIPinchGestureRecognizer(target: target, action: #selector(ReviewStageGesture.Coordinator.didPinch))
        let tap = UITapGestureRecognizer(target: target, action: #selector(ReviewStageGesture.Coordinator.didTap))
        let hold = UILongPressGestureRecognizer(target: target, action: #selector(ReviewStageGesture.Coordinator.didHold))
        hold.minimumPressDuration = 0.30
        hold.allowableMovement = 11
        let pan = UIPanGestureRecognizer(target: target, action: #selector(ReviewStageGesture.Coordinator.didPan))
        pan.maximumNumberOfTouches = 1
        tap.require(toFail: hold)
        for recognizer in [pinch, tap, hold, pan] {
            recognizer.delegate = target
            recognizer.cancelsTouchesInView = false
            recognizer.delaysTouchesBegan = false
            recognizer.delaysTouchesEnded = false
            addGestureRecognizer(recognizer)
        }
    }
}
#endif
