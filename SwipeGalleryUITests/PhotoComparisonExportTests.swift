import AVFoundation
import CoreVideo
import UIKit
import XCTest

/// Product exporter and shared timeline are compiled into the disposable UI-test runner,
/// not a mock. No PhotoKit, no real Photos, no audio, no source modification.
final class PhotoComparisonExportTests: XCTestCase {
    private struct Pixel {
        let r: Double, g: Double, b: Double
    }
    private struct Frame {
        let pts: Double
        let center: Pixel
        let upperRight: Pixel
        let topCenter: Pixel
    }

    @MainActor
    private func image(_ color: UIColor, width: Int, height: Int, marker: Bool = false) -> UIImage {
        let size = CGSize(width: width, height: height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            color.setFill(); context.fill(CGRect(origin: .zero, size: size))
            if marker {
                UIColor.green.setFill()
                context.fill(CGRect(x: 0, y: 0, width: size.width / 4, height: size.height / 4))
            }
        }
    }

    private func average(_ buffer: CVPixelBuffer, x: Double, y: Double) throws -> Pixel {
        XCTAssertEqual(CVPixelBufferGetPixelFormatType(buffer), kCVPixelFormatType_32BGRA)
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(buffer)).assumingMemoryBound(to: UInt8.self)
        let w = CVPixelBufferGetWidth(buffer), h = CVPixelBufferGetHeight(buffer)
        let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
        // Sample a solid interior patch, avoiding H.264 block edges and chroma boundaries.
        let cx = Int(Double(w - 1) * x), cy = Int(Double(h - 1) * y)
        let radius = max(1, min(w,h) / 30)
        var r = 0.0, g = 0.0, b = 0.0, count = 0.0
        for row in max(0,cy-radius)...min(h-1,cy+radius) {
            for col in max(0,cx-radius)...min(w-1,cx+radius) {
                let offset = row * rowBytes + col * 4
                b += Double(base[offset]); g += Double(base[offset+1]); r += Double(base[offset+2]); count += 1
            }
        }
        return Pixel(r: r/count, g: g/count, b: b/count)
    }

    @MainActor
    private func decode(_ url: URL, timeline: ComparisonTimeline, expectedAspect: Double) async throws -> [Frame] {
        let asset = AVURLAsset(url: url)
        let video = try await asset.loadTracks(withMediaType: .video)
        let audio = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(video.count, 1, "Exactly one video track")
        XCTAssertTrue(audio.isEmpty, "Comparison is silent: no audio track")
        let track = try XCTUnwrap(video.first)
        let size = try await track.load(.naturalSize)
        let preferred = try await track.load(.preferredTransform)
        let upright = CGRect(origin: .zero, size: size).applying(preferred).standardized.size
        XCTAssertEqual(Double(upright.width / upright.height), expectedAspect, accuracy: 0.03)
        XCTAssertLessThanOrEqual(max(upright.width,upright.height), 1080)
        XCTAssertEqual(Int(upright.width) % 2, 0)
        XCTAssertEqual(Int(upright.height) % 2, 0)
        let duration = try await asset.load(.duration)
        XCTAssertEqual(duration.seconds, Double(timeline.frameCount) / Double(timeline.framesPerSecond), accuracy: 1.0 / 30.0)
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        output.alwaysCopiesSampleData = false
        XCTAssertTrue(reader.canAdd(output))
        reader.add(output)
        XCTAssertTrue(reader.startReading(), reader.error?.localizedDescription ?? "reader did not start")
        var frames: [Frame] = []
        while let sample = output.copyNextSampleBuffer() {
            let buffer = try XCTUnwrap(CMSampleBufferGetImageBuffer(sample))
            let pts = CMSampleBufferGetPresentationTimeStamp(sample).seconds
            frames.append(Frame(pts: pts, center: try average(buffer, x: 0.5, y: 0.5), upperRight: try average(buffer, x: 0.86, y: 0.13), topCenter: try average(buffer, x: 0.5, y: 0.08)))
            XCTAssertLessThanOrEqual(frames.count, timeline.frameCount, "Unexpected extra encoded frame")
        }
        XCTAssertEqual(reader.status, .completed, reader.error?.localizedDescription ?? "decode failed")
        XCTAssertEqual(frames.count, timeline.frameCount)
        for (index, frame) in frames.enumerated() {
            XCTAssertEqual(frame.pts, Double(index)/Double(timeline.framesPerSecond), accuracy: 0.002, "PTS frame \(index)")
        }
        return frames
    }

    private func assertColor(_ pixel: Pixel, red: Double, green: Double, blue: Double, tolerance: Double = 25, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertEqual(pixel.r, red, accuracy: tolerance, file: file, line: line)
        XCTAssertEqual(pixel.g, green, accuracy: tolerance, file: file, line: line)
        XCTAssertEqual(pixel.b, blue, accuracy: tolerance, file: file, line: line)
    }

    @MainActor
    func testDefaultComparisonDecodesEverySilentFrameAndReturnsExactlyToA() async throws {
        continueAfterFailure = false
        let settings = ComparisonTimeline.Settings()
        let timeline = ComparisonTimeline(settings: settings)
        XCTAssertEqual(settings.blendOpacity, 0.5, accuracy: 0.0001)
        XCTAssertEqual(settings.blendHold, 6, accuracy: 0.0001)
        let a = image(.red, width: 120, height: 80), b = image(.blue, width: 120, height: 80)
        let originalA = try XCTUnwrap(a.pngData()), originalB = try XCTUnwrap(b.pngData())
        let url = try await PhotoComparisonExporter.export(a: a, b: b, settings: settings, progress: { _ in })
        defer { try? FileManager.default.removeItem(at: url) }
        let frames = try await decode(url, timeline: timeline, expectedAspect: 1.5)
        XCTAssertEqual(frames.count, 259, "Independent default phase frame budget")
        assertColor(frames[0].center, red: 255, green: 0, blue: 0)
        assertColor(frames[26].center, red: 255, green: 0, blue: 0)
        assertColor(frames[34].center, red: 127.5, green: 0, blue: 127.5)
        assertColor(frames[213].center, red: 127.5, green: 0, blue: 127.5)
        assertColor(frames[224].center, red: 0, green: 0, blue: 255)
        assertColor(frames[253].center, red: 0, green: 0, blue: 255)
        assertColor(try XCTUnwrap(frames.last).center, red: 255, green: 0, blue: 0)
        for (index, frame) in frames.enumerated() {
            let opacity = timeline.opacity(atFrame: index)
            assertColor(frame.center, red: 255*(1-opacity), green: 0, blue: 255*opacity)
        }
        XCTAssertEqual(a.pngData(), originalA, "A bytes unchanged")
        XCTAssertEqual(b.pngData(), originalB, "B bytes unchanged")
    }

    @MainActor
    func testComparisonRespectsOrientedABoundsAndAspectFitsB() async throws {
        continueAfterFailure = false
        let rawA = image(.red, width: 120, height: 80, marker: true)
        let a = UIImage(cgImage: try XCTUnwrap(rawA.cgImage), scale: 1, orientation: .right)
        let b = image(.blue, width: 120, height: 80)
        var settings = ComparisonTimeline.Settings()
        settings.baseHold = 0.1; settings.fadeToBlend = 0.1; settings.blendOpacity = 0.4
        settings.blendHold = 0.2; settings.fadeToFull = 0.1; settings.fullHold = 0.2; settings.fadeBack = 0.1
        let timeline = ComparisonTimeline(settings: settings)
        let url = try await PhotoComparisonExporter.export(a: a, b: b, settings: settings, progress: { _ in })
        defer { try? FileManager.default.removeItem(at: url) }
        let frames = try await decode(url, timeline: timeline, expectedAspect: 2.0/3.0)
        assertColor(frames[0].center, red: 255, green: 0, blue: 0)
        // UIImage .right rotates the original top-left green patch clockwise to top-right.
        assertColor(frames[0].upperRight, red: 0, green: 255, blue: 0)
        let full = try XCTUnwrap(frames.indices.first(where: { timeline.opacity(atFrame: $0) == 1 }))
        assertColor(frames[full].center, red: 0, green: 0, blue: 255)
        assertColor(frames[full].topCenter, red: 20.4, green: 20.4, blue: 21.4, tolerance: 16)
        assertColor(try XCTUnwrap(frames.last).upperRight, red: 0, green: 255, blue: 0)
    }

    @MainActor
    func testPrecancelledComparisonDoesNotReturnAnOutput() async throws {
        let a = image(.red, width: 120, height: 80), b = image(.blue, width: 120, height: 80)
        let before = try comparisonScratchFiles()
        let task = Task { @MainActor in
            withUnsafeCurrentTask { $0?.cancel() }
            return try await PhotoComparisonExporter.export(a: a, b: b, settings: .init(), progress: { _ in })
        }
        do {
            let output = try await task.value
            defer { try? FileManager.default.removeItem(at: output) }
            XCTFail("Cancelled comparison wrote \(output.lastPathComponent)")
        } catch is CancellationError {
            XCTAssertEqual(try comparisonScratchFiles(), before, "Entry cancellation creates no scratch output")
        }
    }

    private func comparisonScratchFiles() throws -> Set<String> {
        Set(try FileManager.default.contentsOfDirectory(atPath: FileManager.default.temporaryDirectory.path)
            .filter { $0.hasPrefix("SwipeGallery-Comparison-") && $0.hasSuffix(".mp4") })
    }

    @MainActor
    func testInFlightCancellationCleansTemporaryOutputAndCanRetry() async throws {
        continueAfterFailure = false
        let before = try comparisonScratchFiles()
        let a = image(.red, width: 120, height: 80), b = image(.blue, width: 120, height: 80)
        // Request cancellation from the first nonzero encode progress callback;
        // this ensures writer activity has begun, rather than only testing entry cancellation.
        let task = Task { @MainActor in
            try await PhotoComparisonExporter.export(a: a, b: b, settings: .init(), progress: { value in
                if value > 0 && value < 1 { withUnsafeCurrentTask { $0?.cancel() } }
            })
        }
        do {
            let url = try await task.value
            defer { try? FileManager.default.removeItem(at: url) }
            XCTFail("In-flight cancel unexpectedly returned output")
        } catch is CancellationError {
            XCTAssertEqual(try comparisonScratchFiles(), before, "Cancellation removes only its own scratch file")
        }
        // Prove cancellation does not poison the subsequent attempt.
        var settings = ComparisonTimeline.Settings()
        settings.baseHold = 0.1; settings.fadeToBlend = 0.1; settings.blendHold = 0.1
        settings.fadeToFull = 0.1; settings.fullHold = 0.1; settings.fadeBack = 0.1
        let url = try await PhotoComparisonExporter.export(a: a, b: b, settings: settings, progress: { _ in })
        defer { try? FileManager.default.removeItem(at: url) }
        let frames = try await decode(url, timeline: ComparisonTimeline(settings: settings), expectedAspect: 1.5)
        XCTAssertFalse(frames.isEmpty)
    }

}
