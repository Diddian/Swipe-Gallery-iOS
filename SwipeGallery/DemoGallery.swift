import AVKit
import Photos
import SwiftUI

/// The read boundary shared by actual library and sandbox media. Demo cannot
/// produce a PHAsset, so a Photos mutation has no valid demo argument.
struct DemoMedia {
    let id: String
    let name: String
    var image: UIImage
    var videoURL: URL?
    var duration: Double = 0
    var revision = 0
    var burst = false
    var fingerprint: String { "\(id):\(revision)" }
}

enum GalleryMediaSource {
    case library(PHAsset)
    case demo(DemoMedia)

    var libraryAsset: PHAsset? { if case .library(let asset) = self { asset } else { nil } }
    var isDemo: Bool { libraryAsset == nil }
    var localIdentifier: String {
        switch self { case .library(let asset): asset.localIdentifier; case .demo(let media): media.id }
    }
    var fingerprint: String {
        switch self { case .library(let asset): asset.fingerprint; case .demo(let media): media.fingerprint }
    }
    var mediaType: PHAssetMediaType {
        switch self { case .library(let asset): asset.mediaType; case .demo(let media): media.videoURL == nil ? .image : .video }
    }
    var creationLabel: String {
        switch self { case .library(let asset): asset.creationLabel; case .demo(let media): media.name }
    }
    var pixelWidth: Int {
        switch self { case .library(let asset): asset.pixelWidth; case .demo(let media): Int(media.image.size.width) }
    }
    var pixelHeight: Int {
        switch self { case .library(let asset): asset.pixelHeight; case .demo(let media): Int(media.image.size.height) }
    }
    var duration: Double {
        switch self { case .library(let asset): asset.duration; case .demo(let media): media.duration }
    }
    var metadataSummary: [MediaMetadataField] {
        switch self {
        case .library(let asset): asset.metadataSummary
        case .demo(let media):
            [.init(title: "Filename", value: media.name + (media.videoURL == nil ? ".jpg" : ".mp4")),
             .init(title: "Created", value: "Demo sample"),
             .init(title: "Dimensions", value: "\(pixelWidth) × \(pixelHeight) px"),
             .init(title: "File type", value: media.videoURL == nil ? "JPEG image" : "Video"),
             .init(title: "Duration", value: media.videoURL == nil ? "" : Duration.seconds(media.duration).formatted(.time(pattern: .minuteSecond)))]
                .filter { !$0.value.isEmpty }
        }
    }

    @MainActor func image(edge: CGFloat, download: Bool, fast: Bool = false) async -> UIImage? {
        guard !Task.isCancelled else { return nil }
        switch self {
        case .library(let asset): return await PhotosMedia.image(asset, edge: edge, download: download, fast: fast)
        case .demo(let media): return media.image
        }
    }
    @MainActor func video() async -> AVPlayerItem? {
        guard !Task.isCancelled else { return nil }
        switch self {
        case .library(let asset): return await PhotosMedia.video(asset)
        case .demo(let media): return media.videoURL.map { AVPlayerItem(url: $0) }
        }
    }
    @MainActor func localMetadata() async -> MediaMetadataReport {
        switch self {
        case .library(let asset): return await PhotosMedia.localMetadata(asset)
        case .demo:
            return .init(fields: [
                .init(title: "Description", value: "Demo artwork, evening landscape\n- blur, distortion"),
                .init(title: "Creator", value: "Swipe Gallery synthetic demo")
            ], note: nil)
        }
    }
}

/// Actual practice actions update only the disposable local ledger.
struct DemoGuide: Equatable {
    enum Event: CaseIterable, Hashable {
        case queue, keep, previous, next, zoom, pan, info, more, grid, select, rectangle, slide, burst, compare
        var hint: String {
            switch self {
            case .queue: "Swipe left to queue deletion"
            case .keep: "Swipe right to keep"
            case .previous: "Tap the left edge for the previous item"
            case .next: "Tap the right edge for the next item"
            case .zoom: "Pinch to zoom the media"
            case .pan: "Drag zoomed media to pan"
            case .info: "Hold the photo for information"
            case .more: "Swipe information upward for full metadata"
            case .grid: "Use the grid icon for Gallery"
            case .select: "Tap Select to choose photos"
            case .rectangle: "Drag across a rectangle of thumbnails to select"
            case .slide: "Press, slide and release across an action bar"
            case .burst: "Find the Best Shot group and choose a keeper"
            case .compare: "Choose two photos with the Blend icon"
            }
        }
    }
    private(set) var attempted: Set<Event> = []
    var visible = true
    func hint(among events: [Event]) -> Event? { visible ? events.first(where: { !attempted.contains($0) }) : nil }
    mutating func record(_ event: Event) { attempted.insert(event) }
    mutating func toggle() {
        if visible { visible = false }
        else { attempted.removeAll(); visible = true }
    }
}

