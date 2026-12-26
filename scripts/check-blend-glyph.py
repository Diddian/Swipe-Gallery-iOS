#!/usr/bin/env python3
"""Source contract for optical size, vector checkerboard and unchanged interaction."""
from pathlib import Path
import sys
root=Path(sys.argv[1]) if len(sys.argv)>1 else Path(__file__).resolve().parents[1]/"SwipeGallery"
app=(root/"SwipeGalleryApp.swift").read_text()
ui=(root/"GalleryExperienceViews.swift").read_text()
card=(root/"ReviewCard.swift").read_text()
menu=ui.partition("struct GalleryToolsMenu: View")[2].partition("/// The same lens")[0]
glyph=app.partition("struct FadeBlendIcon: View")[2].partition("struct FadeComparisonScreen:")[0]
checks={
"single shared custom vector glyph": ui.count("FadeBlendIcon()")==1 and "struct FadeBlendPattern: Shape" in glyph and "path.addRect" in glyph,
"17pt optical footprint matches peer symbols": "opticalSize: CGFloat = 17" in glyph and ".frame(width: Self.opticalSize, height: Self.opticalSize)" in glyph and "FadeBlendIcon().frame" not in ui,
"rounded outlined frame and staggered lower checkerboard": "RoundedRectangle(cornerRadius: 3.6)" in glyph and "lineWidth: 1.65" in glyph and "(0.50, 0.058, [0.28, 0.50, 0.72])" in glyph and "(0.61, 0.085, [0.17, 0.39, 0.61, 0.83])" in glyph and "(0.72, 0.105, [0.28, 0.50, 0.72])" in glyph and "(0.85, 0.145, [0.17, 0.39, 0.61, 0.83])" in glyph,
"no photo or raster asset": not any(x in glyph for x in ("UIImage", "Image(", "CGImage", "Color.black", "Color.white")),
"same interactive 44pt group cell and accessible label": ".frame(minWidth: 44, maxWidth: compact ? 44 : .infinity, minHeight: fullHeight ? GalleryDockMetrics.bottomAnchorDiameter : (compact ? 44" in ui and ".accessibilityLabel(Text(item.accessibilityTitle ?? item.title))" in ui and ".accessibilityHidden(true)" in glyph,
"native Library comparison row and Review information gesture preserved": 'identifier: "open-fade-comparison"' in app and 'if gallery && store.canRead' in app and 'action: openBlendPicker' in app and 'fadeAssets = []; fadePicking = true' in app and 'Image(systemName: item.symbol)' in menu and 'accessibilityIdentifier(item.identifier)' in menu and 'hold: openCompactInformation' in card,
}
for name,p in checks.items():print(("PASS" if p else "FAIL")+": "+name)
print(f"{sum(checks.values())}/{len(checks)} Blend icon checks")
sys.exit(not all(checks.values()))
