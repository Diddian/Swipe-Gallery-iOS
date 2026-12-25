import AVFoundation
import CoreGraphics
import CoreVideo
import Foundation
import ImageIO
import UniformTypeIdentifiers

@main
struct DisposableGalleryMedia {
    enum Failure: Error { case arguments, photo, video }

    static func main() throws {
        guard CommandLine.arguments.count == 2 else { throw Failure.arguments }
        let folder = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let fm = FileManager.default
        guard try fm.contentsOfDirectory(atPath: folder.path).isEmpty else { throw Failure.arguments }
        for index in 0..<72 { try writePhoto(index, to: folder) }
        try writeVideo(to: folder.appendingPathComponent("SwipeQA-Video.mov"))
        let names = try fm.contentsOfDirectory(atPath: folder.path)
        guard names.count == 73,
              names.filter({ $0.hasSuffix(".jpg") }).count == 72 else { throw Failure.photo }
        print("Created 72 synthetic date-stamped photos and one 4-second 320×180 H.264 video")
    }

    private static func writePhoto(_ index: Int, to folder: URL) throws {
        let clock = TimeZone(secondsFromGMT: 0)!
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = clock
        let first = calendar.date(from: DateComponents(year: 2020, month: 1, day: 1, hour: 12))!
        let when = calendar.date(byAdding: .day, value: index, to: first)!
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = clock
        formatter.dateFormat = "yyyy:MM:dd HH:mm:ss"
        let stamp = formatter.string(from: when)
        let filename = String(format: "SwipeQA-%03d.jpg", index)
        let url = folder.appendingPathComponent(filename)
        guard let raster = CGContext(data: nil, width: 96, height: 96, bitsPerComponent: 8,
                                    bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { throw Failure.photo }
        raster.setFillColor(red: CGFloat(index * 47 % 255) / 255, green: CGFloat(index * 73 % 255) / 255,
                            blue: CGFloat(index * 131 % 255) / 255, alpha: 1)
        raster.fill(CGRect(x: 0, y: 0, width: 96, height: 96))
        raster.setFillColor(gray: 1, alpha: 1)
        for marker in 0..<7 where index & (1 << marker) != 0 {
            raster.fill(CGRect(x: marker * 11 + 12, y: 38, width: 6, height: 20))
        }
        // One deterministic metadata-positive still, adjacent to a metadata-negative still.
        // No real prompt, person, account, location or private data in this fixture.
        var tiff: [String: Any] = [kCGImagePropertyTIFFDateTime as String: stamp]
        if index == 71 {
            tiff[kCGImagePropertyTIFFImageDescription as String] = "Swipe QA synthetic description: blue square, no personal data."
        }
        let tags: [String: Any] = [
            kCGImagePropertyExifDictionary as String: [
                kCGImagePropertyExifDateTimeOriginal as String: stamp,
                kCGImagePropertyExifDateTimeDigitized as String: stamp
            ],
            kCGImagePropertyTIFFDictionary as String: tiff
        ]
        guard let image = raster.makeImage(),
              let output = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw Failure.photo }
        CGImageDestinationAddImage(output, image, tags as CFDictionary)
        guard CGImageDestinationFinalize(output) else { throw Failure.photo }
        try FileManager.default.setAttributes([.creationDate: when, .modificationDate: when], ofItemAtPath: url.path)
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
              let exif = properties[kCGImagePropertyExifDictionary as String] as? [String: Any],
              exif[kCGImagePropertyExifDateTimeOriginal as String] as? String == stamp,
              let verifiedTIFF = properties[kCGImagePropertyTIFFDictionary as String] as? [String: Any]
        else { throw Failure.photo }
        let description = verifiedTIFF[kCGImagePropertyTIFFImageDescription as String] as? String
        guard index == 71 ? description == "Swipe QA synthetic description: blue square, no personal data." : description == nil
        else { throw Failure.photo }
    }

    private static func writeVideo(to url: URL) throws {
        let width = 320, height = 180, fps: Int32 = 24
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let creation = AVMutableMetadataItem()
        creation.identifier = .quickTimeMetadataCreationDate
        creation.value = "2021-01-01T12:00:00Z" as NSString
        writer.metadata = [creation]
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height
        ])
        guard writer.canAdd(input) else { throw Failure.video }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? Failure.video }
        writer.startSession(atSourceTime: .zero)
        guard let pool = adaptor.pixelBufferPool else { throw Failure.video }
        let deadline = Date().addingTimeInterval(30)
        for frame in 0..<(Int(fps) * 4) {
            while !input.isReadyForMoreMediaData && writer.status == .writing && Date() < deadline {
                Thread.sleep(forTimeInterval: 0.003)
            }
            guard input.isReadyForMoreMediaData else { writer.cancelWriting(); throw Failure.video }
            var allocated: CVPixelBuffer?
            guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &allocated) == kCVReturnSuccess,
                  let buffer = allocated else { throw Failure.video }
            CVPixelBufferLockBaseAddress(buffer, [])
            if let destination = CVPixelBufferGetBaseAddress(buffer) {
                let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
                for y in 0..<height {
                    let row = destination.advanced(by: y * rowBytes).assumingMemoryBound(to: UInt32.self)
                    for x in 0..<width {
                        let blue = UInt32((x + frame * 4) % 256)
                        let bar = UInt32(y % 256) << 8
                        row[x] = 0xff310000 | bar | blue
                    }
                }
            }
            CVPixelBufferUnlockBaseAddress(buffer, [])
            guard adaptor.append(buffer, withPresentationTime: CMTime(value: Int64(frame), timescale: fps))
            else { throw writer.error ?? Failure.video }
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(value: 4, timescale: 1))
        let done = DispatchSemaphore(value: 0)
        writer.finishWriting { done.signal() }
        guard done.wait(timeout: .now() + 30) == .success, writer.status == .completed
        else { throw writer.error ?? Failure.video }
        let when = Date(timeIntervalSince1970: 1609502400)
        try FileManager.default.setAttributes([.creationDate: when, .modificationDate: when], ofItemAtPath: url.path)
    }
}