/// No GalleryStore, PhotoKit writer, UserDefaults or shared review receipts.
/// All records and generated outputs belong to this session only.
@MainActor final class DemoSession: ObservableObject {
    @Published var media: [DemoMedia] = []
    @Published var ledger = ReviewLedger()
    @Published private(set) var videoError = false
    @Published private(set) var preparingVideo = true
    private var videoStarted = false
    private var closed = false
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("SwipeDemo-" + UUID().uuidString, isDirectory: true)

    init() {
        media = [
            Self.art("demo:1", "Evening landscape", index: 0, size: CGSize(width: 720, height: 900)),
            Self.art("demo:2", "Landscape before edit", index: 1, size: CGSize(width: 900, height: 680)),
            Self.art("demo:3", "Landscape after edit", index: 2, size: CGSize(width: 900, height: 680)),
            Self.art("demo:burst:1", "Burst 1", index: 3, size: CGSize(width: 900, height: 680), burst: true),
            Self.art("demo:burst:2", "Burst 2", index: 4, size: CGSize(width: 900, height: 680), burst: true),
            Self.art("demo:burst:3", "Burst 3", index: 5, size: CGSize(width: 900, height: 680), burst: true),
            Self.art("demo:4", "Tall portrait", index: 6, size: CGSize(width: 680, height: 900)),
            Self.art("demo:5", "Wide landscape", index: 7, size: CGSize(width: 960, height: 540))
        ]
    }
    private static func art(_ id: String, _ name: String, index: Int, size: CGSize, burst: Bool = false) -> DemoMedia {
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        let image = UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let w = size.width, h = size.height
            let hue = burst ? 0.58 : CGFloat(index % 7) / 8
            UIColor(hue: hue, saturation: 0.40, brightness: 0.70, alpha: 1).setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            UIColor(hue: hue + 0.07, saturation: 0.55, brightness: 0.95, alpha: 1).setFill()
            ctx.cgContext.fillEllipse(in: CGRect(x: w * (0.66 + (burst ? CGFloat(index - 4) * 0.03 : 0)), y: h * 0.13, width: w * 0.16, height: w * 0.16))
            for n in 0..<3 {
                UIColor(hue: hue, saturation: 0.34 + CGFloat(n) * 0.10, brightness: 0.50 - CGFloat(n) * 0.11, alpha: 1).setFill()
                let p = UIBezierPath()
                let base = h * (0.73 + CGFloat(n) * 0.08)
                p.move(to: CGPoint(x: 0, y: base))
                p.addLine(to: CGPoint(x: w * 0.22, y: base - h * 0.28))
                p.addLine(to: CGPoint(x: w * 0.52, y: base - h * 0.03))
                p.addLine(to: CGPoint(x: w * 0.78, y: base - h * 0.19))
                p.addLine(to: CGPoint(x: w, y: base - h * 0.02))
                p.addLine(to: CGPoint(x: w, y: h)); p.addLine(to: CGPoint(x: 0, y: h)); p.close(); p.fill()
            }
        }
        return .init(id: id, name: name, image: image, burst: burst)
    }

    func makeVideo() async {
        guard !videoStarted, !closed, media.count >= 3 else { return }
        videoStarted = true
        defer { preparingVideo = false }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let settings = ComparisonTimeline.Settings(baseHold: 0.4, fadeToBlend: 0.2, blendHold: 0.3, fadeToFull: 0.2, fullHold: 0.5, fadeBack: 0.2)
            let a = media[1].image, b = media[2].image
            let url = try await PhotoComparisonExporter.export(a: a, b: b, settings: settings) { _ in }
            defer { try? FileManager.default.removeItem(at: url) }
            guard !closed, !Task.isCancelled else { return }
            let target = folder.appendingPathComponent("Demo-clip.mp4")
            try FileManager.default.moveItem(at: url, to: target)
            media.append(.init(id: "demo:video", name: "Demo clip", image: a, videoURL: target,
                               duration: ComparisonTimeline(settings: settings).duration))
        } catch { if !closed && !Task.isCancelled { videoError = true } }
    }

    func crop(_ draft: CropSession, id: String) -> Bool {
        guard !closed, let index = media.firstIndex(where: { $0.id == id }),
              media[index].videoURL == nil, draft.acceptsSource(assetID: id, fingerprint: media[index].fingerprint),
              let data = media[index].image.jpegData(compressionQuality: 1) else { return false }
        let source = folder.appendingPathComponent(UUID().uuidString + ".jpg")
        let output = folder.appendingPathComponent(UUID().uuidString + ".jpg")
        defer { try? FileManager.default.removeItem(at: source); try? FileManager.default.removeItem(at: output) }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: source)
            _ = try PhotoCropRenderer.render(source: source, orientation: 1, crop: draft, output: output)
            guard let image = UIImage(data: try Data(contentsOf: output)) else { return false }
            media[index].image = image; media[index].revision += 1
            ledger.record(.cropped, for: id)
            return true
        } catch { return false }
    }
    func rotatePhoto(_ id: String) {
        guard !closed, let index = media.firstIndex(where: { $0.id == id }), media[index].videoURL == nil else { return }
        let input = media[index].image, size = CGSize(width: input.size.height, height: input.size.width)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        let result = UIGraphicsImageRenderer(size: size, format: format).image { context in
            context.cgContext.translateBy(x: size.width, y: 0)
            context.cgContext.rotate(by: .pi / 2)
            input.draw(in: CGRect(origin: .zero, size: input.size))
        }
        media[index].image = result; media[index].revision += 1
    }
    func cropVideo(_ edit: ReviewMediaTransform, id: String) async -> Bool {
        guard !closed, let original = media.first(where: { $0.id == id }), let url = original.videoURL else { return false }
        let output = folder.appendingPathComponent(UUID().uuidString + ".mov")
        var retain = false
        defer { if !retain { try? FileManager.default.removeItem(at: output) } }
        do {
            let video = try await ReviewVideoPreview.prepare(AVURLAsset(url: url))
            _ = try await video.exportCopy(selection: edit, to: output)
            guard !closed, !Task.isCancelled, let index = media.firstIndex(where: { $0.fingerprint == original.fingerprint }) else { return false }
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: output))
            generator.appliesPreferredTrackTransform = true
            let poster = try await generator.image(at: .zero).image
            guard !closed, !Task.isCancelled, media.indices.contains(index), media[index].fingerprint == original.fingerprint else { return false }
            media[index].videoURL = output; media[index].image = UIImage(cgImage: poster); media[index].revision += 1
            retain = true
            return true
        } catch { return false }
    }
    func emptyQueue() {
        guard !closed else { return }
        let ids = Set(ledger.pending)
        for id in ids { ledger.record(.deleted, for: id) }
        media.removeAll { ids.contains($0.id) }
    }
    func close() {
        closed = true
        try? FileManager.default.removeItem(at: folder)
    }
}

