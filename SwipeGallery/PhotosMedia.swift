import AVKit
import Photos
import SwiftUI
import UniformTypeIdentifiers
import Vision

extension PHAsset {
    var supportsCrop: Bool {
        mediaType == .image && !mediaSubtypes.contains(.photoLive)
            && playbackStyle != .imageAnimated && canPerform(.content)
    }

    var supportsTransformCopy: Bool {
        switch mediaType {
        case .image: !mediaSubtypes.contains(.photoLive) && playbackStyle != .imageAnimated
        case .video: true
        default: false
        }
    }

    var fingerprint: String {
        "\(localIdentifier):\(modificationDate?.timeIntervalSinceReferenceDate ?? 0)"
    }

    var creationLabel: String {
        creationDate?.formatted(date: .abbreviated, time: .omitted) ?? "Date unknown"
    }

    var badges: [String] {
        let kinds: [(PHAssetMediaSubtype, String)] = [
            (.photoLive, "Live"), (.photoDepthEffect, "Portrait"), (.photoHDR, "HDR"),
            (.photoPanorama, "Panorama"), (.photoScreenshot, "Screenshot"),
            (.videoHighFrameRate, "Slo-mo"), (.videoTimelapse, "Time-lapse"),
            (.videoCinematic, "Cinematic")
        ]
        let resources = PHAssetResource.assetResources(for: self)
        var labels = kinds.compactMap { mediaSubtypes.contains($0.0) ? $0.1 : nil }
        if resources.contains(where: { UTType($0.uniformTypeIdentifier)?.conforms(to: .rawImage) == true }) {
            labels.insert("RAW", at: 0)
        }
        if representsBurst { labels.append("Burst") }
        if playbackStyle == .imageAnimated { labels.append("Animated") }
        if labels.isEmpty && mediaType == .video { labels.append("Video") }
        return labels
    }

    var details: [String] {
        let resource = PHAssetResource.assetResources(for: self).first {
            $0.type == .photo || $0.type == .video
        }
        var values = [resource?.originalFilename,
                      creationDate?.formatted(date: .abbreviated, time: .shortened),
                      "\(pixelWidth) × \(pixelHeight) px"].compactMap { $0 }
        if mediaType == .video {
            values.append(Duration.seconds(duration).formatted(.time(pattern: .minuteSecond)))
        }
        if let location {
            let coordinate = location.coordinate
            values.append(String(format: "%.5f°, %.5f°", coordinate.latitude, coordinate.longitude))
        }
        return values
    }
}

struct CropPreparation {
    let fingerprint: String
    let input: PHContentEditingInput
}

@MainActor
enum PhotosMedia {
    static let manager = PHCachingImageManager()

    static func image(_ asset: PHAsset, edge: CGFloat, download: Bool, fast: Bool = false) async -> UIImage? {
        let options = PHImageRequestOptions()
        options.deliveryMode = fast ? .fastFormat : .highQualityFormat
        options.resizeMode = .fast
        options.isNetworkAccessAllowed = download
        return await request({ complete in
            manager.requestImage(for: asset, targetSize: CGSize(width: edge, height: edge),
                                 contentMode: .aspectFit, options: options) { image, info in
                guard fast || info?[PHImageResultIsDegradedKey] as? Bool != true else { return }
                complete(image)
            }
        }, cancel: { manager.cancelImageRequest($0) })
    }

    static func video(_ asset: PHAsset) async -> AVPlayerItem? {
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        return await request({ complete in
            manager.requestPlayerItem(forVideo: asset, options: options) { item, _ in complete(item) }
        }, cancel: { manager.cancelImageRequest($0) })
    }

    struct VideoSource {
        let asset: AVAsset
        let audioMix: AVAudioMix?
    }

    static func videoSource(_ asset: PHAsset) async -> VideoSource? {
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        options.version = .current
        options.deliveryMode = .highQualityFormat
        return await request({ complete in
            manager.requestAVAsset(forVideo: asset, options: options) { item, mix, _ in
                complete(item.map { VideoSource(asset: $0, audioMix: mix) })
            }
        }, cancel: { manager.cancelImageRequest($0) })
    }

