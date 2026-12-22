import AVFoundation
import CoreImage
import ImageIO

enum ReviewMediaRenderError: LocalizedError {
    case unavailable, unsupported, invalidExport

    var errorDescription: String? {
        switch self {
        case .unavailable: "The original couldn’t be loaded."
        case .unsupported: "This format can’t be safely copied with these edits."
        case .invalidExport: "The copy could not be verified. Your original is unchanged."
        }
    }
}

struct ReviewVideoPreview {
    let source: AVAsset
    let track: AVAssetTrack
    let naturalSize: CGSize
    let preferred: CGAffineTransform
    let frameDuration: CMTime
    let duration: CMTime
    let audioTracks: [AVAssetTrack]
    let audioMix: AVAudioMix?

    static func prepare(_ source: AVAsset, audioMix: AVAudioMix? = nil) async throws -> Self {
        let tracks = try await source.loadTracks(withMediaType: .video)
        guard tracks.count == 1, let track = tracks.first else { throw ReviewMediaRenderError.unsupported }
        let duration = try await source.load(.duration)
        guard duration.isNumeric, duration.seconds > 0 else { throw ReviewMediaRenderError.unsupported }
        let size = try await track.load(.naturalSize)
        let transform = try await track.load(.preferredTransform)
        let rate = try await track.load(.nominalFrameRate)
        let frameDuration = rate.isFinite && (1...240).contains(rate)
            ? CMTime(seconds: 1 / Double(rate), preferredTimescale: 60_000)
            : CMTime(value: 1, timescale: 30)
        return Self(source: source, track: track, naturalSize: size, preferred: transform, frameDuration: frameDuration,
                    duration: duration, audioTracks: try await source.loadTracks(withMediaType: .audio), audioMix: audioMix)
    }

    func composition(for selection: ReviewMediaTransform) throws -> AVVideoComposition {
        guard let geometry = selection.videoGeometry(natural: naturalSize, preferred: preferred) else {
            throw ReviewMediaRenderError.unsupported
        }
        let layer = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
        layer.setTransform(geometry.transform, at: .zero)
        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: duration)
        instruction.layerInstructions = [layer]
        let composition = AVMutableVideoComposition()
        composition.renderSize = geometry.renderedSize
        composition.frameDuration = frameDuration
        composition.instructions = [instruction]
        return composition
    }

    func exportCopy(selection: ReviewMediaTransform, to url: URL) async throws {
        guard selection.hasChanges, let session = AVAssetExportSession(asset: source,
                                                                        presetName: AVAssetExportPresetHighestQuality),
              session.supportedFileTypes.contains(.mov) else { throw ReviewMediaRenderError.unsupported }
        session.videoComposition = try composition(for: selection)
        session.audioMix = audioMix
        session.shouldOptimizeForNetworkUse = true
        try Task.checkCancellation()
        if #available(iOS 18.0, macOS 15.0, *) {
            try await session.export(to: url, as: .mov)
        } else {
            session.outputURL = url
            session.outputFileType = .mov
            await session.export()
            guard session.status == .completed else { throw session.error ?? ReviewMediaRenderError.invalidExport }
        }
        try Task.checkCancellation()
        let copy = AVURLAsset(url: url)
        let outputVideo = try await copy.loadTracks(withMediaType: .video)
        let outputAudio = try await copy.loadTracks(withMediaType: .audio)
        let outputDuration = try await copy.load(.duration)
        let expectedComposition = try composition(for: selection)
        guard outputVideo.count == 1, let video = outputVideo.first, outputAudio.count == audioTracks.count,
              abs(outputDuration.seconds - duration.seconds) <= max(0.10, frameDuration.seconds * 2) else {
            throw ReviewMediaRenderError.invalidExport
        }
        let outputSize = try await video.load(.naturalSize)
        let outputOrientation = try await video.load(.preferredTransform)
        let displayedSize = CGRect(origin: .zero, size: outputSize).applying(outputOrientation).standardized.size
        guard displayedSize == expectedComposition.renderSize else { throw ReviewMediaRenderError.invalidExport }
        for (original, copied) in zip(audioTracks, outputAudio) {
            let from = try await original.load(.timeRange)
            let to = try await copied.load(.timeRange)
            guard abs(from.start.seconds - to.start.seconds) <= 0.1,
                  abs(from.duration.seconds - to.duration.seconds) <= 0.1 else {
                throw ReviewMediaRenderError.invalidExport
            }
        }
    }
}

enum ReviewImageCopy {
    static func export(_ input: URL, selection: ReviewMediaTransform, to output: URL) throws {
        guard selection.hasChanges,
              let original = CIImage(contentsOf: input, options: [.applyOrientationProperty: true]) else {
            throw ReviewMediaRenderError.unavailable
        }
        let orientation: CGImagePropertyOrientation = switch selection.quarterTurns {
        case 1: .right
        case 2: .down
        case 3: .left
        default: .up
        }
        let image = original.oriented(orientation)
        let upright = image.transformed(by: CGAffineTransform(translationX: -image.extent.minX, y: -image.extent.minY))
        guard let crop = selection.cropRect(in: upright.extent.size),
              let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) else { throw ReviewMediaRenderError.unsupported }
        try CIContext().writeJPEGRepresentation(of: upright.cropped(to: crop), to: output, colorSpace: colorSpace)
        guard let source = CGImageSourceCreateWithURL(output as CFURL, nil),
              let rendered = CGImageSourceCreateImageAtIndex(source, 0, nil),
              CGSize(width: rendered.width, height: rendered.height) == crop.size else {
            throw ReviewMediaRenderError.invalidExport
        }
    }
}
