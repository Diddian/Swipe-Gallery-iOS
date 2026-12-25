import Foundation
import CoreGraphics

@main
struct ReviewZoomRegression {
    static func main() {
        var count = 0
        func check(_ actual: @autoclosure () -> Bool, _ subject: String) {
            guard actual() else { fatalError("FAIL: \(subject)") }
            count += 1
        }
        let area = CGSize(width: 400, height: 600)
        let landscapeVideo = CGSize(width: 1600, height: 900)
        let c = CGPoint(x: 200, y: 300)
        let base = ReviewZoomViewport()
        check(base.panned(by: CGSize(width: 120, height: 200), in: area, media: landscapeVideo) == base, "never pan at 1×")
        let zoom = base.magnified(by: 2, around: CGPoint(x: 160, y: 300), in: area, media: landscapeVideo)
        check(zoom.isZoomed && zoom.scale == 2 && zoom.offset.width == 40, "pinch stays anchored under fingers")
        let pan = zoom.panned(by: CGSize(width: 1000, height: 900), in: area, media: landscapeVideo)
        check(pan.offset == CGSize(width: 200, height: 0), "pans only along media overflow")
        let composed = pan.videoPresentation(isEditing: true)
        check(composed.scale == 1 && composed.offset == .zero, "entering video crop neutralizes both viewing-only axes")
        check(pan.videoPresentation(isEditing: false) == pan, "cancel or return restores the exact review viewport")
        check(base.videoPresentation(isEditing: true) == base, "starting edit without previously zooming is unchanged")
        let capped = zoom.magnified(by: 10, around: c, in: area, media: landscapeVideo)
        check(capped.scale == 4, "zoom cap avoids extreme scale")
        check(zoom.magnified(by: 0.1, around: c, in: area, media: landscapeVideo) == base, "pinch-out resets pan at 1×")
        check(zoom.magnified(by: .infinity, around: c, in: area, media: landscapeVideo) == zoom, "nonfinite gesture ignored")
        let portrait = CGSize(width: 1600, height: 2400)
        let zoomedPhoto = base.magnified(by: 2, around: c, in: area, media: portrait)
        check(zoomedPhoto.panned(by: CGSize(width: -900, height: -1600), in: area, media: portrait).offset
                == CGSize(width: -200, height: -300), "portrait photo pans on both overfilled axes")
        check(ReviewZoomViewport.fittedContent(media: landscapeVideo, in: area) == CGSize(width: 400, height: 225),
              "video geometry respects aspect fit, not the entire stage")
        let smallPoster = CGSize(width: 320, height: 180)
        let posterRequest = base.magnified(by: 2, around: CGPoint(x: 160, y: 300), in: area, media: smallPoster)
        let beforePlayer = posterRequest.previewPresentation(isEditing: false, media: smallPoster, in: area)
        check(beforePlayer.isZoomed && beforePlayer.offset.width == 40, "a real cached poster already supports anchored viewing zoom")
        check(beforePlayer.clamped(in: area, media: landscapeVideo) == beforePlayer, "native dimensions with same display aspect preserve the exact viewport")
        let tallPoster = beforePlayer.previewPresentation(isEditing: false, media: portrait, in: area)
        check(tallPoster.scale == beforePlayer.scale, "media handoff only clamps offsets and never snaps scale to 1x")
        check(beforePlayer.previewPresentation(isEditing: true, media: smallPoster, in: area) == base,
              "an editing fallback poster never inherits review zoom")
        check(beforePlayer.previewPresentation(isEditing: false, media: smallPoster, in: area) == beforePlayer,
              "leaving edit returns to the restored poster viewing zoom")
        var touches = ReviewTouchRun()
        touches.begin(activeContacts: 0, newContacts: 1)
        check(touches.acceptsSingleFingerAction(zoomed: false), "real one finger can browse, hold, or review")
        touches.begin(activeContacts: 1, newContacts: 1)
        check(!touches.acceptsSingleFingerAction(zoomed: false), "second contact cancels even with no pinch scaling")
        touches.cancelReviewActions()
        check(!touches.acceptsSingleFingerAction(zoomed: false), "pinching back to 1× does not resurrect decision")
        touches.begin(activeContacts: 0, newContacts: 2)
        check(!touches.acceptsSingleFingerAction(zoomed: false), "simultaneous touches are blocked")
        touches.begin(activeContacts: 0, newContacts: 1)
        check(touches.acceptsSingleFingerAction(zoomed: false), "subsequent deliberate taps still work")
        check(!touches.acceptsSingleFingerAction(zoomed: true), "zoomed single-finger drag pans without review")
        check(touches.acceptsMetadataHold, "fresh stationary press opens compact information even while viewport remains zoomed")
        touches.begin(activeContacts: 1, newContacts: 1)
        check(!touches.acceptsMetadataHold, "adding a contact invalidates the hold even without a pinch transform")
        touches.cancelReviewActions()
        check(!touches.acceptsMetadataHold, "ending a pinch cannot become a metadata press")
        touches.begin(activeContacts: 0, newContacts: 2)
        check(!touches.acceptsMetadataHold, "two contacts started together cannot open information")
        touches.begin(activeContacts: 0, newContacts: 1)
        check(touches.acceptsMetadataHold && !touches.acceptsSingleFingerAction(zoomed: true),
              "next independent press opens information without unlocking review decisions")
        check(touches.claimMetadataHold(), "one fresh stationary touch claims information on recognition")
        check(!touches.claimMetadataHold(), "same hold cannot dispatch twice")
        check(!touches.acceptsMetadataHold && !touches.acceptsSingleFingerAction(zoomed: false),
              "claimed hold cannot later publish a tap or review decision")
        touches.begin(activeContacts: 1, newContacts: 1)
        check(!touches.claimMetadataHold() && touches.pinched, "later pinch cannot resurrect claimed hold")
        touches.begin(activeContacts: 0, newContacts: 1)
        check(touches.acceptsMetadataHold && touches.acceptsSingleFingerAction(zoomed: false),
              "only a separate new contact restores deliberate actions")
        touches.begin(activeContacts: 1, newContacts: 1)
        check(!touches.claimMetadataHold(), "pinch before threshold never claims information")
        touches.begin(activeContacts: 0, newContacts: 1, reviewReady: false)
        check(!touches.reviewReadyAtStart && touches.acceptsSingleFingerAction(zoomed: false),
              "blank touch can browse but cannot become a review decision")
        touches.begin(activeContacts: 1, newContacts: 0, reviewReady: true)
        check(!touches.reviewReadyAtStart, "poster arriving during the touch does not retrospectively authorize it")
        touches.begin(activeContacts: 0, newContacts: 1, reviewReady: true)
        check(touches.reviewReadyAtStart, "a new touch after poster arrival is review-ready")
        var pinch = ReviewPinchSession()
        pinch.begin(eligible: true)
        check(pinch.factor(0.55) == 0.55, "fit-origin pinch has only a zoom factor")
        check(pinch.factor(0.55) == 0.55, "repeated contraction remains zoom-only")
        check(pinch.finish() && !pinch.finish(), "completed viewing gesture reports once")
        check(pinch.factor(2) == nil, "ended gesture cannot revive")
        pinch.begin(eligible: true)
        check(pinch.factor(2) == 2, "outward zoom")
        check(pinch.factor(0.35) == 0.35, "return to fit zoom")
        check(pinch.finish(), "viewing zoom completes")
        pinch.begin(eligible: false)
        check(pinch.factor(2) == nil && !pinch.finish(), "ineligible contact cannot zoom")
        pinch.begin(eligible: true)
        pinch.invalidate()
        check(pinch.factor(0.55) == nil && !pinch.finish(), "cancelled or changed context cannot zoom")
        pinch.begin(eligible: true)
        check(pinch.factor(.nan) == nil && !pinch.finish(), "invalid scale cancels the contact")
        pinch.begin(eligible: true)
        check(pinch.factor(0) == nil && !pinch.finish(), "zero scale cancels")
        touches.begin(activeContacts:0,newContacts:2);touches.begin(activeContacts:2,newContacts:1)
        check(touches.maximumContacts==3,"third contact invalidates viewing pinch")
        print("PASS \(count) viewport and touch-arbitration checks")
    }
}
