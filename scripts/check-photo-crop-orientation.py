"""Portable integration criteria for direct ratio orientation in the same crop editor."""
from pathlib import Path
import sys
root = Path(__file__).resolve().parents[1]
card = (Path(sys.argv[1]) if len(sys.argv) > 1 else root / "SwipeGallery/ReviewCard.swift").read_text()
crop = (Path(sys.argv[2]) if len(sys.argv) > 2 else root / "SwipeGallery/CropSession.swift").read_text()
rail = card.partition("private var toolRail")[2].partition("private var videoTransportSlot")[0]
badge = crop.partition("var templateControlLabel:")[2].partition("var ratioLabel")[0]
ui = (root / "SwipeGallery/GalleryExperienceViews.swift").read_text()
button = ui.partition("struct GallerySlidingActions:")[2].partition("struct GalleryCompletionAction:")[0]
geometry = (root / "SwipeGallery/GalleryNavigationMotion.swift").read_text()
photo_branch = rail.partition("if let cropEdit")[2].partition("if let transformEdit")[0]
checks = [
    ("top is numeric: active preset when locked, prospective exact preset otherwise", "if placement.mode == .locked { return presetLabel }" in badge and "let next = nextTemplate" in badge and "next.ratio.sides(landscape: next.landscape)" in badge and "let next = nextTemplate" in crop.partition("mutating func cycleTemplate()")[2].partition("mutating func cycleFrameMode()")[0]),
    ("accessible ratio value names current lock/freeform/original state", "value: draft.wrappedValue.templateControlAccessibilityValue" in photo_branch and "draft.wrappedValue.templateControlLabel" in photo_branch and "next preset" in badge),
    ("the same active row contains a direct orientation control", 'identifier: "crop-orientation"' in photo_branch and "draft.wrappedValue.flipOrientation()" in photo_branch),
    ("orientation action says which mode it will switch to", "nextOrientationLabel" in photo_branch and "orientationLabel" in photo_branch and "Switch crop to" in photo_branch),
    ("only the non-square locked crop can use the orientation slot", "canFlip ? .init" in photo_branch and ": .space" in photo_branch and "if item.placeholder" in button and ".allowsHitTesting(false).accessibilityHidden(true)" in button and "enabled[originIndex]" in geometry and "enabled[index]" in geometry and "placement.mode == .locked && placement.ratio != .square" in crop),
    ("optional orientation stays left of the adjacent ratio/Rotate pair", "canFlip ? .init" in photo_branch and ": .space" in photo_branch and 'identifier: "crop-orientation"' in photo_branch and 'identifier: "crop-template"' in photo_branch and 'identifier: "rotate-crop"' in photo_branch
     and photo_branch.index('identifier: "crop-orientation"') < photo_branch.index('identifier: "crop-template"') < photo_branch.index('identifier: "rotate-crop"')),
    ("orientation is not a pixel rotation or a different editor", "placement.landscape.toggle()" in crop.partition("mutating func flipOrientation()")[2].partition("mutating func move")[0] and "quarterTurns" not in crop.partition("mutating func flipOrientation()")[2].partition("mutating func move")[0] and "NavigationStack" not in photo_branch),
    ("accessible 44pt controls use the shared existing visual style", 'minWidth: 44, maxWidth: compact ? 44 : .infinity, minHeight: fullHeight ? GalleryDockMetrics.bottomAnchorDiameter : (compact ? 44' in button and 'GalleryControlGroup' in rail and 'GallerySlidingActions(items: toolItems' in rail and '.accessibilityLabel(Text(item.accessibilityTitle ?? item.title))' in button),
    ("video ratio and explicit Rotate action are retained", 'identifier: "video-copy-ratio"' in rail and 'identifier: "rotate-media-copy"' in rail),
]
for name, passed in checks:
    if not passed: print("FAIL:", name)
print(f"{sum(passed for _, passed in checks)}/{len(checks)} direct photo crop orientation contracts")
sys.exit(not all(x[1] for x in checks))
