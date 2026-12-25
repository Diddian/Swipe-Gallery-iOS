"""Portable wiring gate for the exact inline editor and shared copy lifecycle."""
from pathlib import Path
import sys
root = Path(__file__).resolve().parents[1]
paths = ["ReviewMediaEditor", "SwipeGalleryApp", "ReviewMediaTransform", "ReviewMediaCopyJob"]
editor, app, model, copy = [
    (Path(sys.argv[i + 1]) if len(sys.argv) > 1 else root / f"SwipeGallery/{name}.swift").read_text()
    for i, name in enumerate(paths)
]
apply = editor.partition("private func apply()")[2]
complete = model.partition("mutating func complete(_ attempt")[2].partition("mutating func discard")[0]
footer = app.partition("private var footer:")[2].partition("private var ",)[0]
done = app.partition("private func startTransformCopy(")[2].partition("private func saveAssetCopy(")[0]
quick = app.partition("private func scheduleQuickRotation()")[2].partition("private func startTransformCopy(")[0]
checks = [
    ("the editor never closes at submission", "startCopy(asset, preparation, selection)" in apply and "close()" not in apply),
    ("editor sessions have unique identity and their own prepared input", "let sessionID = UUID()" in editor and ".id(request.sessionID)" in footer),
    ("only a matching confirmed save may close the editor", "currentSession == attempt.session" in complete and "if saved { return .close }" in complete and "if outcome == .close { closeInlineMode() }" in done),
    ("stop and pre-import failure preserve the original draft with an enabled explicit retry", "if submitted" in complete and "return .keep" in complete and "transformSelection =" not in done),
    ("duplicate exact edit is blocked after an uncertain Photos submission", "blocked.append(attempt)" in complete and "blocked.contains(attempt)" in model and "submissionUncertain" in editor),
    ("Photos boundary is marked only via the store’s handoff gateway", "try await save(asset, url, selection) {\n                    phase = .addingToPhotos\n                    didSubmitToPhotos = true" in copy and "willSubmit: willSubmit" in app),
    ("review navigation and copy status still reflect quick rotation elsewhere", "quickRotation.complete(intent, saved: saved)" in quick and "case .stopped:" in app),
    ("Cancel label cannot pretend to cancel a submission; explicit Stop still shared", "enabled: !ownCopyBusy" in editor and "GallerySlidingActions(items: editorItems" in editor and 'Button(action: mediaCopyJob.stopBeforeImport)' in app),
    ("closing one session discards only its duplicate protections", "draftLifecycle.discard(session:" in app and "blocked.removeAll { $0.session == session }" in model),
    ("same-screen numeric ratio and Rotate remain in review", "onCycleVideoTemplate: videoCropEditing(asset)" in app and "onRotateVideoCrop: videoCropEditing(asset)" in app),
]
for name, passed in checks:
    if not passed: print("FAIL:", name)
print(f"{sum(passed for _, passed in checks)}/{len(checks)} video crop draft contracts")
sys.exit(not all(x[1] for x in checks))
