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
        // ImageIO's JPEG writer does not reliably retain TIFF ImageDescription.
        // Seed the positive still with exact APP1 EXIF bytes, then ask ImageIO to
        // read them back before importing anything into the disposable simulator.
        let description = "Swipe QA synthetic description: blue square, no personal data."
        let tags: [String: Any] = [
            kCGImagePropertyExifDictionary as String: [
                kCGImagePropertyExifDateTimeOriginal as String: stamp,
                kCGImagePropertyExifDateTimeDigitized as String: stamp
            ],
            kCGImagePropertyTIFFDictionary as String: [kCGImagePropertyTIFFDateTime as String: stamp]
        ]
        guard let image = raster.makeImage(),
              let output = CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil)
        else { throw Failure.photo }
        let writerTags: CFDictionary? = index == 71 ? nil : tags as CFDictionary
        CGImageDestinationAddImage(output, image, writerTags)
        guard CGImageDestinationFinalize(output) else { throw Failure.photo }
        if index == 71 { try addSyntheticExif(to: url, description: description, stamp: stamp) }
        try FileManager.default.setAttributes([.creationDate: when, .modificationDate: when], ofItemAtPath: url.path)
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
              let exif = properties[kCGImagePropertyExifDictionary as String] as? [String: Any],
              exif[kCGImagePropertyExifDateTimeOriginal as String] as? String == stamp
        else {
            print("Synthetic JPEG date read-back failed at index \(index).")
            throw Failure.photo
        }
        let verifiedTIFF = properties[kCGImagePropertyTIFFDictionary as String] as? [String: Any]
        let iptc = properties[kCGImagePropertyIPTCDictionary as String] as? [String: Any]
        // ImageIO normalizes JPEG IFD0 tag 270 to IPTC Caption/Abstract and
        // XMP dc:description[x-default] on the actual Xcode 26.3 runner. A
        // TIFF dictionary key is not a portable read-back oracle for JPEG.
        // Accept only known description aliases, never arbitrary metadata text.
        var descriptions = [
            verifiedTIFF?[kCGImagePropertyTIFFImageDescription as String] as? String,
            iptc?[kCGImagePropertyIPTCCaptionAbstract as String] as? String
        ].compactMap { $0 }.filter { !$0.isEmpty }
        var tiffDates = [verifiedTIFF?[kCGImagePropertyTIFFDateTime as String] as? String].compactMap { $0 }
        var digitizedDates = [exif[kCGImagePropertyExifDateTimeDigitized as String] as? String].compactMap { $0 }
        if let metadata = CGImageSourceCopyMetadataAtIndex(source, 0, nil) {
            let options = [kCGImageMetadataEnumerateRecursively as String: true] as CFDictionary
            CGImageMetadataEnumerateTagsUsingBlock(metadata, nil, options) { path, tag in
                guard let value = CGImageMetadataTagCopyValue(tag) as? String, !value.isEmpty else { return true }
                switch path as String {
                case "dc:description", "dc:description[x-default]": descriptions.append(value)
                case "tiff:DateTime", "xmp:ModifyDate": tiffDates.append(value)
                case "exif:DateTimeDigitized", "xmp:CreateDate": digitizedDates.append(value)
                default: break
                }
                return true
            }
        }
        if index == 71 {
            // The raw APP1 read-back in addSyntheticExif verifies every encoded
            // byte and date pointer. When ImageIO exposes alternate timestamps,
            // require exact equivalent values too; it may omit or normalize tags.
            let iso = String(stamp.prefix(10)).replacingOccurrences(of: ":", with: "-") + "T" + String(stamp.suffix(8))
            let acceptedDates = Set([stamp, iso, iso + "Z", iso + "+00:00", iso + ".000", iso + ".000Z", iso + ".000+00:00"])
            guard tiffDates.allSatisfy(acceptedDates.contains),
                  digitizedDates.allSatisfy(acceptedDates.contains) else {
                print("Synthetic JPEG alternate date read-back failed at index \(index).")
                throw Failure.photo
            }
        }
        let matchesDescription = !descriptions.isEmpty && descriptions.allSatisfy { $0 == description }
        guard index == 71 ? matchesDescription : descriptions.isEmpty else {
            print("Synthetic JPEG description read-back failed at index \(index).")
            throw Failure.photo
        }
    }

    /// The positive fixture has an explicit, standards-shaped little-endian
    /// TIFF IFD0 in JPEG APP1 EXIF. The IFD0 ImageDescription and DateTime,
    /// plus ExifIFD DateTimeOriginal/Digitized, are all independent of the
    /// platform encoder's metadata-writing policy.
    private static func addSyntheticExif(to url: URL, description: String, stamp: String) throws {
        let descriptionBytes = Array(description.utf8) + [0]
        let stampBytes = Array(stamp.utf8) + [0]
        guard descriptionBytes.count > 4, stampBytes.count == 20 else { throw Failure.photo }
        var tiff: [UInt8] = [0x49, 0x49, 0x2a, 0x00, 0x08, 0x00, 0x00, 0x00]
        func append16(_ value: UInt16) {
            tiff.append(UInt8(truncatingIfNeeded: value))
            tiff.append(UInt8(truncatingIfNeeded: value >> 8))
        }
        func append32(_ value: UInt32) {
            for shift in stride(from: 0, to: 32, by: 8) {
                tiff.append(UInt8(truncatingIfNeeded: value >> shift))
            }
        }
        func entry(_ tag: UInt16, type: UInt16, count: UInt32, offset: UInt32) {
            append16(tag); append16(type); append32(count); append32(offset)
        }
        let descriptionOffset: UInt32 = 80
        // TIFF pointed values start at an even byte boundary.
        let descriptionEnd = descriptionOffset + UInt32(descriptionBytes.count)
        let dateOffset = (descriptionEnd + 1) & ~UInt32(1)
        // IFD0 starts at offset 8, contains three sorted 12-byte entries,
        // and points to the Exif sub-IFD at offset 50.
        append16(3)
        entry(0x010e, type: 2, count: UInt32(descriptionBytes.count), offset: descriptionOffset)
        entry(0x0132, type: 2, count: UInt32(stampBytes.count), offset: dateOffset)
        entry(0x8769, type: 4, count: 1, offset: 50)
        append32(0)
        guard tiff.count == 50 else { throw Failure.photo }
        append16(2)
        entry(0x9003, type: 2, count: UInt32(stampBytes.count), offset: dateOffset)
        entry(0x9004, type: 2, count: UInt32(stampBytes.count), offset: dateOffset)
        append32(0)
        guard tiff.count == Int(descriptionOffset) else { throw Failure.photo }
        tiff.append(contentsOf: descriptionBytes)
        if tiff.count % 2 != 0 { tiff.append(0) }
        guard tiff.count == Int(dateOffset) else { throw Failure.photo }
        tiff.append(contentsOf: stampBytes)
        let exifSignature: [UInt8] = [0x45, 0x78, 0x69, 0x66, 0x00, 0x00]
        let payload = exifSignature + tiff
        guard payload.count + 2 <= Int(UInt16.max) else { throw Failure.photo }
        let segmentLength = UInt16(payload.count + 2)

        // Preserve the pixel stream and all non-EXIF segments. A JPEG encoder
        // may emit its own APP1 even for a nil properties dictionary; remove
        // only an existing EXIF APP1 to avoid competing metadata owners.
        let original = [UInt8](try Data(contentsOf: url))
        guard original.starts(with: [0xff, 0xd8]) else { throw Failure.photo }
        var jpeg = Data([0xff, 0xd8, 0xff, 0xe1, UInt8(segmentLength >> 8), UInt8(truncatingIfNeeded: segmentLength)])
        jpeg.append(contentsOf: payload)
        var cursor = 2
        var sawScan = false
        while cursor < original.count {
            let beginning = cursor
            guard original[cursor] == 0xff else { throw Failure.photo }
            while cursor < original.count && original[cursor] == 0xff { cursor += 1 }
            guard cursor < original.count else { throw Failure.photo }
            let marker = original[cursor]; cursor += 1
            if marker == 0xda { // Preserve the SOS header and the entire entropy stream verbatim.
                jpeg.append(contentsOf: original[beginning...])
                sawScan = true
                break
            }
            guard marker != 0xd9, cursor + 2 <= original.count else { throw Failure.photo }
            let length = Int(original[cursor]) << 8 | Int(original[cursor + 1])
            guard length >= 2, cursor + length <= original.count else { throw Failure.photo }
            let end = cursor + length
            let existingExif = marker == 0xe1 && original[(cursor + 2)..<end].starts(with: exifSignature)
            if !existingExif { jpeg.append(contentsOf: original[beginning..<end]) }
            cursor = end
        }
        guard sawScan else { throw Failure.photo }
        try jpeg.write(to: url, options: .atomic)
        // The deterministic TIFF IFD offsets, ImageDescription and all three
        // date tags are part of these exact bytes. This independent file
        // read-back also guards against a metadata-normalizing disk writer.
        guard try Data(contentsOf: url) == jpeg else { throw Failure.photo }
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
