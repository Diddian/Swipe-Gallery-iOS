import AVFoundation
import Foundation

/// Synthetic production-entry integration fixture. Does not read or write Photos.
/// Fixture paths: 155s rotated 3840×2160 H264 + AAC, the same video with a tmcd
/// track, and 155s rotated 3840×2160 HEVC + AAC. Small static source samples can
/// be loop-remuxed; a 155s pixel re-encode is deliberately not measured here.
@main
struct ReviewLongRotationRegression {
    static func main() async throws {
        guard CommandLine.arguments.count == 5 else {
            fatalError("usage: check-review-4k-passthrough <h264.mov> <h264-timecode.mov> <hevc.mov> <empty result dir>")
        }
        let output = URL(fileURLWithPath: CommandLine.arguments[4], isDirectory: true)
        let h264 = URL(fileURLWithPath: CommandLine.arguments[1])
        let timecode = URL(fileURLWithPath: CommandLine.arguments[2])
        let hevc = URL(fileURLWithPath: CommandLine.arguments[3])
        let originals = try [h264, timecode, hevc].map { try Data(contentsOf: $0) }
        let avc = AVURLAsset(url: h264)
        let composition = AVMutableComposition()
        for original in try await avc.load(.tracks) {
            guard let target = composition.addMutableTrack(withMediaType: original.mediaType,
                preferredTrackID: kCMPersistentTrackID_Invalid) else { fatalError("would not compose") }
            let range = try await original.load(.timeRange)
            try target.insertTimeRange(range, of: original, at: range.start)
            if original.mediaType == .video { target.preferredTransform = try await original.load(.preferredTransform) }
        }

        try await check("h264", source: avc, expectedVideoCodec: kCMVideoCodecType_H264,
                        expectsTimecode: false, output: output)
        try await check("h264+timecode", source: AVURLAsset(url: timecode), expectedVideoCodec: kCMVideoCodecType_H264,
                        expectsTimecode: true, output: output)
        try await check("hevc", source: AVURLAsset(url: hevc), expectedVideoCodec: kCMVideoCodecType_HEVC,
                        expectsTimecode: false, output: output)
        try await check("current-composition", source: composition, expectedVideoCodec: kCMVideoCodecType_H264,
                        expectsTimecode: false, output: output)
        for (url, original) in zip([h264, timecode, hevc], originals) {
            guard try Data(contentsOf: url) == original else { fatalError("A source was changed") }
        }
        print("PASS: all originals are byte-identical")
    }

    private static func check(_ label: String, source: AVAsset, expectedVideoCodec: FourCharCode,
                              expectsTimecode: Bool, output: URL) async throws {
        let preview = try await ReviewVideoPreview.prepare(source)
        guard preview.naturalSize == CGSize(width: 3840, height: 2160),
              abs(preview.duration.seconds - 155) < 0.05, preview.preferred != .identity
        else { fatalError("Wrong baseline fixture for \(label)") }
        let beforeTimecode = try await source.loadTracks(withMediaType: .timecode)
        let beforeAssociation = try await preview.track.loadAssociatedTracks(ofType: .timecode)
        guard beforeTimecode.count == (expectsTimecode ? 1 : 0),
              beforeAssociation.count == beforeTimecode.count
        else { fatalError("Missing or unexpected fixture timecode association") }
        var selection = ReviewMediaTransform()
        selection.rotateClockwise()
        let url = output.appendingPathComponent(label + ".mov")
        let start = ContinuousClock.now
        let route = try await preview.exportCopy(selection: selection, to: url)
        let elapsed = start.duration(to: .now)
        guard route == .passthrough else { fatalError("\(label) unnecessarily rendered") }
        let rendered = try await ReviewVideoPreview.prepare(AVURLAsset(url: url))
        let actualSize = CGRect(origin: .zero, size: rendered.naturalSize).applying(rendered.preferred).standardized.size
        guard actualSize == CGSize(width: 3840, height: 2160),
              rendered.preferred == selection.videoGeometry(natural: preview.naturalSize,
                                                             preferred: preview.preferred)?.transform,
              abs(rendered.duration.seconds - preview.duration.seconds) < 0.05,
              try await codecs(rendered.track) == [expectedVideoCodec],
              rendered.audioTracks.count == 1, let audio = rendered.audioTracks.first,
              try await codecs(audio) == [kAudioFormatMPEG4AAC]
        else { fatalError("Orientation, dimensions, duration or A/V codec diverged") }
        let afterTimecode = try await rendered.source.loadTracks(withMediaType: .timecode)
        let afterAssociation = try await rendered.track.loadAssociatedTracks(ofType: .timecode)
        guard afterTimecode.count == beforeTimecode.count, afterAssociation.count == beforeAssociation.count,
              afterAssociation.first?.trackID == afterTimecode.first?.trackID
        else { fatalError("Timecode track or A/V association was lost") }
        print("PASS \(label): \(elapsed), verified dimensions, rotation, duration, A/V codecs and timecode")
    }

    private static func codecs(_ track: AVAssetTrack) async throws -> Set<FourCharCode> {
        Set(try await track.load(.formatDescriptions).map(CMFormatDescriptionGetMediaSubType))
    }
}
