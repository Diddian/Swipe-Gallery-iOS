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

/// A fit-origin inward pinch is a distinct, release-committed route intent.
/// A gesture beginning magnified, or one that zooms outwards past 1.01,
/// remains a viewing zoom for the entire contact run.
struct ReviewGalleryPinchIntent {
    static let commitScale: CGFloat = 0.80
    enum Update: Equatable {
        case none
        case preview(CGFloat)
        case zoom(CGFloat)
    }
    private(set) var active = false
    private(set) var galleryCandidate = false
    private(set) var cumulative: CGFloat = 1

    mutating func begin(atFit: Bool, eligible: Bool) {
        active = true
        galleryCandidate = atFit && eligible
        cumulative = 1
    }

    mutating func update(factor: CGFloat) -> Update {
        guard active else { return .none }
        guard factor.isFinite && factor > 0 else { invalidate(); return .none }
        guard galleryCandidate else { return .zoom(factor) }
        let next = cumulative * factor
        guard next.isFinite, next > 0 else { invalidate(); return .none }
        cumulative = max(0.01, next)
        if cumulative > 1.01 {
            galleryCandidate = false
            // Resume the normal zoom owner from the true cumulative fit scale,
            // not the latest reverse delta after the inward preview.
            return .zoom(cumulative)
        }
        return .preview(max(0.84, min(1, cumulative)))
    }

    mutating func finish(stillEligible: Bool, atFit: Bool) -> Bool {
        let commit = active && galleryCandidate && stillEligible && atFit && cumulative <= Self.commitScale
        invalidate()
        return commit
    }

    mutating func invalidate() {
        active = false
        galleryCandidate = false
        cumulative = 1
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
    let galleryAvailable: Bool
    let tap: (CGPoint) -> Void
    let hold: () -> Void
    let galleryPinch: () -> Void
    let pinchPreview: (CGFloat) -> Void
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
        private var galleryIntent = ReviewGalleryPinchIntent()
        private var priorPan = CGPoint.zero
        private var panStartedZoomed = false

        init(_ parent: ReviewStageGesture) { self.parent = parent }

        func updateParent(_ next: ReviewStageGesture) {
            if next.contextID != parent.contextID || next.disabled || (!next.galleryAvailable && galleryIntent.galleryCandidate) {
                galleryIntent.invalidate()
            }
            parent = next
        }

        func onTouchStart(_ existing: Int, _ joined: Int) {
            run.begin(activeContacts: existing, newContacts: joined, reviewReady: parent.decisionAvailable)
            if run.pinched { parent.reviewDrag(.zero) }
            if run.maximumContacts > 2 { galleryIntent.invalidate(); parent.pinchPreview(1) }
        }

        @objc func didTap(_ recognizer: UITapGestureRecognizer) {
            guard !parent.disabled, run.acceptsSingleFingerAction(zoomed: parent.zoomed) else { return }
            parent.tap(recognizer.location(in: recognizer.view))
        }

        @objc func didHold(_ recognizer: UILongPressGestureRecognizer) {
            guard recognizer.state == .began, !parent.disabled,
                  recognizer.numberOfTouches == 1, parent.galleryAvailable, run.reviewReadyAtStart, run.claimMetadataHold() else { return }
            parent.reviewDrag(.zero)
            parent.hold()
            #if DEBUG && targetEnvironment(simulator)
            if ProcessInfo.processInfo.environment["SWIPE_GALLERY_TEST_DISPOSABLE_PHOTOS"] == "1" {
                GalleryDiagnostics.record("review.metadata-hold.began")
            }
            #endif
        }

        @objc func didPinch(_ recognizer: UIPinchGestureRecognizer) {
            guard !parent.disabled, !run.metadataHoldClaimed else {
                galleryIntent.invalidate(); parent.pinchPreview(1); return
            }
            // Do not infer a second gesture from returning a magnified view to fit.
            // Every route intent is tied to one newly begun two-contact run.
            if recognizer.state == .began {
                galleryIntent.begin(atFit: !parent.zoomed,
                    eligible: parent.galleryAvailable && run.reviewReadyAtStart && run.maximumContacts <= 2 && recognizer.numberOfTouches == 2)
            }
            switch recognizer.state {
            case .began, .changed, .ended:
                run.cancelReviewActions()
                parent.reviewDrag(.zero)
                if run.maximumContacts > 2 || (!parent.galleryAvailable && galleryIntent.galleryCandidate) {
                    galleryIntent.invalidate(); parent.pinchPreview(1)
                }
                let location = recognizer.location(in: recognizer.view)
                switch galleryIntent.update(factor: recognizer.scale) {
                case .preview(let scale): parent.pinchPreview(scale)
                case .zoom(let factor): parent.pinchPreview(1); parent.pinch(factor, location)
                case .none: parent.pinchPreview(1)
                }
                recognizer.scale = 1
                if recognizer.state == .ended {
                    let commit = galleryIntent.finish(stillEligible: parent.galleryAvailable && run.maximumContacts == 2,
                                                       atFit: !parent.zoomed)
                    if commit {
                        parent.galleryPinch()
                        #if DEBUG && targetEnvironment(simulator)
                        if ProcessInfo.processInfo.environment["SWIPE_GALLERY_TEST_DISPOSABLE_PHOTOS"] == "1" {
                            GalleryDiagnostics.record("review.gallery-pinch.ended")
                        }
                        #endif
                    }
                    parent.pinchPreview(1)
                }
            case .cancelled, .failed:
                galleryIntent.invalidate()
                parent.pinchPreview(1)
                parent.reviewDrag(.zero)
            default: break
            }
        }

        @objc func didPan(_ recognizer: UIPanGestureRecognizer) {
            let translation = recognizer.translation(in: recognizer.view)
            if recognizer.state == .began {
                priorPan = .zero
                panStartedZoomed = parent.zoomed
            }
            defer { priorPan = translation }
            guard !parent.disabled, !run.pinched, !run.metadataHoldClaimed, recognizer.numberOfTouches <= 1 else {
                parent.reviewDrag(.zero)
                return
            }
            let dragged = CGSize(width: translation.x, height: translation.y)
            switch recognizer.state {
            case .began, .changed:
                if panStartedZoomed {
                    parent.pan(CGSize(width: translation.x - priorPan.x, height: translation.y - priorPan.y))
                } else if run.reviewReadyAtStart, parent.decisionAvailable,
                          run.acceptsSingleFingerAction(zoomed: parent.zoomed) {
                    parent.reviewDrag(dragged)
                }
            case .ended:
                if !panStartedZoomed, run.reviewReadyAtStart, parent.decisionAvailable,
                   run.acceptsSingleFingerAction(zoomed: parent.zoomed) {
                    let velocity = recognizer.velocity(in: recognizer.view)
                    let prediction = CGSize(width: dragged.width + velocity.x * 0.16,
                                            height: dragged.height + velocity.y * 0.16)
                    parent.reviewEnd(dragged, prediction)
                }
                parent.reviewDrag(.zero)
            case .cancelled, .failed:
                parent.reviewDrag(.zero)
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
