"""Portable actual-path contracts for guarding decisions before media exists."""
from pathlib import Path
import sys
root=Path(sys.argv[1]) if len(sys.argv)>1 else Path(__file__).resolve().parents[1]
def read(n):return (root/"SwipeGallery"/(n+".swift")).read_text()
app,card,model,gesture=map(read,["SwipeGalleryApp","ReviewCard","ReviewExperience","ReviewStageGesture"])
surface=card.partition("private func gestureSurface")[2].partition("private var zoomMediaSize")[0]
dock=app.partition("private func reviewItems(for")[2].partition("private func cropItems")[0]
submit=app.partition("private func submit(_ action")[2].partition("private func openKeptReview")[0]
checks={
"presentation receipt is source/route scoped and token bound": "struct ReviewPresentationReceipt" in model and "owner == token" in model and "key == presentationKey" in model,
"late departure never clears a newer receipt": "guard owner == token else { return }" in model and "onPresentationDeparted(presentationToken)" in card,
"current real presentation alone enables decisions": "func canDecideDisplayedAsset" in app and "reviewPresentation.isVisible(presentationKey:" in app and "displayedAsset?.fingerprint == asset.fingerprint" in app,
"card reports original local thumbnail/final media availability": "onPresentationAppeared(presentationToken, hasVisibleMedia)" in card and "onPresentationChanged(presentationToken, visible)" in card and ".id(presentedKey)" in app,
"empty media swipe cannot animate or queue": "guard canDecideMedia else { offset = 0; return }" in surface and "guard canDecideMedia else { return }" in surface,
"touch beginning on blank cannot become a decision when the poster arrives": "decisionAvailable: canDecideMedia" in surface and "reviewReady: parent.decisionAvailable" in gesture and "reviewReadyAtStart = reviewReady" in gesture and gesture.count("run.reviewReadyAtStart, parent.decisionAvailable") == 2,
"accessibility Keep and Queue use same gate": surface.count("if canDecideMedia { decide(")==2 and ".accessibilityActions {" in surface,
"dock blocks Delete Keep and Favourite while source absent":dock.count("enabled: canDecide") == 3 and "enabled: canUndo" in dock,
"practice stays nonmutating and live submit rechecks current receipt": "SwipeTourProgress.blocksLiveAction" in submit and "guard canDecideDisplayedAsset(asset, practiceOnly: false)" in submit,
"browse and explicit gallery escape stay available on absent media without implicit pinch navigation": 'Text("Open gallery grid")) { presentGrid() }' in surface and "GalleryRouteDock(selected:" in app and "navigate(direction)" in surface and "guard !disabled, !editing, panel == .none else { return }" in card and "metadataAvailable: hasVisibleMedia" in surface and "hold: openCompactInformation" in surface,
}
for name,ok in checks.items():print(("PASS " if ok else "FAIL ")+name)
print(f"{sum(checks.values())}/{len(checks)} visible review decision contracts")
sys.exit(not all(checks.values()))
