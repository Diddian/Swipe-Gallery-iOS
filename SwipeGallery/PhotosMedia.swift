import AVKit
import Compression
import ImageIO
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

    var metadataSummary: [MediaMetadataField] {
        let resources = PHAssetResource.assetResources(for: self)
        let resource = resources.first { $0.type == .photo || $0.type == .video } ?? resources.first
        var rows: [MediaMetadataField] = []
        func add(_ title: String, _ value: String?) {
            if let value, !value.isEmpty { rows.append(.init(title: title, value: value)) }
        }
        add("Filename", resource?.originalFilename)
        add("Created", creationDate?.formatted(date: .abbreviated, time: .shortened))
        add("Modified", modificationDate?.formatted(date: .abbreviated, time: .shortened))
        add("Dimensions", "\(pixelWidth) × \(pixelHeight) px")
        add("File type", resource.flatMap { UTType($0.uniformTypeIdentifier)?.localizedDescription } ?? (mediaType == .video ? "Video" : "Image"))
        add("Media", badges.isEmpty ? nil : badges.joined(separator: " · "))
        if mediaType == .video { add("Duration", Duration.seconds(duration).formatted(.time(pattern: .minuteSecond))) }
        if let location {
            let coordinate = location.coordinate
            add("Location", String(format: "%.5f°, %.5f°", coordinate.latitude, coordinate.longitude))
        }
        return rows
    }
}

/// These values are displayed only at the user's request. Never send them to
/// diagnostics or a server: metadata can contain GPS, names, and private text.
struct MediaMetadataField: Equatable, Hashable, Sendable {
    let title: String
    let value: String
}

struct MediaMetadataReport: Sendable {
    var fields: [MediaMetadataField]
    var note: String?
    static var unavailable: Self {
        .init(fields: [], note: "Original metadata is not available locally. Photos library details are shown.")
    }
}

/// Stable local preferences contain labels/order only, never media metadata.
struct MediaMetadataPreferences: Codable, Equatable, Sendable {
    static let storageKey = "mediaMetadataPreferences.v1"
    static let defaultOrder = [
        "Description", "User comment", "Comment", "AI prompt", "Negative prompt",
        "Generation parameters", "Title", "Keywords", "Instructions",
        "Filename", "Created", "Modified", "Dimensions", "File type", "Media", "Duration", "Location",
        "Prompt author", "AI system", "AI system version", "Creator", "Copyright", "Credit",
        "Source", "Software", "Generator", "Model", "Model hash", "Seed", "Steps", "Sampler",
        "Guidance scale", "Denoising strength", "Camera make", "Camera model", "Lens make",
        "Lens model", "ISO", "Exposure time", "Aperture", "Focal length",
        "35 mm equivalent focal length", "Exposure compensation", "Exposure mode", "Flash",
        "White balance", "Metering mode", "Capture date", "Digitized date", "Frame rate", "Video data rate"
    ]
    var order: [String]
    var hidden: [String]

    static var defaults: Self { .init(order: defaultOrder, hidden: []) }

    /// Missing/new labels append in canonical order. Duplicate and unknown
    /// entries cannot hide a valid field. Invalid storage fails to defaults.
    static func decode(_ text: String) -> Self {
        guard text.utf8.count <= 65_536,
              let data = text.data(using: .utf8),
              let saved = try? JSONDecoder().decode(Self.self, from: data) else { return defaults }
        return saved.normalized
    }

    var normalized: Self {
        let known = Set(Self.defaultOrder)
        var seen = Set<String>()
        let ordered = (order + Self.defaultOrder).filter { known.contains($0) && seen.insert($0).inserted }
        let hiddenSet = Set(hidden).intersection(known)
        return .init(order: ordered, hidden: ordered.filter { hiddenSet.contains($0) })
    }

