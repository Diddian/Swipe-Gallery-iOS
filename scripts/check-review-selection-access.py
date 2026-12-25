"""Portable integration gate across Photos refresh, bulk actions and the history write."""
from pathlib import Path
import sys
root = Path(__file__).resolve().parents[1]
paths = ["GalleryStore", "SwipeGalleryApp", "ReviewExperience"]
store, app, policy = [
    (Path(sys.argv[i + 1]) if len(sys.argv) > 1 else root / f"SwipeGallery/{name}.swift").read_text()
    for i, name in enumerate(paths)
]
decide = store.partition("func decide(")[2].partition("func saveBestShot(")[0]
rate = store.partition("func rate(")[2].partition("func assets(")[0]
access = store.partition("private func refreshAuthorization(")[2].partition("func browseReview")[0]
reconcile = app.partition("private func reconcileLibrary(")[2].partition("private func animate(")[0]
selection = app.partition("private func reconcileGridSelection(")[2].partition("private func startBatch(")[0]
batch = app.partition("private func startBatch(")[2].partition("private func advanceBatch(")[0]
model = policy.partition("enum ReviewSelectionAccess")[2].partition("struct ReviewLibraryWindow")[0]
checks = [
    ("access snapshots are nonempty, exact and unique", "!requested.isEmpty" in model and "expected.count == requested.count" in model and "Set(accessible) == expected" in model),
    ("passive selection only prunes hidden identifiers", "selected.intersection(accessible)" in model and "let retained = ReviewSelectionAccess.retaining" in selection and "if retained != current {\n            selection = retained" in selection),
    ("library refresh reconciles flag and selected count without a popup", "else if route == .grid" in reconcile and "reconcileGridSelection()" in reconcile and "message =" not in reconcile),
    ("bulk Keep/Queue must get the exact IDs before doing thumbnail work", "guard let targets = exactAccessibleAssets(for: ids)" in decide and "await PhotosMedia.image" in decide),
    ("bulk Keep/Queue rechecks the exact access after thumbnail suspension before atomic journal save", "exactAccessibleAssets(for: ids) != nil" in decide and decide.index("exactAccessibleAssets(for: ids) != nil") > decide.index("await PhotosMedia.image") and decide.index("exactAccessibleAssets(for: ids) != nil") < decide.index("save(update, to: archive)")),
    ("Favourite uses full captured IDs and the same exact check", "exactAccessibleAssets(for: ids) != nil" in rate and "store.rate(stars, for: selection.sorted())" in app),
    ("batch crop first checks access, then preserves existing eligible-stills filter", "guard let accessible = store.exactAccessibleAssets(for: selection.sorted())" in batch and "accessible.filter" in batch),
    ("change observer and open both refresh PhotoKit status", "self.refreshAuthorization()" in store and "guard let self, !self.demoSuspended" in store and "func open() {\n        guard !demoSuspended else { return }\n        refreshAuthorization()" in store and "PHPhotoLibrary.authorizationStatus(for: .readWrite)" in access),
    ("full access loss clears old zoom/copy intent without touching the real queue", "quickRotation = ReviewQuickRotation<PHAsset>()" in reconcile and "mediaCopyJob.stopBeforeImport()" in reconcile and "selection = nil" in reconcile and "emptyQueue" not in reconcile),
    ("a changed passive selection dismisses any pending rating action", "showBatchRating = false" in selection and "if retained != current" in selection),
    ("same selected count is exposed and changes are announced accessibly", 'accessibilityIdentifier("gallery-selection-count")' in app and 'UIAccessibility.post(notification: .announcement' in selection),
    ("empty state remains existing and does not request permissions again", 'Text("Open your photo library")' in app and ".requestAuthorization(" not in reconcile),
    ("history retains the existing Full Access rule for cached thumbnail pixels", "if store.status == .authorized, let data = entry.thumbnail" in app),
    ("existing fail-closed Photos deletion path stays separate", "QueueDeletionIntent.matches(expectedIDs, current: requestIDs)" in store and "PHAssetChangeRequest.deleteAssets" in store),
]
for name, passed in checks:
    if not passed: print("FAIL:", name)
print(f"{sum(passed for _, passed in checks)}/{len(checks)} selection access contracts")
sys.exit(not all(x[1] for x in checks))
