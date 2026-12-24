"""Portable integration gate, not device acceptance."""
from pathlib import Path
import sys
root = Path(sys.argv[1]) if len(sys.argv)>1 else Path(__file__).resolve().parents[1]
def read(n): return (root / "SwipeGallery" / (n+".swift")).read_text()
app, store, policy, ui = map(read, ["SwipeGalleryApp", "GalleryStore", "ReviewExperience", "GalleryExperienceViews"])
prompt = app.partition("private func promptToDeleteReviewedItems")[2].partition("private var footer")[0]
queue = app.partition("private var queue: some View")[2].partition("private var history")[0]
checks = {
"immutable intent preflight checks unique exact accessible IDs": "static func accessible" in policy and "requested.count == pending.count" in policy and "visible.count == accessible.count" in policy and "requested == visible" in policy,
"preflight checks live permission and work state": "func accessibleQueueDeletionIntent()" in store and "let permission = PHPhotoLibrary.authorizationStatus(for: .readWrite)" in store and "permission == .authorized || permission == .limited" in store,
"completion uses same live preflight as queue": "store.accessibleQueueDeletionIntent()" in prompt and "store.accessibleQueueDeletionIntent()" in queue,
"incomplete completion route opens queue review without a delete prompt": "deletionIntent = nil" in prompt and "sheet = .queue" in prompt and "if let intent" in prompt,
"accessible completion still explicit confirmation": "deletionIntent = intent" in prompt and "Delete queued items…" in app and ".confirmQueueDeletion($deletionIntent)" in app,
"queue failure never constructs a smaller stale intent": "QueueDeletionIntent(ids: accessible.map" not in queue and "deletionPreflightFailed = deletionIntent == nil" in queue and "queue-delete-preflight-feedback" in queue,
"queue unavailable recovery and live final confirmation preserved": "unavailableQueueCleanupIntent()" in queue and ".disabled(store.working || unavailable > 0)" in queue and "QueueDeletionIntent.matches(expectedIDs, current: requestIDs)" in store,
"explicit native Cancel and safe receipt intact": 'Button("Cancel", role: .cancel)' in ui and "PHAssetChangeRequest.deleteAssets" in store and "journalSaved: journalSaved" in store,
}
for name, passed in checks.items(): print(("PASS " if passed else "FAIL ")+name)
print(f"{sum(checks.values())}/{len(checks)} completion preflight contracts")
sys.exit(not all(checks.values()))
