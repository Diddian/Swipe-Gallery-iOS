#!/usr/bin/env python3
"""Actual extracted Swift layer state, aperture geometry and frame cache; no Photos."""
from pathlib import Path
import math, subprocess, sys, tempfile
root=Path(sys.argv[1]) if len(sys.argv)>1 and not sys.argv[1].startswith("--") else Path(__file__).absolute().parent.parent
source_only="--source-only" in sys.argv
read=lambda file:(root/"SwipeGallery"/(file+".swift")).read_text()
app,demo,card,grid,photos,store,ui=map(read,("SwipeGalleryApp","DemoGallery","ReviewCard","PhotoGrid","PhotosMedia","GalleryStore","GalleryExperienceViews"))
def take(s,a,b):
    if a not in s or b not in s[s.find(a)+len(a):]:return ""
    start=s.index(a);return s[start:s.index(b,start+len(a))]
state=take(app,"struct GalleryReviewLayerState {","private struct GalleryLayerAperture:")
cache=grid[grid.find("private final class GalleryTileFrameCache:"):] if "private final class GalleryTileFrameCache:" in grid else ""
# Extract the exact bounded cache class (no SwiftUI or PhotoKit needed).
if cache:
    start=cache.index("{");depth=0
    for i,c in enumerate(cache[start:],start):
        if c=="{":depth+=1
        elif c=="}":
            depth-=1
            if depth==0:cache=cache[:i+1];break
    cache=cache.replace("private final class GalleryTileFrameCache:","final class GalleryTileFrameCache:",1)
if not state or not cache:
    print("FAIL: production mounted-layer state/geometry or tracked frame cache missing")
    sys.exit(1)
