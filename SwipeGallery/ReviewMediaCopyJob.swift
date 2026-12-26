import Foundation
#if canImport(AVFoundation)
import AVFoundation
#endif

#if canImport(UIKit)
import Photos
import SwiftUI
import UIKit
#endif

/// Describes which step failed without copying raw AVFoundation/PhotoKit
/// messages (which can contain filenames, URLs or document metadata).
enum ReviewCopyFailure {
    enum Stage: String {
        case preparing = "prepare"
        case exporting = "export"
        case checkingBeforePhotos = "preflight"
        case addingToPhotos = "photos"

        // After submitting to PhotoKit, a second copy is never offered as a retry.
        var allowsExplicitRetry: Bool { self != .addingToPhotos }
    }

    static func canRetry(stage: Stage, sourceChanged: Bool) -> Bool {
        stage.allowsExplicitRetry && !sourceChanged
    }

    /// Exporters can wrap a normal file-system failure in one or more errors.
    /// Walk a small fixed number of causes without exposing private error text.
    static func isOutOfSpace(_ original: NSError) -> Bool {
        var current: NSError? = original
        for _ in 0..<8 {
            guard let error = current else { return false }
            if (error.domain == NSCocoaErrorDomain && error.code == CocoaError.Code.fileWriteOutOfSpace.rawValue)
                || (error.domain == NSPOSIXErrorDomain && [Int(ENOSPC), Int(EDQUOT)].contains(error.code)) {
                return true
            }
            #if canImport(AVFoundation)
            if error.domain == "AVFoundationErrorDomain" && error.code == AVError.Code.diskFull.rawValue {
                return true
            }
            #endif
            current = error.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return false
    }

    static func message(stage: Stage, error: NSError, backgroundExpired: Bool,
                        verifiedLocalDescription: String? = nil) -> String {
        let unconfirmed = "Photos didn’t confirm the copy. Check Photos before trying again. Your original is unchanged."
        if stage == .addingToPhotos { return unconfirmed }
        if backgroundExpired {
            return "The copy stopped when background time ran out. Your original is unchanged."
        }
        if isOutOfSpace(error) {
            return "Not enough storage to save a copy. Your original is unchanged."
        }
        if let verifiedLocalDescription,
           stage == .preparing || stage == .exporting || stage == .checkingBeforePhotos {
            return verifiedLocalDescription
        }
        switch stage {
        case .preparing: return "The copy couldn’t be started. Your original is unchanged."
        case .exporting: return "The copy couldn’t be prepared. Your original is unchanged."
        case .checkingBeforePhotos: return "The copy did not pass its final check and was not sent to Photos."
        case .addingToPhotos: return unconfirmed
        }
    }

    static func diagnostic(stage: Stage, error: NSError, backgroundExpired: Bool) -> String {
        let prefix = "copy.failed stage=\(stage.rawValue)"
        if stage != .addingToPhotos, backgroundExpired { return prefix + " reason=background-expired" }
        if isOutOfSpace(error) { return prefix + " reason=storage-exhausted" }
        let domain: String
        switch error.domain {
        case "AVFoundationErrorDomain": domain = "avfoundation"
        case "PHPhotosErrorDomain": domain = "photos"
        case NSCocoaErrorDomain: domain = "cocoa"
        case NSPOSIXErrorDomain: domain = "posix"
        case NSURLErrorDomain: domain = "network"
        default: return prefix + " domain=other"
        }
        return prefix + " domain=\(domain) code=\(error.code)"
    }
}

enum ReviewCopyScratch {
    static func ownedRegularFile(_ file: URL, root: URL, video: Bool,
                                 manager: FileManager = .default) -> URL? {
        guard file.isFileURL, root.isFileURL, file.lastPathComponent == (video ? "Copy.mov" : "Copy.jpg")
        else { return nil }
        let folder = file.deletingLastPathComponent().standardizedFileURL
        let prefix = "swipe-copy-"
        guard folder.lastPathComponent.hasPrefix(prefix),
              UUID(uuidString: String(folder.lastPathComponent.dropFirst(prefix.count))) != nil,
              folder.deletingLastPathComponent().resolvingSymlinksInPath().path
                == root.standardizedFileURL.resolvingSymlinksInPath().path,
              let folderInfo = try? manager.attributesOfItem(atPath: folder.path),
              folderInfo[.type] as? FileAttributeType == .typeDirectory,
              let fileInfo = try? manager.attributesOfItem(atPath: file.standardizedFileURL.path),
              fileInfo[.type] as? FileAttributeType == .typeRegular,
              (fileInfo[.referenceCount] as? NSNumber)?.intValue == 1,
              (fileInfo[.size] as? NSNumber)?.int64Value ?? 0 > 0 else { return nil }
        return file.standardizedFileURL.resolvingSymlinksInPath()
    }
}

/// Small write-ahead receipts: no media bytes, names, paths, URLs or snapshots.
struct TransformCopyReceipts: Codable, Equatable {
    struct Receipt: Codable, Equatable {
        let id: UUID
        let sourceFingerprint: String
        let quarterTurns: Int
        let rotationOnly: Bool
        let quickRotation: Bool