struct DemoGalleryView: View {
    let onClose: () -> Void
    @StateObject private var session = DemoSession()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Namespace private var motion
    @State private var grid = false
    @State private var keptOnly = false
    @State private var inspecting = false
    @State private var reviewResumeID: String? = "demo:1"
    @State private var browseArrival: (fingerprint: String, direction: ReviewBrowseDirection)?
    @State private var selectedID: String? = "demo:1"
    @State private var scrollAnchor: String?
    @State private var selection: Set<String>?
    @State private var selectionPreview = GallerySelectionPreview<String>()
    @State private var panel: CardPanel = .none
    @State private var crop: CropSession?
    @State private var preparation: CropPreparation?
    @State private var videoEdit: ReviewMediaTransform?
    @State private var videoSession: UUID?
    @State private var videoReady = false
    @State private var copying = false
    @State private var copyTask: Task<Void, Never>?
    @State private var guide = DemoGuide()
    @State private var burst = false
    @State private var fade: [String]? = nil
    @State private var pair: [DemoMedia] = []
    @State private var showCompare = false
    @State private var showQueue = false
    @State private var confirmQueueDeletion = false
    @State private var cropBatch: CropBatch?
    @State private var showHistory = false
    @State private var batchRate = false
    @State private var message: String?

    private var current: DemoMedia? { session.media.first { $0.id == selectedID } }
    private var editing: Bool { crop != nil || videoEdit != nil }
    private var displayedSelection: Set<String>? { selection == nil ? nil : selectionPreview.selected ?? selection }
    private var burstMedia: [DemoMedia] { session.media.filter { $0.burst && session.ledger.decisions[$0.id] == nil } }

