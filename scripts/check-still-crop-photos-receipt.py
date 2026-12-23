#!/usr/bin/env python3
"""Verify the exact crop dispatch/receipt boundary; optional baseline tree."""
from pathlib import Path
import re
import sys
root = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parents[1]
def read(n): return (root / "SwipeGallery" / (n+".swift")).read_text()
store, app, card, model, copy = map(read, ["GalleryStore", "SwipeGalleryApp", "ReviewCard", "CropSession", "ReviewMediaCopyJob"])
save = store.partition("func saveCrop(")[2].partition("func verifyTransformSource(")[0]
# Product assertions describe the normal Release path, never a simulator fault seam.
save = re.sub(r"(?m)^ *#if DEBUG && targetEnvironment\(simulator\)\n.*?^ *#endif\n", "", save, flags=re.DOTALL)
before, _, after = save.partition("try await PHPhotoLibrary.shared().performChanges")
confirmed, _, catch = after.partition("} catch {")
restart = store.partition("func open()")[2].partition("func authorize()")[0]
dock = app.partition("private func cropActions(")[2].partition("private var rotationNow")[0]
verify = store.partition("func checkPhotoCropInPhotos()")[2].partition("func verifyTransformSource")[0]
receipt = store.partition("private func persistPhotoCropReceipts(")[2].partition("func checkPhotoCropInPhotos")[0]
checks = {
    "local durable receipt separate from decision history": 'photo-crop-receipts.json' in restart and 'reviews.json' in restart and "struct PhotoCropReceipts: Codable" in model,
    "relaunch reads receipt before opening photo workflow or fails closed": "try JSONDecoder().decode(PhotoCropReceipts.self" in restart and "error.code == .fileReadNoSuchFile" in restart and "catch {" in restart and "photoCropReceipts = nil" in restart,
    "store and Save both block exact unresolved Photos revision": "!receipts.blocks(crop.sourceFingerprint)" in before and "store.photoCropReceipts?.blocks(crop.sourceFingerprint) == false" in dock,
    "protected atomic receipt commits before actual Photos handoff": "try persistPhotoCropReceipts(pending)" in before and "didSubmit = true" in before and "[.atomic, .completeFileProtectionUntilFirstUserAuthentication]" in receipt and "photoCropReceipts = entry" in receipt,
    "file write errors cannot fall through to a Photos call": before.count("persistPhotoCropReceipts(pending)") == 1 and "try persistPhotoCropReceipts(pending)\n            if Task.isCancelled" in before,
    "cancellation and revision drift can clear reservation only before dispatch": "if Task.isCancelled {\n                clearPhotoCropReceipt" in before and "fingerprint: dispatchTarget.fingerprint) else {\n                clearPhotoCropReceipt" in before,
    "catch after real dispatch avoids both clearing and invented history": "if didSubmit {" in catch and "refresh()" in catch.split("else if", 1)[0] and "clearPhotoCropReceipt" not in catch.split("    private func persist", 1)[0] and "update.record" not in catch,
    "normal success still updates history exactly once and only after actual Photos": confirmed.count("update.record(.cropped") == 1 and "clearPhotoCropReceipt(crop.sourceFingerprint)" in confirmed and "return true" in confirmed,
    "preflight errors use inline feedback and no popup or automatic retry": "The crop wasn’t sent to Photos. You can try again." in catch and "photo-crop-preflight-feedback" in card and "photoCropIssue = (crop.sessionID," in after,
    "unchanged revision keeps the exact context and does not expose Save": "photo-crop-receipt-unconfirmed" in card and "This version won’t be submitted again." in card and "check-photo-crop-receipt" in dock and "else if !store.working, let crop, store.photoCropReceipts?.blocks" in dock,
    "Check again never saves/retries and existing explicit reload requires a new revision": "store.checkPhotoCropInPhotos()" in dock and "refresh()" in verify and "performChanges" not in verify and "!crop.acceptsSource(assetID:" in dock and "beginCrop(asset)" in dock,
    "Cancel/Skip and batch behavior remains available": 'batch == nil ? "Cancel" : "Skip"' in dock and 'endCrop("saved")\n                if batch != nil {\n                    advanceBatch()' in dock,
    "source-only guard clearing does not edit history": "receipts.clear(exactSource)" in receipt and "try? persistPhotoCropReceipts(receipts)" in receipt and "ledger" not in receipt,
    "copy path also calls an unconfirmed Photos result unconfirmed": "Photos didn’t confirm the copy. Check Photos before trying again. Your original is unchanged." in copy,
}
for name,x in checks.items(): print(("PASS " if x else "FAIL ") + name)
print(f"{sum(bool(x) for x in checks.values())}/{len(checks)} still crop receipt checks")
sys.exit(not all(checks.values()))
