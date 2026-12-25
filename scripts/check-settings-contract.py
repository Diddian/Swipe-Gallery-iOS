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
demo = settings.split("private struct GallerySamplePhotoReview:", 1)[-1] if (
    "private struct GallerySamplePhotoReview:" in settings
) else ""
history_pos = app.find('title: "Review history", identifier: "gallery-history"')
gear_pos = app.find('title: "Settings", identifier: "gallery-settings"')
grid_pos = card.find('title: "Open gallery grid", identifier: "open-grid"')
checks = {
    "gear follows History; Gallery moved to media tool rail": 0 <= history_pos < gear_pos and grid_pos >= 0 and 'identifier: "open-grid"' not in app,
    "Settings available without Photos gate": "if route == .settings {" in app and
        'identifier: "gallery-settings"' in app and 'GallerySlidingActions(items: headerActions(gallery: false)' in app and 'if !keptOnly {' in app,
    "native Settings form retains existing preference":
        "NavigationStack {" in settings and "Form {" in settings and
        'Toggle("Show swipe guide", isOn: $showSwipeGuide)' in settings and
        "Binding(get: { !finishedCoach }" in app,
    "public credit only":
        'LabeledContent("Maintainer", value: "@Diddian")' in settings and
        "https://github.com/Diddian/Swipe-Gallery-iOS" in settings and
        "mailto:" not in settings,
    "practice actions only in Settings Advanced":
        "private var advanced: some View" in settings and
        'Label("Try sample burst"' in settings and 'Label("Practice photo swipes"' in settings and
        "Try sample burst" not in history and "Try sample burst" not in empty,
    "local sample uses actual gesture rules and no live services":
        "ReviewSwipePolicy.direction(" in demo and "SampleBurstFrame(index:" in demo and
        all(name not in demo for name in ("GalleryStore", "PHAsset", "PHPhotoLibrary",
                                         "PhotosMedia", "ReviewLedger", "AppStorage")),
    "sample burst loads only synthesized frames":
        "guard case .library(let assets) = source else { return }" in burst and
        "sampleFinished = true\n            return" in burst,
}
for name, passes in checks.items():
    if not passes:
        print("FAIL:", name)
print(f"{sum(checks.values())}/{len(checks)} Settings and practice contracts")
sys.exit(not all(checks.values()))
