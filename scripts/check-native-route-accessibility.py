#!/usr/bin/env python3
"""Native run 51775672350 regression: avoid AX parent ID propagation and lazy ordinals."""
from pathlib import Path
import sys
root = Path(sys.argv[1]) if len(sys.argv)>1 else Path.cwd()
review = (root/'SwipeGallery/ReviewCard.swift').read_text()
ui = (root/'SwipeGalleryUITests/GalleryFlowTests.swift').read_text()
tools = review.split('private var toolRail:',1)[1].split('private var toolItems:',1)[0]
crop = ui.split('private func openSyntheticStillAndCrop',1)[1].split('private func countCropHistory',1)[0]
navigation = ui.split('func testGalleryNavigationDragCommitCancelAndOrdinaryTap()',1)[1].split('func testEditBackCancelsSameAssetAndPreservesCopySafety()',1)[0]
checks = {
 'tool group preserves real child AX identifiers': '.accessibilityElement(children: .contain)\n        .accessibilityIdentifier("review-tool-rail")' in tools,
 'crop test requires unique hittable actual 44-point target': 'crop.isHittable' in crop and 'app.buttons.matching(identifier: "crop").count, 1' in crop and 'crop.frame.width, 44' in crop and 'crop.frame.height, 44' in crop,
 'fixed fixture identity, viewport and queue required (not a lazy ordinal)': all(s in navigation for s in ['oldestMatches.count, 1','oldestDate.formatted','oldestStill.frame.maxY, dock.frame.minY + 1','oldestStill.frame.minY, grid.frame.minY - 1','currentSyntheticMedia(in: app).first, "SwipeQA-000.jpg"','Same fixture remains anchored in Gallery','app.buttons["queue"].value as? String, queue']) and 'element(boundBy: 71)' not in navigation
}
for title, passed in checks.items():
 print(('PASS ' if passed else 'FAIL ')+title)
print(f'{sum(checks.values())}/{len(checks)} native route source contracts')
raise SystemExit(0 if all(checks.values()) else 1)
