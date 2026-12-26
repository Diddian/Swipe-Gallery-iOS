#!/usr/bin/env python3
"""Check exact demo integration/isolation; native simulator remains mandatory."""
from pathlib import Path
import sys
root=Path(sys.argv[1]) if len(sys.argv)>1 else Path(__file__).resolve().parents[1]
def read(n):
    path=root/"SwipeGallery"/(n+".swift")
    return path.read_text() if path.exists() else ""
demo,app,card,grid,store,settings,burst=map(read,("DemoGallery","SwipeGalleryApp","ReviewCard","PhotoGrid","GalleryStore","GalleryExperienceViews","BestShotView"))
session=demo.partition("final class DemoSession")[2].partition("struct DemoGalleryView")[0]
view=demo.partition("struct DemoGalleryView")[2]
comparison=app.partition("struct FadeComparisonScreen")[2].partition("struct FadeComparisonCanvas")[0]
checks={
 "single direct Settings demo button, no duplicate sample screens": "gallery-settings-advanced" not in settings and settings.count('accessibilityIdentifier("gallery-settings-demo")')==1 and 'GallerySamplePhotoReview' not in settings and 'try-best-shot-sample' not in settings,
 "actual shared production review renderer": "ReviewCard(asset: .library(asset)" in app and "ReviewCard(asset: .demo(item)" in demo and "let asset: GalleryMediaSource" in card,
 "same production selection and compare controls": "GalleryComparisonStartButton(enabled: fade?.count == 2" in view and "GalleryComparisonStartButton(enabled: fadeAssets.count == 2" in app and "GalleryHeaderTextButton(title:" in view and "GalleryHeaderTextButton(title: title" in app,
 "lazy shared grid; stable source identity": "GalleryMediaGrid(items: items" in grid and "GalleryMediaGrid(items: GalleryMediaItems" in view and "ObjectIdentifier(source)" in grid and "ObjectIdentifier(session)" in view,
 "no real Photos source or writer in demo owner": all(x not in session+view for x in ("PHAsset(", "PHPhotoLibrary.", "GalleryStore(", "requestAuthorization", "performChanges", "@AppStorage", "UserDefaults", "PhotosMedia.")),
 "separate ledger and deterministic synthetic IDs": "var ledger = ReviewLedger()" in session and '"demo:burst:1"' in session and '"demo:video"' in session and "recordBestShot" in view,
 "actual local crop and video render, no Photos writing": "PhotoCropRenderer.render" in session and "video.exportCopy" in session and "PhotoComparisonExporter.export" in session,
 "demo closes and discards generated sandbox": "session.close(); onClose()" in view and "FileManager.default.removeItem(at: folder)" in session,
 "actual shared comparison but explicit branch before Photos authorization": "FadeComparisonScreen(first: .demo" in view and "FadeComparisonScreen(first: .library" in app and "if demoMode {\n                    // Local output" in comparison and "PHPhotoLibrary.requestAuthorization" in comparison and comparison.index("if demoMode {\n                    // Local output")<comparison.index("PHPhotoLibrary.requestAuthorization") and "if !demoMode { ComparisonPreferences.saveTiming" in comparison,
 "Demo reads automatic comparison preference as snapshot and uses same guarded pair path; no extra CTA in automatic mode": "DemoGalleryView(skipConfirmation: skipFadeConfirmation" in app and "if skipConfirmation && picks.count == 2 { startComparison() }" in view and "if !skipConfirmation { GalleryComparisonStartButton" in view and "showsCTA: !skipConfirmation" in view and "guard !showCompare, pair.isEmpty" in view,
 "no demo uncertainty write": "nonmutating set { if !demoMode { liveUncertainSave" in comparison,
 "real source observer/getters suspend; no edits during enter": "store.suspendForDemo()" in app and "store.resumeAfterDemo()" in app and "guard !demoSuspended" in store and "unregisterChangeObserver" in store and "quickRotation.nextDeadline == nil" in app,
 "guide uses real accepted actions and hit transparent overlay": "demoGesture?(.zoom)" in card and "demoGesture?(.info)" in card and "demoGesture?(.more)" in card and "mark(.rectangle)" in view and "demoGesture: mark" in view and "GalleryReviewShell(showsActions: returnItem != nil, bottomSafeArea: bottomSafeArea, passive: libraryUnderlay)" in view and "GalleryToolsMenu(items: menu" in view and ".allowsHitTesting(false)" in view,
 "guide visually anchors actual contextual gestures, retires each cue, and never intercepts touches": "guidePlacement(anchor)" in view and "guide.showSwipeCue(.queue)" in view and "guide.showSwipeCue(.keep)" in view and "guide.galleryHint(selecting:" in view and ".allowsHitTesting(false)" in view,
 "guide never teaches an unavailable control or removed slide dock": "guide.reviewHint(media: currentGuideMedia" in view and "demoMediaState?(state)" in card and "guideMedia.fingerprint == current?.fingerprint" in view and "guide.comparisonInstruction(selectedCount: $0.count)" in view and "Tap Library in the bottom-left pill" in demo and "Open Actions, choose Blend photos" in demo and "Open Actions, choose Best Shot" in demo and "optionalSlideHint" not in demo and "demo-optional-slide-hint" not in view and "Press, slide and release across an action bar" not in demo,
 "demo metadata fields don't change real preferences": "preferences: asset.isDemo ? .defaults" in card,
 "no legacy live guide exposure or preference write": "@AppStorage(SwipeTourProgress.persistenceKey)" not in app and "skip-swipe-coach" not in app and 'Toggle("Show swipe guide"' not in settings and "SwipeTourProgress.blocksLiveAction(startedInPractice: practiceOnly, coachActive: false)" in app,
 "native copy stop keeps own child identifier": 'accessibilityElement(children: .contain)\n                .accessibilityIdentifier("media-copy-in-progress")' in app and 'accessibilityIdentifier("media-copy-stop")' in app,
 "queue deletion is local and explicitly confirmed": "func emptyQueue()" in session and "media.removeAll { ids.contains($0.id) }" in session and 'confirmationDialog("Delete only queued demo samples?"' in view and 'Button("Cancel", role: .cancel)' in view,
 "shared action and guide dispatch with no extra source action": "if abs(value.translation.width) > 12 { onSlide?() }" in settings and settings.count("activate(destination, fromSlide: true)")==1,
 "demo cancels temporary render on exit, batch guarded during selection": "copyTask?.cancel(); session.close()" in view and "guard !selectionPreview.isActive" in view and "CropBatch(ids:" in view,
 "all live mutation entry points fail closed while demo mounted": store.count("guard !demoSuspended else") >= 18 and "Task.isCancelled || demoSuspended" in store and "pendingKeptCheckpoint == nil" in store,
 "review browses undecided media; inspection browses full gallery and decisions return to grid": "inspecting || session.ledger.decisions[item.id] == nil" in view and "pass.browse(direction, retaining:" in view and "keptPass?.advance()" in view and "if keptOnly { _ = browse(.previous); return }" in view and "if inspecting { openGrid(); return }" in view and "openReview(item, inspecting: true)" in view and "reviewResumeID" in view,
 "actual disposable-only ledger/receipt/photo-count/route/preference proof": "SWIPE_GALLERY_TEST_DEMO_ISOLATION" in app and "SWIPE_GALLERY_TEST_DEMO_ISOLATION" in store and "SHA256.hash(data:" in app and "SHA256.hash(data:" in store and "photosCountUnchanged" in app and "preferencesUnchanged" in app and "routeStateUnchanged" in app and "receiptFilesUnchanged" in app,
}
for name,passed in checks.items():print(("PASS " if passed else "FAIL ")+name)
print(f"{sum(checks.values())}/{len(checks)} demo integration source checks")
sys.exit(not all(checks.values()))