    var encoded: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(normalized),
              let text = String(data: data, encoding: .utf8) else { return "" }
        return text
    }

    func isVisible(_ title: String) -> Bool { !hidden.contains(title) }

    mutating func setVisible(_ visible: Bool, title: String) {
        guard Self.defaultOrder.contains(title) else { return }
        hidden.removeAll { $0 == title }
        if !visible { hidden.append(title) }
        self = normalized
    }

    /// Foundation-only implementation mirrors List's onMove offset semantics.
    mutating func move(from offsets: IndexSet, to destination: Int) {
        self = normalized
        guard !offsets.isEmpty, destination >= 0, destination <= order.count,
              offsets.allSatisfy({ order.indices.contains($0) }) else { return }
        let moved = offsets.map { order[$0] }
        let insertion = destination - offsets.filter { $0 < destination }.count
        let remaining = order.enumerated().filter { !offsets.contains($0.offset) }.map(\.element)
        guard insertion >= 0 && insertion <= remaining.count else { return }
        order = remaining
        order.insert(contentsOf: moved, at: insertion)
        self = normalized
    }
}

/// Presentation is separate from original metadata parsing. Preserve the exact
/// stored value for copy; de-duplicate aliases by readable label + value, and
/// leave low-level regions/masks/decoder internals out of the information UI.
enum MediaMetadataPresentation {
    private static let basic = ["Filename", "Created", "Dimensions", "File type", "Duration", "Media"]

    static func basicRows(_ fields: [MediaMetadataField]) -> [MediaMetadataField] {
        basic.compactMap { title in fields.first { $0.title == title } }
    }

    static func expandedRows(summary: [MediaMetadataField], embedded: [MediaMetadataField],
                             preferences: MediaMetadataPreferences = .defaults) -> [MediaMetadataField] {
        let preference = preferences.normalized
        var seen = Set<MediaMetadataField>()
        var groups: [String: [MediaMetadataField]] = [:]
        for field in summary where seen.insert(field).inserted {
            groups[field.title, default: []].append(field)
        }
        for raw in embedded {
            guard let label = label(for: raw.title) else { continue }
            let field = MediaMetadataField(title: label, value: raw.value)
            guard seen.insert(field).inserted else { continue }
            groups[label, default: []].append(field)
        }

        // Derive only an unambiguous pair from the original Description, before
        // applying visibility. Explicit semantic metadata always wins separately
        // for each prompt type; aliases never create duplicate derived values.
        if groups["AI prompt"] == nil || groups["Negative prompt"] == nil || groups["Generation parameters"] == nil {
            let pairs = (groups["Description"] ?? []).compactMap { promptPair(in: $0.value) }
            // ImageIO may expose the same description through TIFF, IPTC and
            // XMP with different line-ending normalization. Compare only a
            // canonical identity; use one original pair for exact display/copy.
            if let pair = pairs.first, pairs.allSatisfy({ $0.identity == pair.identity }) {
                if groups["AI prompt"] == nil {
                    groups["AI prompt"] = [.init(title: "AI prompt", value: pair.positive)]
                }
                if groups["Negative prompt"] == nil {
                    groups["Negative prompt"] = [.init(title: "Negative prompt", value: pair.negative)]
                }
                if groups["Generation parameters"] == nil, let generation = pair.generation {
                    groups["Generation parameters"] = [.init(title: "Generation parameters", value: generation)]
                }
            }
        }

        // Stable order and independent visibility apply to originals and derived
        // values alike. Raw Description is never replaced or rewritten.
        return preference.order.flatMap { preference.isVisible($0) ? (groups[$0] ?? []) : [] }
    }

    private struct PromptPair: Hashable {
        let positive: String
        let negative: String
        let generation: String?
        var identity: Self {
            func lineEndings(_ text: String) -> String {
                text.replacingOccurrences(of: "\r\n", with: "\n")
                    .replacingOccurrences(of: "\r", with: "\n")
                    .replacingOccurrences(of: "\u{0085}", with: "\n")
                    .replacingOccurrences(of: "\u{2028}", with: "\n")
                    .replacingOccurrences(of: "\u{2029}", with: "\n")
            }
            return .init(positive: lineEndings(positive), negative: lineEndings(negative), generation: generation.map(lineEndings))
        }
    }

