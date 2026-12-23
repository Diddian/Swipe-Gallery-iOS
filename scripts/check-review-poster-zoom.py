"""Portable integration gate: the loading poster and final media share viewing zoom."""
from pathlib import Path
import sys
root = Path(__file__).resolve().parents[1]
card = (Path(sys.argv[1]) if len(sys.argv) > 1 else root / "SwipeGallery/ReviewCard.swift").read_text()
gesture = (Path(sys.argv[2]) if len(sys.argv) > 2 else root / "SwipeGallery/ReviewStageGesture.swift").read_text()
stage = card.partition("private func gestureSurface")[2].partition("private var zoomMediaSize")[0]
poster = card.partition("} else if let poster = loadingPreview")[2].partition("} else if !loadingFailed")[0]
zoom_area = card.partition("private var zoomMediaSize")[2].partition("private func resetZoom")[0]
handoff = card.partition("private func load()")[2].partition("struct AssetThumbnail")[0]
checks = [
    ("native pinch works on any real visible media, including a still poster", "guard hasVisibleMedia else { return }" in stage and "parent.pinch(" in gesture),
    ("VoiceOver zoom uses the same visibility and edit gates", "guard !disabled, !editing, hasVisibleMedia else { return }" in zoom_area and 'Text("Zoom in")' in stage and 'Text("Reset zoom")' in stage),
    ("local poster dimensions contribute to the current viewport", "loadingPreview?.size" in zoom_area and "asset.pixelWidth" in zoom_area),
    ("poster scales and pans with existing viewing state", "zoom.previewPresentation(isEditing: editing" in poster and ".scaleEffect(posterZoom.scale)" in poster and ".offset(posterZoom.offset)" in poster),
    ("entering crop never leaks viewing zoom into a clean editor", "return isEditing ? Self() : clamped(in: viewport, media: media)" in gesture and "zoom.videoPresentation(isEditing: transformEdit != nil)" in card),
    ("geometry change reclamps zoom instead of resetting it", ".onChange(of: zoomMediaSize)" in stage and "zoom = zoom.clamped(in: viewport, media: size)" in stage and "resetZoom()" not in stage.partition(".onChange(of: zoomMediaSize)")[2].partition(".accessibilityElement")[0]),
    ("motion, real media and transport stay behind same overlay", 'accessibilityIdentifier("review-canvas")' in card and "videoTransportSlot" in card and "hasVisibleMedia: Bool { photo != nil || player != nil || loadingPreview != nil }" in card),
    ("the poster stays this asset's local-only request", "PhotosMedia.image(asset, edge: 560, download: false, fast: true)" in handoff and "guard !Task.isCancelled, photo == nil, player == nil" in handoff),
    ("pinch contact still cannot submit a review decision", "run.cancelReviewActions()" in gesture and "run.acceptsSingleFingerAction(zoomed: parent.zoomed)" in gesture),
]
for name, passed in checks:
    if not passed: print("FAIL:", name)
print(f"{sum(passed for _, passed in checks)}/{len(checks)} poster viewing-zoom contracts")
sys.exit(not all(x[1] for x in checks))
