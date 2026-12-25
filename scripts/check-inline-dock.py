"""Source contract checks for review's inline mode/side-effect boundary. UIKit rendering needs an iPhone."""
from pathlib import Path
import sys

root = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).absolute().parent.parent
read = lambda file: (root / "SwipeGallery" / (file + ".swift")).read_text()
app, card, best, rotate, crop, dock = map(read, ["SwipeGalleryApp", "ReviewCard", "BestShotView", "ReviewMediaEditor", "CropEditor", "GalleryExperienceViews"])
kept_start = 'GalleryCompletionAction(title: keptResumeID == nil ? "Review kept" : "Continue kept review"'
kept_cta = app.partition(kept_start)[2].partition('accessibilityIdentifier("review-kept")')[0]
navigation = app.partition("private var navigationDock:")[2].partition("private var showingBestShot:")[0]
navigation_component = dock.partition("struct GalleryRouteDock:")[2].partition("struct GalleryActionItem")[0]
coach = app.partition("if coachActive {")[2].partition("if case .bestShot")[0]
review_dock = dock.partition("struct ReviewDock<")[2].partition("/// One contextual navigation row")[0]
checks = {
    "navigation group has explicit container and route-specific child IDs":
        '.accessibilityElement(children: .contain)\n        .accessibilityIdentifier("gallery-navigation-dock")' in navigation
        and 'GalleryRouteDock(selected: route == .review ? 0 : 1)' in navigation
        and navigation_component.count('identifier: "open-grid", index: 1') == 1
        and navigation_component.count('identifier: "Back to review", index: 0') == 1
        and '.accessibilityIdentifier(identifier)' in navigation_component
        and '.accessibilityAddTraits(selected == index ? .isSelected : [])' in navigation_component
        and app.count('identifier: "open-grid"') == 0 and card.count('identifier: "open-grid"') == 1 and '.accessibilityIdentifier(item.identifier)' in dock
        and 'if !fadePicking && !showsActions && showsNavigation' in app and 'else if showsNavigation && route != .grid' in app
        and 'else if showsActions' in app,
    "live review never intercepts with a separate practice surface; Demo has explicit guide":
        '.accessibilityIdentifier("review-coach")' not in app
        and '.accessibilityIdentifier("skip-swipe-coach")' not in app
        and 'identifier: "demo-guide"' in card and "SwipeTourProgress.blocksLiveAction" in app,
    "review dock is a semantic container, not the accessibility identity of its children":
        '.accessibilityElement(children: .contain)\n            .accessibilityIdentifier("review-dock")' in review_dock
        and all(f'identifier: "{x}"' in app for x in ["delete", "undo", "rate", "keep"])
        and '.accessibilityIdentifier(identifier)' in dock,
    "comparison canvas remains an isolated semantic leaf":
        '.accessibilityElement(children: .ignore)\n                        .accessibilityLabel("Photo comparison")' in app
        and '.accessibilityIdentifier("hold-fade")' in app,
    "single inline mode owner": "enum InlineMode" in app and "@State private var inlineMode: InlineMode?" in app and "private var transformRequest" in app and "inlineMode == nil" in app,
    "only history/queue remain on sheet": app.count(".sheet(") == 1 and ".sheet(item: $sheet, onDismiss: presentRequestedDemo)" in app,
    "no user-facing fullscreen entry": "open-full-screen" not in app + card and "toggleFullscreen" not in app,
    "no photo or video badge lookup in review": "asset.badges" not in card and "func badge(" not in card,
    "info lives with queue, not media": "GallerySlidingActions(items: headerActions(gallery: false" in app and 'identifier: "metadata"' in app and 'identifier: "queue"' in app and 'accessibilityIdentifier("metadata")' not in card,
    "review & kept share the four dock buttons": 'if route != .kept' not in app[app.find("private func reviewItems(for"):app.find("private func cropItems")] and all(f'identifier: "{x}"' in app for x in ["delete", "undo", "rate", "keep"]),
    "review kept CTA uses shared completion style for both titles": kept_start in app and "action: openKeptReview" in kept_cta
        and ".borderedProminent" not in kept_cta and ".tint(" not in kept_cta,
    "return label is visible in the dock": 'title: "Return", identifier: "undo",' in app,
    "inline rotation does not own job or navigation": "NavigationStack" not in rotate
        and "GallerySlidingActions(items: editorItems" in rotate and "startCopy(asset, preparation, selection)" in rotate
        and "close()" not in rotate.partition("private func apply()")[2]
        and "if outcome == .close { closeInlineMode() }" in app,
    "photo crop framing control no longer overlays photo": "CropControl" not in crop and 'identifier: "crop-ratio"' in app and "GallerySlidingActions(items: cropItems(for: asset)" in app,
    "inline compare and explicit queue review": "ReviewDock {" in best and "NavigationStack" not in best and ".confirmationDialog" not in best and "review = selection.decision" in best and "commit(decision)" in best,
    "sample does not read or commit real assets": "guard case .library(let assets) = source" in best and "if case .demo = source { images = [:] }" in best and "decision == selection.decision, decision == review, ready" in best,
    "44+ point dock and quiet rail": "static let itemHeight: CGFloat = 50" in dock and "minWidth: 44, maxWidth: compact ? 44 : .infinity, minHeight: compact ? 44 : GalleryDockMetrics.itemHeight" in dock and "ReviewDock {" in app and "width: 44, height: 44" in card,
    "store queue confirmation and prior gesture route preserved": ".confirmQueueDeletion($deletionIntent)" in app and "ReviewStageGesture(" in card and "reviewEnd:" in card,
}
for name, passed in checks.items():
    if not passed: print("FAIL:", name)
print(f"{sum(checks.values())}/{len(checks)} inline dock source contracts")
sys.exit(not all(checks.values()))
