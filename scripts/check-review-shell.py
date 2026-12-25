"""The stable review stage is a structural invariant; coordinate tests are in GalleryFlowTests."""
from pathlib import Path
import sys

root = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).absolute().parent.parent
read = lambda file: (root / "SwipeGallery" / (file + ".swift")).read_text()
app, card, crop, transform = map(read, ["SwipeGalleryApp", "ReviewCard", "CropEditor", "ReviewMediaEditor"])
card_call = app[app.find("private func card(for"):app.find("// An unwrapped optional Binding")]
checks = {
    "one ReviewCard entry, never swapped for Crop or Rotate": card_call.count("ReviewCard(") == 1 and "return ReviewCard(" in card_call and "CropEditor(" not in card_call,
    "only Best Shot selects different stage content": "if case .bestShot(let source) = inlineMode" in app and "inlineContent(inlineMode)" not in app,
    "same header for edits": "inlineModeTitle" not in app and 'Text("Crop").font(.title2' not in app,
    "same review canvas and image mount": 'accessibilityIdentifier("review-canvas")' in card and card.count("Image(uiImage: photo)") == 1,
    "crop canvas is guides only": "CropEditor(asset: asset" in card and "Image(uiImage:" not in crop and "eoFill: true" in crop,
    "rotate uses same player and item": card.count("AVPlayer(playerItem: item)") == 1 and "item.videoComposition = previewEdit.hasChanges" in card and "replaceCurrentItem" not in card,
    "rotate dock has no preview or presentation": "controls.task" in transform and "VideoPlayer(" not in transform and "GeometryReader" not in transform,
    "crop and rotate reuse exactly the four-button dock": "GallerySlidingActions(items: editorItems" in transform and "ReviewDock {" in app and "transition(dockTransition)" in app,
    "photo crop doesn't add an outside dock rail": "Crop frame options" in app and 'id(crop?.sessionID)' in app and "photoCrop: ReviewCropBinding?" in app,
    "play/slider/mute in continuous native rail": "videoTimeline(player).frame(maxWidth: .infinity)" in card
        and card.index('id: "video-playback"') < card.index("videoTimeline(player).frame") < card.index('id: "video-mute"'),
    "old previous control gone, edge browsing still works": "previous-photo" not in card and "ReviewBrowseDirection.at(x:" in card,
    "safe gesture gates and queue confirmation": "disabled: disabled || editing" in card and ".confirmQueueDeletion($deletionIntent)" in app,
}
for name, passed in checks.items():
    if not passed: print("FAIL:", name)
print(f"{sum(checks.values())}/{len(checks)} persistent canvas contracts")
sys.exit(not all(checks.values()))
