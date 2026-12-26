import Foundation
#if canImport(AVFoundation)
import AVFoundation
#endif

@main
struct CheckReviewCopyFailure {
    static func main() throws {
        // A stopped batch never yields a later source, including when Photos
        // confirms the active submission after Stop was requested.
        var batch = ReviewBulkRotation(items: ["first", "second", "third"])
        precondition(batch.current == "first" && batch.saved == 0 && batch.total == 3)
        batch.recordSaved()
        precondition(batch.current == "second" && Array(batch.completed) == ["first"])
        batch.stop()
        precondition(batch.current == nil && batch.stopRequested)
        batch.recordSaved() // late confirmed current Photos receipt
        precondition(batch.current == nil && Array(batch.completed) == ["first", "second"])
        var whole = ReviewBulkRotation(items: [1, 2])
        whole.recordSaved(); precondition(whole.current == 2)
        whole.recordSaved(); precondition(whole.current == nil && whole.saved == 2)
        whole.recordSaved(); precondition(whole.saved == 2)
        let empty = ReviewBulkRotation(items: [Int]())
        precondition(empty.current == nil && empty.saved == 0)
        let diskFull = NSError(domain: NSCocoaErrorDomain,
            code: CocoaError.Code.fileWriteOutOfSpace.rawValue,
            userInfo: [NSLocalizedDescriptionKey: "PRIVATE_PATH/clip.mov"])
        let privateError = NSError(domain: "private.example.com", code: 123,
            userInfo: [NSLocalizedDescriptionKey: "PRIVATE_TOKEN"])
        let av = NSError(domain: "AVFoundationErrorDomain", code: -11800)
        let photos = NSError(domain: "PHPhotosErrorDomain", code: 3302)
        // A missing scratch file and a stale source both reject the dispatch,
        // but only the recoverable scratch failure may re-run the old edit.
        precondition(ReviewCopyFailure.canRetry(stage: .checkingBeforePhotos, sourceChanged: false))
        precondition(!ReviewCopyFailure.canRetry(stage: .checkingBeforePhotos, sourceChanged: true))
        precondition(!ReviewCopyFailure.canRetry(stage: .preparing, sourceChanged: true))
        precondition(!ReviewCopyFailure.canRetry(stage: .exporting, sourceChanged: true))
        precondition(!ReviewCopyFailure.canRetry(stage: .addingToPhotos, sourceChanged: false))
        precondition(!ReviewCopyFailure.canRetry(stage: .addingToPhotos, sourceChanged: true))
        precondition(ReviewCopyFailure.message(stage: .checkingBeforePhotos, error: privateError, backgroundExpired: false)
            == "The copy did not pass its final check and was not sent to Photos.")
        precondition(ReviewCopyFailure.diagnostic(stage: .checkingBeforePhotos, error: privateError, backgroundExpired: false)
            == "copy.failed stage=preflight domain=other")
        precondition(ReviewCopyFailure.message(stage: .checkingBeforePhotos, error: av, backgroundExpired: true)
            == "The copy stopped when background time ran out. Your original is unchanged.")
        precondition(ReviewCopyFailure.message(stage: .preparing, error: diskFull, backgroundExpired: false)
            == "Not enough storage to save a copy. Your original is unchanged.")
        precondition(ReviewCopyFailure.message(stage: .exporting, error: av, backgroundExpired: true)
            == "The copy stopped when background time ran out. Your original is unchanged.")
        precondition(ReviewCopyFailure.message(stage: .exporting, error: av, backgroundExpired: false)
            == "The copy couldn’t be prepared. Your original is unchanged.")
        precondition(ReviewCopyFailure.message(stage: .addingToPhotos, error: photos, backgroundExpired: true)
            == "Photos didn’t confirm the copy. Check Photos before trying again. Your original is unchanged.")
        precondition(ReviewCopyFailure.diagnostic(stage: .exporting, error: av, backgroundExpired: false)
            == "copy.failed stage=export domain=avfoundation code=-11800")
        precondition(ReviewCopyFailure.diagnostic(stage: .addingToPhotos, error: photos, backgroundExpired: false)
            == "copy.failed stage=photos domain=photos code=3302")
        precondition(ReviewCopyFailure.diagnostic(stage: .exporting, error: privateError, backgroundExpired: false)
            == "copy.failed stage=export domain=other")
        precondition(!ReviewCopyFailure.diagnostic(stage: .preparing, error: diskFull, backgroundExpired: false)
            .contains("PRIVATE"))
        precondition(ReviewCopyFailure.diagnostic(stage: .exporting, error: av, backgroundExpired: true)
            == "copy.failed stage=export reason=background-expired")
        let enospc = NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC))
        let quota = NSError(domain: NSPOSIXErrorDomain, code: Int(EDQUOT))
        let wrapped = NSError(domain: "AVFoundationErrorDomain", code: -11800, userInfo: [
            NSUnderlyingErrorKey: NSError(domain: NSCocoaErrorDomain, code: 512, userInfo: [
                NSUnderlyingErrorKey: enospc, NSLocalizedDescriptionKey: "PRIVATE_PATH/4K.mov"
            ])
        ])
        precondition(ReviewCopyFailure.isOutOfSpace(enospc))
        precondition(ReviewCopyFailure.isOutOfSpace(quota))
        precondition(ReviewCopyFailure.isOutOfSpace(wrapped))
        precondition(!ReviewCopyFailure.isOutOfSpace(av))
        precondition(!ReviewCopyFailure.isOutOfSpace(NSError(domain: "unrelated.domain", code: Int(ENOSPC))))
        precondition(ReviewCopyFailure.message(stage: .exporting, error: wrapped, backgroundExpired: false)
            == "Not enough storage to save a copy. Your original is unchanged.")
        precondition(ReviewCopyFailure.diagnostic(stage: .exporting, error: wrapped, backgroundExpired: false)
            == "copy.failed stage=export reason=storage-exhausted")
        precondition(ReviewCopyFailure.diagnostic(stage: .exporting, error: wrapped, backgroundExpired: true)
            == "copy.failed stage=export reason=background-expired")
        let nestedTooFar = (0..<8).reduce(enospc) { cause, _ in
            NSError(domain: "AVFoundationErrorDomain", code: -11800, userInfo: [NSUnderlyingErrorKey: cause])
        }
        precondition(!ReviewCopyFailure.isOutOfSpace(nestedTooFar), "Classify at a fixed depth")
        #if canImport(AVFoundation)
        let avStorage = NSError(domain: "AVFoundationErrorDomain", code: AVError.Code.diskFull.rawValue)
        precondition(ReviewCopyFailure.isOutOfSpace(avStorage))
        precondition(!ReviewCopyFailure.isOutOfSpace(NSError(domain: "unrelated.domain", code: avStorage.code)))
        #endif
        let manager = FileManager.default
        let temp = manager.temporaryDirectory.appendingPathComponent("copy-policy-" + UUID().uuidString)
        let scratch = temp.appendingPathComponent("swipe-copy-" + UUID().uuidString)
        try manager.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: temp) }
        let original = temp.appendingPathComponent("original.mov")
        let generated = scratch.appendingPathComponent("Copy.mov")
        let content = Data([1, 2, 3])
        try content.write(to: original)
        try content.write(to: generated)
        precondition(ReviewCopyScratch.ownedRegularFile(generated, root: temp, video: true) != nil)
        precondition(ReviewCopyScratch.ownedRegularFile(original, root: temp, video: true) == nil)
        precondition(ReviewCopyScratch.ownedRegularFile(generated, root: temp, video: false) == nil)
        precondition(ReviewCopyScratch.ownedRegularFile(generated, root: scratch, video: true) == nil)
        let hardlink = scratch.appendingPathComponent("second-link")
        try manager.linkItem(at: generated, to: hardlink)
        precondition(ReviewCopyScratch.ownedRegularFile(generated, root: temp, video: true) == nil)
        try manager.removeItem(at: hardlink)
        try manager.removeItem(at: generated)
        try manager.createSymbolicLink(at: generated, withDestinationURL: original)
        precondition(ReviewCopyScratch.ownedRegularFile(generated, root: temp, video: true) == nil)
        try manager.removeItem(at: generated)
        try Data().write(to: generated)
        precondition(ReviewCopyScratch.ownedRegularFile(generated, root: temp, video: true) == nil)
        let originalBytes = try Data(contentsOf: original)
        precondition(originalBytes == content)
        print("Copy failure stages, nested storage errors, diagnostic redaction and move-only scratch ownership passed")
    }
}