    private func animate(_ action: () -> Void) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: GalleryMotion.quickFadeSeconds), action)
    }
    private func mark(_ event: DemoGuide.Event) { guide.record(event) }
    private func openGrid() {
        guard !copying, !editing else { return }
        mark(.grid); animate {
            if !grid && !inspecting && !keptOnly { reviewResumeID = selectedID }
            panel = .none; scrollAnchor = selectedID; grid = true; keptOnly = false; inspecting = false
        }
    }
    private func openReview(_ item: DemoMedia, inspecting nextInspection: Bool = false, direction: ReviewBrowseDirection? = nil) {
        animate { panel = .none; crop = nil; videoEdit = nil; selectedID = item.id; browseArrival = direction.map { (item.fingerprint, $0) }; inspecting = nextInspection; grid = false; selection = nil; selectionPreview.invalidate() }
    }
    private func decide(_ action: ReviewLedger.Action, id: String) {
        guard !editing, !copying, session.media.contains(where: { $0.id == id }) else { return }
        mark(action == .kept ? .keep : .queue)
        if session.ledger.decisions[id] != action { session.ledger.record(action, for: id) }
        panel = .none
        if inspecting { openGrid(); return }
        if let position = session.media.firstIndex(where: { $0.id == id }) {
            let candidates = session.media.suffix(from: position + 1) + session.media.prefix(position)
            selectedID = candidates.first { keptOnly ? session.ledger.decisions[$0.id] == .kept : session.ledger.decisions[$0.id] == nil }?.id
        }
    }
    private func undo() {
        guard let entry = session.ledger.undoTarget else { return }
        let ids = session.ledger.intactBestShotUndoIDs(for: entry) ?? [entry.assetID]
        for id in ids { session.ledger.record(.returned, for: id) }
        if let item = session.media.first(where: { $0.id == entry.assetID }) { keptOnly = false; openReview(item) }
    }
    private func browse(_ direction: ReviewBrowseDirection) -> Bool {
        let items = session.media.filter { item in
            inspecting || (keptOnly ? session.ledger.decisions[item.id] == .kept : session.ledger.decisions[item.id] == nil)
        }
        guard let index = items.firstIndex(where: { $0.id == selectedID }),
              let next = direction.destination(from: index, count: items.count) else { return false }
        mark(direction == .next ? .next : .previous); openReview(items[next], inspecting: inspecting, direction: direction); return true
    }
    private func exit() {
        // Only a disposable render can be active here. Cancel it and discard
        // the sandbox immediately; the renderer checks session/fingerprint
        // again before publishing a result.
        copyTask?.cancel(); session.close(); onClose()
    }
    private func beginCrop(_ item: DemoMedia) {
        panel = .none
        if item.videoURL != nil {
            videoEdit = .init(); videoSession = UUID(); videoReady = false
        } else {
            crop = CropSession(assetID: item.id, sourceSize: item.image.size, sourceFingerprint: item.fingerprint)
        }
    }
    private func endEdit() { crop = nil; preparation = nil; videoEdit = nil; videoSession = nil }
    private func cancelEdit() {
        guard !copying else { return }
        endEdit(); if cropBatch != nil { advanceBatch() }
    }
    private func beginBatch(_ ids: Set<String>) {
        guard !selectionPreview.isActive else { return }
        cropBatch = CropBatch(ids: session.media.filter { ids.contains($0.id) }.map(\.id))
        openBatchItem()
    }
    private func advanceBatch() { cropBatch?.advance(); openBatchItem() }
    private func openBatchItem() {
        guard let id = cropBatch?.currentID, let item = session.media.first(where: { $0.id == id }) else {
            cropBatch = nil; grid = true; selection = nil; return
        }
        openReview(item); beginCrop(item)
    }

    private func rotate(_ item: DemoMedia) {
        if item.videoURL == nil { session.rotatePhoto(item.id) }
        else { beginCrop(item); videoEdit?.rotateClockwise() }
    }
    private func saveVideo(_ item: DemoMedia) {
        guard let edit = videoEdit, edit.hasChanges, !copying else { return }
        copying = true
        copyTask = Task { @MainActor in
            let success = await session.cropVideo(edit, id: item.id)
            copying = false; copyTask = nil
            if success { endEdit(); if cropBatch != nil { advanceBatch() } } else if !Task.isCancelled { message = "Demo copy could not be created." }
        }
    }
    private func choose(_ item: DemoMedia) {
        if var picks = fade {
            guard item.videoURL == nil else { return }
            if let index = picks.firstIndex(of: item.id) { picks.remove(at: index) }
            else if picks.count < 2 { picks.append(item.id) }
            fade = picks
        } else if var items = selection {
            selectionPreview.invalidate()
            if !items.insert(item.id).inserted { items.remove(item.id) }
            selection = items
        } else { openReview(item, inspecting: true) }
    }
    private func startComparison() {
        guard let ids = fade, ids.count == 2, ids[0] != ids[1] else { return }
        pair = ids.compactMap { id in session.media.first { $0.id == id && $0.videoURL == nil } }
        guard pair.count == 2 else { return }
        mark(.compare); showCompare = true
    }

    var body: some View {
        let snapshots = session.media
        VStack(spacing: 8) {
            header
            if copying {
                ProgressView("Creating demo copy…").font(.caption).accessibilityIdentifier("demo-copy-progress")
            } else if grid && session.preparingVideo {
                Label("Preparing demo clip…", systemImage: "film").font(.caption).foregroundStyle(GalleryTheme.secondary)
            } else if grid && session.videoError {
                Text("Demo clip unavailable. Reopen Demo to retry.").font(.caption).foregroundStyle(GalleryTheme.secondary)
            }
            if burst {
                BestShotView(source: .demo(burstMedia), onClose: { burst = false }) { decision, _ in
                    guard session.ledger.recordBestShot(decision, resolvedIDs: burstMedia.map(\.id), thumbnails: [:]) else { return "The sample group changed." }
                    mark(.burst)
                    selectedID = session.media.first { session.ledger.decisions[$0.id] == nil }?.id
                    return nil
                }
            } else if grid {
                GalleryMediaGrid(items: GalleryMediaItems(count: snapshots.count, sourceID: ObjectIdentifier(session), element: { .demo(snapshots[$0]) }),
                    decisions: session.ledger.decisions, selection: fade.map { Set($0) } ?? displayedSelection,
                    activate: { if case .demo(let item) = $0 { choose(item) } }, select: { if case .demo(let item) = $0 {
                        if fade == nil && selection == nil { selection = [] }
                        choose(item)
                    } }, dragSelection: { event, source in
                        guard fade == nil, let baseline = selection, source == ObjectIdentifier(session) else { return }
                        switch event {
                        case .began(let token): selectionPreview.begin(token, committed: baseline)
                        case .changed(let token, let adding, let removing): selectionPreview.change(token, adding: adding, removing: removing)
                        case .ended(let token): if let committed = selectionPreview.finish(token) { selection = committed; mark(.rectangle) }
                        case .cancelled(let token): selectionPreview.cancel(token)
                        }
                    }, scrollAnchor: $scrollAnchor, motion: reduceMotion ? nil : motion, matchedAssetID: selectedID,
                    allowsDragSelection: fade == nil, comparisonSelection: fade)
                    .safeAreaInset(edge: .bottom, spacing: 0) { if fade == nil && selection == nil { navigation } }
                    .overlay(alignment: .top) {
                        if let event = guide.hint(among: [.select, .rectangle, .slide, .compare]) {
                            Text(event.hint).font(.footnote.weight(.medium)).padding(8)
                                .galleryGlass(in: Capsule()).padding(10).allowsHitTesting(false)
                        }
                    }
            } else if let item = current {
                card(item)
                    .id(item.fingerprint)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.horizontal, 6)
                    .overlay { guideOverlay }
            } else {
                VStack(spacing: 14) {
                    ContentUnavailableView("Demo complete", systemImage: "checkmark.circle",
                        description: Text("Only the sample library changed. Your photos are untouched."))
                    GalleryCompletionAction(title: "Review kept", symbol: "checkmark", tint: GalleryTheme.keep) {
                        keptOnly = true; inspecting = false; selectedID = session.ledger.keptIDs.first
                    }.disabled(!session.ledger.hasKept)
                    GalleryCompletionAction(title: "Open gallery", symbol: "square.grid.2x2", tint: GalleryTheme.ink, action: openGrid)
                }.frame(maxHeight: .infinity)
            }
            if grid && !burst {
                if fade != nil {
                    GalleryComparisonStartButton(enabled: fade?.count == 2, action: startComparison)
                } else if let chosen = displayedSelection {
                    ReviewDock {
                        GallerySlidingActions(items: [
                            .init(symbol: "xmark", title: "Remove", identifier: "bulk-delete", style: .delete, enabled: !chosen.isEmpty && !selectionPreview.isActive) { batch(.queued, ids: chosen) },
                            .init(symbol: "crop", title: "Crop", identifier: "bulk-crop", enabled: !chosen.isEmpty && !selectionPreview.isActive) { beginBatch(chosen) },
                            .init(symbol: "star", title: "Rate", identifier: "bulk-rate", style: .favourite, enabled: !chosen.isEmpty && !selectionPreview.isActive) { batchRate = true },
                            .init(symbol: "checkmark", title: "Keep", identifier: "bulk-keep", style: .keep, enabled: !chosen.isEmpty && !selectionPreview.isActive) { batch(.kept, ids: chosen) }
                        ], context: "demo-selection-\(chosen.sorted())", onSlide: { mark(.slide) })
                    }
                }
            } else if !burst, let item = current {
                ReviewDock { GallerySlidingActions(items: dockItems(item), context: "demo-review-\(item.fingerprint)-\(panel)-\(editing)", onSlide: { mark(.slide) }) }
            }
        }
        .frame(maxWidth: grid ? .infinity : 650, maxHeight: .infinity)
        .padding(.bottom, grid ? 0 : 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(GalleryTheme.canvas.ignoresSafeArea())
        .foregroundStyle(GalleryTheme.ink)
        .preferredColorScheme(.dark)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("demo-gallery")
        .interactiveDismissDisabled(true)
        .task { await session.makeVideo() }
        .fullScreenCover(isPresented: $showCompare, onDismiss: { fade = nil; pair = [] }) {
            if pair.count == 2 { FadeComparisonScreen(first: .demo(pair[0]), second: .demo(pair[1]), onClose: { showCompare = false }) }
        }
        .sheet(isPresented: $showQueue) { queueSheet }
        .sheet(isPresented: $showHistory) { historySheet }
        .confirmationDialog("Rate selected demo items", isPresented: $batchRate) {
            ForEach(0...5, id: \.self) { stars in Button(stars == 0 ? "Clear ratings" : "\(stars) stars") {
                for id in selection ?? [] { session.ledger.rate(id, stars: stars) }; selection = nil
            } }
        }
        .alert("Demo", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") { message = nil }
        } message: { Text(message ?? "") }
    }

    private var header: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 5) { title.fixedSize(); Spacer(minLength: 4); headerControls }
            VStack(alignment: .leading, spacing: 4) { title; HStack { Spacer(minLength: 0); headerControls } }
        }.padding(.horizontal, 16).padding(.top, 5)
    }
    private var title: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(grid ? (fade.map { $0.isEmpty ? "Choose photo A" : $0.count == 1 ? "Choose photo B" : "Compare photos" }
                        ?? displayedSelection.map { "\($0.count) selected" } ?? "Gallery")
                      : keptOnly ? "Review kept" : "Review").font(.title2.weight(.bold)).tracking(-0.45)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier(grid ? "gallery-selection-count" : "demo-review-title")
            Text("Demo · " + (grid ? "\(session.media.count) samples" : current?.name ?? "Complete"))
                .font(.caption.monospacedDigit()).foregroundStyle(GalleryTheme.secondary)
        }
    }
    private var headerControls: some View {
        HStack(spacing: 5) {
            GalleryControlGroup {
                GallerySlidingActions(items: headerItems, context: "demo-header-\(grid)-\(editing)-\(fade != nil)-\(selection != nil)", compact: true, onSlide: { mark(.slide) })
            }.fixedSize(horizontal: true, vertical: false)
            if grid && !burst {
                if selection != nil || fade != nil {
                    GalleryHeaderTextButton(title: "Cancel") { fade = nil; selection = nil; selectionPreview.invalidate() }
                } else {
                    GalleryHeaderTextButton(title: "Select") { selection = []; mark(.select) }
                }
            }
        }
    }
    private var headerItems: [GalleryActionItem] {
        var items: [GalleryActionItem] = []
        if editing { items.append(.init(symbol: "chevron.left", title: "Back", identifier: "edit-back", enabled: !copying, iconOnly: true, action: cancelEdit)) }
        else if grid {
            if fade == nil && selection == nil {
                items.append(.init(symbol: "circle.lefthalf.filled", title: "Blend photos", identifier: "open-fade-comparison", iconOnly: true) { fade = [] })
            }
        } else if current != nil {
            items.append(.init(symbol: "info.circle", title: "Show information", identifier: "metadata", iconOnly: true) {
                panel = panel == .details ? .none : .details; mark(.info)
            })
        }
        items.append(.init(symbol: "trash", title: "Deletion queue", identifier: "queue", style: session.ledger.pending.isEmpty ? .standard : .delete, enabled: !editing && !copying, value: session.ledger.pending.count.formatted(), iconOnly: true,
            badge: session.ledger.pending.isEmpty ? nil : String(session.ledger.pending.count)) { showQueue = true })
        items.append(.init(symbol: "clock.arrow.circlepath", title: "Review history", identifier: "gallery-history", enabled: !editing && !copying, iconOnly: true) { showHistory = true })
        items.append(.init(symbol: "gearshape", title: "Exit Demo", identifier: "gallery-settings", iconOnly: true, action: exit))
        return items
    }
    private var navigation: some View {
        GalleryRouteDock(selected: grid ? 1 : 0) { destination in
            if destination == 0 {
                let eligible = session.media.filter { session.ledger.decisions[$0.id] == nil }
                selectedID = eligible.first(where: { $0.id == reviewResumeID })?.id ?? eligible.first?.id
                grid = false; inspecting = false; keptOnly = false; selection = nil; fade = nil
            }
            else { openGrid() }
        }.frame(maxWidth: 240).padding(.horizontal, 16)
            .accessibilityElement(children: .contain).accessibilityIdentifier("gallery-navigation-dock")
    }

    private var guideOverlay: some View {
        VStack(spacing: 8) {
            if let event = guide.hint(among: [.queue, .keep, .previous, .next, .zoom, .pan, .info, .more, .grid, .slide, .burst, .compare]) {
                Text(event.hint).font(.footnote.weight(.medium)).padding(.horizontal, 12).padding(.vertical, 8)
                    .galleryGlass(in: Capsule()).accessibilityIdentifier("demo-gesture-hint")
            }
            Spacer(minLength: 0)
            if guide.visible && panel == .none && !editing {
                HStack { Label("Queue", systemImage: "arrow.left"); Spacer(); Label("Keep", systemImage: "arrow.right") }
                    .font(.caption.weight(.medium)).padding(8)
                    .galleryGlass(in: Capsule()).padding(.bottom, 60)
            }
        }.frame(maxWidth: 350, maxHeight: .infinity).padding(10).allowsHitTesting(false)
    }

    private func card(_ item: DemoMedia) -> some View {
        let cropBinding = crop.map { draft in
            ReviewCropBinding(session: Binding(get: { crop ?? draft }, set: { if crop?.sessionID == $0.sessionID { crop = $0 } }), prepared: $preparation)
        }
        return ReviewCard(asset: .demo(item), cropEdit: cropBinding,
            photoCropWaitingToReload: false, photoCropReceiptUnconfirmed: false, photoCropFeedback: nil,
            transformEdit: videoEdit, transformSessionID: videoSession,
            onCycleVideoTemplate: videoEdit == nil ? nil : { videoEdit?.cycleFraming() },
            onRotateVideoCrop: videoEdit == nil ? nil : { videoEdit?.rotateClockwise() },
            onVideoFreeform: videoEdit == nil ? nil : { videoEdit?.setFreeformRect($0) },
            videoCropReady: videoReady && !copying, transformCopyBlocked: copying, quickRotationTurns: 0,
            onPreviewReady: { videoReady = $0 }, disabled: copying, practiceOnly: false,
            onPresentationAppeared: { _, _ in }, onPresentationChanged: { _, _ in }, onPresentationDeparted: { _ in },
            stars: session.ledger.ratings[item.id, default: 0], panel: $panel,
            crop: { beginCrop(item) }, transformCopy: { rotate(item) },
            bestShot: item.burst && burstMedia.count >= 2 ? { burst = true } : nil,
            browseDirection: browseArrival?.fingerprint == item.fingerprint ? browseArrival?.direction : nil, browse: browse, galleryNavigationAllowed: !copying && !editing,
            showGrid: openGrid, motion: reduceMotion ? nil : motion, nudge: 0,
            decide: { action, _ in decide(action, id: item.id) }, rate: { session.ledger.rate(item.id, stars: $0) },
            demoGuide: { guide.toggle() }, demoGesture: mark)
    }

    private func dockItems(_ item: DemoMedia) -> [GalleryActionItem] {
        if let draft = crop {
            let mode = draft.placement.mode
            return [
                .init(symbol: "xmark", title: cropBatch == nil ? "Cancel" : "Skip", identifier: "cancel-crop", style: .delete, glyphOnlyTint: true, action: cancelEdit),
                .init(symbol: "arrow.uturn.backward", title: "Return", identifier: "undo-crop", enabled: draft.canUndo) { crop?.undo() },
                .init(symbol: mode == .locked ? "lock" : mode == .freeform ? "crop" : "aspectratio", title: LocalizedStringKey(mode.label), identifier: "crop-ratio", style: mode == .locked ? .favourite : .standard, value: mode.label) { crop?.cycleFrameMode() },
                .init(symbol: "checkmark", title: "Save", identifier: "save-crop", style: .keep) {
                    if session.crop(draft, id: item.id) { endEdit(); if cropBatch != nil { advanceBatch() } } else { message = "Demo crop could not be rendered." }
                }
            ]
        }
        if let edit = videoEdit {
            let mode = edit.frameMode
            return [
                .init(symbol: "xmark", title: copying ? "Stop" : cropBatch == nil ? "Cancel" : "Skip", identifier: "cancel-media-copy", style: .delete) { if copying { copyTask?.cancel() } else { cancelEdit() } },
                .init(symbol: "arrow.counterclockwise", title: "Reset", identifier: "reset-media-copy", enabled: !copying && edit.hasChanges) { videoEdit = .init() },
                .init(symbol: mode == .locked ? "lock" : mode == .freeform ? "crop" : "aspectratio", title: LocalizedStringKey(mode.label), identifier: "video-crop-ratio-mode", enabled: videoReady && !copying) {
                    videoEdit?.cycleFrameMode(displaySize: item.image.size)
                },
                .init(symbol: "checkmark", title: copying ? "Copy in progress" : "Save copy", identifier: "save-media-copy", style: .keep, enabled: !copying && videoReady && edit.hasChanges) { saveVideo(item) }
            ]
        }
        return [
            .init(symbol: "xmark", title: "Delete", identifier: "delete", style: .delete, accessibilityTitle: "Queue for deletion") { decide(.queued, id: item.id) },
            .init(symbol: "arrow.uturn.backward", title: "Return", identifier: "undo", enabled: session.ledger.undoTarget != nil, action: undo),
            .init(symbol: session.ledger.ratings[item.id] != nil || panel == .rating ? "star.fill" : "star", title: "Favourite", identifier: "rate", style: .favourite) { panel = panel == .rating ? .none : .rating },
            .init(symbol: "checkmark", title: "Keep", identifier: "keep", style: .keep) { decide(.kept, id: item.id) }
        ]
    }

    private func batch(_ action: ReviewLedger.Action, ids: Set<String>) {
        for item in session.media where ids.contains(item.id) && session.ledger.decisions[item.id] != action { session.ledger.record(action, for: item.id) }
        selectionPreview.invalidate(); selection = nil
    }

    private var queueSheet: some View {
        NavigationStack {
            List {
                ForEach(session.media.filter { session.ledger.pending.contains($0.id) }, id: \.id) { item in
                    HStack { Text(item.name); Spacer(); Button("Return") { session.ledger.record(.returned, for: item.id) }.buttonStyle(.borderless) }
                }
                if !session.ledger.pending.isEmpty {
                    Button("Delete queued items…", role: .destructive) { confirmQueueDeletion = true }
                        .accessibilityIdentifier("demo-delete-queue")
                }
                if session.ledger.pending.isEmpty { ContentUnavailableView("Nothing queued", systemImage: "trash") }
            }.navigationTitle("Demo deletion queue")
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showQueue = false } } }
                .confirmationDialog("Delete only queued demo samples?", isPresented: $confirmQueueDeletion, titleVisibility: .visible) {
                    Button("Delete demo samples", role: .destructive) {
                        session.emptyQueue()
                        if current == nil { selectedID = session.media.first { session.ledger.decisions[$0.id] == nil }?.id }
                        selectionPreview.invalidate(); selection = nil
                    }
                    Button("Cancel", role: .cancel) {}
                } message: { Text("Your Photos library is not affected.") }
        }
    }
    private var historySheet: some View {
        NavigationStack {
            List(session.ledger.history.reversed()) { entry in
                VStack(alignment: .leading) { Text(session.media.first { $0.id == entry.assetID }?.name ?? "Sample"); Text(entry.action == .deleted ? "Removed from demo" : entry.action.label).font(.caption) }
            }.navigationTitle("Demo review history")
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { showHistory = false } } }
        }
    }
}
