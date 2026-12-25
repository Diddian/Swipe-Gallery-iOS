import Foundation
import UIKit
import AVFoundation
import CoreVideo
import CoreGraphics

/// The preview and movie share the A-defined, even-pixel canvas and opaque matte.
/// No Photos writes happen here: the caller owns the returned temporary movie.
enum PhotoComparisonExporter {
    enum ExportError: LocalizedError {
        case invalidImage, cannotPrepare, cannotEncode, stalled, invalidMovie

        var errorDescription: String? {
            switch self {
            case .invalidImage: return "One of these photos could not be decoded."
            case .cannotPrepare: return "The comparison movie could not be prepared."
            case .cannotEncode: return "The comparison movie could not be encoded."
            case .stalled: return "The video encoder stopped responding. Please try again."
            case .invalidMovie: return "The resulting movie could not be verified."
            }
        }
    }

    private static let maximumEdge = 1080
    // The matte matches the comparison view's opaque fitted layers.
    static let matteRed = 0.08
    static let matteGreen = 0.08
    static let matteBlue = 0.084

    @MainActor
    static func orientedSize(for image: UIImage) -> CGSize {
        if let cg = image.cgImage {
            switch image.imageOrientation {
            case .left, .right, .leftMirrored, .rightMirrored:
                return CGSize(width: cg.height, height: cg.width)
            default:
                return CGSize(width: cg.width, height: cg.height)
            }
        }
        // UIKit supplies orientation-aware logical dimensions for non-CG images.
        return image.size
    }

    @MainActor
    static func canvasSize(for image: UIImage) -> CGSize {
        let size = orientedSize(for: image)
        guard size.width.isFinite, size.height.isFinite,
              size.width > 0, size.height > 0 else { return .zero }
        let scale = min(1, CGFloat(maximumEdge) / max(size.width, size.height))
        func even(_ value: CGFloat) -> CGFloat { max(2, floor(value / 2) * 2) }
        return CGSize(width: even(size.width * scale), height: even(size.height * scale))
    }

    // Only immutable, bounded, normalised CGImages cross from UIKit to the encoder.
    private struct Prepared: @unchecked Sendable {
        let a: CGImage
        let b: CGImage
        let width: Int
        let height: Int
    }

    @MainActor
    private static func prepare(_ image: UIImage, canvas: CGSize) throws -> CGImage {
        let size = orientedSize(for: image)
        guard size.width.isFinite, size.height.isFinite,
              size.width > 0, size.height > 0 else { throw ExportError.invalidImage }
        let scale = min(canvas.width / size.width, canvas.height / size.height)
        let box = CGSize(width: size.width * scale, height: size.height * scale)
        let rect = CGRect(x: (canvas.width - box.width) / 2,
                          y: (canvas.height - box.height) / 2,
                          width: box.width, height: box.height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        let rendered = UIGraphicsImageRenderer(size: canvas, format: format).image { context in
            UIColor(red: matteRed, green: matteGreen, blue: matteBlue, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: canvas))
            // UIKit applies all eight EXIF orientations, including mirrored photos.
            image.draw(in: rect)
        }
        guard let cg = rendered.cgImage else { throw ExportError.invalidImage }
        return cg
    }

    @MainActor
    static func export(a: UIImage, b: UIImage, settings: ComparisonTimeline.Settings,
                       progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        try Task.checkCancellation()
        progress(0)
        let canvas = canvasSize(for: a)
        guard canvas.width >= 2, canvas.height >= 2 else { throw ExportError.invalidImage }
        let prepared = try Prepared(a: prepare(a, canvas: canvas), b: prepare(b, canvas: canvas),
                                    width: Int(canvas.width), height: Int(canvas.height))
        try Task.checkCancellation()
        let worker = Task.detached(priority: .userInitiated) {
            try await encode(prepared, settings: settings, progress: progress)
        }
        // Detached work avoids blocking the view; cancellation still belongs to the caller.
        return try await withTaskCancellationHandler(operation: {
            let url = try await worker.value
            if Task.isCancelled {
                try? FileManager.default.removeItem(at: url)
                throw CancellationError()
            }
            return url
        }, onCancel: { worker.cancel() })
    }

