import AVKit
import Photos
import SwiftUI

struct ReviewMediaEditRequest {
    let asset: PHAsset
    var enteringCrop = false
}

/// The transform controls prepare the high-quality export source but do not mount a player or preview.
struct ReviewMediaEditor: View {
    let request: ReviewMediaEditRequest
    let close: () -> Void
    let previewReady: Bool
    let copyBusy: Bool
    @Binding var selection: ReviewMediaTransform
    let startCopy: (PHAsset, ReviewCopySource, ReviewMediaTransform) -> Bool
    private var asset: PHAsset { request.asset }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var preparation: ReviewCopySource?
    @State private var error: String?
    @State private var generation = 0

    var body: some View {
        controls.task(id: generation) { await prepare() }
    }

    private var controls: some View {
        ReviewDockRow {
            ReviewDockButton(symbol: "xmark", title: "Cancel", identifier: "cancel-media-copy", action: close)
            ReviewDockButton(symbol: "rotate.right", title: "Rotate", identifier: "rotate-media-copy",
                             accessibilityTitle: "Rotate clockwise") {
                withAnimation(reduceMotion || asset.mediaType == .video ? nil : .easeInOut(duration: 0.18)) {
                    selection.rotateClockwise()
                }
            }
            .disabled(!previewReady)
            if asset.mediaType == .video {
                ReviewDockButton(symbol: "crop", title: LocalizedStringKey(selection.framing.label),
                                 identifier: "video-copy-ratio", accessibilityTitle: "Next video crop ratio") {
                    let choices = ReviewMediaTransform.Framing.allCases
                    let current = choices.firstIndex(of: selection.framing) ?? 0
                    selection.framing = choices[(current + 1) % choices.count]
                }
                .accessibilityValue(selection.framing.label)
                .disabled(!previewReady)
            } else {
                ReviewDockButton(symbol: "arrow.counterclockwise", title: "Reset", identifier: "reset-media-copy") {
                    selection = ReviewMediaTransform()
                }
                .disabled(!selection.hasChanges)
            }
            ReviewDockButton(symbol: error != nil ? "arrow.clockwise" : "checkmark",
                             title: copyBusy ? "Copy in progress" : error != nil ? "Retry" : preparation == nil ? "Preparing" : "Save copy",
                             identifier: "save-media-copy", style: .keep) {
                if error != nil { generation += 1 }
                else { apply() }
            }
            .accessibilityHint(error ?? "")
            .disabled(copyBusy || (error == nil && (preparation == nil || !previewReady || !selection.hasChanges)))
        }
    }

    private func prepare() async {
        error = nil
        do {
            preparation = try await ReviewCopySource.prepare(asset)
        } catch {
            if !Task.isCancelled {
                self.error = (error as? LocalizedError)?.errorDescription ?? "The original couldn’t be loaded."
            }
        }
    }

    private func apply() {
        guard let preparation, previewReady, selection.hasChanges, error == nil else { return }
        if startCopy(asset, preparation, selection) { close() }
    }
}
