import Photos
#if DEBUG && targetEnvironment(simulator)
import CryptoKit
#endif
import SwiftUI
import UniformTypeIdentifiers

@MainActor
final class GalleryStore: NSObject, ObservableObject, PHPhotoLibraryChangeObserver {
    @Published private(set) var status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
    @Published private(set) var deck: [PHAsset] = []
    @Published private(set) var reviewRemaining: Int?
    private var reviewDecidedIndices: [Int] = []
    private var reviewDeckIDs = Set<String>()
    @Published private(set) var current: PHAsset?
    @Published private(set) var ledger = ReviewLedger()
    @Published private(set) var working = false {
        didSet { if !working { flushKeptReviewCheckpoint() } }
    }
    @Published private(set) var loaded = false
    @Published private(set) var deletionReceipt: QueueDeletionReceipt?
    @Published var message: String?
    @Published private(set) var photoCropReceipts: PhotoCropReceipts?
    @Published private(set) var transformCopyReceipts: TransformCopyReceipts?
    @Published private(set) var photoCropIssue: (sessionID: UUID, text: String)?

    @Published private(set) var library: PHFetchResult<PHAsset>?
    private var window = ReviewLibraryWindow()
    private var archive: URL?
    private var photoCropReceiptFile: URL?
    private var transformCopyReceiptFile: URL?
    private var transformCopyReceiptHasExisted = false
    // WindowGroup can create more than one GalleryStore. Every operation is
    // main-actor serialized, and another window must not resolve live work.
    private static var activeTransformReceipts = Set<UUID>()
    private let similarity = PhotoSimilarity()
    private var observing = false
    private var demoSuspended = false

    func suspendForDemo() -> Bool {
        guard !working, !demoSuspended, pendingKeptCheckpoint == nil else { return false }
        demoSuspended = true
        if observing { PHPhotoLibrary.shared().unregisterChangeObserver(self); observing = false }
        return true
    }

    func resumeAfterDemo() {
        guard demoSuspended else { return }
        demoSuspended = false
        refreshAuthorization()
        refresh(preferredID: current?.localIdentifier)
    }

    #if DEBUG && targetEnvironment(simulator)
    struct DemoSafetySnapshot: Equatable {
        enum FileDigest: Equatable {
            case absent, digest(String), unavailable
        }
        let ledger: String?
        let archive: FileDigest
        let photoReceipts: FileDigest
        let transformReceipts: FileDigest
        let photosCount: Int?
        let currentFingerprint: String?
        var readable: Bool {
            ledger != nil && photosCount != nil &&
                archive != .unavailable && photoReceipts != .unavailable && transformReceipts != .unavailable
        }
    }

    /// The authorized QA fixture only. Hash locally; no source identifiers or
    /// receipt contents are printed, persisted as proof, or uploaded.
    func demoSafetySnapshot() -> DemoSafetySnapshot? {
        let env = ProcessInfo.processInfo.environment
        guard env["SWIPE_GALLERY_TEST_DISPOSABLE_PHOTOS"] == "1",
              env["SWIPE_GALLERY_TEST_DEMO_ISOLATION"] == "1" else { return nil }
        func digest(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }
        func fileDigest(_ url: URL?) -> DemoSafetySnapshot.FileDigest {
            guard let url else { return .unavailable }
            do { return .digest(digest(try Data(contentsOf: url))) }
            catch let error as CocoaError where error.code == .fileReadNoSuchFile { return .absent }
            catch { return .unavailable }
        }
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        return .init(ledger: (try? encoder.encode(ledger)).map(digest), archive: fileDigest(archive),
            photoReceipts: fileDigest(photoCropReceiptFile), transformReceipts: fileDigest(transformCopyReceiptFile),
            photosCount: library?.count, currentFingerprint: current?.fingerprint)
    }
    #endif

    private enum KeptCheckpoint { case write(String?) }
    private var pendingKeptCheckpoint: KeptCheckpoint?

    var canRead: Bool { status == .authorized || status == .limited }

