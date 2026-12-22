import Foundation

@main
struct CheckReviewCopyFailure {
    static func main() throws {
        let diskFull = NSError(domain: NSCocoaErrorDomain,
            code: CocoaError.Code.fileWriteOutOfSpace.rawValue,
            userInfo: [NSLocalizedDescriptionKey: "PRIVATE_PATH/clip.mov"])
        let privateError = NSError(domain: "private.example.com", code: 123,
            userInfo: [NSLocalizedDescriptionKey: "PRIVATE_TOKEN"])
        let av = NSError(domain: "AVFoundationErrorDomain", code: -11800)
        let photos = NSError(domain: "PHPhotosErrorDomain", code: 3302)
        precondition(ReviewCopyFailure.message(stage: .preparing, error: diskFull, backgroundExpired: false)
            == "Not enough storage to save a copy. Your original is unchanged.")
        precondition(ReviewCopyFailure.message(stage: .exporting, error: av, backgroundExpired: true)
            == "The copy stopped when background time ran out. Your original is unchanged.")
        precondition(ReviewCopyFailure.message(stage: .exporting, error: av, backgroundExpired: false)
            == "The copy couldn’t be prepared. Your original is unchanged.")
        precondition(ReviewCopyFailure.message(stage: .addingToPhotos, error: photos, backgroundExpired: true)
            == "The copy couldn’t be added to Photos. Your original is unchanged.")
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
        print("Copy failure stages, diagnostic redaction and move-only scratch ownership passed (17 assertions)")
    }
}
