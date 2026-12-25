#!/usr/bin/env python3
"""Check the real source ownership flow, optionally against a tree before the fix."""
from pathlib import Path
import sys

root = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parents[1]
def read(name): return (root / "SwipeGallery" / (name + ".swift")).read_text()
model, app, store, card = map(read, ["CropSession", "SwipeGalleryApp", "GalleryStore", "ReviewCard"])
save = store.split("func saveCrop(", 1)[1].split("func saveTransformCopy", 1)[0]
render_marker = 'stage = "render"' if 'stage = "render"' in save else 'stage = "render crop"'
before, after = save.split(render_marker, 1)
photo_handoff = after.split('stage = "photos"', 1)[0]
check = {
    "draft owns immutable source revision": "let sourceFingerprint: String" in model and "sourceFingerprint == fingerprint" in model,
    "incoming asset binds revision at start": "sourceFingerprint: asset.fingerprint" in app,
    "mismatch blocks guide even if same asset ID": "guard snapshot.acceptsSource(assetID: asset.localIdentifier, fingerprint: asset.fingerprint)" in app,
    "retiring source cannot install another revision input": "updated?.fingerprint == crop.sourceFingerprint" in app and "crop.sessionID == id" in app,
    "in-session gesture events cannot mutate while saving": "guard !store.working, crop?.sessionID == snapshot.sessionID" in app and ".allowsHitTesting(!disabled && !photoCropReceiptUnconfirmed)" in card,
    "stale state suppresses swipes and edit controls without popup": "cropEdit != nil || photoCropWaitingToReload || transformEdit != nil" in card and "guard !photoCropWaitingToReload, !photoCropReceiptUnconfirmed else { return [] }" in card and "photo-crop-source-changed" in card,
    "explicit reload restarts current photo with reset hint": "reload-crop-source" in app and "The previous crop will not be applied." in app and "beginCrop(asset)" in app[app.index("reload-crop-source"):app.index("reload-crop-source")+450] if "reload-crop-source" in app else False,
    "reject changed displayed and prepared revisions before rendering": "fingerprint: preparation.fingerprint" in before and "fingerprint: asset.fingerprint" in before and "fingerprint: latest.fingerprint" in before,
    "revalidate against same draft just before PhotoKit handoff": "fingerprint: current.fingerprint" in photo_handoff and "guard canRead, let current" in photo_handoff and "fingerprint: dispatchTarget.fingerprint" in photo_handoff and "PHAssetChangeRequest(for: dispatchTarget)" in after,
    "failed crop retains editor and batch; real success advances": 'guard saved else {\n                    reconcileLibrary()\n                    return' in app and 'endCrop("saved")\n                if batch != nil {\n                    advanceBatch()' in app,
    "successful crop recounts one actual edit after Photos confirms": after.count("update.record(.cropped") == 1 and after.index("performChanges") < after.index("update.record(.cropped"),
    "existing preview kind and crop renderer still scoped to active asset": "mountedMedia(in: geometry.size, crop: cropGeometry)" in card and "PhotoCropRenderer.render(source: source" in save,
}
for name, passed in check.items(): print(("PASS " if passed else "FAIL ") + name)
print(f"{sum(check.values())}/{len(check)} photo crop source checks")
sys.exit(not all(check.values()))
