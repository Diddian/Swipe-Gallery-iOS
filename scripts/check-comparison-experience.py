#!/usr/bin/env python3
"""Read-only comparison source contract. Native Swift/XCTest remain separate gates."""
from pathlib import Path
import argparse, subprocess, sys
p=argparse.ArgumentParser()
p.add_argument('root',type=Path)
p.add_argument('--ref',help='Read exact Git revision instead of working tree')
a=p.parse_args()
def read(name):
    if a.ref:
        return subprocess.check_output(['git','-C',str(a.root),'show',a.ref+':'+name],text=True)
    return (a.root/name).read_text()
app=read('SwipeGallery/SwipeGalleryApp.swift')
model=read('SwipeGallery/ComparisonTimeline.swift')
settings=read('SwipeGallery/GalleryExperienceViews.swift')
def section(s,start,end):
    return s.split(start,1)[-1].split(end,1)[0] if start in s else ''
entry=section(app,'@State private var fadePicking','private var showsActions')
ctaEntry=section(app,'if route == .grid && fadePicking','} else if route == .grid && selection != nil')
cta=section(settings,'struct GalleryComparisonStartButton','struct ReviewDock')
demo=read('SwipeGallery/DemoGallery.swift')
nav=section(app,'private func navigationDock(','private var showingBestShot')
icon=section(app,'struct FadeBlendIcon','struct FadeComparisonScreen')
stage=section(app,'struct FadeComparisonScreen','private struct FadeComparisonCanvas')
canvas=section(app,'private struct FadeComparisonCanvas','private final class FadeComparisonScrollView')
native=app.split('private final class FadeComparisonScrollView',1)[-1]
checks={
 'one guarded pair presentation owner': app.count('fadePresented = true')==1 and 'private func presentFadePair()' in entry and 'fadeAssets[0].localIdentifier != fadeAssets[1].localIdentifier' in entry and 'fadeAssets.allSatisfy' in entry and 'fadePresentedAssets.isEmpty, !fadePresented' in entry,
 'skip is opt-in and shares guarded presentation': '@AppStorage(ComparisonPreferences.skipConfirmationKey) private var skipFadeConfirmation = false' in app and '@AppStorage(ComparisonPreferences.skipConfirmationKey) private var skipFadeConfirmation = false' in settings and 'if skipFadeConfirmation && fadeAssets.count == 2 { presentFadePair() }' in entry and 'GalleryComparisonStartButton(enabled: fadeAssets.count == 2 && !store.working, action: presentFadePair)' in ctaEntry,
 'CTA reuses navigation sizing and shape': 'GalleryControlGroup' in cta and 'GalleryRouteDock' in nav and 'compact: true' in nav and 'frame(maxWidth: 240)' in cta and 'padding(.horizontal, 16)' in cta and 'minHeight: GalleryDockMetrics.bottomAnchorDiameter' in cta and 'minHeight: compact ? GalleryDockMetrics.bottomAnchorDiameter : GalleryDockMetrics.itemHeight' in section(settings,'struct GalleryRouteDock','private var navigationTouch') and 'GalleryDockMetrics.navigationPadding' in section(settings,'struct GalleryControlGroup','struct GalleryPressStyle') and 'GalleryDockMetrics.navigationPadding' in section(settings,'struct GalleryRouteDock','private func itemLabel') and 'galleryGlass(in: Capsule(), interactive: !passive && !reduceMotion)' in section(settings,'struct GalleryRouteDock','private func itemLabel') and 'galleryGlass(in: Capsule(), interactive: true)' in section(settings,'struct GalleryControlGroup','struct GalleryPressStyle') and 'contentShape(Capsule())' in cta and 'Color.accentColor' in cta,
 'CTA remains disabled until two valid stills': 'disabled(!enabled)' in cta and 'GalleryComparisonStartButton(enabled: fadeAssets.count == 2 && !store.working, action: presentFadePair)' in ctaEntry and 'GalleryComparisonStartButton(enabled: fade?.count == 2, action: startComparison)' in demo and 'asset.mediaType == .image' in entry and 'if fadeAssets.count < 2' in entry,
 'blend icon square with bottom dot rows and no central ring': 'struct FadeBlendPattern: Shape' in icon and 'RoundedRectangle' in icon and 'path.addRect' in icon and 'addEllipse' not in icon and 'opticalSize: CGFloat = 17' in icon and 'FadeBlendIcon()' in settings and 'FadeBlendIcon().frame' not in settings and 'GalleryToolsMenu(items: menu' in app and 'identifier: "open-fade-comparison"' in app and 'if gallery && store.canRead' in app and 'action: openBlendPicker' in app and 'Image(systemName: item.symbol)' in section(settings,'struct GalleryToolsMenu','/// The same lens'),
 'settings persist normalized exact seven values': 'enum ComparisonPreferences' in model and 'JSONEncoder().encode(normalizedForControls(settings))' in model and 'JSONDecoder().decode(ComparisonTimeline.Settings.self, from: data)' in model and 'ComparisonPreferences.loadTiming()' in stage and 'ComparisonPreferences.saveTiming(newSettings)' in stage,
 'reset writes through shared change observer': 'Button("Reset") { settings = .init() }' in stage and '.onChange(of: settings) { _, newSettings in' in stage,
 'HUD restore control remains always available when ready': 'comparison-toggle-hud' in stage and 'if ready {' in stage and 'hidesHUD ? "Show controls" : "Hide controls"' in stage and 'hidesHUD ? "Hidden" : "Visible"' in stage,
 'HUD never hides active export or unresolved receipt': 'private var requiresHUD: Bool { busy || uncertainSave || status != nil }' in stage and 'private var hidesHUD: Bool { hudHidden && !requiresHUD }' in stage and '.disabled(requiresHUD)' in stage and 'comparison-export-progress' in stage,
 'HUD top and bottom have direction-appropriate transitions': '.move(edge: .top).combined(with: .opacity)' in stage and '.move(edge: .bottom).combined(with: .opacity)' in stage and 'reduceMotion ? .opacity' in stage and 'ready && !hidesHUD' in stage,
 'passive plain A/B/Blend title preserves AX stage and does not intercept hits': 'Text(previewStart != nil ? "Preview"' in stage and 'let centerX = min(max(proxy.size.width / 2' in stage and '.position(x: centerX, y: proxy.size.height / 2)' in stage and '.allowsHitTesting(false)' in stage and 'accessibilityValue(opacity > 0.99 ? "B" : opacity < 0.01 ? "A" : "Blend")' in stage and 'let width = min(CGFloat(84), max(1, proxy.size.width - 214))' in stage,
 'hold begins at B and continuous viewport-relative scrub is bounded': 'struct ComparisonScrubState' in model and 'opacity = 1' in model and 'width * 0.45' in model and 'min(1, max(0, 1 - abs(position - startX) / travel))' in model and 'farthestEdge' in model,
 'stored timing always fits current slider range': 'timingFadeRange: ClosedRange<Double> = (1.0 / 30.0)...2' in model and stage.count('range: ComparisonPreferences.timingFadeRange') == 3 and 'normalizedForControls' in model and 'fadeDurationRange: ClosedRange<Double> = (1.0 / 30.0)...30' in model,
 'hold and release fade while scrub/timeline use direct samples': 'shouldAnimateTransition(animationsAllowed: Bool, wasHolding: Bool, isHolding: Bool)' in model and 'animationsAllowed && !(wasHolding && isHolding)' in model and 'holdActive: heldOpacity != nil' in stage and 'animated: previewStart == nil && !reduceMotion' in stage and 'wasHolding: presentedHoldActive, isHolding: holdActive' in native and 'if animateTransition {' in native and 'withDuration: 0.13' in native,
 'real native changed gesture routes into scrub owner': 'case .changed:' in native and 'scrub.move(x: x)' in native and 'recognizer.numberOfTouchesRequired = 1' in native and 'recognizer.minimumNumberOfTouches' not in native and 'gesture.location(in: self).x - bounds.minX' in native and 'let onHold: (Double?) -> Void' in canvas,
 'release/cancel/failure and pinch/pan clear transient scrub': 'case .ended, .cancelled, .failed:' in native and 'scrub.cancel()' in native and 'scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) { cancelScrub() }' in native and 'scrollViewWillBeginDragging(_ scrollView: UIScrollView) { cancelScrub() }' in native and 'heldOpacity ?? (accessibleOverlay ? 1 : 0)' in stage,
 'preview/export/scene reset clear any hold': 'private func stopPreview() {\n        heldOpacity = nil; accessibleOverlay = false; previewStart = nil' in stage and 'if phase != .active { stopPreview() }' in stage and 'stopPreview(); status = nil; progress = 0' in stage,
 'disposable-only bounded gesture breadcrumbs': '#if DEBUG' in native and 'SWIPE_GALLERY_TEST_DISPOSABLE_PHOTOS' in native and 'didLogBlend' in native and 'recordFixtureScrub("begin")' in native and 'recordFixtureScrub("blend")' in native and 'recordFixtureScrub("end")' in native,
 'selection close snapshot remains through dismissal': 'fadePresentedAssets = []' in entry and 'private func finishCloseFade()' in entry and '.fullScreenCover(isPresented: $fadePresented, onDismiss: finishCloseFade)' in app,
 'save and cancel actual existing safety guards remain': 'guard first.isDemo == second.isDemo, !busy, !saved, !uncertainSave' in stage and 'uncertainSave = true' in stage and 'beganPhotosTransaction = true' in stage and 'status = "Video saved to Photos."' in stage and 'comparison-cancel-export' in stage,
}
for name,passed in checks.items():
    print(('PASS ' if passed else 'FAIL ')+name)
print(f'{sum(checks.values())}/{len(checks)} source assertions')
sys.exit(0 if all(checks.values()) else 1)
