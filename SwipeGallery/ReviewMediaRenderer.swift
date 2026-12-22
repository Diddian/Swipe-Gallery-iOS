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

    enum ExportRoute: Equatable { case passthrough, render }

    @discardableResult
    func exportCopy(selection: ReviewMediaTransform, to url: URL, allowPassthrough: Bool = true) async throws -> ExportRoute {
        guard selection.hasChanges, !FileManager.default.fileExists(atPath: url.path) else {
            throw ReviewMediaRenderError.unsupported
        }
        try Task.checkCancellation()
        if allowPassthrough, selection.isRotationOnly, audioMix == nil {
            do {
                try await exportRotationMetadata(selection: selection, to: url)
                return .passthrough
            } catch {
                // A failed fast-path must not leave a partial output for the old renderer.
                if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
                try Task.checkCancellation()
            }
        }
        try await exportRenderedCopy(selection: selection, to: url)
        return .render
    }

    private func exportRotationMetadata(selection: ReviewMediaTransform, to url: URL) async throws {
        // Restrict passthrough to standard, directly copied media. Mixed/edited assets and
        // tracks this composition does not own go through the established renderer.
        guard source is AVURLAsset else { throw ReviewMediaRenderError.unsupported }
        let sourceTracks = try await source.load(.tracks)
        guard sourceTracks.count == 1 + audioTracks.count,
              let geometry = selection.videoGeometry(natural: naturalSize, preferred: preferred),
              let upright = ReviewMediaTransform().videoGeometry(natural: naturalSize, preferred: preferred),
              CGRect(origin: .zero, size: naturalSize).applying(geometry.transform).standardized.size == geometry.renderedSize,
              Self.isOrthogonalVideoMatrix(preferred),
              CGRect(origin: .zero, size: naturalSize).applying(preferred).standardized.size == upright.renderedSize else {
            throw ReviewMediaRenderError.unsupported
        }
        let videoCodecs = try await Self.codecs(track)
        guard !videoCodecs.isEmpty, videoCodecs.isSubset(of: [kCMVideoCodecType_H264, kCMVideoCodecType_HEVC]) else {
            throw ReviewMediaRenderError.unsupported
        }

        let copy = AVMutableComposition()
        for original in [track] + audioTracks {
            try Task.checkCancellation()
            let range = try await original.load(.timeRange)
            guard range.start.isNumeric, range.duration.isNumeric, range.start.seconds >= 0,
                  range.duration.seconds > 0 else { throw ReviewMediaRenderError.unsupported }
            guard let target = copy.addMutableTrack(withMediaType: original.mediaType,
                                                    preferredTrackID: kCMPersistentTrackID_Invalid) else {
                throw ReviewMediaRenderError.unsupported
            }
            try target.insertTimeRange(range, of: original, at: range.start)
            if original.mediaType == .video { target.preferredTransform = geometry.transform }
        }

        guard let session = AVAssetExportSession(asset: copy, presetName: AVAssetExportPresetPassthrough) else {
            throw ReviewMediaRenderError.unsupported
        }
        session.metadata = try await source.load(.metadata)
        try await export(session, to: url)
        try await validate(url, selection: selection, expectedPassthroughMatrix: geometry.transform)
    }

    private func exportRenderedCopy(selection: ReviewMediaTransform, to url: URL) async throws {
        guard let session = AVAssetExportSession(asset: source, presetName: AVAssetExportPresetHighestQuality) else {
            throw ReviewMediaRenderError.unsupported
        }
        session.videoComposition = try composition(for: selection)
        session.audioMix = audioMix
        session.shouldOptimizeForNetworkUse = true
        try await export(session, to: url)
        try await validate(url, selection: selection, expectedPassthroughMatrix: nil)
    }

    @MainActor
    private func export(_ session: AVAssetExportSession, to url: URL) async throws {
        guard session.supportedFileTypes.contains(.mov) else { throw ReviewMediaRenderError.unsupported }
        try Task.checkCancellation()
        if #available(iOS 18.0, macOS 15.0, *) {
            // The async API observes cancellation of its owning Swift task.
            try await session.export(to: url, as: .mov)
        } else {
            // iOS 17 uses the older API; keep its reference inside an actor-isolated holder.
            let legacy = LegacyExportCancellation(session)
            try await withTaskCancellationHandler {
                session.outputURL = url
                session.outputFileType = .mov
                await session.export()
                guard session.status == .completed else { throw session.error ?? ReviewMediaRenderError.invalidExport }
            } onCancel: { Task { @MainActor in legacy.cancel() } }
        }
        try Task.checkCancellation()
    }

    @MainActor
    private final class LegacyExportCancellation {
        let session: AVAssetExportSession
        init(_ session: AVAssetExportSession) { self.session = session }
        func cancel() { session.cancelExport() }
    }

    private func validate(_ url: URL, selection: ReviewMediaTransform,
                          expectedPassthroughMatrix: CGAffineTransform?) async throws {
        let copy = AVURLAsset(url: url)
        let outputVideo = try await copy.loadTracks(withMediaType: .video)
        let outputAudio = try await copy.loadTracks(withMediaType: .audio)
        let outputDuration = try await copy.load(.duration)
        guard let expected = selection.videoGeometry(natural: naturalSize, preferred: preferred),
              outputVideo.count == 1, let video = outputVideo.first, outputAudio.count == audioTracks.count,
              abs(outputDuration.seconds - duration.seconds) <= max(0.10, frameDuration.seconds * 2) else {
            throw ReviewMediaRenderError.invalidExport
        }
        let outputSize = try await video.load(.naturalSize)
        let outputOrientation = try await video.load(.preferredTransform)
        let displayedSize = CGRect(origin: .zero, size: outputSize).applying(outputOrientation).standardized.size
        guard displayedSize == expected.renderedSize else { throw ReviewMediaRenderError.invalidExport }

        if let expectedPassthroughMatrix {
            guard outputSize == naturalSize, Self.closeMatrix(outputOrientation, expectedPassthroughMatrix),
                  try await Self.codecs(video) == Self.codecs(track),
                  try await Self.sameTiming(track, video, tolerance: max(0.04, frameDuration.seconds)) else {
                throw ReviewMediaRenderError.invalidExport
            }
        }

        for (original, copied) in zip(audioTracks, outputAudio) {
            guard try await Self.sameTiming(original, copied, tolerance: expectedPassthroughMatrix == nil ? 0.1 : 0.04) else {
                throw ReviewMediaRenderError.invalidExport
            }
            if expectedPassthroughMatrix != nil {
                let originalCodecs = try await Self.codecs(original)
                let outputCodecs = try await Self.codecs(copied)
                guard !originalCodecs.isEmpty, originalCodecs == outputCodecs else {
                    throw ReviewMediaRenderError.invalidExport
                }
            }
        }
    }

    private static func codecs(_ track: AVAssetTrack) async throws -> Set<FourCharCode> {
        Set(try await track.load(.formatDescriptions).map(CMFormatDescriptionGetMediaSubType))
    }

    private static func sameTiming(_ a: AVAssetTrack, _ b: AVAssetTrack, tolerance: Double) async throws -> Bool {
        let from = try await a.load(.timeRange)
        let to = try await b.load(.timeRange)
        return abs(from.start.seconds - to.start.seconds) <= tolerance
            && abs(from.duration.seconds - to.duration.seconds) <= tolerance
    }

    private static func isOrthogonalVideoMatrix(_ matrix: CGAffineTransform) -> Bool {
        let family = [CGAffineTransform.identity, CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 0, ty: 0),
                      CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: 0, ty: 0),
                      CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: 0)]
        let linear = CGAffineTransform(a: matrix.a, b: matrix.b, c: matrix.c, d: matrix.d, tx: 0, ty: 0)
        return family.contains { closeMatrix(linear, $0) }
    }

    private static func closeMatrix(_ a: CGAffineTransform, _ b: CGAffineTransform) -> Bool {
        zip([a.a, a.b, a.c, a.d, a.tx, a.ty], [b.a, b.b, b.c, b.d, b.tx, b.ty]).allSatisfy {
            abs($0 - $1) < 0.01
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