    static func prepareCrop(_ asset: PHAsset) async -> CropPreparation? {
        let options = PHContentEditingInputRequestOptions()
        options.isNetworkAccessAllowed = true
        // Edit the current rendered version, including any previous Photos edits.
        options.canHandleAdjustmentData = { _ in false }
        let input: PHContentEditingInput? = await request({ complete in
            asset.requestContentEditingInput(with: options) { input, _ in complete(input) }
        }, cancel: { asset.cancelContentEditingInputRequest($0) })
        guard let input, input.fullSizeImageURL != nil, !Task.isCancelled else { return nil }
        return CropPreparation(fingerprint: asset.fingerprint, input: input)
    }

    static func preview(_ image: UIImage?) -> Data? {
        guard let image, image.size.width > 0, image.size.height > 0 else { return nil }
        let scale = min(1, 150 / max(image.size.width, image.size.height))
        let size = CGSize(width: max(1, floor(image.size.width * scale)),
                          height: max(1, floor(image.size.height * scale)))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let preview = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.black.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        for quality: CGFloat in [0.55, 0.35, 0.18] {
            if let data = preview.jpegData(compressionQuality: quality), data.count <= 10_000 {
                return data
            }
        }
        return nil
    }

    private static func request<Value, RequestID>(
        _ start: (@escaping @Sendable (Value?) -> Void) -> RequestID,
        cancel: @escaping (RequestID) -> Void
    ) async -> Value? {
        let pending = MediaRequest<Value, RequestID>()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard !Task.isCancelled else { continuation.resume(returning: nil); return }
                pending.continuation = continuation
                pending.id = start { value in
                    Task { @MainActor in pending.finish(value) }
                }
            }
        } onCancel: {
            Task { @MainActor in
                if let id = pending.id { cancel(id) }
                pending.finish(nil)
            }
        }
    }
}

@MainActor
private final class MediaRequest<Value, RequestID> {
    var id: RequestID?
    var continuation: CheckedContinuation<Value?, Never>?

    func finish(_ value: Value?) {
        continuation?.resume(returning: value)
        continuation = nil
        id = nil
    }
}

actor PhotoSimilarity {
    private var prints: [String: VNFeaturePrintObservation] = [:]

    func matches(anchor: String, candidates: [String], previews: [String: UIImage]) -> [String] {
        if prints.count > 128 { prints.removeAll(keepingCapacity: true) }
        for (key, image) in previews where prints[key] == nil {
            if Task.isCancelled { return [] }
            guard let cgImage = image.cgImage else { continue }
            let request = VNGenerateImageFeaturePrintRequest()
            request.revision = VNGenerateImageFeaturePrintRequestRevision2
            let handler = VNImageRequestHandler(cgImage: cgImage, orientation: image.visionOrientation)
            if (try? handler.perform([request])) != nil {
                prints[key] = request.results?.first
            }
        }
        guard let reference = prints[anchor] else { return [] }
        return candidates.filter { key in
            guard let candidate = prints[key] else { return false }
            var distance: Float = 0
            return (try? reference.computeDistance(&distance, to: candidate)) != nil && distance <= 0.30
        }
    }
}

private extension UIImage {
    var visionOrientation: CGImagePropertyOrientation {
        switch imageOrientation {
        case .up: .up
        case .down: .down
        case .left: .left
        case .right: .right
        case .upMirrored: .upMirrored
        case .downMirrored: .downMirrored
        case .leftMirrored: .leftMirrored
        case .rightMirrored: .rightMirrored
        @unknown default: .up
        }
    }
}

struct NativeVideo: UIViewControllerRepresentable {
    let player: AVPlayer

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        controller.showsPlaybackControls = false
        controller.allowsPictureInPicturePlayback = false
        controller.videoGravity = .resizeAspect
        controller.view.backgroundColor = .clear
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        controller.player = player
    }
}
