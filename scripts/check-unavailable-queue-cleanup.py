"""Portable integration gate for a permission-sensitive cleanup of local queue metadata."""
from pathlib import Path
import sys
root = Path(__file__).resolve().parents[1]
names = ["GalleryStore", "ReviewExperience", "SwipeGalleryApp"]
store, policy, app = [
    (Path(sys.argv[i + 1]) if len(sys.argv) > 1 else root / f"SwipeGallery/{name}.swift").read_text()
    for i, name in enumerate(names)
]
queue = app.partition("private var queue: some View")[2].partition("private var history")[0]
clear = store.partition("func clearUnavailable(")[2].partition("func similar(")[0]
snapshot = policy.partition("struct QueueUnavailableIntent")[2].partition("struct BestShotSelection")[0]
checks = [
    ("live full Photos permission is mandatory before building a cleanup intent",
     "func unavailableQueueCleanupIntent()" in store and "guard PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized" in store),
    ("snapshot has exact queued and genuinely missing unique identities",
     "queued = Set(pendingIDs)" in snapshot and "queued.subtracting(visible)" in snapshot and "visible.isSubset(of: queued)" in snapshot
     and "queued.count == pendingIDs.count" in snapshot),
    ("limited/denied UI keeps hidden IDs without a cleanup button",
     "if store.status == .authorized" in queue and "queue entries are kept" in queue and "unavailableQueueCleanupIntent()" in queue),
    ("one existing confirmation carries the exact immutable intent",
     "presenting: unavailableCleanup" in queue and "store.clearUnavailable(expected: intent)" in queue and
     "intent.unavailableIDs.count" in queue),
    ("live snapshot and permission rechecked at confirmation before any write",
     "guard let current = unavailableQueueCleanupIntent()" in clear and "expected.matches(current)" in clear and
     "PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized" in clear),
    ("exact queue and missing set cannot be swapped after the prompt",
     "pendingIDs == current.pendingIDs && unavailableIDs == current.unavailableIDs" in snapshot),
    ("cleanup only changes explicitly authorized queue history identities",
     "expected.unavailableIDs.sorted()" in clear and "update.record(.unavailable, for: id)" in clear and "save(update" in clear),
    ("cleanup never deletes or touches Photos media",
     "performChanges" not in clear and "deleteAssets" not in clear),
    ("actual delete still has separate exact confirmation and photos write",
     "QueueDeletionIntent.matches(expectedIDs, current: requestIDs)" in store and "PHAssetChangeRequest.deleteAssets" in store and ".confirmQueueDeletion(" in queue),
    ("history retains unavailable and Recently Deleted as distinct events", "update.record(.unavailable" in store and "update.record(.deleted" in store),
]
for name, passed in checks:
    if not passed: print("FAIL:", name)
print(f"{sum(passed for _, passed in checks)}/{len(checks)} unavailable queue cleanup contracts")
sys.exit(not all(x[1] for x in checks))