        var valid: Bool {
            !sourceFingerprint.isEmpty && (0...3).contains(quarterTurns)
                && (!rotationOnly || quarterTurns != 0) && (!quickRotation || rotationOnly)
        }
    }

    private var pending: [String: Receipt] = [:]
    private enum CodingKeys: String, CodingKey { case pending }

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let entries = try container.decode([String: Receipt].self, forKey: .pending)
        guard entries.allSatisfy({ $0.key == $0.value.sourceFingerprint && $0.value.valid }) else {
            throw DecodingError.dataCorruptedError(forKey: .pending, in: container,
                                                   debugDescription: "Invalid transform-copy receipt")
        }
        pending = entries
    }

    func receipt(for fingerprint: String) -> Receipt? { pending[fingerprint] }

    mutating func reserve(_ fingerprint: String, quarterTurns: Int, rotationOnly: Bool, quickRotation: Bool) -> Receipt? {
        let receipt = Receipt(id: UUID(), sourceFingerprint: fingerprint, quarterTurns: quarterTurns,
                              rotationOnly: rotationOnly, quickRotation: quickRotation)
        guard receipt.valid, pending[fingerprint] == nil else { return nil }
        pending[fingerprint] = receipt
        return receipt
    }

    @discardableResult
    mutating func clear(_ receipt: Receipt) -> Bool {
        guard pending[receipt.sourceFingerprint] == receipt else { return false }
        pending.removeValue(forKey: receipt.sourceFingerprint)
        return true
    }
}

/// Short-lived preview and confirmed save state for each immutable source.
struct ReviewQuickRotation<Snapshot> {
    static var delay: Duration { .milliseconds(1500) }

    struct Intent {
        let snapshot: Snapshot
        let turns: Int
        fileprivate let fingerprint: String
        fileprivate let claim: UInt64

        func matches(_ other: Self) -> Bool {
            fingerprint == other.fingerprint && claim == other.claim && turns == other.turns
        }
    }

    struct Failure {
        let intent: Intent
        let message: String
        let retryable: Bool
    }

    private struct Claim {
        let id: UInt64
        let turns: Int
    }

    private struct Entry {
        let snapshot: Snapshot
        var turns = 0
        var lastSavedTurns = 0
        var inFlight: Claim?
        var deadline: Duration?
        var order: UInt64 = 0
        var failure: Failure?
    }

    private var entries: [String: Entry] = [:]
    private var order: UInt64 = 0

    func previewTurns(for fingerprint: String) -> Int { entries[fingerprint]?.turns ?? 0 }
    var nextDeadline: Duration? { entries.values.compactMap(\.deadline).min() }

    func failure(for fingerprint: String) -> Failure? { entries[fingerprint]?.failure }

    /// Ordinary dismissal is never evidence that a potentially submitted copy
    /// did not exist.
    mutating func dismissFailure(for fingerprint: String) {
        guard var entry = entries[fingerprint], entry.failure?.retryable == true else { return }
        entry.failure = nil
        entries[fingerprint] = entry
    }

    /// The user checks Photos explicitly before resolving an uncertain receipt.
    /// Neither choice schedules new work.
    mutating func resolveUncertain(_ intent: Intent, copyFound: Bool) {
        guard var entry = entries[intent.fingerprint], let failure = entry.failure, !failure.retryable,
              failure.intent.matches(intent) else { return }
        if copyFound {
            entry.lastSavedTurns = intent.turns
            entry.turns = intent.turns
        }
        order &+= 1
        entry.order = order
        entry.failure = nil
        entries[intent.fingerprint] = entry
    }

