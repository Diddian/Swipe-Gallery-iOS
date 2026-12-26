"""Contract checks for the exact review controls and contact-sheet overhaul."""
import sys
from pathlib import Path
src=Path(sys.argv[1]) if len(sys.argv)>1 else Path(__file__).resolve().parents[1]
read=lambda name: (src / "SwipeGallery" / (name+".swift")).read_text()
grid, card, app, ui = map(read, ("PhotoGrid","ReviewCard","SwipeGalleryApp","GalleryExperienceViews"))
shared=ui.partition("struct GallerySlidingActions:")[2].partition("struct GalleryCompletionAction:")[0]
rail=card.partition("private var toolRail")[2].partition("private func playbackBar")[0]
duration=grid.partition("Text(Duration.seconds")[2].partition(".overlay(alignment: .topTrailing)")[0]
checks={
    "review undo has a Return label": 'title: "Return", identifier: "undo",' in app,
    "Library reselect retains the existing grid return": 'else if route == .card { openGrid() }' in app and 'GalleryRouteDock(selected:' in app,
    "Crop and Rotate are icon-only accessible shared glass actions": 'title: "Crop", identifier: "crop"' in rail and 'title: "Rotate", identifier: "transform-media-copy"' in rail and rail.count("iconOnly: true") >= 4 and "GalleryControlGroup" in rail and "GallerySlidingActions(items: toolItems" in rail and ".accessibilityLabel(Text(item.accessibilityTitle ?? item.title))" in shared and "if !item.iconOnly" in shared,
    "crop and rotate share ordinary menu and direct editing rail": "Spacer(minLength: 0)" in rail and ".padding(.horizontal, 16)" in rail and 'if reviewChrome == nil || editing { toolRail' in card and 'reviewChrome(toolItems)' in card and 'reviewSurfaceChrome(for: asset, mediaTools: tools)' in app and 'surfaceChrome(for: asset, mediaTools: mediaTools, bottomSafeArea: 0)' in app,
    "the tool slot keeps its height during edit": "minWidth: 44, maxWidth: compact ? 44 : .infinity, minHeight: fullHeight ? GalleryDockMetrics.bottomAnchorDiameter : (compact ? 44" in shared
        and 'identifier: "crop-template"' in rail and 'identifier: "rotate-crop"' in rail
        and ".opacity(transformEdit == nil || onCycleVideoTemplate != nil ? 1 : 0)" in rail and ".accessibilityHidden(transformEdit != nil && onCycleVideoTemplate == nil)" in rail,
    "flat, zero-gutter photo tiles": "GridItem(.flexible(minimum: 1), spacing: 0)" in grid and "LazyVGrid(columns: columns, spacing: 0)" in grid and ".strokeBorder(" not in grid and ".clipShape(RoundedRectangle" not in grid and "            .padding(5)" not in grid,
    "video duration is readable without a badge outline": bool(duration) and ".galleryPlate(" not in duration and "LinearGradient(" in duration,
    "photo selection remains visible and accessible": 'Image(systemName: "checkmark")' in grid and ".isSelected" in grid and 'Text("Toggle selection")' in grid,
}
for name, passes in checks.items():
    if not passes: print("FAIL:",name)
print(f"{sum(checks.values())}/{len(checks)} flat photo and edit-control contracts")
sys.exit(not all(checks.values()))
