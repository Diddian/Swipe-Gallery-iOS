#!/usr/bin/env python3
"""#58 exact source ownership and independent mathematical rank model.
Native Swift compilation/rendering is a separate required gate."""
from pathlib import Path
import bisect, itertools, sys
root=Path(sys.argv[1]) if len(sys.argv)>1 else Path(__file__).resolve().parents[1]
read=lambda n:(root/'SwipeGallery'/(n+'.swift')).read_text()
a,d,r,g,u,st,gl,model=map(read,['SwipeGalleryApp','DemoGallery','ReviewCard','PhotoGrid','GalleryExperienceViews','GalleryStore','GalleryGlass','ReviewExperience'])
def region(s,first,last): return s.partition(first)[2].partition(last)[0]
live=region(a,'private var galleryLayout: some View','private func trackLibraryTile')
demo=region(d,'var body: some View {\n        GeometryReader { screen','private var demoPositionText')
mat=region(a,'struct GalleryHeaderMaterial: View','enum GalleryBulkIntent')
sel=region(a,'struct GalleryLibrarySelectionDock: View','struct GalleryLibrarySelectionCancel')
stage=region(r,'var body: some View {','private var stage: some View')
livecar=region(a,'private var carouselScope:','private func card(for asset:')
democar=region(d,'private var carouselScope:','private func card(_ item:')
checks={
'one persistent Library and one expanded physical root in live and Demo':a.count('PhotoGrid(')==1 and d.count('GalleryMediaGrid(')==1 and all('let insets = screen.safeAreaInsets' in z and '.ignoresSafeArea()' in z for z in [live,demo]),
'actual top safe inset captured before expansion, material begins behind clock': 'libraryLayer(topInset: insets.top)' in live and 'demoLibraryLayer(topInset: insets.top)' in demo and '.padding(.top, topInset + 6)' in a and '.padding(.top, topInset + 6)' in d and all('header' in z and '.padding(.top, insets.top)' in z for z in [live,demo]),
'header material frames full tail before gradient mask, no blanket solid strip':'.ultraThinMaterial' in mat and 'proxy.size.height + tail' in mat and mat.index('.frame(width: proxy.size.width, height: height)') < mat.index('.mask(LinearGradient') and 'location: solidUntil' in mat and 'location: 1' in mat and 'reduceTransparency' in mat and '.allowsHitTesting(false)' in mat,
'opaque full-view Review backing prevents status-area Library leakage':all('GalleryTheme.stage' in z and '.zIndex(1)' in z and 'GalleryReviewMediaLayer(state:' in z for z in [live,demo]) and 'stage.ignoresSafeArea()' in stage,
'normal, empty and selected docks use one physical bottom inset, native dark selected lens':all('bottomSafeArea: 0' in z and 'bottomSafeArea: insets.bottom + 5' in z for z in [a,d]) and 'GalleryDockMetrics.bottomPhysicalInset' in sel and 'Color.black.opacity(lifted ? 0.62 : 0.52)' in gl and 'Color.white : Color.white.opacity(0.92)' in u,
'actual bulk mode primary is left, compact selection center, native alternative menu right':sel.index('primary.action()')<sel.index('Show Selected')<sel.index('GalleryToolsMenu(items: actions') and 'primary.enabled' in sel and 'accessibilityIdentifier(primary.identifier)' in sel and '.padding(.horizontal, 20)' in sel and '.frame(maxWidth: .infinity' not in sel and all('identifier: "bulk-exit"' in z and 'beginLibrarySelection(.crop)' in z and 'beginLibrarySelection(.rotate)' in z and 'beginLibrarySelection(.rate)' in z for z in [a,d]),
'one cancel owner resets actual selection, previous density and anchor':all('GalleryLibrarySelectionCancel(cancel: cancelLibrarySelection)' in z and 'restoreFullSelectionView(); bulkIntent = .queue' in z and 'action: cancelLibrarySelection' in z for z in [a,d]),
'selected-only density actual IDs, not user preference, neither filter nor comparison changed': 'automaticDensity: showingSelectedOnly && selection != nil && !fadePicking' in a and 'automaticDensity: showingSelectedOnly && selection != nil && fade == nil' in d and '.defaultScrollAnchor(automaticDensity ? .top : .bottom)' in g and 'selectedCount: automaticDensity ? (items?.count ?? 0) : nil' in g,
'no Kept or queued status badge in bulk; real selection is blue bottom-right': 'if selection == nil, comparisonSelection == nil, decision == .queued || decision == .kept' in g and 'if bulkSelecting && selected {' in g and '.background(Color.blue, in: Circle())' in g and '.isSelected' in g,
'carousel is parent sibling outside keyed card, actual route visuals remain stable':all('stableReviewCarousel\n' in z and '.padding(.bottom, reviewDockHeight + 4)' in z for z in [live,demo]) and 'GalleryThumbnailCarousel' not in region(a,'private func reviewSurfaceChrome','private func card(for asset:') and 'GalleryThumbnailCarousel' not in region(d,'private func reviewSurfaceChrome','private func card(_ item:'),
'held window freezes actual bounded identity and rejects stale source, no ledger mutation': all('carouselWindow.begin' in z and 'carouselWindow.target' in z and 'carouselWindow.end()' in z and 'onScrubChange: updateCarouselScrub' in z for z in [livecar,democar]) and 'latest.fingerprint == next.fingerprint' in livecar and 'session.media.first(where: { $0.fingerprint == next.fingerprint })' in democar and 'store.decide(' not in livecar and 'ledger.record(' not in democar and 'private var frozen' in model,
'normal Review removal animation only after existing durable decision; kept and inspection unchanged': 'animateRemoval: route == .review' in livecar and 'animateRemoval: !keptOnly && !inspecting' in democar and '.transition(.opacity)' in u and 'save(update, to: archive)' in st and 'removeFromReview(Set(targets.map' in st,
'actual local-only scrub preview, no start cloud or video load while held': 'if scrubPreviewOnly {' in r and 'asset.image(edge: 560, download: false, fast: true)' in region(r,'if scrubPreviewOnly {','if fullyLoadedReload') and '.task(id: "\\(reload)-\\(scrubPreviewOnly)")' in r and all('scrubPreviewOnly: carouselWindow.isActive' in z for z in [a,d]),
'held scrub skips repeated underlay tracking and similarity work': 'trackedTileID: carouselWindow.isActive ? nil : displayedAsset?.localIdentifier' in a and 'trackedTileID: carouselWindow.isActive ? nil : current?.id' in d and '!carouselWindow.isActive, comparisonAnchor?.fingerprint == anchor.fingerprint' in a,
'exact active queue rank uses real accessible decided indices, bounded legal range and no fake total': 'store.reviewProgress(for: asset)' in a and 'progress.total.formatted()' in a and 'index + 1 - lowerReviewBound(index)' in st and 'guard (1...total).contains(position)' in st and 'accessibleDecisionIndices(Array(ledger.decisions.keys), in: result).sorted()' in st and 'reviewRemaining = max(0, library.count - reviewDecidedIndices.count)' in st,
'deck membership cache stays tied to every actual deck mutation; no hold-time linear search': 'guard reviewDeckIDs.contains(asset.localIdentifier)' in st and st.count('reviewDeckIDs = included')==2 and st.count('reviewDeckIDs.removeAll()')==2 and 'reviewDeckIDs.subtract(decidedIDs)' in st,
}
for name,ok in checks.items():print(('PASS ' if ok else 'FAIL ')+name)
cases=0
for n in range(1,11):
 for mask in range(1<<n):
  decided=[i for i in range(n) if mask>>i&1]
  undecided=[i for i in range(n) if not mask>>i&1]
  for expected, index in enumerate(undecided,1):
   low=0;high=len(decided)
   while low<high:
    middle=low+(high-low)//2
    if decided[middle]<index: low=middle+1
    else:high=middle
   assert index+1-low==expected and low==bisect.bisect_left(decided,index)
   cases+=1
print(f'{sum(checks.values())}/{len(checks)} exact source ownership checks; {cases} independent rank shadow cases (not compiled Swift).')
sys.exit(not all(checks.values()))
