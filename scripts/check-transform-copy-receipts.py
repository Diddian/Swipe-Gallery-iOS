"""Source integration gates for fail-closed transform dispatch receipts."""
from pathlib import Path
import sys
root = Path(sys.argv[1]) if len(sys.argv)>1 else Path(__file__).resolve().parents[1]
def read(n): return (root / "SwipeGallery" / (n+".swift")).read_text()
store, job, app, card = map(read, ["GalleryStore", "ReviewMediaCopyJob", "SwipeGalleryApp", "ReviewCard"])
load = store.partition("private func reloadTransformCopyReceipts()")[2].partition("func verifyTransformSource(")[0]
save = store.partition("func saveTransformCopy(")[2].partition("private func persistTransformCopyReceipts")[0]
before, called, after = save.partition("willSubmit()")
model = job.partition("struct TransformCopyReceipts: Codable, Equatable")[2].partition("/// Short-lived preview")[0]
persist = store.partition("private func persistTransformCopyReceipts")[2].partition("private func clearTransformCopyReceipt")[0]
clear = store.partition("private func clearTransformCopyReceipt")[2].partition("func resolveTransformCopyReceipt")[0]
resolve = store.partition("func resolveTransformCopyReceipt")[2].partition("func keptAssets")[0]
shown = app.partition("private var visibleTransformReceipt:")[2].partition("private var visibleRotationFailure:")[0]
checks = {
    "minimal independent source receipt with strict identity and valid angle": "let sourceFingerprint: String" in model and "let quarterTurns: Int" in model and "let rotationOnly: Bool" in model and "let quickRotation: Bool" in model and "entries.allSatisfy" in model and "UIImage" not in model and "URL" not in model,
    "only true missing file permits a new on-disk ledger": "transform-copy-receipts.json" in store and "error.code == .fileReadNoSuchFile" in load and "guard !transformCopyReceiptHasExisted" in load and "transformCopyReceipts = nil" in load,
    "exact reservation cannot overwrite or clear different attempt": "pending[fingerprint] == nil" in model and "pending[receipt.sourceFingerprint] == receipt" in model,
    "write-ahead record before actual dispatch callback": "try persistTransformCopyReceipts(pending)" in before and "pending.reserve(asset.fingerprint" in before and bool(called),
    "fresh source check and cancellation after reservation precede dispatch": "try Task.checkCancellation()" in before.partition("try persistTransformCopyReceipts(pending)")[2] and "try verifyTransformSourceIdentity(asset)" in before.partition("try persistTransformCopyReceipts(pending)")[2],
    "definitely pre-dispatch failure clears only its reservation": "_ = clearTransformCopyReceipt(receipt)" in before and "throw error" in before,
    "no callback success or clear until after actual Photos transaction": after.lstrip().startswith("try await PHPhotoLibrary.shared().performChanges") and "_ = clearTransformCopyReceipt(receipt)" in after and after.index("performChanges") < after.index("_ = clearTransformCopyReceipt(receipt)"),
    "atomic protected write before assigning observable receipt state": ".atomic, .completeFileProtectionUntilFirstUserAuthentication" in persist and persist.index(".write(to:") < persist.index("transformCopyReceipts = receipts"),
    "clear failure leaves block untouched": "try persistTransformCopyReceipts(receipts)" in clear and "return false" in clear,
    "real copy source verification shared by both single-copy modes and bulk rotation; unresolved or unavailable fails closed": "let receipts = try reloadTransformCopyReceipts()" in store and "guard receipts.receipt(for: asset.fingerprint) == nil" in store and app.count("verifySource: store.verifyTransformSource") == 3 and "verifySource: store.verifyTransformSource" in app.partition("private func runNextBulkRotation")[2].partition("private func stopBulkRotation")[0],
    "current exact source receipt can resolve only by explicit UI, no automatic copy replay": "latest.fingerprint == receipt.sourceFingerprint" in resolve and "receipts.receipt(for: receipt.sourceFingerprint) == receipt" in resolve and "visible == receipt" in shown and "quickRotation.reconcileReceipt(receipt" in shown and "scheduleQuickRotation()" not in shown and "media-transform-no-copy-found" in app and "media-transform-copy-found" in app,
    "all transform entry points and actions are guarded, other still crop untouched": app.count("!transformCopyBlocked(for: asset)") >= 3 and "enabled: !transformCopyBlocked" in card and "enabled: !(asset.mediaType == .video && transformCopyBlocked)" in card,
    "other windows refresh and cannot resolve active dispatch": "Self.activeTransformReceipts.insert(receipt.id)" in before and "Self.activeTransformReceipts.remove(receipt.id)" in before and "canResolveTransformCopyReceipt(receipt)" in resolve and "try? reloadTransformCopyReceipts()" in clear,
    "both playback rotation and explicit edit pass exact edit through existing job callback": "try await save(asset, url, selection)" in job and "file: file, selection: selection, quickRotation: quickRotation, willSubmit: willSubmit" in app and "quickRotation: true" in app and "quickRotation: false" in app,
    "native fixture interruption is disposable-only and avoids PhotoKit dispatch": "SWIPE_GALLERY_TEST_TRANSFORM_RECEIPT" in before and "SWIPE_GALLERY_TEST_DISPOSABLE_PHOTOS" in before and "interrupt-before-dispatch" in before and before.index("try persistTransformCopyReceipts(pending)") < before.index("interrupt-before-dispatch"),
}
for name, passed in checks.items():
    print(("PASS " if passed else "FAIL ") + name)
print(f"{sum(bool(x) for x in checks.values())}/{len(checks)} durable copy receipt contracts")
sys.exit(not all(checks.values()))
