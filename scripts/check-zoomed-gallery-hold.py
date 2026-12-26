#!/usr/bin/env python3
"""Check gesture separation and shared Gallery destination against exact source."""
from pathlib import Path
import sys
root = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parents[1]
def read(n): return (root / "SwipeGallery" / (n + ".swift")).read_text()
gesture, card, app, ui, grid = map(read, ["ReviewStageGesture", "ReviewCard", "SwipeGalleryApp", "GalleryExperienceViews", "PhotoGrid"])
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
    "hold and VoiceOver share information; persistent Library and VoiceOver share gallery route":
        "hold: openCompactInformation" in card and 'item("Library", symbol:' in ui and 'identifier: "open-grid", index: 1' in ui and "GalleryRouteDock(selected:" in app and 'else if route != .grid, store.canRead { openGrid() }' in app and "private func openGrid() {" in app and "dismissReviewLayer(to: asset)" in app.partition("private func openGrid() {")[2].partition("private func openGrid(from")[0] and "else { openGrid(from: displayedAsset) }" in app and 'identifier: "open-grid"' not in card and 'Text("Show information")) { openCompactInformation() }' in card and 'Text("Open gallery grid")) { presentGrid() }' in card and "player?.pause()" in present and "showGrid()" in present and "guard galleryNavigationAllowed" in present and "galleryNavigationAllowed: store.canRead && !store.working && !headerEditing && !mediaCopyJob.isActive" in app,
    "shared navigation preserves the exact Gallery tile and Reduce Motion":
        "showGrid: { if ordinaryReviewLayer { dismissReviewLayer(to: asset) } else { openGrid(from: asset) } }" in app and
        "dismissToLibrary: { handleReviewDismiss($0, asset: asset) }" in app and
        "matchedAssetID = asset?.localIdentifier" in app and "if trackedTileIdentity != matchedAssetID || trackedTileFrame == nil { scrollAnchor = matchedAssetID }" in app and
        "if reviewLayer.target == nil { scrollAnchor = asset.localIdentifier }" in app and "reviewLayer.ticket == ticket else { return }\n            guard displayedAsset?.fingerprint == fingerprint" in app and
        "if trackedTileID == id { onTrackedTileFrame?(id, tileFrames.isVisible(frame) ? frame : .zero) }" in grid and
        "guard let frame = frames[id], isVisible(frame) else { return nil }" in grid and "if trackedTileIdentity == id { trackedTileIdentity = nil; trackedTileFrame = nil }" in app and
        "GalleryReviewMediaLayer(state: reviewLayer, reduceMotion: reduceMotion)" in app and "reduceMotion ? nil : .easeOut(duration: 0.24)" in app,
    "downward dismissal owns only the existing safe fit gesture and never publishes another action":
        "ReviewLibraryDismissSession" in gesture and "recognizer.translation(in: recognizer.view?.window)" in gesture and
        "axis == .downward, libraryReadyAtStart, parent.libraryDismissAvailable" in gesture and "dismissSession.shouldCommit" in gesture and
        "parent.libraryDismiss(.committed)" in gesture and "else if axis == .horizontal, run.reviewReadyAtStart, parent.decisionAvailable" in gesture and
        "cancelLibraryDismiss()" in hold and "libraryDismissAvailable: canDecideMedia && hasVisibleMedia && !practiceOnly && galleryNavigationAllowed && dismissToLibrary != nil" in card and
        "displayedAsset?.fingerprint == asset.fingerprint" in app.partition("private func handleReviewDismiss(")[2].partition("switch event")[0] and
        "reviewLayer.fingerprint == asset.fingerprint" in app.partition("private func handleReviewDismiss(")[2].partition("private func dismissReviewLayer(")[0] and
        "if reviewLayer.phase == .settled" in app.partition("private func dismissReviewLayer(")[2].partition("private func openReviewLayer(")[0] and
        gesture.count("let pan = UIPanGestureRecognizer(") == 1 and gesture.count("let hold = UILongPressGestureRecognizer(") == 1,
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