    /// Reconcile a verified on-disk receipt with this process's transient
    /// rotation state. A receipt can predate this app process.
    mutating func reconcileReceipt(_ receipt: TransformCopyReceipts.Receipt, snapshot: Snapshot, copyFound: Bool) {
        var entry = entries[receipt.sourceFingerprint] ?? Entry(snapshot: snapshot)
        guard entry.inFlight == nil else { return }
        if copyFound && receipt.quickRotation && receipt.rotationOnly {
            entry.lastSavedTurns = receipt.quarterTurns
        }
        entry.turns = entry.lastSavedTurns
        entry.deadline = nil
        entry.failure = nil
        order &+= 1
        entry.order = order
        entries[receipt.sourceFingerprint] = entry
    }

    mutating func tap(_ fingerprint: String, snapshot: Snapshot, at now: Duration) {
        var entry = entries[fingerprint] ?? Entry(snapshot: snapshot)
        guard entry.failure?.retryable != false else { return }
        entry.failure = nil
        order &+= 1
        entry.order = order
        entry.turns = (entry.turns + 1) % 4
        let alreadyHandled = entry.turns == 0 || entry.turns == entry.lastSavedTurns
        entry.deadline = alreadyHandled ? nil : now + Self.delay
        entries[fingerprint] = entry
        // Retain every pending source. An older settled preview can fall back to its original.
        let settled = entries.filter {
            $0.value.deadline == nil && $0.value.inFlight == nil && $0.value.failure == nil
        }
            .sorted { $0.value.order > $1.value.order }
        for (fingerprint, _) in settled.dropFirst(32) { entries.removeValue(forKey: fingerprint) }
    }

    func canRetry(_ intent: Intent) -> Bool {
        guard let entry = entries[intent.fingerprint] else { return false }
        return entry.inFlight == nil && entry.deadline == nil && entry.order == intent.claim
            && entry.failure?.retryable != false && entry.turns == entry.lastSavedTurns && intent.turns != entry.lastSavedTurns
    }

    @discardableResult
    mutating func retry(_ intent: Intent, at now: Duration) -> Bool {
        guard canRetry(intent), var entry = entries[intent.fingerprint] else { return false }
        order &+= 1
        entry.order = order
        entry.turns = intent.turns
        entry.failure = nil
        entry.deadline = now
        entries[intent.fingerprint] = entry
        return true
    }

    mutating func takeDue(at now: Duration) -> Intent? {
        let due = entries.compactMap { key, entry -> (String, Duration, UInt64)? in
            guard entry.inFlight == nil, entry.failure?.retryable != false,
                  let deadline = entry.deadline, deadline <= now else { return nil }
            return (key, deadline, entry.order)
        }.min { left, right in
            left.1 == right.1 ? left.2 < right.2 : left.1 < right.1
        }
        guard let (key, _, _) = due, var entry = entries[key] else { return nil }
        entry.deadline = nil
        entry.inFlight = Claim(id: entry.order, turns: entry.turns)
        entries[key] = entry
        return Intent(snapshot: entry.snapshot, turns: entry.turns, fingerprint: key, claim: entry.order)
    }

    /// A user stop discards this active source's entire unsaved burst while
    /// leaving other sources and the confirmed rotation angle intact.
    mutating func cancel(_ intent: Intent) {
        guard var entry = entries[intent.fingerprint], entry.inFlight?.id == intent.claim else { return }
        order &+= 1
        entry.order = order
        entry.inFlight = nil
        entry.deadline = nil
        entry.failure = nil
        entry.turns = entry.lastSavedTurns
        entries[intent.fingerprint] = entry
    }

    mutating func complete(_ intent: Intent, saved: Bool, failure: Failure? = nil) {
        guard var entry = entries[intent.fingerprint], entry.inFlight?.id == intent.claim else { return }
        entry.inFlight = nil
        if saved {
            entry.failure = nil
            entry.lastSavedTurns = intent.turns
            // A newer burst landing on the angle that just succeeded needs no second copy.
            if entry.turns == intent.turns { entry.deadline = nil }
        } else if let failure, failure.intent.matches(intent), !failure.retryable {
            // PhotoKit may already own the requested copy. Do not start a later
            // automatic burst of this same source until the user checks Photos.
            entry.failure = failure
            entry.deadline = nil
            entry.turns = entry.lastSavedTurns
        } else if entry.deadline == nil && entry.turns == intent.turns {
            // The preview was never copied. Restore the last confirmed state so
            // another deliberate tap can retry without rotating to a different angle.
            entry.turns = entry.lastSavedTurns
            if let failure, failure.intent.matches(intent), entry.order == intent.claim {
                entry.failure = failure
            }
        }
        entries[intent.fingerprint] = entry
    }
}

