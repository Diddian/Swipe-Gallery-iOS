"""Portable regression gates for Settings and its no-permission practice routes."""
from pathlib import Path
import sys

root = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parents[1]
app = (root / "SwipeGallery/SwipeGalleryApp.swift").read_text()
card = (root / "SwipeGallery/ReviewCard.swift").read_text()
ui = (root / "SwipeGallery/GalleryExperienceViews.swift").read_text()
burst = (root / "SwipeGallery/BestShotView.swift").read_text()
history = app.split("private var history: some View", 1)[-1]
empty = app.split("private var emptyState:", 1)[-1].split(
    "private func promptToDeleteReviewedItems", 1
)[0]
settings = ui.split("struct GallerySettingsView:", 1)[-1] if "struct GallerySettingsView:" in ui else ""
demo = (root / "SwipeGallery/DemoGallery.swift").read_text()
sandbox = demo.partition("final class DemoSession")[2]
history_pos = app.find('title: "Review history", identifier: "gallery-history"')
gear_pos = app.find('title: "Settings", identifier: "gallery-settings"')
grid_pos = card.find('title: "Open gallery grid", identifier: "open-grid"')
checks = {
    "gear follows History; Gallery moved to media tool rail": 0 <= history_pos < gear_pos and grid_pos >= 0 and 'identifier: "open-grid"' not in app,
    "Settings available without Photos gate": "if route == .settings {" in app and
        'identifier: "gallery-settings"' in app and 'GallerySlidingActions(items: headerActions(gallery: false)' in app and 'if !keptOnly {' in app,
    "native Settings retains actual comparison preference; swipe guide is only in Demo":
        "NavigationStack {" in settings and "Form {" in settings and
        'Toggle("Open comparison after selecting two photos"' in settings and
        'Toggle("Show swipe guide"' not in settings and "@AppStorage(SwipeTourProgress.persistenceKey)" not in app and
        "demoGuide: { guide.toggle() }" in demo,
    "public credit only":
        'LabeledContent("Maintainer", value: "@Diddian")' in settings and
        "https://github.com/Diddian/Swipe-Gallery-iOS" in settings and
        "mailto:" not in settings,
    "single Demo entry only in Settings Advanced":
        "private var advanced: some View" in settings and
        'Label("Demo"' in settings and 'gallery-settings-demo' in settings and
        "Try sample burst" not in history and "Try sample burst" not in empty and "GallerySamplePhotoReview" not in settings,
    "demo uses actual review gesture rules and no live service writer":
        "ReviewCard(asset: .demo(item)" in demo and "ReviewSwipePolicy.direction(" in card and
        all(name not in sandbox for name in ("GalleryStore(", "PHAsset(", "PHPhotoLibrary.", "requestAuthorization", "performChanges", "@AppStorage", "UserDefaults")),
    "sample burst loads only synthesized frames":
        "guard case .library(let assets) = source else { return }" in burst and
        "case .demo(let items)" in burst and "BestShotView(source: .demo(burstMedia)" in demo,

}
for name, passes in checks.items():
    if not passes:
        print("FAIL:", name)
print(f"{sum(checks.values())}/{len(checks)} Settings and practice contracts")
sys.exit(not all(checks.values()))
