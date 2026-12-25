"""Portable actual-path contracts for coherent photo/video crop modes."""
from pathlib import Path
import sys
root = Path(sys.argv[1]) if len(sys.argv)>1 else Path(__file__).resolve().parents[1]
def read(n):
    p = root / "SwipeGallery" / (n+".swift")
    return p.read_text() if p.exists() else ""
app, card, editor, model, still, mode = map(read, ["SwipeGalleryApp", "ReviewCard", "ReviewMediaEditor", "ReviewMediaTransform", "CropSession", "CropFrameMode"])
stage = card.partition("private var stage:")[2].partition("private var photoCropStageFeedback")[0]
rail = card.partition("private var toolRail")[2].partition("private func playbackBar")[0]
render = card.partition("private func updateLiveVideo(")[2].partition("private var toolRail")[0]
source = (root / "SwipeGallery.xcodeproj/project.pbxproj").read_text()
checks = {
    "one shared mode enum and identical Lock Freeform Original labels/order": "enum CropFrameMode" in mode and "enum CropFrameMode" not in still and all(x in mode for x in ['case .locked: "Lock ratio"', 'case .freeform: "Freeform"', 'case .original: "Original"', 'case .locked: .freeform', 'case .freeform: .original', 'case .original: .locked']),
    "shared mode added to actual app build": "CropFrameMode.swift in Sources" in source,
    "top uses exclusively numeric template and actual mode hint": "transformEdit.templateControlLabel" in rail and "transformEdit.templateControlAccessibilityValue" in rail and "hint: transformEdit.frameMode != .locked" in rail and 'identifier: "video-copy-ratio"' in rail,
    "independent bottom mode switch uses shared icon, mode-only label and next action": 'identifier: "video-crop-ratio-mode"' in editor and "title: LocalizedStringKey(mode.label)" in editor and "value: mode.label" in editor and "mode.next.label" in editor and "selection.cycleFrameMode(displaySize:" in editor,
    "video has four stable dock controls, no popups": all(f'identifier: "{x}"' in editor for x in ["cancel-media-copy", "reset-media-copy", "video-crop-ratio-mode", "save-media-copy"]) and "Menu {" not in editor and ".sheet" not in editor,
    "top cycle locks preset, bottom mode does not advance it": "template = nextTemplate" in model and "frameMode = .locked" in model and "let next = frameMode.next" in model,
    "original or full freeform with zero rotation is no copy; rotate-only keeps prior route": "frameMode == .freeform && freeformRect != Self.unitFrame" in model and "isRotationOnly: Bool { quarterTurns != 0 && !activeCrop }" in model,
    "true normalized freeform crop region with source clamping and even-pixel output": "resizedFreeform" in model and "movedFreeform" in model and "frame.minX * size.width" in model and "size.width * frame.width / unit" in model and "minimumFrameSide" in model,
    "freeform follows rotation in displayed coordinates": "x: 1 - frame.maxY, y: frame.minX, width: frame.height, height: frame.width" in model,
    "same player, full oriented source guide, no recomposition on each drag": "VideoFreeformCropGuide(" in stage and "edit.uncroppedPresentation.videoGeometry" in stage and "frameMode == .freeform ? uncroppedPresentation : self" in model and "let previewEdit = edit.previewPresentation" in render and "appliedVideoTransform == previewEdit" in render,
    "guide has four 44pt accessible corners and stable drag origin": "Corner.allCases" in card and "width: 44, height: 44" in card and "VideoCropDragTarget" in card and "coordinateSpace: .global" in card and "if origin == nil { origin = selection }" in card and ".accessibilityAdjustableAction" in card,
    "review swipe disabled during edit or overlay and actual export uses exact selection": ".allowsHitTesting(!editing && panel == .none)" in stage and "startCopy(asset, preparation, selection)" in editor,
    "stale gesture and dock writes reject different editor or receipt-blocked source": app.count("canChangeVideoCrop(session: previewSession, asset: asset)") == 3 and "transformRequest?.sessionID == request.sessionID" in app and "selection: transformBinding(for: request)" in app and "!transformCopyBlocked(for: asset)" in app,
    "full reset may clear mode-only changes, Cancel still closes without saving": "selection != ReviewMediaTransform()" in editor and "selection = ReviewMediaTransform()" in editor and 'identifier: "cancel-media-copy", style: .delete, enabled: !ownCopyBusy, glyphOnlyTint: true, action: close' in editor,
}
for name, passed in checks.items():
    print(("PASS " if passed else "FAIL ") + name)
print(f"{sum(bool(x) for x in checks.values())}/{len(checks)} app-wide crop mode contracts")
sys.exit(not all(checks.values()))
