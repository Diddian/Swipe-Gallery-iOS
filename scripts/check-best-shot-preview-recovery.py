"""Portable source gate, intentionally not native/PhotoKit acceptance."""
from pathlib import Path
import sys
root = Path(sys.argv[1]) if len(sys.argv)>1 else Path(__file__).resolve().parents[1]
def read(n): return (root / "SwipeGallery" / (n+".swift")).read_text()
view, model, store = map(read, ["BestShotView", "ReviewExperience", "GalleryStore"])
checks = {
"exact missing ID plan, stable order": "struct BestShotPreviewPlan" in model and "ids.filter { !loaded.contains($0) }" in model,
"exact readiness not count of arbitrary dictionary": "plan(loaded: Set(previews.keys)).missing.isEmpty" in view,
"initial fetch local only, later fetch only deliberate action": "previewAttempt = 0" in view and "download: attempt > 0" in view and 'Text("Load missing photos").frame(minHeight: 44)' in view,
"only missing source IDs retried": "Set(plan(loaded: Set(previews.keys)).missing)" in view and "where missing.contains(asset.localIdentifier)" in view,
"stale or cancelled result rejected before publishing": "guard !Task.isCancelled, previewAttempt == attempt else { return }" in view,
"old attempt cannot clear newer busy state": "if previewAttempt == attempt { loading = false }" in view,
"progress shows received count and exact total": "ProgressView(value: Double(selection.ids.count - missingCount), total: Double(selection.ids.count))" in view,
"visible retry explains possible iCloud access and retains original controls": "May download from iCloud" in view and "comparisonActions" in view and "case .demo(let items)" in view and "_previews = State(initialValue:" in view,
"sample makes no PhotoKit request": "guard case .library(let assets) = source else { return }" in view,
"all previews and explicit review required for commit": "decision == selection.decision, decision == review, ready" in view,
"store still validates exact original fingerprints before queue-only journal": "Set(targets.map(\\.fingerprint)) == Set(original)" in store and "recordBestShot" in store,
}
for name, passed in checks.items(): print(("PASS " if passed else "FAIL ")+name)
print(f"{sum(checks.values())}/{len(checks)} Best Shot preview recovery contracts")
sys.exit(not all(checks.values()))
