#!/usr/bin/env python3
"""Check shared dock shell, typography, and interaction authority without user photos."""
from pathlib import Path
import sys
root=Path(sys.argv[1]); ui=(root/'SwipeGallery/GalleryExperienceViews.swift').read_text(); app=(root/'SwipeGallery/SwipeGalleryApp.swift').read_text()
section=lambda s,a,b:s.partition(a)[2].partition(b)[0]
review=section(ui,'struct ReviewDock','struct GalleryReviewShell'); group=section(ui,'struct GalleryControlGroup','struct GalleryPressStyle'); nav=section(ui,'struct GalleryRouteDock','struct GalleryActionItem'); actions=section(ui,'struct GallerySlidingActions','struct GalleryCompletionAction'); header=section(app,'private func headerTextButton','private var emptyState'); grid=section(app,'private var gridHeaderControls','private var reviewHeaderTitle')
checks={
 'single shared review capsule shell': 'GalleryControlGroup { content() }' in review and '.galleryGlass(' not in review and 'actionPadding' not in ui,
 'header text shares one native compact capsule': 'GalleryHeaderTextButton(title: title' in header and '.frame(minHeight: 44)' in section(ui,'struct GalleryHeaderTextButton','struct GalleryComparisonStartButton') and section(ui,'struct GalleryHeaderTextButton','struct GalleryComparisonStartButton').count('.galleryGlass(in: Capsule(), interactive: true)') == 1 and 'headerTextButton("Select")' in grid and 'GalleryLibraryFilterMenu(selected: libraryFilter' in grid,
 'same nav/group 3pt padding and capsule': all('GalleryDockMetrics.navigationPadding' in s and '.galleryGlass(in: Capsule(),' in s for s in (nav,group)) and 'static let navigationPadding: CGFloat = 3' in ui,
 'same 50pt labelled dock height and 44pt compact targets': 'static let itemHeight: CGFloat = 50' in ui and 'minHeight: compact ? GalleryDockMetrics.bottomAnchorDiameter : GalleryDockMetrics.itemHeight' in nav and 'static let bottomAnchorDiameter: CGFloat = 61' in ui and 'minWidth: 44, maxWidth: compact ? 44 : .infinity, minHeight: fullHeight ? GalleryDockMetrics.bottomAnchorDiameter : (compact ? 44 : GalleryDockMetrics.itemHeight)' in actions,
 'same body semibold labelled glyphs': '.font(.body.weight(.semibold))' in nav and '.font(compact ? .subheadline.weight(.bold) : .body.weight(.semibold))' in actions,
 'same medium idle, semibold highlighted label': 'preview == index ? .semibold : .medium' in nav and 'sample?.candidate == index ? .semibold : .medium' in actions,
 'momentary lens only on actual touch, same geometry': 'if let sample {' in actions and 'GalleryNavigationLens(lifted: !reduceMotion)' in actions and '.spring(duration: 0.28, bounce: 0.18)' in nav and '.spring(duration: 0.28, bounce: 0.18)' in actions and 'current.release(origin: origin' in actions and 'if let destination {' in actions and actions.count('activate(destination, fromSlide: true)') == 1,
 'queue confirmation preserved': 'confirmQueueDeletion' in ui and 'confirmationDialog("Delete reviewed items?"' in ui and 'promptToDeleteReviewedItems' in app,
 'edit/bulk/crop and comparison retain shared action owner': all(x in app for x in ('GallerySlidingActions(items: reviewItems','GallerySlidingActions(items: bulkItems','GallerySlidingActions(items: cropItems','comparison-action-dock')),
 'ordinary Review and Library use shared shell rather than legacy action row': 'GalleryReviewShell(showsActions: returnItem != nil, bottomSafeArea: bottomSafeArea, passive: passive)' in app and 'GalleryReturnButton(item: returnItem)' in app and 'GalleryToolsMenu(items: menu' in app and 'reviewChrome: usesSurfaceChrome ?' in app,
}
for k,v in checks.items():print(('PASS' if v else 'FAIL')+' '+k)
print(f'{sum(checks.values())}/{len(checks)}');raise SystemExit(not all(checks.values()))
