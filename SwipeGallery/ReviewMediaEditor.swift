import AVKit
import Photos
import SwiftUI

struct ReviewMediaEditRequest {
    let asset: PHAsset
    let sessionID = UUID()
    var enteringCrop = false
}

/// The transform controls prepare the high-quality export source but do not mount a player or preview.
struct ReviewMediaEditor: View {
    let request: ReviewMediaEditRequest
    let close: () -> Void
    let previewReady: Bool
    let copyBusy: Bool
    let ownCopyBusy: Bool
    let submissionUncertain: Bool
    @Binding var selection: ReviewMediaTransform
    let startCopy: (PHAsset, ReviewCopySource, ReviewMediaTransform) -> Void
    private var asset: PHAsset { request.asset }
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var preparation: ReviewCopySource?
    @State private var error: String?
    @State private var generation = 0

    var body: some View {
        controls.task(id: generation) { await prepare() }
    }

    private var videoDisplaySize: CGSize? {
        guard case .video(let input)? = preparation else { return nil }
        return selection.uncroppedPresentation.videoGeometry(natural: input.naturalSize, preferred: input.preferred)?.renderedSize
    }

    private var controls: some View {
        ReviewDockRow {
            ReviewDockButton(symbol: "xmark", title: "Cancel", identifier: "cancel-media-copy", action: close)
                .disabled(ownCopyBusy)
            if !(asset.mediaType == .video && request.enteringCrop) {
                ReviewDockButton(symbol: "rotate.right", title: "Rotate", identifier: "rotate-media-copy",
                                 accessibilityTitle: "Rotate clockwise") {
                    withAnimation(reduceMotion || asset.mediaType == .video ? nil : .easeInOut(duration: 0.18)) {
                        selection.rotateClockwise()
                    }
                }
                .disabled(!previewReady || copyBusy)
            }
            ReviewDockButton(symbol: "arrow.counterclockwise", title: "Reset", identifier: "reset-media-copy") {
                selection = ReviewMediaTransform()
            }
            .disabled(selection == ReviewMediaTransform() || copyBusy || submissionUncertain)
            if asset.mediaType == .video && request.enteringCrop {
                let mode = selection.frameMode
                ReviewDockButton(symbol: mode == .locked ? "lock" : mode == .freeform ? "crop" : "aspectratio",
                                 title: LocalizedStringKey(mode.label), identifier: "video-crop-ratio-mode",
                                 accessibilityTitle: "Crop frame options") {
                    guard let displaySize = videoDisplaySize else { return }
                    selection.cycleFrameMode(displaySize: displaySize)
                }
                .accessibilityValue(mode.label)
                .accessibilityHint("Switch to \(mode.next.label)")
                .disabled(!previewReady || copyBusy || submissionUncertain || videoDisplaySize == nil)
            }
            ReviewDockButton(symbol: submissionUncertain ? "photo.on.rectangle" : error != nil ? "arrow.clockwise" : "checkmark",
                             title: copyBusy ? "Copy in progress" : submissionUncertain ? "Check Photos"
                                 : error != nil ? "Retry" : preparation == nil ? "Preparing" : "Save copy",
                             identifier: "save-media-copy", style: .keep) {
                if error != nil { generation += 1 }
                else { apply() }
            }
            .accessibilityHint(submissionUncertain ? "Photos did not confirm the copy. Check Photos before trying again." : error ?? "")
            .disabled(copyBusy || submissionUncertain || (error == nil && (preparation == nil || !previewReady || !selection.hasChanges)))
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
        guard let preparation, previewReady, selection.hasChanges, error == nil,
              !copyBusy, !submissionUncertain else { return }
        startCopy(asset, preparation, selection)
    }
}
