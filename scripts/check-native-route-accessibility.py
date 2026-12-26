#!/usr/bin/env python3
"""Native run 51775672350 regression: avoid AX parent ID propagation and lazy ordinals.
#56 physically opens the native menu; do not require a fictitious closed-menu Crop icon.
"""
from pathlib import Path
import sys
root = Path(sys.argv[1]) if len(sys.argv)>1 else Path.cwd()
review=(root/'SwipeGallery/ReviewCard.swift').read_text(); ui=(root/'SwipeGalleryUITests/GalleryFlowTests.swift').read_text(); glass=(root/'SwipeGallery/GalleryExperienceViews.swift').read_text();app=(root/'SwipeGallery/SwipeGalleryApp.swift').read_text()
tools=review.split('private var toolRail:',1)[1].split('private var toolItems:',1)[0]
menu=glass.split('struct GalleryToolsMenu:',1)[1].split('struct GallerySlidingActions:',1)[0]
shell=glass.split('struct GalleryReviewShell',1)[1].split('struct GalleryReturnButton',1)[0]
crop=ui.split('private func openSyntheticStillAndCrop',1)[1].split('private func countCropHistory',1)[0]
helper=ui.split('func toolsItem(',1)[1].split('final class GalleryFlowTests',1)[0]
navigation=ui.split('func testGalleryNavigationDragCommitCancelAndOrdinaryTap()',1)[1].split('func testEditBackCancelsSameAssetAndPreservesCopySafety()',1)[0]
demo=(root/'SwipeGallery/DemoGallery.swift').read_text()
routes=glass.split('struct GalleryRouteDock:',1)[1].split('struct GalleryActionItem',1)[0]
filtermenu=app.split('struct GalleryLibraryFilterMenu:',1)[1].split('final class GalleryLibraryHeaderMotion',1)[0]
grid=(root/'SwipeGallery/PhotoGrid.swift').read_text()
checks={
 'run33 cover owns foreground AX and persistent grid no live accessibility while backdrop':
    'private var coverOwnsInteraction: Bool { demoPresented || fadePresented }' in app
    and 'let passive = libraryUnderlay || coverOwnsInteraction' in app
    and 'completionContent\n            .allowsHitTesting(!coverOwnsInteraction)\n            .accessibilityHidden(coverOwnsInteraction)' in app
    and '.accessibilityHidden(showCompare)\n        .fullScreenCover' in demo
    and 'backgroundLibrary: route != .grid || coverOwnsInteraction' in app
    and 'backgroundLibrary: !grid || showCompare' in demo
    and '.accessibilityIdentifier(backgroundLibrary ? "library-backdrop" : "photo-grid")' in grid
    and '.accessibilityIdentifier(backgroundLibrary ? "" : "grid-item")' in grid
    and grid.count('.accessibilityHidden(backgroundLibrary)') >= 2
    and 'if backgroundLibrary {\n            content.allowsHitTesting(false)' in grid,
 'run33 actual route, comparison CTA and action hit size 61 with unchanged outer lens dimensions':
    'minHeight: compact ? GalleryDockMetrics.bottomAnchorDiameter : GalleryDockMetrics.itemHeight' in routes
    and '.padding(.vertical, compact ? 0 : GalleryDockMetrics.navigationPadding)' in routes
    and 'compact ? 2 * GalleryDockMetrics.navigationPadding : 0' in routes
    and 'GalleryControlGroup(fullHeight: true)' in glass
    and 'minHeight: GalleryDockMetrics.bottomAnchorDiameter' in glass
    and 'minHeight: fullHeight ? GalleryDockMetrics.bottomAnchorDiameter : (compact ? 44 : GalleryDockMetrics.itemHeight)' in glass
    and 'GalleryControlGroup(fullHeight: true)' in app and 'fullHeight: true)' in app
    and 'XCTAssertEqual(routes.frame.height, tools.frame.height, accuracy: 2)' in helper,
 'run32 persistent underlay is visual only, foreground has sole actual Menu and route Buttons':
    all(x in menu for x in ['if passive {','triggerLabel.galleryGlass(in: Circle(), interactive: false)','else {','activeMenu','private var activeMenu: some View','Menu {'])
    and 'if passive {' in shell and 'shell.allowsHitTesting(false).accessibilityHidden(true)' in shell
    and 'if passive {' in routes and 'itemLabel(title, symbol: symbol, index: index)' in routes
    and 'guard isEnabled, !passive, scenePhase == .active' in routes
    and 'if passive {' in filtermenu and 'filterLabel.galleryGlass(in: Circle(), interactive: false)' in filtermenu
    and 'passive: passive' in app and 'passive: libraryUnderlay' in demo and all('passive: true' in s for s in (app,demo))
    and 'if passive { dock.accessibilityHidden(true).allowsHitTesting(false) }' in app and 'if libraryUnderlay { dock.accessibilityHidden(true).allowsHitTesting(false) }' in demo
    and 'libraryLayer(topInset: insets.top)' in app and 'demoLibraryLayer(topInset: insets.top)' in demo
    and 'if ordinaryReviewLayer' in app and 'if ordinaryReviewLayer' in demo
    and 'XCTAssertEqual(app.buttons.matching(identifier: "gallery-tools").count, 1' in helper,
 'physical tool groups retain real AX child identifiers in editor and native ordinary menu': '.accessibilityElement(children: .contain)\n        .accessibilityIdentifier("review-tool-rail")' in tools and '.accessibilityElement(children: .contain)' in shell and '.accessibilityIdentifier(item.identifier)' in menu and '.accessibilityIdentifier(identifier)' in menu and 'ForEach(availableItems, id: \\.identifier)' in menu,
 'ordinary Crop uses one actual native menu row after unique ≥44pt app trigger and enabled native 42pt row': 'tapTool(app, "crop")' in crop and 'crop-frame' in crop and all(s in helper for s in ['app.buttons["gallery-tools"]','trigger.isEnabled && trigger.isHittable','app.buttons.matching(identifier: "gallery-tools").count, 1','trigger.frame.width, 44','trigger.frame.height, 44','XCTAssertFalse(app.buttons[id].exists','trigger.tap()','app.buttons.matching(identifier: id).count, 1','matched.count, 1','item.isEnabled && item.isHittable','item.frame.width, 44','item.frame.height, 42','item.tap()']),
 'fixed fixture identity, viewport and queue required (not a lazy ordinal)': all(s in navigation for s in ['oldestMatches.count, 1','oldestDate.formatted','oldestStill.frame.maxY, dock.frame.minY + 1','oldestStill.frame.minY, grid.frame.minY - 1','currentSyntheticMedia(in: app).first, "SwipeQA-000.jpg"','Same fixture remains anchored in Gallery','app.buttons["gallery-tools"].value as? String, queue','grid.swipeDown()','latestVideo.waitForExistence','gallery.tap()']) and 'element(boundBy: 71)' not in navigation,
}
for title, passed in checks.items():print(('PASS ' if passed else 'FAIL ')+title)
print(f'{sum(checks.values())}/{len(checks)} native route source contracts')
raise SystemExit(0 if all(checks.values()) else 1)
