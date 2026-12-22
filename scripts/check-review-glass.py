"""Require a single native control glass owner with solid accessibility fallbacks."""
from pathlib import Path
import sys

root = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).absolute().parent.parent
read = lambda file: (root / "SwipeGallery" / (file + ".swift")).read_text()
glass, dock, app, card = map(read, ["GalleryGlass", "GalleryExperienceViews", "SwipeGalleryApp", "ReviewCard"])
checks = {
    "one eligible iOS 26 effect owner": glass.count(".glassEffect(") == 1 and "if #available(iOS 26" in glass,
    "one native container per mounted dock": dock.count("GlassEffectContainer(") == 1 and "HStack(spacing: 6, content: content)" in dock,
    "neutral controls glass, destructive and primary controls opaque": "label.galleryGlass" in dock and "label.galleryPlate" in dock and "if style.filled" in dock,
    "contrast and reduced transparency use solid fallback": "accessibilityReduceTransparency" in glass and "contrast != .increased" in glass and "fill: GalleryTheme.surface" in glass,
    "no motion with Reduce Motion": "interactive(interactive && !reduceMotion)" in glass and "reduceMotion ? .identity : .opacity" in app,
    "stage has no glass and shared dock sizing unchanged": ".glassEffect(" not in card and "minWidth: 44, maxWidth: .infinity, minHeight: 55" in dock,
}
for name, passed in checks.items():
    if not passed: print("FAIL:", name)
print(f"{sum(checks.values())}/{len(checks)} native dock glass contracts")
sys.exit(not all(checks.values()))
