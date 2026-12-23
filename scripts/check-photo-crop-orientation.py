"""Portable integration criteria for direct ratio orientation in the same crop editor."""
from pathlib import Path
import sys
root = Path(__file__).resolve().parents[1]
card = (Path(sys.argv[1]) if len(sys.argv) > 1 else root / "SwipeGallery/ReviewCard.swift").read_text()
crop = (Path(sys.argv[2]) if len(sys.argv) > 2 else root / "SwipeGallery/CropSession.swift").read_text()
rail = card.partition("private var toolRail")[2].partition("private func videoPresetLabel")[0]
badge = crop.partition("var templateControlLabel:")[2].partition("var ratioLabel")[0]
button = card.partition("private func tool(")[2].partition("private var videoTransportSlot")[0]
photo_branch = rail.partition("if let cropEdit")[2].partition("} else if let transformEdit")[0]
checks = [
    ("top is numeric: active preset when locked, prospective exact preset otherwise", "if placement.mode == .locked { return presetLabel }" in badge and "let next = nextTemplate" in badge and "next.ratio.sides(landscape: next.landscape)" in badge and "let next = nextTemplate" in crop.partition("mutating func cycleTemplate()")[2].partition("mutating func cycleFrameMode()")[0]),
    ("accessible ratio value names current lock/freeform/original state", "accessibilityValue: draft.wrappedValue.templateControlAccessibilityValue" in photo_branch and "draft.wrappedValue.templateControlLabel" in photo_branch and "next preset" in badge),
    ("the same active row contains a direct orientation control", 'id: "crop-orientation"' in photo_branch and "draft.wrappedValue.flipOrientation()" in photo_branch),
    ("orientation action says which mode it will switch to", "nextOrientationLabel" in photo_branch and "orientationLabel" in photo_branch and "Switch crop to" in photo_branch),
    ("only the non-square locked crop can use the orientation slot", ".disabled(!canFlip)" in photo_branch and ".allowsHitTesting(canFlip)" in photo_branch and ".accessibilityHidden(!canFlip)" in photo_branch and "placement.mode == .locked && placement.ratio != .square" in crop),
    ("optional orientation stays left of the adjacent ratio/Rotate pair", ".opacity(canFlip ? 1 : 0)" in photo_branch and 'id: "crop-orientation"' in photo_branch and 'id: "crop-template"' in photo_branch and 'id: "rotate-crop"' in photo_branch
     and photo_branch.index('id: "crop-orientation"') < photo_branch.index('id: "crop-template"') < photo_branch.index('id: "rotate-crop"')),
    ("orientation is not a pixel rotation or a different editor", "placement.landscape.toggle()" in crop.partition("mutating func flipOrientation()")[2].partition("mutating func move")[0] and "quarterTurns" not in crop.partition("mutating func flipOrientation()")[2].partition("mutating func move")[0] and "NavigationStack" not in photo_branch),
    ("accessible 44pt controls use the shared existing visual style", '.frame(width: 44, height: 44)' in button and '.galleryGlass(in: Circle(), interactive: true)' in button),
    ("video ratio and explicit Rotate action are retained", 'id: "video-copy-ratio"' in rail and 'id: "rotate-media-copy"' in rail),
]
for name, passed in checks:
    if not passed: print("FAIL:", name)
print(f"{sum(passed for _, passed in checks)}/{len(checks)} direct photo crop orientation contracts")
sys.exit(not all(x[1] for x in checks))