test=r'''
var passed=0
var failures:[String]=[]
func check(_ value:Bool,_ name:String) {
    if value { passed+=1 } else { failures.append(name) }
}
func near(_ a:CGFloat,_ b:CGFloat)->Bool { a.isFinite && b.isFinite && abs(a-b)<0.00001 }
var s=GalleryReviewLayerState()
check(s.phase == .settled && s.progress==0 && s.translation == .zero && s.fingerprint==nil && s.chromeOpacity==1,"initial settled")
let initialTicket=s.ticket
let tile=CGRect(x:140,y:280,width:100,height:100)
s.begin(.dragging,fingerprint:"synthetic-A",target:tile,previousAnchor:"old-anchor")
let dragTicket=s.ticket
check(s.phase == .dragging && s.target==tile && s.fingerprint=="synthetic-A" && s.previousAnchor=="old-anchor" && dragTicket != initialTicket,"capture exact tile/anchor/ticket")
s.track(translation:CGSize(width:23,height:90),progress:0.5)
check(near(s.progress,0.36) && s.translation==CGSize(width:23,height:90) && s.ticket==dragTicket && near(CGFloat(s.chromeOpacity),0.1),"actual drag and chrome feedback")
s.track(translation:.zero,progress:1.9)
check(near(s.progress,0.72) && s.chromeOpacity==0,"drag bounded below complete")
s.track(translation:.zero,progress:-1)
check(s.progress==0 && s.chromeOpacity==1,"negative drag clamps")
s.finish()
check(s.phase == .closing && s.progress==1 && s.translation == .zero && s.target==tile && s.ticket==dragTicket && s.chromeOpacity==0,"commit retains actual target and ticket")
s.reset()
check(s.phase == .settled && s.progress==0 && s.fingerprint==nil && s.target==nil && s.previousAnchor==nil && s.ticket != dragTicket,"cancel/reset invalidates ticket")
s.begin(.opening,fingerprint:"synthetic-B",target:tile,previousAnchor:nil)
check(s.phase == .opening && s.progress==1 && s.chromeOpacity==0,"opening starts at actual tile")
let view=CGRect(x:0,y:0,width:430,height:934)
let settled=GalleryReviewLayerGeometry(viewport:view,target:tile,progress:0,translation:.zero,reduceMotion:false)
check(near(settled.scale,1) && settled.offset == .zero && settled.aperture == view.size,"settled full viewport")
let midpoint=GalleryReviewLayerGeometry(viewport:view,target:tile,progress:0.5,translation:CGSize(width:40,height:80),reduceMotion:false)
check(near(midpoint.offset.width,(tile.midX-view.midX)*0.5+40*0.5*0.55) && near(midpoint.offset.height,(tile.midY-view.midY)*0.5+80*0.5*0.55),"drag translation blends continuously")
let fallback=CGRect(x:view.midX-36,y:view.maxY-110,width:72,height:72)
for bad in [Optional<CGRect>.none,CGRect.zero,CGRect(x:10,y:10,width:0,height:70),CGRect(x:CGFloat.infinity,y:10,width:70,height:70),CGRect(x:10,y:CGFloat.nan,width:70,height:70)] {
    let g=GalleryReviewLayerGeometry(viewport:view,target:bad,progress:1,translation:.zero,reduceMotion:false)
    check(g.resolvedTarget==fallback && near(g.scale*g.aperture.width,72) && near(g.scale*g.aperture.height,72),"missing or empty fallback finite")
}
let noMotion=GalleryReviewLayerGeometry(viewport:view,target:tile,progress:0.7,translation:CGSize(width:999,height:999),reduceMotion:true)
check(noMotion.scale==1 && noMotion.offset == .zero && noMotion.aperture==view.size,"reduced motion has no spatial transform")
var seed:UInt64=123
func next()->CGFloat{ seed=seed &* 6364136223846793005 &+ 1;return CGFloat((seed >> 33) % 10000)/10000 }
for i in 0..<512 {
    let w=CGFloat(280)+next()*420,h=CGFloat(500)+next()*600
    let viewport=CGRect(x:next()*60-30,y:next()*60-30,width:w,height:h)
    let tw=CGFloat(20)+next()*(w-20),th=CGFloat(20)+next()*(h-20)
    let target=CGRect(x:viewport.minX+next()*(w-tw),y:viewport.minY+next()*(h-th),width:tw,height:th)
    let final=GalleryReviewLayerGeometry(viewport:viewport,target:target,progress:1,translation:CGSize(width:999,height:-777),reduceMotion:false)
    let expectedScale=max(tw/w,th/h)
    check(near(final.scale,expectedScale) && final.scale<=1 && final.scale>0,"uniform scale \(i)")
    check(near(viewport.midX+final.offset.width,target.midX) && near(viewport.midY+final.offset.height,target.midY),"exact target center \(i)")
    check(near(final.aperture.width*final.scale,tw) && near(final.aperture.height*final.scale,th),"exact target aperture \(i)")
    let partial=GalleryReviewLayerGeometry(viewport:viewport,target:target,progress:0.42,translation:.zero,reduceMotion:false)
    check(partial.scale>=final.scale && partial.scale<=1 && partial.aperture.width>=final.aperture.width-0.00001 && partial.aperture.height>=final.aperture.height-0.00001,"continuous approach \(i)")
}
// Frame owner is the actual production bounded cache, not a duplicate map.
let cache=GalleryTileFrameCache();cache.viewport=CGRect(x:0,y:0,width:430,height:934)
cache.record("visible",frame:tile)
check(cache.frame("visible")==tile,"same actual stored visible frame")
let partlyVisible=CGRect(x:-30,y:10,width:80,height:80)
cache.record("partly",frame:partlyVisible)
check(cache.frame("partly")==partlyVisible,"62.5% actual tile intersects visible viewport")
cache.record("hidden",frame:CGRect(x:-60,y:10,width:80,height:80))
check(cache.frame("hidden")==nil,"offscreen/mostly hidden cell not target")
cache.record("invalid",frame:CGRect(x:CGFloat.infinity,y:0,width:80,height:80))
check(cache.frame("invalid")==nil,"nonfinite origin rejected in producer")
cache.record("visible",frame:CGRect(x:210,y:310,width:75,height:75))
check(cache.frame("visible")==CGRect(x:210,y:310,width:75,height:75),"re-record changes target identity frame")
for i in 0..<100 { cache.record("bounded-\(i)",frame:tile) }
check(cache.frame("visible")==nil && cache.frame("bounded-99")==tile,"frame cache bounded, stale cell evicted")
print("ACTUAL SWIFT \(passed)/\(passed+failures.count) state/geometry/cache assertions")
for e in failures { print("FAIL:",e) }
if !failures.isEmpty { exit(1) }
'''
if source_only:
    print("SOURCE ONLY: actual Swift execution skipped (native compiler unavailable)")
else:
    with tempfile.TemporaryDirectory(prefix="swipe-layer-extracted-") as tmp:
        path=Path(tmp)/"test.swift";exe=Path(tmp)/"test"
        path.write_text("import Foundation\nimport CoreGraphics\nprotocol ObservableObject {}\n"+state+"\n"+cache+"\n"+test)
        subprocess.run(["swiftc",str(path),"-o",str(exe)],check=True)
        subprocess.run([str(exe)],check=True)
