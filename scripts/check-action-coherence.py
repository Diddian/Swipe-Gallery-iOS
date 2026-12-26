from pathlib import Path
import sys
root=Path(sys.argv[1]) if len(sys.argv)>1 else Path(__file__).parent
p=root/'SwipeGallery'
app=(p/'SwipeGalleryApp.swift').read_text(); views=(p/'GalleryExperienceViews.swift').read_text(); motion=(p/'GalleryNavigationMotion.swift').read_text(); card=(p/'ReviewCard.swift').read_text(); best=(p/'BestShotView.swift').read_text(); editor=(p/'ReviewMediaEditor.swift').read_text()
group=views[views.index('struct GallerySlidingActions: View'):views.index('struct GalleryCompletionAction: View')] if 'struct GallerySlidingActions: View' in views else ''
menu=views.partition('struct GalleryToolsMenu: View')[2].partition('/// The same lens')[0]
header=app.partition('private func headerActions(gallery:')[2].partition('private func beginLibrarySelection')[0]
checks={
 'single momentary group with shared native material lens': 'GalleryNavigationLens(lifted: !reduceMotion)' in group and 'GalleryNavigationMotion' in group and '.spring(duration: 0.28, bounce: 0.18)' in group,
 'gesture previews only and releases once': '.onChanged' in group and 'if let destination {' in group and group.count('activate(destination, fromSlide: true)') == 1 and 'items[index].action()' in group and 'activate(' not in group.partition('.onChanged {')[2].partition('.onEnded {')[0],
 'strict source snapshot, enabled and inside bounds': 'origin == self' in motion and 'enabled[index]' in motion and 'geometry.release(start:' in motion,
 'current accessibility and state invalidation': all(x in group for x in ('!voiceOver','onChange(of: current)','onChange(of: isEnabled)','onChange(of: scenePhase)','onDisappear','accessibilityIdentifier(item.identifier)')),
 'review, bulk and crop share new action owner': all(x in app for x in ('GallerySlidingActions(items: reviewItems','GallerySlidingActions(items: bulkItems','GallerySlidingActions(items: cropItems')),
 'review and library distinct native menu, explicit filter/select external, settings last': all(x in app for x in ('GalleryToolsMenu(items: menu','headerActions(gallery: route == .grid || libraryUnderlay','let menu = route == .grid || libraryUnderlay ? core : core.filter','review.filter { $0.identifier == "rate" }','mediaTools.filter { $0.identifier != "open-grid" }','if gallery && store.canRead','headerTextButton("Select")','GalleryLibraryFilterMenu(selected: libraryFilter','identifier: "open-fade-comparison"','identifier: "library-bulk-crop"','identifier: "library-bulk-rotate"','identifier: "library-bulk-rate"','identifier: "gallery-settings"')) and menu.index('.menuOrder(.fixed)')>0 and 'Menu {' in menu and 'item.action()' in menu and 'guard item.enabled' in menu and 'accessibilityIdentifier(item.identifier)' in menu and 'identifier: "metadata"' not in header and header.rfind('identifier: "gallery-settings"')>header.rfind('identifier: "library-bulk-rate"'),
 'edit transform and shared Best Shot comparison/confirmation docks; Demo uses same owner': 'GallerySlidingActions(items: editorItems' in editor and best.count('GallerySlidingActions(items:')==2 and all(x in best for x in ('best-shot-close','best-shot-review','best-shot-back','best-shot-confirm')) and 'if case .demo(let items) = source' in best and 'sampleFinished' not in best,
 'comparison bottom and reset/swap group share while sliders untouched': app.count('GallerySlidingActions(items: [')>=2 and 'comparison-reset-zoom' in app and 'comparison-stage-swap' in app and 'Slider(value: $settings.blendOpacity' in app,
 'tool rail has same owner and preserves ratio alternate action': 'GallerySlidingActions(items: toolItems' in card and 'alternateTitle: "Flip template orientation"' in card and 'video-copy-ratio' in card,
 'crop cancel red and lock yellow': 'identifier: "cancel-crop", style: .delete' in app and 'identifier: "crop-ratio", style: mode == .locked ? .favourite : .standard' in app and 'identifier: "video-crop-ratio-mode", style: mode == .locked ? .favourite : .standard' in editor,
 'queue decisions remain commands and actual deletion confirm': all(x in app for x in ('submit(.queued, asset: asset','submit(.kept, asset: asset','guard canDecideDisplayedAsset')) and 'confirmationDialog' in views and 'Move \\(snapshot.ids.count) to Recently Deleted' in views,
}
for label,ok in checks.items():print(('PASS ' if ok else 'FAIL ')+label)
print(f'{sum(checks.values())}/{len(checks)} source contracts');sys.exit(not all(checks.values()))
