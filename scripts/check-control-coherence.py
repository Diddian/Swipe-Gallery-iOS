"""Integration contracts for the shared native toolbar and completion actions."""
from pathlib import Path
import sys
root = Path(sys.argv[1]) if len(sys.argv)>1 else Path(__file__).resolve().parents[1]
app = (root / "SwipeGallery/SwipeGalleryApp.swift").read_text()
ui = (root / "SwipeGallery/GalleryExperienceViews.swift").read_text()
empty = app[app.index("private var emptyState:"):app.index("private func promptToDeleteReviewedItems")]
checks = {
    "one component for all three completion actions":
        'GalleryCompletionAction(title: "Delete queued items…"' in empty
        and 'GalleryCompletionAction(title: keptResumeID == nil ? "Review kept" : "Continue kept review"' in empty
        and 'GalleryCompletionAction(title: store.canUndoBestShotGroup' in empty
        and ".buttonStyle(.bordered)" not in empty,
    "one capsule for Review and Gallery, only navigation":
        'GalleryNavigationItem(title: "Review"' in app and 'GalleryNavigationItem(title: "Gallery"' in app
        and 'accessibilityIdentifier("gallery-navigation-dock")' in app,
    "one selected shape and 44pt+ targets":
        "accessibilityAddTraits(selected ? .isSelected" in ui and "minHeight: 50" in ui and "minHeight: 46" in ui,
    "one chrome owner above the crop/rotate crossfade": "ReviewDock {\n            ZStack" in app,
    "one press language with reduced-motion support":
        "struct GalleryPressStyle" in ui and ".animation(reduceMotion ? nil : " in ui,
    "deletion remains explicitly gated":
        "action: promptToDeleteReviewedItems" in empty and "store.accessibleQueueDeletionIntent()" in app and "deletionIntent = intent" in app,
}
for name, passes in checks.items():
    if not passes:
        print("FAIL:", name)
print(f"{sum(checks.values())}/{len(checks)} coherent control contracts")
sys.exit(not all(checks.values()))