/// A batch is an immutable list of exact selected snapshots. The single-copy
/// owner remains responsible for source verification, rendering and receipts.
struct ReviewBulkRotation<Snapshot> {
    let items: [Snapshot]
    private(set) var saved = 0
    private(set) var stopRequested = false
    init(items: [Snapshot]) { self.items = items }
    var current: Snapshot? { !stopRequested && items.indices.contains(saved) ? items[saved] : nil }
    var completed: ArraySlice<Snapshot> { items.prefix(saved) }
    var total: Int { items.count }
    mutating func recordSaved() { if saved < total { saved += 1 } }
    mutating func stop() { stopRequested = true }
}

#if canImport(UIKit)

enum ReviewCopySource {
    case still(CropPreparation)
    case video(ReviewVideoPreview)

    @MainActor static func prepare(_ asset: PHAsset) async throws -> Self {
        let prepared: Self
        if asset.mediaType == .video {
            guard let source = await PhotosMedia.videoSource(asset) else { throw ReviewMediaRenderError.unavailable }
            prepared = .video(try await ReviewVideoPreview.prepare(source.asset, audioMix: source.audioMix))
        } else {
            guard let source = await PhotosMedia.prepareCrop(asset) else { throw ReviewMediaRenderError.unavailable }
            prepared = .still(source)
        }
        try Task.checkCancellation()
        return prepared
    }
}

@MainActor
final class ReviewMediaCopyJob: ObservableObject {
    enum Status: Equatable {
        case idle, rendering, stopping, addingToPhotos, saved, stopped, failed(String)
    }

    @Published private(set) var status = Status.idle
    private var task: Task<Void, Never>?
    private var lease = UIBackgroundTaskIdentifier.invalid
    var isActive: Bool { task != nil }
    private(set) var preImportRetryAllowed = false
    private(set) var didSubmitToPhotos = false
    private(set) var sourceUnavailable = false
    #if DEBUG && targetEnvironment(simulator)
    private var injectedFirstCopyFailure = false
    #endif

    typealias Save = @MainActor (PHAsset, URL, ReviewMediaTransform, @MainActor () -> Void) async throws -> Void

    func start(asset: PHAsset, source: ReviewCopySource, selection: ReviewMediaTransform,
               verifySource: @escaping @MainActor (PHAsset) throws -> Void, save: @escaping Save,
               finished: @escaping (_ saved: Bool) -> Void = { _ in }) -> Bool {
        start(asset: asset, selection: selection, prepare: { source },
              verifySource: verifySource, save: save, finished: finished)
    }