    // First line-leading dash splits the ENTIRE original Description. Later
    // dash lines are part of the negative text, never competing separators.
    // Accept Unicode dash punctuation/minus and optional spacing. Explicit
    // Negative prompt labels retain support; an ordinary inline hyphen is not a marker.
    private static let promptSeparator = try? NSRegularExpression(
        pattern: #"(?im)(?:^[\t\p{Zs}]*(?:[\p{Pd}\u2212][\t\p{Zs}]*)?negative[\t\p{Zs}]+prompt[\t\p{Zs}]*:|[\t\p{Zs}]+[\p{Pd}\u2212][\t\p{Zs}]+negative[\t\p{Zs}]+prompt[\t\p{Zs}]*:|^[\t\p{Zs}]*[\p{Pd}\u2212][\t\p{Zs}]*)"#
    )

    // A numeric Steps header plus a known generation-settings key separates
    // the technical suffix from the negative prompt. Do not truncate ordinary
    // prose or an uncorroborated line such as "Steps: 30".
    private static let generationHeader = try? NSRegularExpression(
        pattern: #"(?im)^[\t\p{Zs}]*steps[\t\p{Zs}]*:[\t\p{Zs}]*[0-9]{1,6}(?=[\t\p{Zs}]*(?:,|$))"#
    )
    private static let generationKey = try? NSRegularExpression(
        pattern: #"(?im)(?:^|[,])[\t\p{Zs}]*(?:sampler|scheduler|cfg[\t\p{Zs}]+scale|guidance[\t\p{Zs}]+scale|seed|size|model(?:[\t\p{Zs}]+hash)?|denoising[\t\p{Zs}]+strength|clip[\t\p{Zs}]+skip|version)[\t\p{Zs}]*:"#
    )

