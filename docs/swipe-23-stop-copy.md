# Build 23 source checkpoint — stop a long copy safely
Base: build 22 / ced262da15e3067ae684d66d8720c6c7c3316a14.

A long rotation/crop copy now has a 44pt Stop copy button while preparing or exporting, in the existing shared progress banner. It does not open a sheet or disable browsing. Stop disables further clicks and honestly shows “Stopping copy…” until the worker has finished its cancellation cleanup. “Copy stopped” then confirms there was no Photos submission; this is neither a failure nor a retry offer. Once the copy has been submitted to the Photos save path, no Stop action is available and the actual Photos result remains authoritative. No new Photos request or background permission.

The quick-rotation ledger invalidates only the claimed immutable source: restore the last confirmed angle, cancel its later unsaved angles, and let every other source run normally. Explicitly tapping Rotate later starts a fresh job. Ordinary failure still keeps newer intents; successful and duplicate-save safeguards are unchanged. The original #23 inline editor closed at submission; continued draft editing after Stop is fixed in #26.

Exact baseline: 2/13 pre-import stop contracts; new: 13/13 plus 128 prior contracts. Added six executable Swift ledger assertions covering stale claims, confirmed angle restore, no duplicate retry, cross-asset intent and fresh tap. Device/Swift native were not run on cloud; no IPA started here and no measured runtime or speed claim.

Native test: rotate a disposable long video, tap Stop during preparation/export, keep browsing, and verify one stop receipt, zero Photos copies and unchanged originals. Queue another asset and prove it still saves. Repeat during video Crop Save. Deliberately test the Photos-handoff boundary: once the UI says Adding copy to Photos, there must be no Stop and no premature success/failure; await the real callback. Verify VoiceOver exposes the control, 44pt hit target, no obscured toolbar, and Reduced Motion unaffected.