layer=take(app,"struct GalleryReviewMediaLayer<","struct GalleryLibraryFilterMenu")
live=take(app,"private func libraryLayer(topInset:","private func trackLibraryTile(")
liveDismiss=take(app,"private func handleReviewDismiss(","@ViewBuilder private func inlineBestShot")
demoLayer=take(demo,"private func demoLibraryLayer(topInset:","var body: some View") or take(demo,"private func demoLibraryLayer(topInset:","private func")
demoDismiss=take(demo,"private func handleReviewDismiss(","private func openReview(")
checks={
 "single mounted live and Demo Library behind visual layer":app.count("PhotoGrid(")==1 and demo.count("GalleryMediaGrid(")==1 and "if store.canRead {\n                libraryLayer(topInset: insets.top)" in live and "demoLibraryLayer(topInset: insets.top).opacity(grid || ordinaryReviewLayer ? 1 : 0)" in demo,
 "underlay unavailable interaction / AX":".allowsHitTesting(route == .grid && !coverOwnsInteraction)" in live and ".accessibilityHidden(route != .grid || coverOwnsInteraction)" in live and ".allowsHitTesting(grid && !showCompare).accessibilityHidden(!grid || showCompare)" in demo and ".allowsHitTesting(reviewLayer.phase == .settled || reviewLayer.phase == .dragging)" in live and ".allowsHitTesting(reviewLayer.phase == .settled || reviewLayer.phase == .dragging)" in demo,
 "actual global tile frame cache and exact tracked identity":".onGeometryChange(for: CGRect.self) { $0.frame(in: .global) }" in grid and "tileFrames.record(id, frame: frame)" in grid and "onTrackedTileFrame?(id, tileFrames.isVisible(frame) ? frame : .zero)" in grid and "onTrackedTileFrame?(id, tileFrames.frame(id) ?? .zero)" in grid and all("trackedTileIdentity = nil; trackedTileFrame = nil" in x and "if reviewLayer.phase == .dragging { reviewLayer.target = nil }" in x for x in (app,demo)) and "onTileActivation?(asset.localIdentifier, frame)" in grid and "trackedTileIdentity == asset.localIdentifier ? trackedTileFrame : nil" in liveDismiss and "trackedTileIdentity == item.id ? trackedTileFrame : nil" in demoDismiss,
 "background thumbnails never request network": "backgroundLibrary: route != .grid" in live and "backgroundLibrary: !grid" in demo and "GridMediaThumbnail(asset: asset, download: !backgroundLibrary)" in grid and "AssetThumbnail(asset: original, edge: 320, download: download)" in grid and "PhotosMedia.image(asset, edge: edge, download: download)" in card and "options.isNetworkAccessAllowed = download" in photos,
 "uniform visual layer uses exact geometry and aperture with reduced motion":".scaleEffect(geometry.scale)" in layer and ".offset(geometry.offset)" in layer and "GalleryLayerAperture(width: geometry.aperture.width, height: geometry.aperture.height" in layer and "reduceMotion ? (1 - Double(state.progress))" in layer,
 "live and demo dismissal from existing gesture, actual current fingerprint and cancelled anchor": "dismissToLibrary: { handleReviewDismiss($0, asset: asset) }" in app and "dismissToLibrary: { handleReviewDismiss($0, item: item) }" in demo and "dismissToLibrary?(event)" in card and "displayedAsset?.fingerprint == asset.fingerprint" in liveDismiss and "current?.fingerprint == item.fingerprint" in demoDismiss and "resetReviewLayer(restoreAnchor: true)" in liveDismiss and "resetReviewLayer(restoreAnchor: true)" in demoDismiss,
 "async completion ticket guarded and reduced motion skip":all("reviewLayer.ticket == ticket" in s and "!Task.isCancelled" in s and "if !reduceMotion" in s for s in (liveDismiss,demoDismiss)),
 "same-ticket interrupted closing restores visible Review instead of stranding invisible chrome": "route != .grid, !store.working, !mediaCopyJob.isActive else {" in liveDismiss and "current?.fingerprint == item.fingerprint, !grid, !copying else {" in demoDismiss and all("guard !Task.isCancelled, reviewLayer.ticket == ticket else { return }\n            guard" in t and "withAnimation(reduceMotion ? nil : .easeOut(duration: 0.20)) { resetReviewLayer(restoreAnchor: true) }\n                return" in t for t in (liveDismiss,demoDismiss)),
 "conditional source opens actual tracked cell and no fabricated selection": "pendingTileActivation?.0 == asset.localIdentifier" in liveDismiss and "pendingTileActivation?.0 == item.id" in demoDismiss and "if let frame, !reduceMotion" in liveDismiss and "if let frame, !reduceMotion" in demoDismiss,
 "real remaining count uses existing live receipt and isolated demo ledger": "reviewRemainingText = route == .review ? store.reviewRemaining : nil" in app and "remaining: reviewRemainingText" in app and "reviewDecidedIndices = accessibleDecisionIndices(Array(ledger.decisions.keys), in: result).sorted()" in store and "reviewRemaining = max(0, library.count - reviewDecidedIndices.count)" in store and "index + 1 - lowerReviewBound(index)" in store and "session.media.filter { session.ledger.decisions[$0.id] == nil }.count" in demo and 'accessibilityIdentifier("review-remaining")' in ui,
 "dismissal does not write or bypass existing business/Photos action owner":all("store.decide(" not in s and "ledger.record(" not in s and "PHAssetChangeRequest" not in s for s in (liveDismiss,demoDismiss)),
}
for name,ok in checks.items():print(("PASS" if ok else "FAIL"),name)
print(f"{sum(checks.values())}/{len(checks)} source ownership checks")
sys.exit(not all(checks.values()))
