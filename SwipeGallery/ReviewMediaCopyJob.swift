import Photos
import SwiftUI
import UIKit

enum ReviewCopySource {
    case still(CropPreparation)
    case video(ReviewVideoPreview)
}

@MainActor
final class ReviewMediaCopyJob: ObservableObject {
    enum Status: Equatable {
        case idle, rendering, addingToPhotos, saved, failed(String)
    }

    @Published private(set) var status = Status.idle
    private var task: Task<Void, Never>?
    private var lease = UIBackgroundTaskIdentifier.invalid
    var isActive: Bool { task != nil }

    func start(asset: PHAsset, source: ReviewCopySource, selection: ReviewMediaTransform,
               save: @escaping (PHAsset, URL) async throws -> Void) -> Bool {
        guard task == nil, selection.hasChanges else { return false }
        status = .rendering
        lease = UIApplication.shared.beginBackgroundTask(withName: "Save Gallery copy") { [weak self] in
            // UIKit runs expiry on the main thread. If PhotoKit already accepted a request,
            // don't report a cancel before its completion callback tells us the outcome.
            MainActor.assumeIsolated { self?.backgroundTimeExpired() }
        }

        task = Task {
            let scratch = FileManager.default.temporaryDirectory
                .appendingPathComponent("swipe-copy-" + UUID().uuidString, isDirectory: true)
            defer {
                try? FileManager.default.removeItem(at: scratch)
                endLease()
                task = nil
            }
            do {
                try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: false)
                let url: URL
                switch source {
                case .video(let input):
                    url = scratch.appendingPathComponent("Copy.mov")
                    try await input.exportCopy(selection: selection, to: url)
                case .still(let prepared):
                    guard let input = prepared.input.fullSizeImageURL else { throw ReviewMediaRenderError.unavailable }
                    url = scratch.appendingPathComponent("Copy.jpg")
                    let render = Task.detached(priority: .userInitiated) {
                        try Task.checkCancellation()
                        try ReviewImageCopy.export(input, selection: selection, to: url)
                    }
                    try await withTaskCancellationHandler { try await render.value } onCancel: { render.cancel() }
                }
                try Task.checkCancellation()
                status = .addingToPhotos
                try await save(asset, url)
                status = .saved
                UIAccessibility.post(notification: .announcement, argument: String(localized: "Copy saved to Photos"))
            } catch {
                let detail = Task.isCancelled
                    ? "The copy stopped when background time ran out. Your original is unchanged."
                    : (error as? ReviewMediaRenderError)?.errorDescription
                        ?? "The copy couldn’t be saved. Your original is unchanged."
                status = .failed(detail)
                UIAccessibility.post(notification: .announcement, argument: detail)
            }
        }
        return true
    }

    func dismissStatus() {
        guard !isActive else { return }
        status = .idle
    }

    private func backgroundTimeExpired() {
        if status == .rendering { task?.cancel() }
        endLease()
    }

    private func endLease() {
        guard lease != .invalid else { return }
        UIApplication.shared.endBackgroundTask(lease)
        lease = .invalid
    }
}
