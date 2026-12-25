"""Source integration gates for direct Crop controls, not iPhone evidence."""
import subprocess
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[1]
def read(name):
    path = f"SwipeGallery/{name}.swift"
    if len(sys.argv) <= 1:
        return (root / path).read_text()
    result = subprocess.run(["git", "show", f"{sys.argv[1]}:{path}"], cwd=root, text=True, capture_output=True)
    if result.returncode != 0 and name == "CropFrameMode":
        # Historical reference before the shared mode type was split out.
        return subprocess.check_output(["git", "show", f"{sys.argv[1]}:SwipeGallery/CropSession.swift"], cwd=root, text=True)
    result.check_returncode()
    return result.stdout

app, card, model, guide, renderer, store, mode = map(read, ["SwipeGalleryApp", "ReviewCard", "CropSession", "CropEditor", "PhotoCropRenderer", "GalleryStore", "CropFrameMode"])
dock = app.partition("private func cropItems")[2].partition("private var rotationNow")[0]
rail = card.partition("private var toolRail")[2].partition("private func playbackBar")[0]
checks = {
    "mode control cycles in the four-button dock without menu": "crop?.cycleFrameMode()" in dock
        and 'identifier: "crop-ratio"' in dock and "Menu {" not in dock and "hint: " in dock,
    "photo numeric aspect is on top and lower switch is mode-only": 'textIcon: draft.wrappedValue.templateControlLabel' in rail
        and 'value: draft.wrappedValue.templateControlAccessibilityValue' in rail
        and 'title: LocalizedStringKey(mode.label)' in dock and 'value: mode.label' in dock
        and 'modeTitle' not in dock and 'case .locked: "Lock ratio"' in mode
        and 'if placement.mode == .locked, let index' not in model,
    "video has the same top placement and keeps one save-copy owner": 'textIcon: transformEdit.templateControlLabel' in rail
        and 'identifier: "video-copy-ratio"' in rail and 'identifier: "rotate-media-copy"' in rail
        and 'transformSelection.cycleFraming()' in app,
    "template and rotate are quiet retained shared controls": 'identifier: "crop-template"' in rail and 'identifier: "rotate-crop"' in rail
        and "draft.wrappedValue.cycleTemplate()" in rail and "draft.wrappedValue.rotateClockwise()" in rail,
    "end-to-end rotate stays in draft and renders before crop": "cropEdit?.session.wrappedValue.placement.quarterTurns" in card
        and ".rotationEffect(.degrees(Double(turns) * 90))" in card and "crop.placement.quarterTurns" in renderer
        and renderer.index("oriented(forExifOrientation: 6)") < renderer.index("pixelRect(in: bounds)")
        and "rotateImmediately(" not in rail.partition('if let cropEdit')[2].partition('} else {')[0],
    "Freeform exposes an accessible 44pt gesture only in Freeform": "session.placement.mode == .freeform" in guide
        and "session.reshapeFreeform" in guide and ".accessibilityAdjustableAction" in guide
        and ".frame(width: 44, height: 44)" in guide,
    "one placement owner preserves undo, real mode math and photo gestures": "var customAspect: CGFloat?" in model
        and "func cycleFrameMode()" in model and "if placement.mode == .freeform, let custom" in model
        and "session.finishStep(from: origin)" in guide and "MagnifyGesture()" in guide,
    "persist via old explicit save and non-destructive Photos adjustment": "action: cancelCurrentEdit" in dock and 'else { endCrop("cancel") }' in app.partition("private func cancelCurrentEdit")[2].partition("private func editBackButton")[0]
        and "await store.saveCrop(crop, for: asset, preparation: cropInput)" in dock
        and "contentEditingOutput = output" in store and "beginTransformCopy(asset, enteringCrop: true)" in app,
}
for name, passed in checks.items():
    if not passed: print("FAIL:", name)
print(f"{sum(checks.values())}/{len(checks)} inline crop form contracts")
sys.exit(not all(checks.values()))