    func open() {
        guard !demoSuspended else { return }
        refreshAuthorization()
        if archive == nil && !loaded {
            do {
                let root = try FileManager.default.url(for: .applicationSupportDirectory, in: .userDomainMask,
                                                       appropriateFor: nil, create: true)
                    .appendingPathComponent("Swipe Gallery", isDirectory: true)
                try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
                var directory = root
                var values = URLResourceValues()
                values.isExcludedFromBackup = true
                try directory.setResourceValues(values)
                let file = root.appendingPathComponent("reviews.json")
                if FileManager.default.fileExists(atPath: file.path) {
                    ledger = try JSONDecoder().decode(ReviewLedger.self, from: Data(contentsOf: file))
                }
                archive = file
            } catch {
                message = "Swipe Gallery could not read its review history. Decisions are paused to protect it."
            }
        }
        if photoCropReceiptFile == nil, let archive {
            let file = archive.deletingLastPathComponent().appendingPathComponent("photo-crop-receipts.json")
            do {
                photoCropReceipts = try JSONDecoder().decode(PhotoCropReceipts.self, from: Data(contentsOf: file))
                photoCropReceiptFile = file
            } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
                // A truly new installation has no receipts yet. Never treat
                // denied, corrupt or temporarily protected data as missing.
                photoCropReceipts = PhotoCropReceipts()
                photoCropReceiptFile = file
            } catch {
                photoCropReceipts = nil
            }
        }
        if transformCopyReceiptFile == nil, let archive {
            transformCopyReceiptFile = archive.deletingLastPathComponent().appendingPathComponent("transform-copy-receipts.json")
        }
        // Reopening/re-foregrounding rechecks the durable source of truth.
        _ = try? reloadTransformCopyReceipts()
        refresh()
        loaded = true
    }

    func authorize() async {
        guard !demoSuspended else { return }
        _ = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
        open()
    }

    nonisolated func photoLibraryDidChange(_ changeInstance: PHChange) {
        Task { @MainActor [weak self] in
            guard let self, !self.demoSuspended else { return }
            self.refreshAuthorization()
            self.refresh()
        }
    }

    private func refreshAuthorization() {
        guard !demoSuspended else { return }
        let next = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        if status != next { status = next }
        if canRead && !observing {
            PHPhotoLibrary.shared().register(self)
            observing = true
        }
        if !canRead && observing {
            PHPhotoLibrary.shared().unregisterChangeObserver(self)
            observing = false
        }
    }

    func browseReview(_ direction: ReviewBrowseDirection) -> Bool {
        guard !demoSuspended else { return false }
        guard !working, let current, let index = deck.firstIndex(where: { $0.localIdentifier == current.localIdentifier }) else { return false }
        if direction == .next && index + 1 == deck.count { refill(minimum: deck.count + 1) }
        if direction == .previous && index == 0 { prependEarlier(minimum: 1) }
        guard let position = deck.firstIndex(where: { $0.localIdentifier == current.localIdentifier }),
              let destination = direction.destination(from: position, count: deck.count) else { return false }
        self.current = deck[destination]
        return true
    }

    func libraryNeighbor(from asset: PHAsset, direction: ReviewBrowseDirection) -> PHAsset? {
        guard !demoSuspended else { return nil }
        guard !working, canRead, let library else { return nil }
        let index = library.index(of: asset)
        guard index != NSNotFound, let destination = direction.destination(from: index, count: library.count) else { return nil }
        return library.object(at: destination)
    }

    func select(_ asset: PHAsset) {
        guard !demoSuspended else { return }
        guard reviewDeckIDs.contains(asset.localIdentifier) else { return }
        current = asset
    }

    func decide(_ action: ReviewLedger.Action, ids: [String], image: UIImage? = nil) async -> Bool {
        guard !demoSuspended else { return false }
        guard !working, !Task.isCancelled, let archive else {
            if self.archive == nil { openStorageError() }
            return false
        }
        guard let targets = exactAccessibleAssets(for: ids) else { return false }

        working = true
        defer { working = false }
        let firstPreview = max(0, targets.count - 32)
        var update = ledger
        for (index, asset) in targets.enumerated() {
            if Task.isCancelled { return false }
            var preview: Data?
            if index >= firstPreview && ledger.decisions[asset.localIdentifier] != action {
                let thumbnail: UIImage?
                if let image, targets.count == 1 { thumbnail = image }
                else { thumbnail = await PhotosMedia.image(asset, edge: 150, download: false) }
                preview = PhotosMedia.preview(thumbnail)
            }
            if ledger.decisions[asset.localIdentifier] != action {
                update.record(action, for: asset.localIdentifier, thumbnail: preview)
            }
        }
        // Preview requests can suspend while Photos access changes. Validate
        // the complete captured selection again before the only history write.
        guard !Task.isCancelled, exactAccessibleAssets(for: ids) != nil,
              save(update, to: archive) else { return false }

        removeFromReview(Set(targets.map(\.localIdentifier)))
        return true
    }

    /// The comparison only stages journal changes; actual deletion remains a separate Photos action.
    func saveBestShot(_ decision: BestShotDecision, snapshots: [PHAsset], thumbnails: [String: Data]) -> String? {
        guard !demoSuspended else { return "Exit Demo before changing the photo library." }
        guard !working, !Task.isCancelled, let archive else {
            return "Your review history isn’t available. Nothing changed."
        }
        let targets = assets(for: decision.ids)
        let original = snapshots.map(\.fingerprint)
        guard decision.matches(snapshots.map(\.localIdentifier)),
              targets.allSatisfy({ $0.mediaType == .image }),
              Set(targets.map(\.fingerprint)) == Set(original) else {
            return "These photos changed or are no longer available. Close and reopen Best Shot."
        }
        var update = ledger
        guard update.recordBestShot(decision, resolvedIDs: targets.map(\.localIdentifier), thumbnails: thumbnails) else {
            return "An item was already reviewed. Close and reopen Best Shot."
        }
        guard save(update, to: archive, reportError: false) else {
            return "Couldn’t save your choices. Nothing changed; you can try again."
        }
        removeFromReview(Set(decision.ids))
        return nil
    }

    private func removeFromReview(_ decidedIDs: Set<String>) {
        let priorIndex = current.flatMap { item in deck.firstIndex { $0.localIdentifier == item.localIdentifier } }
        let currentWasDecided = current.map { decidedIDs.contains($0.localIdentifier) } == true
        let following = currentWasDecided ? priorIndex.map { index in
            deck[..<index].filter { !decidedIDs.contains($0.localIdentifier) }.count
        } : nil
        deck.removeAll { decidedIDs.contains($0.localIdentifier) }; reviewDeckIDs.subtract(decidedIDs)
        refill(minimum: max(24, (following ?? -1) + 1))
        if let following {
            if deck.indices.contains(following) { current = deck[following] }
            else {
                if deck.isEmpty { prependEarlier(minimum: 1) }
                current = deck.last
            }
        } else if current == nil || currentWasDecided {
            current = deck.first
        }
    }

    var canReturnLastDecision: Bool { canRead && !working && ledger.undoTarget != nil }

    var canUndoBestShotGroup: Bool {
        guard let target = ledger.undoTarget else { return false }
        return ledger.intactBestShotUndoIDs(for: target) != nil
    }

    @discardableResult
    func undo() -> PHAsset? {
        guard !demoSuspended else { return nil }
        guard canRead, !working else { return nil }
        guard let target = ledger.undoTarget else {
            message = ReviewReturnFeedback.nothingToReturn
            return nil
        }
        guard let archive else { return nil }
        let groupIDs = ledger.intactBestShotUndoIDs(for: target)
        let ids = groupIDs ?? [target.assetID]
        let restored = assets(for: ids)
        guard restored.count == ids.count, let first = restored.first else {
            message = groupIDs == nil ? ReviewReturnFeedback.inaccessibleItem : ReviewReturnFeedback.inaccessibleGroup
            return nil
        }
        var update = ledger
        for id in ids { update.record(.returned, for: id) }
        guard save(update, to: archive) else { return nil }
        refresh(preferredID: first.localIdentifier)
        return first
    }

    @discardableResult
    func rate(_ stars: Int, for ids: [String]) -> Bool {
        guard !demoSuspended else { return false }
        guard !working, !ids.isEmpty, let archive else {
            if self.archive == nil { openStorageError() }
            return false
        }
        guard exactAccessibleAssets(for: ids) != nil else { return false }
        var update = ledger
        for id in ids { update.rate(id, stars: stars) }
        return save(update, to: archive)
    }

    func assets(for ids: [String]) -> [PHAsset] {
        let byID = Dictionary(uniqueKeysWithValues: find(ids).map { ($0.localIdentifier, $0) })
        return ids.compactMap { byID[$0] }
    }

    func exactAccessibleAssets(for ids: [String]) -> [PHAsset]? {
        let resolved = assets(for: ids)
        guard ReviewSelectionAccess.matches(requested: ids, accessible: resolved.map(\.localIdentifier)) else {
            message = "Some selected items are no longer available. Review the current selection and try again. No changes were saved."
            return nil
        }
        return resolved
    }

    func saveCrop(_ crop: CropSession, for asset: PHAsset, preparation: CropPreparation) async -> Bool {
        guard !demoSuspended else { return false }
        guard !working, !Task.isCancelled, asset.localIdentifier == crop.assetID,
              let receipts = photoCropReceipts,
              !receipts.blocks(crop.sourceFingerprint) else { return false }
        photoCropIssue = nil
        guard asset.supportsCrop else {
            photoCropIssue = (crop.sessionID, "Photos does not allow editing this item.")
            return false
        }
        guard let archive else {
            openStorageError()
            return false
        }
        guard crop.acceptsSource(assetID: asset.localIdentifier, fingerprint: asset.fingerprint),
              crop.acceptsSource(assetID: asset.localIdentifier, fingerprint: preparation.fingerprint),
              let latest = find([crop.assetID]).first,
              crop.acceptsSource(assetID: latest.localIdentifier, fingerprint: latest.fingerprint) else {
            refresh()
            return false
        }

        working = true
        defer { working = false }
        let input = preparation.input
        guard let source = input.fullSizeImageURL else {
            photoCropIssue = (crop.sessionID, "Photos couldn’t load the full-size image. You can try again.")
            return false
        }

        var stage = "prepare"
        var didSubmit = false
        do {
            let output = PHContentEditingOutput(contentEditingInput: input)
            let orientation = input.fullSizeImageOrientation
            let destination: URL
            if #available(iOS 26.0, *), output.supportedRenderedContentTypes.contains(.jpeg) {
                destination = try output.renderedContentURL(for: .jpeg)
            } else {
                destination = output.renderedContentURL
            }
            stage = "render"
            let preview = try await Task.detached(priority: .userInitiated) {
                try PhotoCropRenderer.render(source: source, orientation: orientation, crop: crop, output: destination)
            }.value
            output.adjustmentData = PHAdjustmentData(formatIdentifier: "com.diddian.swipegallery.crop",
                                                      formatVersion: "1",
                                                      data: try JSONEncoder().encode(crop.selection))
            guard !Task.isCancelled else { return false }
            guard canRead, let current = find([crop.assetID]).first,
                  crop.acceptsSource(assetID: current.localIdentifier, fingerprint: current.fingerprint) else {
                refresh()
                return false
            }
            // Reserve this exact revision on disk before asking Photos to modify it.
            // App termination or an uncertain callback must not re-enable Save.
            stage = "receipt"
            var pending = photoCropReceipts ?? receipts
            guard pending.reserve(crop.sourceFingerprint) else { return false }
            #if DEBUG && targetEnvironment(simulator)
            let fixture = ProcessInfo.processInfo.environment
            if fixture["SWIPE_GALLERY_TEST_DISPOSABLE_PHOTOS"] == "1",
               fixture["SWIPE_GALLERY_TEST_STILL_CROP_RECEIPT"] == "preflight-rejected" {
                throw CocoaError(.fileWriteUnknown)
            }
            #endif
            try persistPhotoCropReceipts(pending)
            #if DEBUG && targetEnvironment(simulator)
            if fixture["SWIPE_GALLERY_TEST_DISPOSABLE_PHOTOS"] == "1",
               fixture["SWIPE_GALLERY_TEST_STILL_CROP_RECEIPT"] == "interrupt-before-dispatch" {
                // Model a relaunch with a durable reservation and no result.
                // No PhotoKit write, review entry or automatic retry.
                return false
            }
            #endif
            if Task.isCancelled {
                clearPhotoCropReceipt(crop.sourceFingerprint)
                return false
            }
            guard canRead, let dispatchTarget = find([crop.assetID]).first,
                  crop.acceptsSource(assetID: dispatchTarget.localIdentifier, fingerprint: dispatchTarget.fingerprint) else {
                clearPhotoCropReceipt(crop.sourceFingerprint)
                refresh()
                return false
            }
            stage = "photos"
            didSubmit = true
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest(for: dispatchTarget).contentEditingOutput = output
            }
            var update = ledger
            update.record(.cropped, for: crop.assetID,
                          thumbnail: PhotosMedia.preview(preview.map { UIImage(cgImage: $0) }))
            if !save(update, to: archive) {
                message = "Photos saved the crop. Swipe Gallery could not save its review history."
            }
            clearPhotoCropReceipt(crop.sourceFingerprint)
            refresh()
            return true
        } catch {
            let failure = error as NSError
            GalleryDiagnostics.record("crop.save.error stage=\(stage) code=\(failure.code)")
            if didSubmit {
                // The durable receipt stays blocked. Re-read Photos, but never
                // record a Crop or infer success from a date change alone.
                refresh()
            } else if !Task.isCancelled {
                photoCropIssue = (crop.sessionID, "The crop wasn’t sent to Photos. You can try again.")
            }
            return false
        }
    }

    private func persistPhotoCropReceipts(_ entry: PhotoCropReceipts) throws {
        guard let photoCropReceiptFile else { throw CocoaError(.fileWriteUnknown) }
        try JSONEncoder().encode(entry).write(to: photoCropReceiptFile,
                                               options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        photoCropReceipts = entry
    }

    private func clearPhotoCropReceipt(_ exactSource: String) {
        guard var receipts = photoCropReceipts, receipts.clear(exactSource) else { return }
        // If clearing fails, keep the old block in memory and on disk.
        try? persistPhotoCropReceipts(receipts)
    }

    func checkPhotoCropInPhotos() {
        guard !demoSuspended else { return }
        refreshAuthorization()
        refresh()
    }

    @discardableResult
    private func reloadTransformCopyReceipts() throws -> TransformCopyReceipts {
        guard let transformCopyReceiptFile else { throw ReviewMediaRenderError.copyReceiptUnavailable }
        let receipts: TransformCopyReceipts
        do {
            let bytes = try Data(contentsOf: transformCopyReceiptFile)
            transformCopyReceiptHasExisted = true
            receipts = try JSONDecoder().decode(TransformCopyReceipts.self, from: bytes)
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            // Missing only is initially a fresh ledger. A disappeared known
            // file is a storage failure, not permission to re-import.
            guard !transformCopyReceiptHasExisted else {
                transformCopyReceipts = nil
                throw ReviewMediaRenderError.copyReceiptUnavailable
            }
            receipts = TransformCopyReceipts()
        } catch {
            transformCopyReceiptHasExisted = true
            transformCopyReceipts = nil
            throw ReviewMediaRenderError.copyReceiptUnavailable
        }
        if receipts != transformCopyReceipts { transformCopyReceipts = receipts }
        return receipts
    }

    func verifyTransformSource(_ asset: PHAsset) throws {
        guard !demoSuspended else { throw ReviewMediaRenderError.unavailable }
        try verifyTransformSourceIdentity(asset)
        let receipts = try reloadTransformCopyReceipts()
        guard receipts.receipt(for: asset.fingerprint) == nil else { throw ReviewMediaRenderError.copyReceiptPending }
    }

    private func verifyTransformSourceIdentity(_ asset: PHAsset) throws {
        guard canRead, let latest = find([asset.localIdentifier]).first,
              latest.fingerprint == asset.fingerprint else {
            refresh()
            throw ReviewMediaRenderError.sourceChanged
        }
        guard latest.supportsTransformCopy else { throw ReviewMediaRenderError.unsupported }
    }

    func saveTransformCopy(for asset: PHAsset, file: URL, selection: ReviewMediaTransform, quickRotation: Bool, willSubmit: @MainActor () -> Void) async throws {
        guard !demoSuspended else { throw ReviewMediaRenderError.unavailable }
        let video = asset.mediaType == .video
        let kind: PHAssetResourceType = video ? .video : .photo
        guard let ownedCopy = ReviewCopyScratch.ownedRegularFile(
            file, root: FileManager.default.temporaryDirectory, video: video
        ) else { throw ReviewMediaRenderError.invalidExport }
        try verifyTransformSource(asset)
        try Task.checkCancellation()
        guard selection.hasChanges, var pending = transformCopyReceipts else {
            throw ReviewMediaRenderError.copyReceiptUnavailable
        }
        guard let receipt = pending.reserve(asset.fingerprint, quarterTurns: selection.quarterTurns,
                                            rotationOnly: selection.isRotationOnly, quickRotation: quickRotation) else {
            throw ReviewMediaRenderError.copyReceiptPending
        }
        #if DEBUG && targetEnvironment(simulator)
        let fixture = ProcessInfo.processInfo.environment
        if fixture["SWIPE_GALLERY_TEST_DISPOSABLE_PHOTOS"] == "1",
           fixture["SWIPE_GALLERY_TEST_TRANSFORM_RECEIPT"] == "preflight-rejected" {
            throw CocoaError(.fileWriteUnknown)
        }
        #endif
        // Durably reserve before any PhotoKit submission. A process could die
        // immediately after dispatch; the next launch must fail closed.
        try persistTransformCopyReceipts(pending)
        #if DEBUG && targetEnvironment(simulator)
        if fixture["SWIPE_GALLERY_TEST_DISPOSABLE_PHOTOS"] == "1",
           fixture["SWIPE_GALLERY_TEST_TRANSFORM_RECEIPT"] == "interrupt-before-dispatch" {
            throw ReviewMediaRenderError.copyReceiptPending
        }
        #endif
        do {
            try Task.checkCancellation()
            try verifyTransformSourceIdentity(asset)
        } catch {
            // Definitely rejected before dispatch. If clearing fails the
            // conservative receipt remains in place.
            _ = clearTransformCopyReceipt(receipt)
            throw error
        }
        // Only the app-created scratch file can move. Photos avoids a second
        // intermediate copy, and no change request ever targets the original.
        // Do not advance the receipt state for a rejected preflight.
        Self.activeTransformReceipts.insert(receipt.id)
        defer { Self.activeTransformReceipts.remove(receipt.id) }
        willSubmit()
        try await PHPhotoLibrary.shared().performChanges {
            let options = PHAssetResourceCreationOptions()
            options.shouldMoveFile = true
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: kind, fileURL: ownedCopy, options: options)
        }
        // Only a confirmed completion clears without user reconciliation.
        // On import error/termination this line cannot execute.
        _ = clearTransformCopyReceipt(receipt)
    }

    private func persistTransformCopyReceipts(_ receipts: TransformCopyReceipts) throws {
        guard let transformCopyReceiptFile else { throw ReviewMediaRenderError.copyReceiptUnavailable }
        try JSONEncoder().encode(receipts).write(to: transformCopyReceiptFile,
                                                 options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        transformCopyReceiptHasExisted = true
        transformCopyReceipts = receipts
    }

    @discardableResult
    private func clearTransformCopyReceipt(_ receipt: TransformCopyReceipts.Receipt) -> Bool {
        guard var receipts = try? reloadTransformCopyReceipts(), receipts.clear(receipt) else { return false }
        do {
            try persistTransformCopyReceipts(receipts)
            return true
        } catch {
            // No in-memory clearing without the atomic disk write.
            return false
        }
    }

    func canResolveTransformCopyReceipt(_ receipt: TransformCopyReceipts.Receipt) -> Bool {
        !Self.activeTransformReceipts.contains(receipt.id)
    }

    func resolveTransformCopyReceipt(_ receipt: TransformCopyReceipts.Receipt, for asset: PHAsset) -> Bool {
        guard !demoSuspended else { return false }
        guard canResolveTransformCopyReceipt(receipt), canRead, let latest = find([asset.localIdentifier]).first,
              latest.fingerprint == receipt.sourceFingerprint, asset.fingerprint == receipt.sourceFingerprint,
              let receipts = try? reloadTransformCopyReceipts(),
              receipts.receipt(for: receipt.sourceFingerprint) == receipt else { return false }
        guard clearTransformCopyReceipt(receipt) else {
            message = "Copy safety record couldn’t be updated. No new copy will be sent."
            return false
        }
        return true
    }

    func keptAssets() -> [PHAsset] {
        find(ledger.keptIDs).sorted { left, right in
            let a = left.creationDate ?? .distantPast
            let b = right.creationDate ?? .distantPast
            return a == b ? left.localIdentifier < right.localIdentifier : a > b
        }
    }

    func checkpointKeptReview(_ id: String?) {
        guard !demoSuspended else { return }
        pendingKeptCheckpoint = .write(id)
        flushKeptReviewCheckpoint()
    }

    private func flushKeptReviewCheckpoint() {
        guard !demoSuspended else { return }
        guard !working, let request = pendingKeptCheckpoint, let archive else { return }
        pendingKeptCheckpoint = nil
        guard case .write(let candidate) = request else { return }
        let valid = candidate.flatMap { id -> String? in
            guard canRead, ledger.decisions[id] == .kept, assets(for: [id]).first != nil else { return nil }
            return id
        }
        // Never reuse a snapshot from before an async decision. Only the
        // latest ledger is modified, and an identical marker is a no-op.
        var update = ledger
        guard update.setKeptReviewResumeID(valid) else { return }
        guard let bytes = try? Data(contentsOf: archive),
              let onDisk = try? JSONDecoder().decode(ReviewLedger.self, from: bytes),
              ledger.matchesReviewContent(onDisk) else {
            // Do not write a bookmark over a different history of decisions,
            // including an earlier irreversible Photos operation whose local save failed.
            pendingKeptCheckpoint = .write(valid)
            return
        }
        if !save(update, to: archive, reportError: false) {
            pendingKeptCheckpoint = .write(valid)
        }
    }

    func validSavedKeptReviewID() -> String? {
        guard canRead, let id = ledger.keptReviewResumeID, ledger.decisions[id] == .kept,
              assets(for: [id]).first != nil else { return nil }
        return id
    }

    func pendingAssets() -> [PHAsset] {
        find(ledger.pending)
    }

    func returnPending(_ asset: PHAsset) {
        guard !demoSuspended else { return }
        guard !working, ledger.decisions[asset.localIdentifier] == .queued, let archive else { return }
        var update = ledger
        update.record(.returned, for: asset.localIdentifier)
        guard save(update, to: archive) else { return }
        refresh()
    }

    func accessibleQueueDeletionIntent() -> QueueDeletionIntent? {
        let permission = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        guard canRead, !working, permission == .authorized || permission == .limited else { return nil }
        let pending = ledger.pending
        return QueueDeletionIntent.accessible(pending: pending, accessible: find(pending).map(\.localIdentifier))
    }

    func emptyQueue(expectedIDs: Set<String>) async {
        guard !demoSuspended else { return }
        guard !working, !ledger.pending.isEmpty, let archive else { return }
        let requestIDs = ledger.pending
        if !QueueDeletionIntent.matches(expectedIDs, current: requestIDs) {
            message = "The deletion queue changed. Confirm the current queue before deleting."
            return
        }
        let targets = find(requestIDs)
        if !targets.isEmpty && targets.count != requestIDs.count {
            message = "Some queued items are unavailable. Review the accessible items or grant Photos access before deleting."
            return
        }
        guard !targets.isEmpty else {
            message = status == .authorized
                ? "No queued items can be found with full Photos access. Review the unavailable queue entries."
                : "No queued items are visible with your current Photos access. The queue is unchanged."
            return
        }
        working = true
        defer { working = false }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                PHAssetChangeRequest.deleteAssets(targets as NSArray)
            }
            var update = ledger
            for id in requestIDs { update.record(.deleted, for: id) }
            let journalSaved = save(update, to: archive, afterDeletion: true)
            refresh()
            // Never signal success on system cancellation/error, a partial queue, or a failed journal.
            if let receipt = QueueDeletionReceipt.cleared(requested: requestIDs.count, photosConfirmed: true,
                                                          journalSaved: journalSaved,
                                                          remaining: ledger.pending.count) {
                deletionReceipt = receipt
            }
        } catch {
            if (error as NSError).code != NSUserCancelledError {
                message = "Photos did not confirm the deletion. The items are still queued."
            }
        }
    }

    func unavailableQueueCleanupIntent() -> QueueUnavailableIntent? {
        // The published status drives the UI, but cannot authorize a write
        // after a live permission change. Never derive absence under Limited.
        guard PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized,
              status == .authorized else { return nil }
        let pending = ledger.pending
        let visible = find(pending).map(\.localIdentifier)
        return QueueUnavailableIntent(pendingIDs: pending, accessibleIDs: visible, fullAccess: true)
    }

    func clearUnavailable(expected: QueueUnavailableIntent) {
        guard !demoSuspended else { return }
        guard !working, let archive else { return }
        guard let current = unavailableQueueCleanupIntent(), expected.matches(current),
              PHPhotoLibrary.authorizationStatus(for: .readWrite) == .authorized else {
            message = "Photos access or the queue changed. No entries were cleared."
            return
        }
        var update = ledger
        for id in expected.unavailableIDs.sorted() { update.record(.unavailable, for: id) }
        _ = save(update, to: archive)
    }

    func similar(to anchor: PHAsset) async -> [PHAsset] {
        guard !demoSuspended else { return [] }
        guard anchor.mediaType == .image, let date = anchor.creationDate else { return [] }
        let nearby = deck.filter { asset in
            guard asset.mediaType == .image, let captured = asset.creationDate else { return false }
            return abs(captured.timeIntervalSince(date)) <= 900 && asset.localIdentifier != anchor.localIdentifier
        }
        let candidates = Array(nearby.prefix(12))
        guard !candidates.isEmpty else { return [] }
        var images: [String: UIImage] = [:]
        for asset in [anchor] + candidates {
            if Task.isCancelled || demoSuspended { return [] }
            images[asset.fingerprint] = await PhotosMedia.image(asset, edge: 256, download: false)
        }
        let matchedKeys = await similarity.matches(anchor: anchor.fingerprint,
                                                  candidates: candidates.map(\.fingerprint), previews: images)
        let matches = candidates.filter { matchedKeys.contains($0.fingerprint) }
        return matches.isEmpty ? [] : [anchor] + matches
    }

    /// Read-only, cheap PhotoKit result projection for Library. Never replaces
    /// the canonical full library or review window. Identifier-backed filters
    /// use only decisions already recorded by the current ledger.
    func libraryForDisplay(_ filter: GalleryLibraryFilter) -> PHFetchResult<PHAsset>? {
        guard !demoSuspended, canRead else { return nil }
        if filter == .all { return library }
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.includeAllBurstAssets = true
        switch filter {
        case .all: return library
        case .photos: return PHAsset.fetchAssets(with: .image, options: options)
        case .videos: return PHAsset.fetchAssets(with: .video, options: options)
        case .rated:
            return PHAsset.fetchAssets(withLocalIdentifiers: ledger.ratings.compactMap { $0.value > 0 ? $0.key : nil }, options: options)
        case .queued: return PHAsset.fetchAssets(withLocalIdentifiers: ledger.pending, options: options)
        case .kept: return PHAsset.fetchAssets(withLocalIdentifiers: ledger.keptIDs, options: options)
        }
    }

    func libraryForSelected(_ ids: Set<String>) -> PHFetchResult<PHAsset>? {
        guard !demoSuspended, canRead, !ids.isEmpty else { return nil }
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.includeAllBurstAssets = true
        return PHAsset.fetchAssets(withLocalIdentifiers: Array(ids), options: options)
    }

    private func refresh(preferredID: String? = nil) {
        guard !demoSuspended else { return }
        guard canRead else { library = nil; deck = []; reviewDeckIDs.removeAll(); current = nil; reviewRemaining = nil; reviewDecidedIndices = []; return }
        let preserve = preferredID ?? current?.localIdentifier
        let options = PHFetchOptions()
        options.sortDescriptors = [NSSortDescriptor(key: "creationDate", ascending: false)]
        options.includeAllBurstAssets = true
        options.predicate = NSPredicate(format: "mediaType == %d OR mediaType == %d",
                                        PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue)
        let result = PHAsset.fetchAssets(with: options)
        library = result
        reviewDecidedIndices = accessibleDecisionIndices(Array(ledger.decisions.keys), in: result).sorted()
        reviewRemaining = max(0, result.count - reviewDecidedIndices.count)
        // Anchor at the asset's true index: a refresh must not temporarily move
        // a photo from deep in the review to the top of the date-ordered queue.
        let focusIndex = preserve.flatMap { id -> Int? in
            guard ledger.decisions[id] == nil, let focus = find([id]).first else { return nil }
            let index = result.index(of: focus)
            return index == NSNotFound ? nil : index
        }
        let focus = focusIndex.map { result.object(at: $0) }
        window = ReviewLibraryWindow(anchor: focusIndex ?? 0, count: result.count)
        deck = []; reviewDeckIDs.removeAll()
        refill()
        if focus != nil { prependEarlier(minimum: 6, scanLimit: 24) }
        current = focus ?? deck.first
    }

    private func refill(minimum: Int = 24) {
        guard let library else { return }
        var included = reviewDeckIDs
        var accepted: [PHAsset] = []
        while deck.count + accepted.count < minimum, let index = window.take(.next) {
            let asset = library.object(at: index)
            if ledger.decisions[asset.localIdentifier] == nil, included.insert(asset.localIdentifier).inserted {
                accepted.append(asset)
            }
        }
        if !accepted.isEmpty { deck.append(contentsOf: accepted); reviewDeckIDs = included }
    }

    private func prependEarlier(minimum: Int, scanLimit: Int = .max) {
        guard let library else { return }
        var included = reviewDeckIDs
        var accepted: [PHAsset] = []
        var scanned = 0
        while accepted.count < minimum, scanned < scanLimit, let index = window.take(.previous) {
            scanned += 1
            let asset = library.object(at: index)
            if ledger.decisions[asset.localIdentifier] == nil, included.insert(asset.localIdentifier).inserted {
                accepted.append(asset)
            }
        }
        if !accepted.isEmpty { deck.insert(contentsOf: accepted.reversed(), at: 0); reviewDeckIDs = included }
    }

    private func find(_ ids: [String]) -> [PHAsset] {
        guard canRead, !ids.isEmpty else { return [] }
        let result = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: nil)
        return (0..<result.count).map { result.object(at: $0) }
    }

    private func accessibleDecisionIndices(_ ids: [String], in source: PHFetchResult<PHAsset>) -> [Int] {
        guard !ids.isEmpty, canRead else { return [] }
        let options = PHFetchOptions()
        options.includeAllBurstAssets = true
        options.predicate = NSPredicate(format: "mediaType == %d OR mediaType == %d",
                                        PHAssetMediaType.image.rawValue, PHAssetMediaType.video.rawValue)
        let result = PHAsset.fetchAssets(withLocalIdentifiers: ids, options: options)
        var indices: [Int] = []; indices.reserveCapacity(result.count)
        result.enumerateObjects { asset, _, _ in
            let index = source.index(of: asset)
            if index != NSNotFound { indices.append(index) }
        }
        return indices
    }

    private func lowerReviewBound(_ index: Int) -> Int {
        var low = 0, high = reviewDecidedIndices.count
        while low < high {
            let middle = low + (high - low) / 2
            if reviewDecidedIndices[middle] < index { low = middle + 1 } else { high = middle }
        }
        return low
    }

    func reviewProgress(for asset: PHAsset) -> (position: Int, total: Int)? {
        guard canRead, let source = library, let total = reviewRemaining, total > 0,
              ledger.decisions[asset.localIdentifier] == nil else { return nil }
        let index = source.index(of: asset)
        guard index != NSNotFound else { return nil }
        let position = index + 1 - lowerReviewBound(index)
        guard (1...total).contains(position) else { return nil }
        return (position, total)
    }

    private func updateReviewRemaining(for update: ReviewLedger) {
        guard reviewRemaining != nil, let library, ledger.decisions != update.decisions else { return }
        let added = update.decisions.keys.filter { ledger.decisions[$0] == nil }
        let removed = ledger.decisions.keys.filter { update.decisions[$0] == nil }
        // Only changed ledger identities touch the cache during an ordinary swipe.
        if !removed.isEmpty {
            let removedIndices = Set(accessibleDecisionIndices(removed, in: library))
            reviewDecidedIndices.removeAll { removedIndices.contains($0) }
        }
        for index in accessibleDecisionIndices(added, in: library) {
            let insertion = lowerReviewBound(index)
            if insertion == reviewDecidedIndices.count || reviewDecidedIndices[insertion] != index {
                reviewDecidedIndices.insert(index, at: insertion)
            }
        }
        reviewRemaining = max(0, library.count - reviewDecidedIndices.count)
    }

    private func save(_ update: ReviewLedger, to file: URL, afterDeletion: Bool = false,
                      reportError: Bool = true) -> Bool {
        do {
            try JSONEncoder().encode(update).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            updateReviewRemaining(for: update)
            ledger = update
            return true
        } catch {
            if afterDeletion {
                updateReviewRemaining(for: update)
                ledger = update
                message = "Photos moved the items to Recently Deleted, but review history could not be saved."
            } else if reportError {
                message = "The change could not be saved. Check your available storage and try again."
            }
            return false
        }
    }

    private func openStorageError() {
        message = "Swipe Gallery cannot write its review history. Reopen the app to try again."
    }
}
