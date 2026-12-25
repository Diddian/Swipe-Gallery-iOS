#!/usr/bin/env python3
"""Check gesture separation and shared Gallery destination against exact source."""
from pathlib import Path
import sys
root = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parents[1]
def read(n): return (root / "SwipeGallery" / (n + ".swift")).read_text()
gesture, card, app = map(read, ["ReviewStageGesture", "ReviewCard", "SwipeGalleryApp"])
tests = (root / "SwipeGalleryUITests/GalleryFlowTests.swift").read_text()
runner = (root / "scripts/run-disposable-simulator-qa.sh").read_text()
hold = gesture.partition("func didHold(")[2].partition("func didPinch")[0]
present = card.partition("private func presentGrid()")[2].partition("private func mountedMedia")[0]
checks = {
    "pinch has exactly one guarded zoom owner and no route or preview":
        "ReviewPinchSession" in gesture and "pinchSession.factor(recognizer.scale)" in gesture and "parent.pinch(factor, recognizer.location" in gesture and "pinchSession.invalidate()" in gesture and "run.maximumContacts > 2" in gesture and "GalleryPinch" not in gesture and "pinchPreview" not in gesture and "galleryPinchScale" not in card,
    "hold has independent pinch-and-consumption policy, not review zoom policy":
        "var acceptsMetadataHold: Bool { !pinched && !metadataHoldClaimed }" in gesture and "run.claimMetadataHold()" in hold and "!zoomed" not in hold and "parent.zoomed" not in hold,
    "stationary single recognizer dispatches once at 300ms before release and no edit": "recognizer.state == .began, !parent.disabled" in hold and ".ended" not in hold and "recognizer.numberOfTouches == 1" in hold and "hold.minimumPressDuration = 0.30" in gesture and
        "hold.allowableMovement = 11" in gesture and "guard !disabled, !editing" in present and "disabled: disabled || editing" in card,
    "new clean touch restores hold but a second contact invalidates it": "pinched = false" in gesture.partition("if activeContacts == 0 {")[2].partition("}")[0] and
        "if activeContacts + newContacts > 1 { pinched = true }" in gesture and "run.cancelReviewActions()" in gesture and "run.claimMetadataHold()" in hold and "metadataHoldClaimed = true" in gesture,
    "edge taps and delete/keep swipe retain the separate zoom guard":
        gesture.count("run.acceptsSingleFingerAction(zoomed: parent.zoomed)") >= 3 and
        "func acceptsSingleFingerAction(zoomed: Bool) -> Bool { !pinched && !metadataHoldClaimed && !zoomed }" in gesture and
        "if panStartedZoomed" in gesture and "parent.pan(" in gesture,
    "hold and VoiceOver share information; explicit tool and VoiceOver share gallery route":
        "hold: openCompactInformation" in card and 'identifier: "open-grid", enabled: galleryNavigationAllowed, iconOnly: true, action: presentGrid' in card and 'Text("Show information")) { openCompactInformation() }' in card and 'Text("Open gallery grid")) { presentGrid() }' in card and "player?.pause()" in present and "showGrid()" in present and "guard galleryNavigationAllowed" in present and "galleryNavigationAllowed: store.canRead && !store.working && !headerEditing && !mediaCopyJob.isActive" in app,
    "shared navigation preserves the exact Gallery tile and Reduce Motion":
        "showGrid: { openGrid(from: asset) }, motion: reduceMotion ? nil : mediaMotion" in app and
        "matchedAssetID = asset?.localIdentifier" in app and "scrollAnchor = matchedAssetID" in app,
    "native photo flow tests zoom, same photo, and no new queue decision":
        "Stationary hold opens compact information from a zoomed photo" in tests and "Magnified pinch returns only to fit" in tests and "Fresh inward pinch at fit stays in Review" in tests and "Gallery preserves the photo anchor" in tests and "try openGalleryFromReviewTools(app)" in tests and
        "The new review card begins at its normal viewing scale" in tests and "The pinch itself is not a Gallery action" in tests,
    "native video flow extends existing zoomed poster handoff with same video return":
        "Video hold opens compact information" in tests and "Zoomed video returns to fit without leaving review" in tests and "Fresh inward pinch from video fit stays in Review" in tests and "sameVideo.tap()" in tests and
        "Mounting the AVPlayer must preserve poster zoom" in tests,
    "required native suite keeps both affected cases and the recovery fixture":
        all(n in runner for n in ("testPhotoCropOrientationModesAndSaveStayInline", "testVideoTransportDoesNotResizeHeldCanvas",
                                  "testStillCropReceiptSurvivesRelaunchWithoutPhotosWrite")),
}
for name,x in checks.items(): print(("PASS " if x else "FAIL ") + name)
print(f"{sum(bool(x) for x in checks.values())}/{len(checks)} zoomed Gallery hold checks")
sys.exit(not all(checks.values()))
