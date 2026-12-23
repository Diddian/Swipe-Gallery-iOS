"""Portable wiring checks for storage classification, cleanup and no transcode retry."""
from pathlib import Path
import sys
root = Path(__file__).resolve().parents[1]
copy_path = Path(sys.argv[1]) if len(sys.argv) > 1 else root / "SwipeGallery/ReviewMediaCopyJob.swift"
render_path = Path(sys.argv[2]) if len(sys.argv) > 2 else root / "SwipeGallery/ReviewMediaRenderer.swift"
copy, render = copy_path.read_text(), render_path.read_text()
fast = render.split("func exportCopy(", 1)[1].split("private func exportRotationMetadata", 1)[0]
classify = copy.partition("static func isOutOfSpace(")[2].partition("static func message")[0]
message = copy.partition("static func message")[2].partition("static func diagnostic")[0]
diagnostic = copy.partition("static func diagnostic")[2].partition("enum ReviewCopyScratch")[0]
checks = [
    ("Cocoa and POSIX storage are still recognized", "fileWriteOutOfSpace.rawValue" in (classify or message) and "Int(ENOSPC)" in (classify or message)),
    ("AVFoundation disk-full code is recognized with its own domain", "AVError.Code.diskFull.rawValue" in classify and 'error.domain == "AVFoundationErrorDomain"' in classify),
    ("underlying errors are followed with a hard bound", "NSUnderlyingErrorKey" in classify and "0..<8" in classify),
    ("the fast path consults shared storage classification before re-encode", "ReviewCopyFailure.isOutOfSpace(exportError as NSError)" in fast and fast.index("ReviewCopyFailure.isOutOfSpace") < fast.index("exportRenderedCopy")),
    ("a proved storage failure returns the same error after cleanup", "if storageExhausted { throw exportError }" in fast and "try FileManager.default.removeItem(at: url)" in fast and fast.count("throw exportError") == 2),
    ("distinct non-storage cleanup failure cannot be hidden", "throw error" in fast and "exportRenderedCopy" in fast),
    ("normal cancellation still precedes fallback", fast.count("try Task.checkCancellation()") >= 2),
    ("safe copy failure message remains or is classified", "Not enough storage" in message and "Your original is unchanged." in message),
    ("diagnostic records only an allow-listed storage reason", "reason=storage-exhausted" in diagnostic and "isOutOfSpace(error)" in diagnostic and "userInfo" not in diagnostic),
    ("no retry after submission to Photos", "var allowsExplicitRetry: Bool { self != .addingToPhotos }" in copy and "preImportRetryAllowed = ReviewCopyFailure.canRetry(stage: phase, sourceChanged: sourceUnavailable)" in copy),
]
for name, passed in checks:
    if not passed: print("FAIL:", name)
print(f"{sum(passed for _, passed in checks)}/{len(checks)} storage-export contracts")
sys.exit(not all(x[1] for x in checks))
