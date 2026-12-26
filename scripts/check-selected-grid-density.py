"""Contract: selected-only projection cannot overwrite user Library pinch density."""
from pathlib import Path
import sys
root = Path(sys.argv[1]) if len(sys.argv)>1 else Path(__file__).resolve().parents[1]
g = (root/"SwipeGallery/PhotoGrid.swift").read_text()
c = (root/"SwipeGallery/GalleryDragSelection.swift").read_text()
checks = {
    "shared projection flag": g.count("var automaticDensity = false") == 2 and "automaticDensity: automaticDensity" in g,
    "actual displayed count, bounded separately from saved": "presentationColumns(preferred: columnCount" in g and "selectedCount: automaticDensity ? (items?.count ?? 0) : nil" in g and "min(5, max(1, selectedCount ?? preferred))" in c,
    "render, hit geometry, visible range and AX report same density": "count: presentedColumns" in g and g.count("columns: presentedColumns") == 2 and 'accessibilityValue("\\(presentedColumns) columns")' in g,
    "top-align short selected grid, preserve normal newest bottom": ".defaultScrollAnchor(automaticDensity ? .top : .bottom)" in g and ".scrollPosition(id: $scrollAnchor)" in g,
    "ordinary density alone may mutate saved preference": "@State private var columnCount = 5" in g and "guard !automaticDensity, next != columnCount else { return }" in g and "guard isEnabled, !automaticDensity else { return }" in g and "state = true" in g and "allowsDragSelection && !pinching" in g,
    "cancel in-flight pinch ticket on mode changes, stable IDs": ".onChange(of: automaticDensity)" in g and "densityTicket = UUID(); pinchOrigin = nil; pinchAnchor = nil" in g and "densityTicket == ticket" in g and "var id: String { asset.localIdentifier }" in g,
    "no dead density accessibility actions in automatic projection": ".accessibilityActions {\n                    if !backgroundLibrary && !automaticDensity {" in g and 'Button("Larger photos")' in g and 'Button("Smaller photos")' in g,
}
for name,p in checks.items():
    print(("PASS " if p else "FAIL ")+name)
print(f"{sum(checks.values())}/{len(checks)} selected density integration source gates")
sys.exit(not all(checks.values()))
