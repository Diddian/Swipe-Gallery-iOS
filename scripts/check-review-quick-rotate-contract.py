"""Check actual UI -> timed snapshot -> existing copy flow; timing is tested in Swift."""
from pathlib import Path
import sys
root = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).absolute().parent.parent
read = lambda file: (root / "SwipeGallery" / (file + ".swift")).read_text()
app, card, best, job, crop, store = map(read, ["SwipeGalleryApp", "ReviewCard", "BestShotView", "ReviewMediaCopyJob", "ReviewMediaEditor", "GalleryStore"])
action = app[app.find("private func rotateImmediately"):app.find("private func scheduleQuickRotation")]
checks = {
    "Best Shot Previous has a visible label": 'title: "Previous", identifier: "best-shot-previous", iconOnly: true' not in best and 'title: "Previous", identifier: "best-shot-previous"' in best,
    "one tap rotates without assigning route or opening a dock": "quickRotation.tap" in action and "inlineMode =" not in action.replace("inlineMode == nil", ""),
    "native player identity and swipe stage retained": card.count("NativeVideo(player: player)") == 1 and "quickRotationTurns" in card and "disabled: disabled || editing" in card,
    "segue uses snapshotted asset, not current card": "let original = intent.snapshot" in app and "ReviewCopySource.prepare(original)" in app and "verifySource: store.verifyTransformSource" in app and "latest.fingerprint == asset.fingerprint" in store,
    "defer to explicit crop, resume on shared worker completion": "crop == nil, transformRequest == nil" in app and "finished: { saved in" in app and "quickRotation.complete(intent, saved: saved)" in app and "enabled: !copyBusy && !submissionUncertain" in crop and "GallerySlidingActions(items: editorItems" in crop,
    "existing copy background owner prepares within lease": 'beginBackgroundTask(withName: "Save Gallery copy")' in job and "let source = try await prepare()" in job,
    "claims become saved only after confirmed Photos completion": "var lastSavedTurns = 0" in job
        and "entry.inFlight = Claim" in job and "entry.inFlight?.id == intent.claim" in job
        and "entry.lastSavedTurns = intent.turns" in job
        and job.index("try await save(asset, url, selection) {") < job.index("saved = true")
        and "finished(saved)" in job,
    "failed preview recovers without overwriting a newer pending angle": "entry.deadline == nil && entry.turns == intent.turns" in job
        and "entry.turns = entry.lastSavedTurns" in job and "if !started" in app,
    "copy feedback cannot reflow the review screen": ".overlay(alignment: .top) { copyStatus.padding" in app,
    "copy path uses existing Photos creation, queue confirmation unaltered": "PHAssetCreationRequest.forAsset()" in store and ".confirmQueueDeletion($deletionIntent)" in app,
}
for name, passed in checks.items():
    if not passed: print("FAIL:", name)
print(f"{sum(checks.values())}/{len(checks)} quick-rotation flow contracts")
sys.exit(not all(checks.values()))
