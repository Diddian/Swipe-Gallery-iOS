#!/usr/bin/env python3
"""Source regression; native testEditBackCancelsSameAssetAndPreservesCopySafety is separate."""
import pathlib, sys
app = pathlib.Path(sys.argv[1]).read_text() if len(sys.argv)>1 else pathlib.Path("SwipeGallery/SwipeGalleryApp.swift").read_text()
demo = pathlib.Path("SwipeGallery/DemoGallery.swift").read_text()
def region(start,end):
    return app.split(start,1)[1].split(end,1)[0] if start in app and end in app else ""
header=region("private var header: some View", "private var gridHeaderTitle")
policy=region("private var canCancelCurrentEdit: Bool", "private var editBackButton")
button=region("private var editBackButton", "@ViewBuilder private var copyStatus")
title=region("private var reviewHeaderTitle", "private func openBlendPicker")
controls=region("private func openBlendPicker", "private func headerActions")
crop=region("private func cropItems", "private var rotationNow")
checks={
"global header only disabled for store write": "header.disabled(store.working)" in app and "header.disabled(store.working ||" not in app,
"matching write/copy-session guard": "guard !store.working, headerEditing" in policy and "draftLifecycle.active?.session != request.sessionID" in policy,
"single cancel/skip owner": "guard canCancelCurrentEdit else" in policy and 'if batch != nil { endCrop("skip"); advanceBatch() }' in policy and 'else { endCrop("cancel") }' in policy and "closeInlineMode()" in policy,
"arrow same owner with safe enabled state": 'action: cancelCurrentEdit' in button and '.disabled(!canCancelCurrentEdit)' in button and 'accessibilityIdentifier("edit-back")' in button,
"route-aware Back before ordinary card navigation": 'if headerEditing' in title and 'editBackButton' in title and 'else if route == .card { openGrid() }' in app,
"kept and batch have edit Back; same identifier and one Demo cancel owner": header.count("editBackButton") >= 2 and 'action: closeKeptReview' in header and 'action: openGrid).disabled(headerEditing)' in header and '.disabled(copying).accessibilityLabel("Back").accessibilityIdentifier("edit-back")' in demo and 'Button(action: cancelEdit)' in demo and 'guard !copying else { return }\n        endEdit(); if cropBatch != nil { advanceBatch() }' in demo,
"other header actions remain disabled": ".disabled(headerEditing)" in header and ".disabled(store.working || headerEditing || mediaCopyJob.isActive)" in app,
"photo and video Cancel same owner": 'identifier: "cancel-crop", style: .delete, glyphOnlyTint: true, action: cancelCurrentEdit' in crop and "ReviewMediaEditor(request: request, close: cancelCurrentEdit," in app,
"copy safety unchanged": 'ownCopyBusy: draftLifecycle.active?.session == request.sessionID' in app and 'Button(action: mediaCopyJob.stopBeforeImport)' in app and 'if outcome == .close { closeInlineMode() }' in app and 'store.photoCropReceipts?.blocks(crop.sourceFingerprint) == false' in crop,
}
for name,passed in checks.items():print(("PASS" if passed else "FAIL")+": "+name)
print(f"{sum(checks.values())}/{len(checks)} edit Back source checks")
sys.exit(not all(checks.values()))