    private static func encode(_ source: Prepared, settings: ComparisonTimeline.Settings,
                               progress: @escaping @Sendable (Double) -> Void) async throws -> URL {
        let timeline = ComparisonTimeline(settings: settings)
        let fps = Int32(timeline.framesPerSecond)
        guard fps > 0, timeline.frameCount > 0 else { throw ExportError.cannotPrepare }
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("SwipeGallery-Comparison-\(UUID().uuidString).mp4")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        var completed = false
        defer {
            if !completed {
                if writer.status == .writing { writer.cancelWriting() }
                try? FileManager.default.removeItem(at: url)
            }
        }
        let video: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: source.width,
            AVVideoHeightKey: source.height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAllowFrameReorderingKey: false,
                AVVideoExpectedSourceFrameRateKey: Int(fps),
                AVVideoMaxKeyFrameIntervalKey: Int(fps)
            ]
        ]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: video)
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: source.width,
                kCVPixelBufferHeightKey as String: source.height,
                kCVPixelBufferCGImageCompatibilityKey as String: true,
                kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
                kCVPixelBufferIOSurfacePropertiesKey as String: [:]
            ])
        guard writer.canAdd(input) else { throw ExportError.cannotPrepare }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? ExportError.cannotPrepare }
        writer.startSession(atSourceTime: .zero)
        guard let pool = adaptor.pixelBufferPool else { throw ExportError.cannotPrepare }
        let allocationAttributes = [kCVPixelBufferPoolAllocationThresholdKey as String: 8] as CFDictionary
        let color = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        let rect = CGRect(x: 0, y: 0, width: source.width, height: source.height)

        for index in 0..<timeline.frameCount {
            let began = ProcessInfo.processInfo.systemUptime
            var appended = false
            while !appended {
                try Task.checkCancellation()
                guard writer.status == .writing else { throw writer.error ?? ExportError.cannotEncode }
                guard ProcessInfo.processInfo.systemUptime - began < 30 else { throw ExportError.stalled }
                if input.isReadyForMoreMediaData {
                    appended = try autoreleasepool {
                        var buffer: CVPixelBuffer?
                        let status = CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(
                            kCFAllocatorDefault, pool, allocationAttributes, &buffer)
                        // Native encoder backpressure, not a second unbounded queue of frames.
                        if status == kCVReturnWouldExceedAllocationThreshold { return false }
                        guard status == kCVReturnSuccess, let buffer else { throw ExportError.cannotEncode }
                        try paint(buffer, source: source, rect: rect, color: color,
                                  opacity: timeline.opacity(atFrame: index))
                        guard adaptor.append(buffer, withPresentationTime: CMTime(value: Int64(index), timescale: fps))
                        else { throw writer.error ?? ExportError.cannotEncode }
                        return true
                    }
                }
                if !appended { try await Task.sleep(nanoseconds: 5_000_000) }
            }
            // Avoid hundreds of UI updates. 100% is reserved for verified completion.
            if index % 3 == 0 { progress(0.98 * Double(index + 1) / Double(timeline.frameCount)) }
        }
        try Task.checkCancellation()
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: Int64(timeline.frameCount), timescale: fps))
        // Do not race cancelWriting against finishWriting. The async operation owns the file
        // until completion; if canceled during finalization it removes the movie afterward.
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            writer.finishWriting { continuation.resume() }
        }
        try Task.checkCancellation()
        guard writer.status == .completed else { throw writer.error ?? ExportError.cannotEncode }
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let audio = try await asset.loadTracks(withMediaType: .audio)
        let duration = try await asset.load(.duration)
        guard tracks.count == 1, audio.isEmpty, let track = tracks.first,
              abs(duration.seconds - Double(timeline.frameCount) / Double(fps)) <= 2 / Double(fps)
        else { throw ExportError.invalidMovie }
        let size = try await track.load(.naturalSize)
        guard Int(size.width) == source.width, Int(size.height) == source.height else { throw ExportError.invalidMovie }
        try Task.checkCancellation()
        completed = true
        progress(1)
        return url
    }

    private static func paint(_ buffer: CVPixelBuffer, source: Prepared, rect: CGRect,
                              color: CGColorSpace, opacity: Double) throws {
        guard CVPixelBufferLockBaseAddress(buffer, []) == kCVReturnSuccess else { throw ExportError.cannotEncode }
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let address = CVPixelBufferGetBaseAddress(buffer),
              let context = CGContext(data: address, width: source.width, height: source.height,
                  bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
                  space: color,
                  bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue)
        else { throw ExportError.cannotEncode }
        context.interpolationQuality = .high
        // Both normalised layers contain the full matte. At B=1 no A letterbox can leak through.
        // Copy A first to initialize every pixel, then composite B over its opaque canvas.
        context.setBlendMode(.copy)
        context.draw(source.a, in: rect)
        if opacity > 0 {
            context.setBlendMode(.normal)
            context.setAlpha(CGFloat(min(1, max(0, opacity))))
            context.draw(source.b, in: rect)
        }
    }
}
