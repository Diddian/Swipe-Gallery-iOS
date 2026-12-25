#!/usr/bin/env python3
"""Verify the job→store→PhotoKit emission boundary; optionally test an older tree."""
from pathlib import Path
import sys
root = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parents[1]
def read(name): return (root / "SwipeGallery" / (name + ".swift")).read_text()
job, store, app, renderer = map(read, ["ReviewMediaCopyJob", "GalleryStore", "SwipeGalleryApp", "ReviewMediaRenderer"])
work = job.partition("func start(asset: PHAsset, selection:")[2].partition("func stopBeforeImport")[0]
before, _, after = work.partition("try await save(asset, url, selection) {")
save = store.partition("func saveTransformCopy(")[2].partition("func keptAssets")[0]
preflight, called, photos = save.partition("willSubmit()")
verify = store.partition("func verifyTransformSource(_ asset: PHAsset)")[2].partition("func saveTransformCopy(")[0]
failure = work.partition("} catch {")[2]
quick = app.partition("private func scheduleQuickRotation()")[2].partition("private func startTransformCopy(")[0]
crop = app.partition("private func startTransformCopy(")[2].partition("private func saveAssetCopy(")[0]
checks = {
    "quick rotate and explicit crop share immutable source verification": "verifySource: store.verifyTransformSource" in quick and "verifySource: store.verifyTransformSource" in crop,
    "source is checked before Photos prepares and again before 4K rendering": "try verifySource(asset)\n                let source = try await prepare()\n                try Task.checkCancellation()\n                try verifySource(asset)\n                phase = .exporting" in before,
    "store looks up exact freshest source before dispatch": "latest.fingerprint == asset.fingerprint" in verify and "try verifyTransformSource(asset)" in preflight,
    "invalid scratch remains local before any callback": 'ReviewCopyScratch.ownedRegularFile' in preflight and "throw ReviewMediaRenderError.invalidExport" in preflight and bool(called),
    "cancellation MUST precede the store’s callback": "try Task.checkCancellation()" in preflight and bool(called),
    "sole callback is immediately before actual PhotoKit API": save.count("willSubmit()") == 1 and photos.lstrip().startswith("try await PHPhotoLibrary.shared().performChanges"),
    "job never enters Photos phase before dispatch callback": "didSubmitToPhotos = true" not in before and "phase = .checkingBeforePhotos" in before and "phase = .addingToPhotos\n                    didSubmitToPhotos = true" in after,
    "no success if a save adapter omitted the required dispatch": "guard didSubmitToPhotos else { throw ReviewMediaRenderError.invalidExport }\n                saved = true" in after,
    "stale original gets separate reason and no explicit retry": "throw ReviewMediaRenderError.sourceChanged" in verify and "stage.allowsExplicitRetry && !sourceChanged" in job and "sourceUnavailable = (error as? ReviewMediaRenderError) == .sourceChanged" in failure and "The original changed or is no longer available." in renderer,
    "stale queued angles are retired only for the affected claim": "mediaCopyJob.sourceUnavailable {\n                    quickRotation.cancel(intent)" in quick and "entries[intent.fingerprint]" in job,
    "true ambiguous Photos failures stay unretryable": "allowsExplicitRetry: Bool { self != .addingToPhotos }" in job and "ReviewCopyFailure.canRetry(stage: phase, sourceChanged: sourceUnavailable)" in failure and "submitted: mediaCopyJob.didSubmitToPhotos" in crop,
    "original is never modified": "PHAssetCreationRequest.forAsset()" in save and "PHAssetChangeRequest" not in save,
    "Stop still takes precedence while preflight has not emitted": "status == .stopping && phase.allowsExplicitRetry" in failure and "status = .stopping\n        task.cancel()" in job,
    "existing explicit retry buttons not automatic loops": app.count("quickRotation.retry(intent, at:") == 1 and 'title: "Retry rotation", identifier: "media-rotation-retry") { retryQuickRotation(intent) }' in app,
}
for name, ok in checks.items(): print(("PASS " if ok else "FAIL ") + name)
print(f"{sum(bool(x) for x in checks.values())}/{len(checks)} real Photos handoff checks")
sys.exit(not all(checks.values()))
