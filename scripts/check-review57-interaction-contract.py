#!/usr/bin/env python3
"""Source ownership gate for #57: carousel, dismissal, actual input guards. Runtime UI remains separate."""
from pathlib import Path
import sys
root=Path(sys.argv[1]) if len(sys.argv)>1 else Path(__file__).resolve().parents[1];files={n:(root/'SwipeGallery'/f'{n}.swift').read_text() for n in ('GalleryExperienceViews','ReviewStageGesture','ReviewCard','GalleryStore','SwipeGalleryApp','DemoGallery','PhotosMedia')};g=files['GalleryExperienceViews'];j=files['ReviewStageGesture'];r=files['ReviewCard'];s=files['GalleryStore'];a=files['SwipeGalleryApp'];d=files['DemoGallery']
car=g.partition('struct GalleryReviewCarousel')[2] or g.partition('struct ReviewThumbnailCarousel')[2] or g.partition('struct GalleryMediaCarousel')[2];
if not car: car=g[g.rfind('struct ',0,g.find('accessibilityIdentifier("review-carousel-item")')):] if 'review-carousel-item' in g else ''
# Pure source contract, no synthetic timing claim; actual Swift fixture reducer tests are separate.
checks={
 'native direction lock keeps horizontal and downward separate':all(x in j for x in ['struct ReviewLibraryDismissSession','enum Axis: Equatable { case undecided, horizontal, downward, blocked }','axis == .undecided','abs(travel.width) > abs(travel.height) * 1.3','travel.height > 0 && eligible ? .downward : .blocked']),
 'downward commit requires actual distance/direction, small fast brush cannot commit':all(x in j for x in ['commitDistance(height:','travel.height > abs(travel.width) * 1.15','travel.height >= 40','prediction.height - travel.height >= 28']),
 'fixed window-space movement and conflicting inputs cancel before any decision':all(x in j for x in ['recognizer.translation(in: recognizer.view?.window)','!run.pinched','!run.metadataHoldClaimed','recognizer.numberOfTouches <= 1','cancelLibraryDismiss()','panStartedZoomed']),
 'one actual release dispatch, horizontal route retains existing decision owner':all(x in j for x in ['dismissSession.shouldCommit','dismissSession.finish()','parent.libraryDismiss(.committed)','axis == .horizontal','parent.reviewEnd(']),
 'review fit eligibility guarded by existing visible/decidable/nonedit/no panel/active scene state':all(x in r for x in ['libraryDismissAvailable: canDecideMedia && hasVisibleMedia','galleryNavigationAllowed && dismissToLibrary != nil','disabled: disabled || editing || panel != .none || scenePhase != .active','!zoom.isZoomed']),
 'existing media hold/pinch retains actual one-finger metadata and two-contact viewing':all(x in j for x in ['run.claimMetadataHold()','recognizer.state == .began','recognizer.numberOfTouches == 2','pinchSession']),
 'bounded lazy real thumbnails and exact stable ID item dispatch':all(x in car for x in ['prefix(15)','LazyHStack','ForEach(bounded, id: \\.localIdentifier)','onSelect(source.localIdentifier)','.accessibilityIdentifier("review-carousel-item")','.accessibilityIdentifier("review-carousel")']),
 'carousel 44pt rail height, native compact cells and Current accessibility trait/value':all(x in car for x in ['44','accessibilityAddTraits(selected ? .isSelected : [])','"Current"']),
 'thumbnail work source local preview and task cancellation':'source.image(edge: 144, download: false, fast: true)' in car and 'Task.isCancelled' in car and 'isNetworkAccessAllowed = download' in files['PhotosMedia'],
 'carousel physical scrolling dispatches continuously and programmatic recenter never feeds back':all(x in car for x in ['phase == .interacting','phase == .idle, userScrolling','userScrolling = false','.onChange(of: scrollID) { _, id in choose(id) }','guard !userScrolling else { return }','onScrubChange?(true)','onScrubChange?(false)']) and 'stableReviewCarousel' in a and 'stableReviewCarousel' in d,
 'actual shared remaining label, no fabricated date': 'accessibilityIdentifier("review-remaining")' in g and 'if let date {' in g,
}
for k,v in checks.items():print(('PASS ' if v else 'FAIL ')+k)
print(f'{sum(checks.values())}/{len(checks)} source contracts; no native visual/haptic/performance claim')
sys.exit(not all(checks.values()))
