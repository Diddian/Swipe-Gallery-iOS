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
        GallerySlidingActions(items: editorItems, context: "transform-\(request.sessionID)-\(selection.frameMode.label)-\(selection.quarterTurns)-\(copyBusy)")
    }

    private var editorItems: [GalleryActionItem] {
        var result: [GalleryActionItem] = [
            .init(symbol: "xmark", title: "Cancel", identifier: "cancel-media-copy", style: .delete, enabled: !ownCopyBusy, glyphOnlyTint: true, action: close)
        ]
        if !(asset.mediaType == .video && request.enteringCrop) {
            result.append(.init(symbol: "rotate.right", title: "Rotate", identifier: "rotate-media-copy", enabled: previewReady && !copyBusy, accessibilityTitle: "Rotate clockwise") {
                withAnimation(reduceMotion || asset.mediaType == .video ? nil : .easeInOut(duration: 0.18)) { selection.rotateClockwise() }
            })
        }
        result.append(.init(symbol: "arrow.counterclockwise", title: "Reset", identifier: "reset-media-copy", enabled: selection != ReviewMediaTransform() && !copyBusy && !submissionUncertain) { selection = ReviewMediaTransform() })
        if asset.mediaType == .video && request.enteringCrop {
            let mode = selection.frameMode
            result.append(.init(symbol: mode == .locked ? "lock" : mode == .freeform ? "crop" : "aspectratio", title: LocalizedStringKey(mode.label), identifier: "video-crop-ratio-mode", style: mode == .locked ? .favourite : .standard,
                                enabled: previewReady && !copyBusy && !submissionUncertain && videoDisplaySize != nil, accessibilityTitle: "Crop frame options", value: mode.label, hint: "Switch to \(mode.next.label)", glyphOnlyTint: true) {
                guard let displaySize = videoDisplaySize else { return }
                selection.cycleFrameMode(displaySize: displaySize)
            })
        }
        result.append(.init(symbol: submissionUncertain ? "photo.on.rectangle" : error != nil ? "arrow.clockwise" : "checkmark",
                            title: copyBusy ? "Copy in progress" : submissionUncertain ? "Check Photos" : error != nil ? "Retry" : preparation == nil ? "Preparing" : "Save copy",
                            identifier: "save-media-copy", style: .keep,
                            enabled: !copyBusy && !submissionUncertain && (error != nil || (preparation != nil && previewReady && selection.hasChanges)),
                            hint: submissionUncertain ? "Photos did not confirm the copy. Check Photos before trying again." : error ?? "") {
                if error != nil { generation += 1 } else { apply() }
            })
        return result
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
