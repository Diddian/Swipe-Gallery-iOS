"""Integration contracts for the shared native toolbar and completion actions."""
from pathlib import Path
import sys
root = Path(sys.argv[1]) if len(sys.argv)>1 else Path(__file__).resolve().parents[1]
app = (root / "SwipeGallery/SwipeGalleryApp.swift").read_text()
ui = (root / "SwipeGallery/GalleryExperienceViews.swift").read_text()
empty = app[app.index("private var emptyState:"):app.index("private func promptToDeleteReviewedItems")]
nav = ui.partition("struct GalleryRouteDock:")[2].partition("struct GalleryActionItem")[0]
compare = app.partition("private var bottomControls: some View")[2].partition("private var exportOptions:")[0]
checks = {
    "Compare bottom action dock uses the canonical navigation capsule and shared height": "GalleryControlGroup(fullHeight: true) {" in compare and "GallerySlidingActions(items:" in compare and 'accessibilityIdentifier("comparison-action-dock")' in compare and "galleryGlass(in: RoundedRectangle" not in compare and "padding(.vertical, fullHeight ? 0 : GalleryDockMetrics.navigationPadding)" in ui and "minHeight: fullHeight ? GalleryDockMetrics.bottomAnchorDiameter : (compact ? 44 : GalleryDockMetrics.itemHeight)" in ui,
    "one component for all three completion actions":
        'GalleryCompletionAction(title: "Delete queued items…"' in empty
        and 'GalleryCompletionAction(title: keptResumeID == nil ? "Review kept" : "Continue kept review"' in empty
        and 'GalleryCompletionAction(title: store.canUndoBestShotGroup' in empty
        and ".buttonStyle(.bordered)" not in empty,
    "one capsule for Review and Library, only navigation":
        'GalleryRouteDock(selected: libraryUnderlay || route == .grid || route == .card ? 1 : 0, compact: true' in app
        and 'item("Review",' in nav and 'item("Library",' in nav
        and 'identifier: "Back to review", index: 0' in nav and 'identifier: "open-grid", index: 1' in nav
        and nav.count('GalleryNavigationLens(lifted:') == 1 and nav.count('.galleryGlass(in: Capsule(), interactive: !passive && !reduceMotion)') == 1
        and 'accessibilityIdentifier("gallery-navigation-dock")' in app and 'GalleryReviewShell(showsActions:' in app
        and 'if route == .grid && fadePicking' in app and 'else if route == .grid && selection != nil' in app and 'surfaceChrome(libraryUnderlay: route != .grid, bottomSafeArea: 0)' in app and 'else if usesSurfaceChrome && route != .grid && displayedAsset == nil' in app and 'surfaceChrome(bottomSafeArea: insets.bottom + 5)' in app and '.allowsHitTesting(route == .grid && !coverOwnsInteraction)' in app and '.accessibilityHidden(route != .grid || coverOwnsInteraction)' in app,
    "one selected shape and 44pt+ targets":
        "accessibilityAddTraits(selected == index ? .isSelected" in nav
        and "static let itemHeight: CGFloat = 50" in ui and "static let navigationPadding: CGFloat = 3" in ui
        and "static let bottomAnchorDiameter: CGFloat = 61" in ui and "static let bottomItemHeight = bottomAnchorDiameter - 2 * navigationPadding" in ui
        and "static let compactRouteItemWidth: CGFloat = 90.5" in ui and "minWidth: compact ? GalleryDockMetrics.compactRouteItemWidth : 56" in nav and "minHeight: compact ? GalleryDockMetrics.bottomAnchorDiameter : GalleryDockMetrics.itemHeight" in nav
        and "minWidth: 44, maxWidth: compact ? 44 : .infinity, minHeight: fullHeight ? GalleryDockMetrics.bottomAnchorDiameter : (compact ? 44 : GalleryDockMetrics.itemHeight)" in ui
        and "minHeight: 46" in ui and ".contentShape(Rectangle())" in nav,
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
