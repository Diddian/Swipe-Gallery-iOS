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
header_actions = app.partition("private func headerActions(gallery:")[2].partition("private func beginLibrarySelection")[0]
navigation = app.partition("private func navigationDock(")[2].partition("private func surfaceChrome")[0]
surface = app.partition("private func surfaceChrome")[2].partition("private var showingBestShot")[0]
checks = {
    "gear follows History; Library has one persistent route owner": 0 <= history_pos < gear_pos and
        'item("Library", symbol:' in ui and 'identifier: "open-grid", index: 1' in ui and
        "GalleryRouteDock(selected:" in navigation and "libraryUnderlay || route == .grid || route == .card ? 1 : 0" in navigation and navigation.count("GalleryRouteDock(selected:") == 1 and 'else if route != .grid, store.canRead { openGrid() }' in navigation and
        'identifier: "open-grid"' not in card and 'mediaTools.filter { $0.identifier != "open-grid" }' in surface,
    "Settings available without Photos gate": "if route == .settings {" in app and
        'title: "Settings", identifier: "gallery-settings", iconOnly: true) { sheet = .settings }' in header_actions and
        'result.append(.init(symbol: "gearshape", title: "Settings"' in header_actions and
        'GalleryToolsMenu(items: menu' in surface and
        'else if usesSurfaceChrome && route != .grid && displayedAsset == nil' in app and
        'surfaceChrome(bottomSafeArea: insets.bottom + 5).transition(dockTransition)' in app and
        '.disabled(store.working || headerEditing || mediaCopyJob.isActive)' in surface,
    "native Settings retains actual comparison preference; swipe guide is only in Demo":
        "NavigationStack {" in settings and "Form {" in settings and
        'Toggle("Open comparison after selecting two photos"' in settings and
        'Toggle("Show swipe guide"' not in settings and "@AppStorage(SwipeTourProgress.persistenceKey)" not in app and
        "demoGuide: { guide.toggle() }" in demo,
    "public credit only":
        'LabeledContent("Maintainer", value: "@Diddian")' in settings and
        "https://github.com/Diddian/Swipe-Gallery-iOS" in settings and
        "mailto:" not in settings,
    "single direct Demo entry in Settings, no Advanced wrapper":
        "private var advanced: some View" not in settings and "gallery-settings-advanced" not in settings and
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
