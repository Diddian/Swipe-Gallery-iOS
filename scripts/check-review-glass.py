"""Require a single native control glass owner with solid accessibility fallbacks."""
from pathlib import Path
import sys

root = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).absolute().parent.parent
read = lambda file: (root / "SwipeGallery" / (file + ".swift")).read_text()
glass, dock, app, card = map(read, ["GalleryGlass", "GalleryExperienceViews", "SwipeGalleryApp", "ReviewCard"])
nav = dock.partition("struct GalleryRouteDock:")[2].partition("struct GalleryActionItem")[0]
lens = glass.partition("struct GalleryNavigationLens:")[2]
shell = dock.partition("struct GalleryReviewShell<")[2].partition("struct GalleryReturnButton")[0]
returned = dock.partition("struct GalleryReturnButton")[2].partition("struct GalleryReviewDateTitle")[0]
tools = dock.partition("struct GalleryToolsMenu")[2].partition("struct GallerySlidingActions")[0]
checks = {
    "one eligible iOS 26 effect owner": glass.count(".glassEffect(") == 1 and "if #available(iOS 26" in glass
        and ".glassEffect(" not in lens and "GalleryNavigationLens(lifted:" in nav
        and nav.count(".galleryGlass(in: Capsule(), interactive: !passive && !reduceMotion)") == 1
        and "LinearGradient" in lens and "Color.primary.opacity(lifted ?" in lens,
    "one capsule surface per toolbar and no per-button plates": ".galleryGlass(in: Capsule(), interactive: true)" in dock
        and ".galleryGlass" not in dock.partition("struct GallerySlidingActions:")[2].partition("struct GalleryCompletionAction:")[0]
        and "shape.strokeBorder" in glass,
    "one stable footer surface outside mode crossfade": "ReviewDock {\n            ZStack" in app
        and "GallerySlidingActions(items: editorItems" in read("ReviewMediaEditor"),
    "contextual controls use one row and consistent geometry":
        "HStack(spacing: 0, content: content)" in dock and "static let itemHeight: CGFloat = 50" in dock and "minWidth: 44, maxWidth: compact ? 44 : .infinity, minHeight: fullHeight ? GalleryDockMetrics.bottomAnchorDiameter : (compact ? 44 : GalleryDockMetrics.itemHeight)" in dock,
    "contrast and reduced transparency use solid fallback": "accessibilityReduceTransparency" in glass and "contrast != .increased" in glass and "fill: GalleryTheme.surface" in glass,
    "no motion with Reduce Motion": "interactive(interactive && !reduceMotion)" in glass and "reduceMotion ? .identity : .opacity" in app
        and "lensAnimation: Animation? { reduceMotion ? nil :" in nav and "pressed && !reduceMotion" in nav,
    "stage has no glass": ".glassEffect(" not in card,
    "ordinary surfaces all use the same native glass owner, no nested action group":
        "actions().fixedSize(horizontal: true, vertical: false)" in shell and "GalleryControlGroup { actions() }" not in shell
        and returned.count(".galleryGlass(in: Circle(), interactive: true)") == 1
        and tools.count(".galleryGlass(in: Circle(), interactive: true)") == 1
        and ".glassEffect(" not in dock and "foregroundStyle(Color.white)" in returned
        and "static let bottomAnchorDiameter: CGFloat = 61" in dock,


}
for name, passed in checks.items():
    if not passed: print("FAIL:", name)
print(f"{sum(checks.values())}/{len(checks)} native dock glass contracts")
sys.exit(not all(checks.values()))