    private static func promptPair(in description: String) -> PromptPair? {
        let full = NSRange(description.startIndex..<description.endIndex, in: description)
        guard let separator = promptSeparator,
              let match = separator.firstMatch(in: description, range: full),
              let range = Range(match.range, in: description) else { return nil }
        let positive = String(description[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        var negative = String(description[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        var generation: String?
        let negativeRange = NSRange(negative.startIndex..<negative.endIndex, in: negative)
        if let header = generationHeader?.firstMatch(in: negative, range: negativeRange),
           let headerRange = Range(header.range, in: negative), headerRange.lowerBound != negative.startIndex {
            let suffix = String(negative[headerRange.lowerBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if generationKey?.firstMatch(in: suffix, range: NSRange(suffix.startIndex..<suffix.endIndex, in: suffix)) != nil {
                generation = suffix
                negative = String(negative[..<headerRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
        }
        guard !positive.isEmpty, !negative.isEmpty else { return nil }
        return .init(positive: positive, negative: negative, generation: generation)
    }

    /// Use explicit semantic names rather than expose the ImageIO dictionary
    /// path, XMP namespace, language/index suffix, or private internal regions.
    /// Unknown low-level tags are not useful to a photo reviewer.
    static func label(for title: String) -> String? {
        func key(_ value: String) -> String {
            value.lowercased().filter { $0.isLetter || $0.isNumber }
        }
        let full = key(title)
        guard !["region", "facerect", "facearea", "facelandmark", "mask", "makernote", "thumbnaildata"].contains(where: { full.contains($0) }) else { return nil }
        // Namespace and array suffixes are only for lookup, never output.
        let leaf = title.split(separator: "/").last.map(String.init) ?? title
        let noIndex = leaf.split(separator: "[", maxSplits: 1).first.map(String.init) ?? leaf
        let rawName = noIndex.split(separator: ":").last.map(String.init) ?? noIndex
        let name = key(rawName)
        if name == "negativeprompt" { return "Negative prompt" }
        if full.contains("aipromptinformation") { return "AI prompt" }
        if full.contains("aipromptwriter") { return "Prompt author" }
        if full.contains("aisystemversion") { return "AI system version" }
        if full.contains("aisystem") { return "AI system" }
        if name == "prompt" || name == "aiprompt" || name == "positiveprompt" { return "AI prompt" }
        if name == "parameters" || name == "generationparameters" || name == "workflow" { return "Generation parameters" }
        switch name {
        case "description", "imagedescription", "caption", "abstract", "captionabstract", "longdescription": return "Description"
        case "usercomment": return "User comment"
        case "comment", "comments": return "Comment"
        case "title", "objectname", "displayname": return "Title"
        case "keywords", "keyword", "subject": return "Keywords"
        case "instructions", "specialinstructions": return "Instructions"
        case "artist", "creator", "author", "byline": return "Creator"
        case "copyright", "copyrightnotice", "rights": return "Copyright"
        case "credit": return "Credit"
        case "source": return "Source"
        case "software", "creatortool", "encodersoftware", "encoder", "tool": return "Software"
        case "generator": return "Generator"
        case "make", "cameramake": return "Camera make"
        case "model", "cameramodel": return title.lowercased().hasPrefix("png") ? "Model" : "Camera model"
        case "lensmake": return "Lens make"
        case "lensmodel", "lens": return "Lens model"
        case "isospeedratings", "iso", "photographicsensitivity": return "ISO"
        case "exposuretime", "shutterspeedvalue", "shutterspeed": return "Exposure time"
        case "fnumber", "aperturevalue", "aperture": return "Aperture"
        case "focallength": return "Focal length"
        case "focallengthin35mmfilm": return "35 mm equivalent focal length"
        case "exposurebiasvalue", "exposurecompensation": return "Exposure compensation"
        case "exposureprogram", "exposuremode": return "Exposure mode"
        case "flash": return "Flash"
        case "whitebalance": return "White balance"
        case "meteringmode": return "Metering mode"
        case "datetimeoriginal", "datecreated": return "Capture date"
        case "datetimedigitized": return "Digitized date"
        case "framerate", "nominalframerate": return "Frame rate"
        case "videodatarate", "estimateddatarate": return "Video data rate"
        case "seed": return "Seed"
        case "steps": return "Steps"
        case "sampler": return "Sampler"
        case "cfgscale", "guidancescale": return "Guidance scale"
        case "denoisingstrength", "strength": return "Denoising strength"
        case "modelhash": return "Model hash"
        default: return nil
        }
    }
}

/// File-level metadata uses the system parsers plus PNG text chunks (which
/// ImageIO may not expose, including arbitrary generation parameters).
/// Read metadata only; never load the pixel stream or write to the original.
enum LocalMediaMetadata {
    static let fieldLimit = 4 * 1024 * 1024
    static let totalLimit = 8 * 1024 * 1024
    static let fieldCountLimit = 1024
    private static let visitLimit = 8192

    static func image(at url: URL) -> MediaMetadataReport {
        guard !Task.isCancelled else { return .unavailable }
        // Preflight PNG text *before* asking ImageIO to parse metadata:
        // compressed text may be much bigger than its encoded chunk.
        let png = pngText(at: url)
        if png.isPNG && png.omitted {
            return .init(fields: png.fields, note: "Some oversized or unreadable metadata fields were omitted.")
        }
        let sourceOptions = [kCGImageSourceShouldCache as String: false] as CFDictionary
        guard !Task.isCancelled,
              let source = CGImageSourceCreateWithURL(url as CFURL, sourceOptions) else { return .unavailable }
        var result: [MediaMetadataField] = []
        var bytes = 0
        var omitted = false
        var visits = 0
        var seen = Set<MediaMetadataField>()
        func add(_ title: String, _ value: String) {
            guard !title.isEmpty, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
            let field = MediaMetadataField(title: title, value: value)
            guard !seen.contains(field) else { return }
            let size = value.utf8.count + title.utf8.count
            guard result.count < fieldCountLimit, size <= fieldLimit, bytes + size <= totalLimit else { omitted = true; return }
            seen.insert(field); bytes += size; result.append(field)
        }
        func flatten(_ raw: Any, path: String, depth: Int = 0) {
            guard !Task.isCancelled else { return }
            visits += 1
            guard visits <= visitLimit, result.count < fieldCountLimit, bytes < totalLimit, depth < 16 else { omitted = true; return }
            if let text = raw as? String { add(path, text) }
            else if let number = raw as? NSNumber { add(path, number.stringValue) }
            else if let dictionary = raw as? [String: Any] {
                for key in dictionary.keys.sorted() {
                    if Task.isCancelled || visits >= visitLimit || result.count >= fieldCountLimit || bytes >= totalLimit { omitted = true; break }
                    if let value = dictionary[key] {
                        flatten(value, path: path.isEmpty ? key : path + " / " + key, depth: depth + 1)
                    }
                }
            } else if let array = raw as? [Any] {
                for (index, item) in array.enumerated() {
                    if Task.isCancelled || visits >= visitLimit || result.count >= fieldCountLimit || bytes >= totalLimit { omitted = true; break }
                    flatten(item, path: path + " [\(index + 1)]", depth: depth + 1)
                }
            }
        }
        if let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) {
            flatten(properties, path: "")
        }
        if let metadata = CGImageSourceCopyMetadataAtIndex(source, 0, nil) {
            let options = [kCGImageMetadataEnumerateRecursively as String: true] as CFDictionary
            CGImageMetadataEnumerateTagsUsingBlock(metadata, nil, options) { path, tag in
                guard !Task.isCancelled else { return false }
                guard visits < visitLimit, result.count < fieldCountLimit, bytes < totalLimit else { omitted = true; return false }
                if let value = CGImageMetadataTagCopyValue(tag) {
                    let namespace = CGImageMetadataTagCopyNamespace(tag).map { $0 as String }
                    let name = CGImageMetadataTagCopyName(tag).map { $0 as String }
                    // IPTC extension standard names identify declared AI
                    // metadata. Other text stays labelled exactly as stored.
                    let iptc: [String: String] = [
                        "AIPromptInformation": "AI prompt information (IPTC)",
                        "AIPromptWriterName": "AI prompt writer (IPTC)",
                        "AISystemUsed": "AI system (IPTC)",
                        "AISystemVersionUsed": "AI system version (IPTC)"
                    ]
                    let title = namespace == "http://iptc.org/std/Iptc4xmpExt/2008-02-29/"
                        ? name.flatMap { iptc[$0] } : nil
                    flatten(value, path: title ?? ("XMP / " + (path as String)))
                }
                return true
            }
        }
        for field in png.fields { add(field.title, field.value) }
        omitted = omitted || png.omitted
        return .init(fields: result, note: omitted ? "Some oversized or unreadable metadata fields were omitted."
                     : result.isEmpty ? "No embedded metadata was exposed by this local original." : nil)
    }

    /// Skips IDAT and all non-text chunks with a seek. Never allocates from an
    /// untrusted length beyond a bounded text budget. Standard PNG text types:
    /// Latin-1 tEXt/zTXt and UTF-8 iTXt (compressed or uncompressed).
    static func pngText(at url: URL) -> (fields: [MediaMetadataField], omitted: Bool, isPNG: Bool) {
        guard let file = try? FileHandle(forReadingFrom: url) else { return ([], false, false) }
        defer { try? file.close() }
        var fields: [MediaMetadataField] = []
        var omitted = false
        var spent = 0
        var readBytes = 0
        var chunks = 0
        var isPNG = false
        var ended = false
        do {
            let end = try file.seekToEnd()
            try file.seek(toOffset: 0)
            guard try file.read(upToCount: 8) == Data([137,80,78,71,13,10,26,10]) else { return ([], false, false) }
            isPNG = true
            while try file.offset() + 12 <= end {
                if Task.isCancelled { break }
                chunks += 1
                guard chunks <= visitLimit, fields.count < fieldCountLimit else { omitted = true; break }
                guard let header = try file.read(upToCount: 8), header.count == 8 else { break }
                let length = header.prefix(4).reduce(0) { ($0 << 8) | Int($1) }
                let type = String(decoding: header.suffix(4), as: UTF8.self)
                let start = try file.offset()
                guard UInt64(length) + 4 <= end - start else { omitted = true; break }
                if type == "IEND" {
                    ended = length == 0
                    break
                }
                if ["tEXt", "zTXt", "iTXt"].contains(type) {
                    if length > fieldLimit || spent >= totalLimit || readBytes + length > totalLimit {
                        omitted = true
                        try file.seek(toOffset: start + UInt64(length) + 4)
                        continue
                    }
                    readBytes += length
                    if let data = try file.read(upToCount: length), data.count == length,
                       let crc = try file.read(upToCount: 4), crc.count == 4,
                       validPNGCRC(type: header.suffix(4), payload: data, checksum: crc),
                       let field = pngTextField(type: type, data: data),
                       spent + field.value.utf8.count <= totalLimit {
                        fields.append(field); spent += field.value.utf8.count
                    } else { omitted = true }
                }
                try file.seek(toOffset: start + UInt64(length) + 4)
            }
        } catch { omitted = true }
        return (fields, omitted || (isPNG && !ended), isPNG)
    }

    private static let crcTable: [UInt32] = (0..<256).map { value in
        var crc = UInt32(value)
        for _ in 0..<8 { crc = (crc & 1 == 1) ? (crc >> 1) ^ 0xedb88320 : crc >> 1 }
        return crc
    }

    private static func validPNGCRC(type: Data, payload: Data, checksum: Data) -> Bool {
        var crc = UInt32.max
        for byte in type { crc = crcTable[Int((crc ^ UInt32(byte)) & 255)] ^ (crc >> 8) }
        for byte in payload { crc = crcTable[Int((crc ^ UInt32(byte)) & 255)] ^ (crc >> 8) }
        return (crc ^ UInt32.max) == checksum.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
    }

    static func pngTextField(type: String, data: Data) -> MediaMetadataField? {
        guard data.count <= fieldLimit else { return nil }
        let raw = Array(data)
        guard let separator = raw.firstIndex(of: 0), (1...79).contains(separator),
              let keyword = String(bytes: raw[..<separator], encoding: .isoLatin1) else { return nil }
        var cursor = separator + 1
        var compressed = false
        var encoding = String.Encoding.isoLatin1
        if type == "zTXt" {
            guard cursor < raw.count, raw[cursor] == 0 else { return nil }
            cursor += 1; compressed = true
        } else if type == "iTXt" {
            guard cursor + 2 <= raw.count, raw[cursor] <= 1, raw[cursor + 1] == 0 else { return nil }
            compressed = raw[cursor] == 1
            cursor += 2
            // language tag and translated keyword, then the original text
            for _ in 0..<2 {
                guard let terminator = raw[cursor...].firstIndex(of: 0) else { return nil }
                cursor = terminator + 1
            }
            encoding = .utf8
        } else if type != "tEXt" { return nil }
        let payload = Data(raw[cursor...])
        let decoded: Data?
        if compressed { decoded = inflatePNGText(payload) } else { decoded = payload }
        guard let decoded, let value = String(data: decoded, encoding: encoding), !value.isEmpty else { return nil }
        return .init(title: "PNG / " + keyword, value: value)
    }

    private static func inflatePNGText(_ stream: Data) -> Data? {
        // Apple Compression uses raw DEFLATE, while PNG wraps it in RFC1950
        // zlib framing. Validate header and Adler-32 before accepting text.
        let raw = Array(stream)
        guard raw.count >= 6, raw[0] & 15 == 8, raw[0] >> 4 <= 7,
              (Int(raw[0]) * 256 + Int(raw[1])) % 31 == 0, raw[1] & 32 == 0 else { return nil }
        let deflate = Array(raw[2..<(raw.count - 4)])
        guard !deflate.isEmpty else { return nil }
        var out = [UInt8](repeating: 0, count: fieldLimit + 1)
        let count = out.withUnsafeMutableBufferPointer { destination in
            deflate.withUnsafeBufferPointer { source in
                compression_decode_buffer(destination.baseAddress!, destination.count,
                                          source.baseAddress!, source.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard count > 0, count <= fieldLimit else { return nil }
        var a: UInt32 = 1, b: UInt32 = 0
        for byte in out.prefix(count) { a = (a + UInt32(byte)) % 65521; b = (b + a) % 65521 }
        let expected = raw.suffix(4).reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        guard (b << 16 | a) == expected else { return nil }
        return Data(out.prefix(count))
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

    /// Metadata is lazily requested only when the Info panel is shown.
    /// No iCloud download is initiated by this path, and no source is edited.
    static func localMetadata(_ asset: PHAsset) async -> MediaMetadataReport {
        if asset.mediaType == .image {
            let options = PHContentEditingInputRequestOptions()
            options.isNetworkAccessAllowed = false
            // Request the source associated with the original metadata, not
            // a new rendered/recompressed image.
            options.canHandleAdjustmentData = { _ in true }
            let input: PHContentEditingInput? = await request({ complete in
                asset.requestContentEditingInput(with: options) { input, _ in complete(input) }
            }, cancel: { asset.cancelContentEditingInputRequest($0) })
            guard let input, let url = input.fullSizeImageURL, !Task.isCancelled else { return .unavailable }
            let task = Task.detached(priority: .utility) { LocalMediaMetadata.image(at: url) }
            let result = await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
            withExtendedLifetime(input) {}
            return result
        }
        guard asset.mediaType == .video else { return .unavailable }
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = false
        options.version = .original
        let source: AVAsset? = await request({ complete in
            manager.requestAVAsset(forVideo: asset, options: options) { asset, _, _ in complete(asset) }
        }, cancel: { manager.cancelImageRequest($0) })
        guard let source, !Task.isCancelled else { return .unavailable }
        do {
            let metadata = try await source.load(.metadata)
            var fields: [MediaMetadataField] = []
            var seen = Set<MediaMetadataField>()
            var bytes = 0
            var omitted = false
            // Video technical values are retrieved from the same local AVAsset,
            // not inferred from resolution, filename or device model.
            if let tracks = try? await source.loadTracks(withMediaType: .video), let track = tracks.first {
                if let rate = try? await track.load(.nominalFrameRate), rate.isFinite && rate > 0 {
                    fields.append(.init(title: "Frame rate", value: String(format: "%.3g fps", rate)))
                }
                if let rate = try? await track.load(.estimatedDataRate), rate.isFinite && rate > 0 {
                    fields.append(.init(title: "Video data rate", value: String(format: "%.2f Mb/s", rate / 1_000_000)))
                }
            }
            for item in metadata {
                try Task.checkCancellation()
                guard let value = try? await item.load(.stringValue), !value.isEmpty else { continue }
                let title = item.commonKey?.rawValue ?? item.identifier?.rawValue ?? (item.key as? String) ?? "Video metadata"
                let field = MediaMetadataField(title: title, value: value)
                let size = value.utf8.count + title.utf8.count
                guard !seen.contains(field) else { continue }
                guard fields.count < LocalMediaMetadata.fieldCountLimit else { omitted = true; break }
                guard size <= LocalMediaMetadata.fieldLimit, bytes + size <= LocalMediaMetadata.totalLimit else { omitted = true; continue }
                seen.insert(field); fields.append(field); bytes += size
            }
            return .init(fields: fields, note: omitted ? "Some oversized metadata fields were omitted."
                         : fields.isEmpty ? "No embedded metadata was exposed by this local original." : nil)
        } catch { return .unavailable }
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
