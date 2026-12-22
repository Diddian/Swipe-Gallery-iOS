import AVFoundation
import Foundation

@main
struct ReviewVideoExportRegression {
    static func main() async throws {
        guard CommandLine.arguments.count == 3 else {
            fatalError("usage: check-review-video-export <synthetic H264/AAC MOV> <empty result directory>")
        }
        let input = URL(fileURLWithPath: CommandLine.arguments[1])
        let output = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
        let preview = try await ReviewVideoPreview.prepare(AVURLAsset(url: input))
        let clock = ContinuousClock()
        var rotates = ReviewMediaTransform()
        rotates.rotateClockwise()
        var cropped = rotates
        cropped.framing = .square

        func export(_ edit: ReviewMediaTransform, filename: String, fast: Bool,
                    expects route: ReviewVideoPreview.ExportRoute) async throws -> Double {
            let start = clock.now
            let result = try await preview.exportCopy(selection: edit, to: output.appendingPathComponent(filename),
                                                      allowPassthrough: fast)
            let duration = start.duration(to: clock.now).components
            let ms = Double(duration.seconds) * 1000 + Double(duration.attoseconds) / 1e15
            guard result == route else { fatalError("\(filename) took \(result), not \(route)") }
            return ms
        }

        // Warm both routes and alternate order to reduce cache/scheduling bias.
        _ = try await export(rotates, filename: "rendered.mov", fast: false, expects: .render)
        _ = try await export(rotates, filename: "metadata.mov", fast: true, expects: .passthrough)
        var slow: [Double] = [], fast: [Double] = []
        for index in 0..<7 {
            if index.isMultiple(of: 2) {
                slow.append(try await export(rotates, filename: "render-\(index).mov", fast: false, expects: .render))
                fast.append(try await export(rotates, filename: "fast-\(index).mov", fast: true, expects: .passthrough))
            } else {
                fast.append(try await export(rotates, filename: "fast-\(index).mov", fast: true, expects: .passthrough))
                slow.append(try await export(rotates, filename: "render-\(index).mov", fast: false, expects: .render))
            }
        }
        _ = try await export(cropped, filename: "crop.mov", fast: true, expects: .render)
        let existing = output.appendingPathComponent("existing.mov")
        let marker = Data("Do not overwrite".utf8)
        try marker.write(to: existing)
        do {
            try await preview.exportCopy(selection: rotates, to: existing)
            fatalError("existing file unexpectedly overwritten")
        } catch ReviewMediaRenderError.unsupported {}
        guard try Data(contentsOf: existing) == marker else { fatalError("existing output changed") }

        let cancelled = output.appendingPathComponent("cancelled.mov")
        let beforeExport = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await preview.exportCopy(selection: rotates, to: cancelled)
        }
        do {
            _ = try await beforeExport.value
            fatalError("cancelled export completed")
        } catch is CancellationError {}
        guard !FileManager.default.fileExists(atPath: cancelled.path) else { fatalError("pre-cancelled export wrote a file") }

        let mixedPreview = try await ReviewVideoPreview.prepare(AVURLAsset(url: input), audioMix: AVMutableAudioMix())
        let mixRoute = try await mixedPreview.exportCopy(selection: rotates, to: output.appendingPathComponent("audio-mix.mov"))
        guard mixRoute == .render else { fatalError("audio mix must not be discarded by passthrough") }
        print("PASS 3 negative-path checks (existing output, pre-cancellation, audio-mix fallback)")

        let rendered = slow.sorted()[slow.count / 2], metadata = fast.sorted()[fast.count / 2]
        print(String(format: "7 runs, median old render %.2f ms, metadata %.2f ms, %.2f×", rendered, metadata, rendered / metadata))
    }
}