    func start(asset: PHAsset, selection: ReviewMediaTransform,
               prepare: @escaping () async throws -> ReviewCopySource,
               verifySource: @escaping @MainActor (PHAsset) throws -> Void, save: @escaping Save,
               finished: @escaping (_ saved: Bool) -> Void) -> Bool {
        guard task == nil, selection.hasChanges else { return false }
        preImportRetryAllowed = false
        didSubmitToPhotos = false
        sourceUnavailable = false
        status = .rendering
        lease = UIApplication.shared.beginBackgroundTask(withName: "Save Gallery copy") { [weak self] in
            // UIKit runs expiry on the main thread. If PhotoKit already accepted a request,
            // don't report a cancel before its completion callback tells us the outcome.
            MainActor.assumeIsolated { self?.backgroundTimeExpired() }
        }

        task = Task {
            let scratch = FileManager.default.temporaryDirectory
                .appendingPathComponent("swipe-copy-" + UUID().uuidString, isDirectory: true)
            var saved = false
            defer {
                try? FileManager.default.removeItem(at: scratch)
                endLease()
                task = nil
                if status == .stopping {
                    status = .stopped
                    UIAccessibility.post(notification: .announcement, argument: String(localized: "Copy stopped. Your original is unchanged."))
                }
                finished(saved)
            }
            var phase = ReviewCopyFailure.Stage.preparing
            GalleryDiagnostics.record("copy.started")
            do {
                try Task.checkCancellation()
                try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: false)
                #if DEBUG && targetEnvironment(simulator)
                if ProcessInfo.processInfo.environment["SWIPE_GALLERY_TEST_DISPOSABLE_PHOTOS"] == "1",
                   ProcessInfo.processInfo.environment["SWIPE_GALLERY_TEST_FAIL_FIRST_COPY"] == "1",
                   !injectedFirstCopyFailure {
                    injectedFirstCopyFailure = true
                    throw NSError(domain: NSCocoaErrorDomain, code: CocoaError.Code.fileWriteOutOfSpace.rawValue)
                }
                if ProcessInfo.processInfo.environment["SWIPE_GALLERY_TEST_HOLD_COPY"] == "1" {
                    // Cancel is the only success path for this held fixture.
                    // Expiry fails closed, never falling into rendering/import.
                    try await Task.sleep(for: .seconds(60))
                    throw ReviewMediaRenderError.unavailable
                }
                #endif
                try verifySource(asset)
                let source = try await prepare()
                try Task.checkCancellation()
                try verifySource(asset)
                phase = .exporting
                let url: URL
                switch source {
                case .video(let input):
                    url = scratch.appendingPathComponent("Copy.mov")
                    let route = try await input.exportCopy(selection: selection, to: url)
                    GalleryDiagnostics.record("copy.export.ok route=" + (route == .passthrough ? "passthrough" : "render"))
                case .still(let prepared):
                    guard let input = prepared.input.fullSizeImageURL else { throw ReviewMediaRenderError.unavailable }
                    url = scratch.appendingPathComponent("Copy.jpg")
                    let render = Task.detached(priority: .userInitiated) {
                        try Task.checkCancellation()
                        try ReviewImageCopy.export(input, selection: selection, to: url)
                    }
                    try await withTaskCancellationHandler { try await render.value } onCancel: { render.cancel() }
                    GalleryDiagnostics.record("copy.export.ok route=still")
                }
                try Task.checkCancellation()
                phase = .checkingBeforePhotos
                // The store invokes this synchronously after source/file/cancel
                // preflight, immediately before submitting its Photos transaction.
                try await save(asset, url, selection) {
                    phase = .addingToPhotos
                    didSubmitToPhotos = true
                    status = .addingToPhotos
                    GalleryDiagnostics.record("copy.photos.started")
                }
                guard didSubmitToPhotos else { throw ReviewMediaRenderError.invalidExport }
                saved = true
                status = .saved
                GalleryDiagnostics.record("copy.photos.saved")
                UIAccessibility.post(notification: .announcement, argument: String(localized: "Copy saved to Photos"))
            } catch {
                if status == .stopping && phase.allowsExplicitRetry {
                    GalleryDiagnostics.record("copy.user.stopped")
                    return
                }
                let bridged = error as NSError
                let backgroundExpired = Task.isCancelled && phase != .addingToPhotos
                GalleryDiagnostics.record(ReviewCopyFailure.diagnostic(
                    stage: phase, error: bridged, backgroundExpired: backgroundExpired
                ))
                let detail = ReviewCopyFailure.message(stage: phase, error: bridged,
                    backgroundExpired: backgroundExpired,
                    verifiedLocalDescription: (error as? ReviewMediaRenderError)?.errorDescription)
                sourceUnavailable = (error as? ReviewMediaRenderError) == .sourceChanged
                preImportRetryAllowed = ReviewCopyFailure.canRetry(stage: phase, sourceChanged: sourceUnavailable)
                status = .failed(detail)
                UIAccessibility.post(notification: .announcement, argument: detail)
            }
        }
        return true
    }

    /// Running on the same actor as the handoff makes the Stop/Photos race
    /// atomic: either this wins before import, or the Photos request owns it.
    func stopBeforeImport() {
        guard status == .rendering, let task else { return }
        preImportRetryAllowed = false
        status = .stopping
        task.cancel()
    }

    func dismissStatus() {
        guard !isActive else { return }
        preImportRetryAllowed = false
        status = .idle
    }

    private func backgroundTimeExpired() {
        if status == .rendering {
            GalleryDiagnostics.record("copy.background.expired before-import")
            task?.cancel()
        } else if status == .addingToPhotos {
            GalleryDiagnostics.record("copy.background.expired awaiting-photos")
        }
        endLease()
    }

    private func endLease() {
        guard lease != .invalid else { return }
        UIApplication.shared.endBackgroundTask(lease)
        lease = .invalid
    }
}
#endif
