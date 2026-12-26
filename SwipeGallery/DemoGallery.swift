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
    // Fixed synthetic sample dates, never inferred from or stored in Photos.
    var creationDate: Date? = nil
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
    enum Placement: Equatable { case center, leading, trailing, topTrailing, bottom, bottomLeading, bottomTrailing }
    enum Event: CaseIterable, Hashable {
        case queue, keep, previous, next, zoom, pan, info, more, grid, select, rectangle, burst, compare
        var placement: Placement {
            switch self {
            case .queue, .keep, .zoom, .pan, .info, .rectangle: .center
            case .previous: .leading
            case .next: .trailing
            case .select: .topTrailing
            case .more: .bottom
            case .grid: .bottomLeading
            case .burst, .compare: .bottomTrailing
            }
        }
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
            case .grid: "Tap Library in the bottom-left pill"
            case .select: "Tap Select to choose photos"
            case .rectangle: "Drag across a rectangle of thumbnails to select"
            case .burst: "Open Actions, choose Best Shot"
            case .compare: "Open Actions, choose Blend photos"
            }
        }
    }
    struct MediaState: Equatable {
        let zoomed: Bool
        let ready: Bool
    }
    private(set) var attempted: Set<Event> = []
    var visible = true
    func hint(among events: [Event]) -> Event? { visible ? events.first(where: { !attempted.contains($0) }) : nil }
    func showSwipeCue(_ event: Event) -> Bool {
        visible && (event == .queue || event == .keep) && !attempted.contains(event)
    }
    /// Only teach a gesture that is usable on the actual current surface.
    func reviewHint(media: MediaState, canPrevious: Bool, canNext: Bool, canBestShot: Bool) -> Event? {
        guard media.ready else { return nil }
        if media.zoomed { return hint(among: [.pan]) }
        var events: [Event] = [.queue, .keep, .zoom]
        if canPrevious { events.append(.previous) }
        if canNext { events.append(.next) }
        events.append(contentsOf: [.info, .grid])
        if canBestShot { events.append(.burst) }
        return hint(among: events)
    }
    func galleryHint(selecting: Bool, comparing: Bool, selectedCount: Int = 0, showsCTA: Bool = true) -> Event? {
        if comparing { return selectedCount >= 2 && !showsCTA ? nil : hint(among: [.compare]) }
        return hint(among: selecting ? [.rectangle] : [.select, .compare])
    }
    func comparisonInstruction(selectedCount: Int) -> (text: String, placement: Placement) {
        switch selectedCount {
        case ...0: ("Choose photo A", .center)
        case 1: ("Choose photo B", .center)
        default: ("Tap Compare A and B", .bottom)
        }
    }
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
        return .init(id: id, name: name, image: image, burst: burst,
                     creationDate: Date(timeIntervalSince1970: 1_767_225_600 + Double(index / 3) * 86_400 + Double(index) * 90))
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
                               duration: ComparisonTimeline(settings: settings).duration,
                               creationDate: Date(timeIntervalSince1970: 1_767_484_800)))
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
    // Read-only snapshot of the actual user preference; Demo never stores it.
    let skipConfirmation: Bool
    let onClose: () -> Void
    @StateObject private var session = DemoSession()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @Namespace private var motion
    @State private var grid = false
    @State private var keptOnly = false
    @State private var keptPass: KeptReviewPass<String>?
    @State private var keptResumeID: String?
    @State private var inspecting = false
    @State private var reviewResumeID: String? = "demo:1"
    @State private var browseArrival: (fingerprint: String, direction: ReviewBrowseDirection)?
    @State private var selectedID: String? = "demo:1"
    @State private var scrollAnchor: String?
    @State private var libraryFilter: GalleryLibraryFilter = .all
    @State private var showingSelectedOnly = false
    @State private var libraryAnchorBeforeSelection: String?
    @State private var libraryJumpToken = UUID()
    @State private var reviewLayer = GalleryReviewLayerState()
    @State private var trackedTileFrame: CGRect?
    @State private var trackedTileIdentity: String?
    @State private var pendingTileActivation: (String, CGRect)?
    @State private var reviewLayerTask: Task<Void, Never>?
    @State private var libraryHeaderOpacity: Double = 1
    @StateObject private var libraryHeaderMotion = GalleryLibraryHeaderMotion()
    @State private var libraryHeaderHeight: CGFloat = 88
    @State private var libraryVisibleDates = ""
    @State private var selection: Set<String>?
    @State private var bulkIntent: GalleryBulkIntent = .queue
    @State private var carouselWindow = ReviewCarouselWindow<DemoMedia>()
    @State private var carouselScrubInvalidated = false
    @State private var reviewDockHeight: CGFloat = 81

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
    // Projection of the actual ReviewCard zoom/media state, keyed so a stale
    // card callback cannot select a lesson for its replacement.
    @State private var guideMedia: (fingerprint: String, state: DemoGuide.MediaState)?
    @State private var burst = false
    @State private var fade: [String]? = nil
    @State private var pair: [DemoMedia] = []
    @State private var showCompare = false
    @State private var showQueue = false
    @State private var confirmQueueDeletion = false
    @State private var cropBatch: CropBatch?
    @State private var showHistory = false
    @State private var batchRate = false
    @State private var pendingBulkRotation: [DemoMedia] = []
    @State private var confirmBulkRotation = false
    @State private var bulkRotation: ReviewBulkRotation<DemoMedia>?
    @State private var message: String?

    private var current: DemoMedia? { session.media.first { $0.id == selectedID } }
    private var visibleSamples: [DemoMedia] {
        if showingSelectedOnly, let selection { return session.media.filter { selection.contains($0.id) } }
        return session.media.filter { libraryFilter.includes(.demo($0), ledger: session.ledger) }
    }
    private func restoreFullSelectionView() {
        guard showingSelectedOnly else { return }
        showingSelectedOnly = false; scrollAnchor = libraryAnchorBeforeSelection; libraryAnchorBeforeSelection = nil
        libraryVisibleDates = ""; libraryHeaderMotion.reset()
        if scrollAnchor == nil { libraryJumpToken = UUID() }
    }
    private func toggleSelectedLibrary() {
        guard let selection, !selection.isEmpty, !selectionPreview.isActive else { return }
        if showingSelectedOnly { restoreFullSelectionView() }
        else {
            libraryAnchorBeforeSelection = scrollAnchor; showingSelectedOnly = true
            if !selection.contains(scrollAnchor ?? "") { scrollAnchor = visibleSamples.last?.id }
            libraryVisibleDates = ""; libraryHeaderMotion.reset()
        }
    }
    private func selectionDock(_ chosen: Set<String>) -> some View {
        let enabled = !chosen.isEmpty && !selectionPreview.isActive && !copying
        let items: [GalleryActionItem] = [
            .init(symbol: "trash", title: "Queue selected for deletion", identifier: "bulk-delete", style: .delete, enabled: enabled) { batch(.queued, ids: chosen) },
            .init(symbol: "crop", title: "Crop", identifier: "bulk-crop", enabled: enabled) { beginBatch(chosen) },
            .init(symbol: "rotate.right", title: "Rotate Selected", identifier: "bulk-rotate", enabled: enabled, action: rotateSelection),
            .init(symbol: "star", title: "Rate Selected", identifier: "bulk-rate", enabled: enabled) { batchRate = true },
            .init(symbol: "checkmark", title: "Keep", identifier: "bulk-keep", style: .keep, enabled: enabled) { batch(.kept, ids: chosen) }
        ]
        let primary = items.first(where: { $0.identifier == bulkIntent.rawValue }) ?? items[0]
        let exitSelection = GalleryActionItem(symbol: "xmark", title: "Exit selection", identifier: "bulk-exit", action: cancelLibrarySelection)
        let exitDemo = GalleryActionItem(symbol: "gearshape", title: "Exit Demo", identifier: "gallery-settings", action: exit)
        return GalleryLibrarySelectionDock(count: chosen.count, showingSelected: showingSelectedOnly,
            queueCount: session.ledger.pending.count.formatted(), primary: primary,
            actions: items.filter { $0.identifier != primary.identifier } + [exitSelection, exitDemo],
            canShowSelected: enabled, toggle: toggleSelectedLibrary)
            .disabled(copying)
    }

    private func cancelLibrarySelection() {
        guard !copying else { return }
        animate {
            selectionPreview.invalidate(); selection = nil
            restoreFullSelectionView(); bulkIntent = .queue
        }
    }

    private func selectLibraryFilter(_ filter: GalleryLibraryFilter) {
        guard selection == nil, fade == nil, filter != libraryFilter else { return }
        libraryFilter = filter; selectionPreview.invalidate(); scrollAnchor = nil
        libraryJumpToken = UUID(); libraryHeaderMotion.reset(); libraryHeaderOpacity = 1; libraryVisibleDates = ""
    }
    private func updateLibraryScroll(_ offset: CGFloat) {
        if let next = libraryHeaderMotion.nextOpacity(offset: offset, current: libraryHeaderOpacity) {
            libraryHeaderOpacity = next
        }
    }
    private func jumpLibraryToLatest() {
        guard grid, selection == nil, fade == nil else { return }
        libraryHeaderMotion.reset(); libraryHeaderOpacity = 1; libraryJumpToken = UUID()
    }
    private var editing: Bool { crop != nil || videoEdit != nil }
    private var displayedSelection: Set<String>? { selection == nil ? nil : selectionPreview.selected ?? selection }
    private var burstMedia: [DemoMedia] { session.media.filter { $0.burst && session.ledger.decisions[$0.id] == nil } }
    private var currentGuideMedia: DemoGuide.MediaState {
        guard let guideMedia, guideMedia.fingerprint == current?.fingerprint else { return .init(zoomed: false, ready: false) }
        return guideMedia.state
    }
    private var reviewBrowseMedia: [DemoMedia] { session.media.filter { item in inspecting || session.ledger.decisions[item.id] == nil } }
    private func canBrowseGuide(_ direction: ReviewBrowseDirection) -> Bool {
        if keptOnly { return keptPass?.canBrowse(direction) == true }
        let items = reviewBrowseMedia
        guard let index = items.firstIndex(where: { $0.id == selectedID }) else { return false }
        return direction.destination(from: index, count: items.count) != nil
    }
    private var primaryReviewHint: DemoGuide.Event? {
        guide.reviewHint(media: currentGuideMedia, canPrevious: canBrowseGuide(.previous),
                         canNext: canBrowseGuide(.next), canBestShot: current?.burst == true && burstMedia.count >= 2)
    }
    private func animate(_ action: () -> Void) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: GalleryMotion.quickFadeSeconds), action)
    }
    private func mark(_ event: DemoGuide.Event) { guide.record(event) }
    private func openGrid() {
        guard !copying, !editing else { return }
        mark(.grid); animate {
            if !grid && !inspecting && !keptOnly { reviewResumeID = selectedID }
            if keptOnly { keptResumeID = keptPass?.current; keptPass = nil }
            guideMedia = nil; panel = .none
            if visibleSamples.contains(where: { $0.id == selectedID }) {
                if trackedTileIdentity != selectedID || trackedTileFrame == nil { scrollAnchor = selectedID }
            }
            else if scrollAnchor == nil { libraryJumpToken = UUID() }
            libraryHeaderMotion.reset(); libraryHeaderOpacity = 1
            grid = true; keptOnly = false; inspecting = false
        }
    }
    private func trackLibraryTile(_ id: String, frame: CGRect) {
        guard current?.id == id else { return }
        guard !frame.isEmpty else {
            if trackedTileIdentity == id { trackedTileIdentity = nil; trackedTileFrame = nil }
            if reviewLayer.phase == .dragging { reviewLayer.target = nil }
            return
        }
        trackedTileIdentity = id; trackedTileFrame = frame
        if reviewLayer.phase == .dragging { reviewLayer.target = frame }
    }

    private func anchorReviewLibrary() {
        guard !grid, let item = current else { return }
        if trackedTileIdentity != item.id { trackedTileIdentity = nil; trackedTileFrame = nil }
        guard visibleSamples.contains(where: { $0.id == item.id }), trackedTileIdentity != item.id else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(16))
            guard !grid, current?.fingerprint == item.fingerprint, trackedTileIdentity != item.id else { return }
            scrollAnchor = item.id
        }
    }

    private func resetReviewLayer(restoreAnchor: Bool = false) {
        reviewLayerTask?.cancel(); reviewLayerTask = nil
        if restoreAnchor { scrollAnchor = reviewLayer.previousAnchor }
        reviewLayer.reset()
    }

    private func handleReviewDismiss(_ event: ReviewLibraryDismissEvent, item: DemoMedia) {
        guard ordinaryReviewLayer, current?.fingerprint == item.fingerprint, !copying,
              panel == .none, scenePhase == .active else {
            if reviewLayer.fingerprint == item.fingerprint { resetReviewLayer() }; return
        }
        switch event {
        case .changed(let translation, let progress):
            guard reviewLayer.phase == .settled || reviewLayer.phase == .dragging else { return }
            if reviewLayer.phase == .settled {
                reviewLayer.begin(.dragging, fingerprint: item.fingerprint,
                                  target: trackedTileIdentity == item.id ? trackedTileFrame : nil, previousAnchor: scrollAnchor)
                if reviewLayer.target == nil { scrollAnchor = item.id }
            }
            reviewLayer.track(translation: translation, progress: progress)
        case .cancelled:
            guard reviewLayer.phase == .dragging, reviewLayer.fingerprint == item.fingerprint else { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.20)) { resetReviewLayer(restoreAnchor: true) }
        case .committed:
            guard reviewLayer.phase == .settled || (reviewLayer.phase == .dragging && reviewLayer.fingerprint == item.fingerprint) else { return }
            dismissReviewLayer(to: item)
        }
    }

    private func dismissReviewLayer(to item: DemoMedia) {
        guard ordinaryReviewLayer, current?.fingerprint == item.fingerprint, !copying else { return }
        if reviewLayer.phase == .settled {
            reviewLayer.begin(.dragging, fingerprint: item.fingerprint,
                              target: trackedTileIdentity == item.id ? trackedTileFrame : nil, previousAnchor: scrollAnchor)
        }
        if reviewLayer.target == nil { scrollAnchor = item.id }
        let ticket = reviewLayer.ticket
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.24)) { reviewLayer.finish() }
        reviewLayerTask?.cancel()
        reviewLayerTask = Task { @MainActor in
            if !reduceMotion { try? await Task.sleep(for: .milliseconds(260)) }
            guard !Task.isCancelled, reviewLayer.ticket == ticket else { return }
            guard current?.fingerprint == item.fingerprint, !grid, !copying else {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.20)) { resetReviewLayer(restoreAnchor: true) }
                return
            }
            if !visibleSamples.contains(where: { $0.id == item.id }) { libraryFilter = .all; libraryVisibleDates = "" }
            openGrid()
            reviewLayer.reset(); reviewLayerTask = nil
        }
    }

    private func requestDemoLibrary() {
        if ordinaryReviewLayer, let item = current, reviewLayer.phase == .settled { dismissReviewLayer(to: item) }
        else { openGrid() }
    }

    private func openDemoReviewLayer(_ item: DemoMedia) {
        let frame = pendingTileActivation?.0 == item.id ? pendingTileActivation?.1 : nil
        pendingTileActivation = nil
        if let frame, !reduceMotion {
            trackedTileIdentity = item.id; trackedTileFrame = frame
            reviewLayer.begin(.opening, fingerprint: item.fingerprint, target: frame, previousAnchor: scrollAnchor)
            openReview(item, inspecting: true)
            let ticket = reviewLayer.ticket
            reviewLayerTask = Task { @MainActor in
                await Task.yield()
                try? await Task.sleep(for: .milliseconds(16))
                guard !Task.isCancelled, reviewLayer.ticket == ticket else { return }
                withAnimation(.easeOut(duration: 0.24)) { reviewLayer.progress = 0 }
                try? await Task.sleep(for: .milliseconds(260))
                guard !Task.isCancelled, reviewLayer.ticket == ticket else { return }
                reviewLayer.reset(); reviewLayerTask = nil
            }
        } else { openReview(item, inspecting: true) }
    }

    private func openReview(_ item: DemoMedia, inspecting nextInspection: Bool = false, direction: ReviewBrowseDirection? = nil) {
        animate { guideMedia = nil; panel = .none; crop = nil; videoEdit = nil; selectedID = item.id; browseArrival = direction.map { (item.fingerprint, $0) }; inspecting = nextInspection; grid = false; selection = nil; selectionPreview.invalidate() }
    }
    private func openKeptReview() {
        let eligible = session.media.filter { session.ledger.decisions[$0.id] == .kept }.map(\.id)
        let resume = keptResumeID
        let pass = KeptReviewPass(eligible, resumeMatching: { $0 == resume })
        guard pass.current != nil else { return }
        animate { keptPass = pass; keptOnly = true; inspecting = false; grid = false; selectedID = pass.current; panel = .none }
    }
    private func refreshKeptCurrent() {
        while let id = keptPass?.current {
            if session.ledger.decisions[id] == .kept, session.media.contains(where: { $0.id == id }) {
                selectedID = id; return
            }
            keptPass?.removeCurrent()
        }
        keptPass = nil; keptOnly = false; keptResumeID = nil; selectedID = nil; panel = .none
    }
    private func decide(_ action: ReviewLedger.Action, id: String) {
        guard !editing, !copying, session.media.contains(where: { $0.id == id }) else { return }
        mark(action == .kept ? .keep : .queue)
        if keptOnly {
            guard keptPass?.current == id, session.ledger.decisions[id] == .kept else { refreshKeptCurrent(); return }
            // Re-reviewing a kept item advances without another journal write.
            if session.ledger.canAdvanceKeptWithoutWrite(action, for: id) { keptPass?.advance() }
            else if action == .queued { session.ledger.record(action, for: id); keptPass?.removeCurrent() }
            panel = .none; refreshKeptCurrent(); return
        }
        if session.ledger.decisions[id] != action { session.ledger.record(action, for: id) }
        panel = .none
        if inspecting { openGrid(); return }
        if let position = session.media.firstIndex(where: { $0.id == id }) {
            let candidates = session.media.suffix(from: position + 1) + session.media.prefix(position)
            selectedID = candidates.first { session.ledger.decisions[$0.id] == nil }?.id
        }
    }
    private func undo() {
        guard !editing, !copying else { return }
        if keptOnly { _ = browse(.previous); return }
        guard let entry = session.ledger.undoTarget else { return }
        let ids = session.ledger.intactBestShotUndoIDs(for: entry) ?? [entry.assetID]
        guard ids.allSatisfy({ id in session.media.contains(where: { $0.id == id }) }),
              let first = ids.first, let item = session.media.first(where: { $0.id == first }) else { return }
        for id in ids { session.ledger.record(.returned, for: id) }
        openReview(item, inspecting: inspecting)
    }
    private func browse(_ direction: ReviewBrowseDirection) -> Bool {
        if keptOnly {
            guard var pass = keptPass else { return false }
            let moved = pass.browse(direction, retaining: { id in
                session.ledger.decisions[id] == .kept && session.media.contains(where: { $0.id == id })
            })
            keptPass = pass
            guard moved, let id = pass.current, let item = session.media.first(where: { $0.id == id }) else { return false }
            mark(direction == .next ? .next : .previous); openReview(item, direction: direction); return true
        }
        let items = reviewBrowseMedia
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

    private func rotateSelection() {
        guard grid, !copying, !selectionPreview.isActive, let selection, !selection.isEmpty else { return }
        let requested = session.media.filter { selection.contains($0.id) }
        guard Set(requested.map(\.id)) == selection else { return }
        pendingBulkRotation = requested; confirmBulkRotation = true
    }
    private func startBulkRotation() {
        let requested = pendingBulkRotation; pendingBulkRotation = []
        guard grid, !copying, !selectionPreview.isActive, let selection, !requested.isEmpty,
              Set(requested.map(\.id)) == selection,
              requested.allSatisfy({ item in session.media.contains { $0.fingerprint == item.fingerprint } }) else { return }
        copying = true; bulkRotation = ReviewBulkRotation(items: requested)
        copyTask = Task { @MainActor in
            while !Task.isCancelled, let item = bulkRotation?.current {
                let saved: Bool
                if item.videoURL != nil {
                    var edit = ReviewMediaTransform(); edit.rotateClockwise()
                    saved = await session.cropVideo(edit, id: item.id)
                } else {
                    session.rotatePhoto(item.id)
                    saved = session.media.contains { $0.id == item.id && $0.revision == item.revision + 1 }
                }
                guard saved else { break }
                bulkRotation?.recordSaved()
                await Task.yield()
            }
            guard let progress = bulkRotation else { return }
            bulkRotation = nil; copying = false; copyTask = nil
            let remaining = (self.selection ?? []).subtracting(progress.completed.map(\.id))
            self.selection = remaining.isEmpty ? nil : remaining
            message = "\(progress.saved) of \(progress.total) demo samples rotated. Your Photos library is unchanged."
        }
    }
    private func stopBulkRotation() {
        bulkRotation?.stop(); copyTask?.cancel()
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
        guard !copying else { return }
        if var picks = fade {
            guard item.videoURL == nil else { return }
            if let index = picks.firstIndex(of: item.id) { picks.remove(at: index) }
            else if picks.count < 2 { picks.append(item.id) }
            fade = picks
            if skipConfirmation && picks.count == 2 { startComparison() }
        } else if var items = selection {
            selectionPreview.invalidate()
            if !items.insert(item.id).inserted { items.remove(item.id) }
            selection = items
        } else { openDemoReviewLayer(item) }
    }
    private func startComparison() {
        guard !showCompare, pair.isEmpty, let ids = fade, ids.count == 2, ids[0] != ids[1] else { return }
        pair = ids.compactMap { id in session.media.first { $0.id == id && $0.videoURL == nil } }
        guard pair.count == 2 else { return }
        mark(.compare); showCompare = true
    }

    private var ordinaryReviewLayer: Bool { !grid && !burst && !editing && current != nil }
    private var layeredSamples: [DemoMedia] {
        if !grid, reviewLayer.phase == .dragging || reviewLayer.phase == .closing,
           let item = current, !visibleSamples.contains(where: { $0.id == item.id }) { return session.media }
        return visibleSamples
    }

    private func demoLibraryLayer(topInset: CGFloat) -> some View {
        let snapshots = layeredSamples
        return GalleryMediaGrid(items: GalleryMediaItems(count: snapshots.count, sourceID: ObjectIdentifier(session), element: { .demo(snapshots[$0]) }, creationDate: { snapshots[$0].creationDate }),
                    decisions: session.ledger.decisions, selection: fade.map { Set($0) } ?? displayedSelection,
                    activate: { if case .demo(let item) = $0 { choose(item) } }, select: { if case .demo(let item) = $0 {
                        if fade == nil && selection == nil { selection = [] }
                        choose(item)
                    } }, dragSelection: { event, source in
                        guard !copying, fade == nil, let baseline = selection, source == ObjectIdentifier(session) else { return }
                        switch event {
                        case .began(let token): selectionPreview.begin(token, committed: baseline)
                        case .changed(let token, let adding, let removing): selectionPreview.change(token, adding: adding, removing: removing)
                        case .ended(let token): if let committed = selectionPreview.finish(token) { selection = committed; mark(.rectangle) }
                        case .cancelled(let token): selectionPreview.cancel(token)
                        }
                    }, scrollAnchor: $scrollAnchor, motion: nil, matchedAssetID: selectedID,
                    allowsDragSelection: fade == nil, comparisonSelection: fade,
                    jumpToLatest: libraryJumpToken, onScrollOffset: updateLibraryScroll,
                    onVisibleDateRange: { libraryVisibleDates = $0 }, contextActions: libraryContextActions,
                    backgroundLibrary: !grid || showCompare, trackedTileID: carouselWindow.isActive ? nil : current?.id,
                    onTrackedTileFrame: { id, frame in trackLibraryTile(id, frame: frame) },
                    onTileActivation: { id, frame in pendingTileActivation = (id, frame) },
                    automaticDensity: showingSelectedOnly && selection != nil && fade == nil)
                    .disabled(copying || !grid)
                    .safeAreaInset(edge: .top, spacing: 0) {
                        Color.clear.frame(height: libraryHeaderHeight).allowsHitTesting(false).accessibilityHidden(true)
                    }
                    .overlay(alignment: .top) { libraryHeader(topInset: topInset).disabled(copying) }
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        if showCompare {
                            surfaceChrome(libraryUnderlay: true, bottomSafeArea: 0)
                        } else if grid, fade != nil {
                            if !skipConfirmation { GalleryComparisonStartButton(enabled: fade?.count == 2, action: startComparison).padding(.bottom, GalleryDockMetrics.bottomPhysicalInset) }
                        } else if grid, let chosen = displayedSelection { selectionDock(chosen) }
                        else { surfaceChrome(libraryUnderlay: !grid, bottomSafeArea: 0) }
                    }
                    .overlay {
                        if grid, let event = guide.galleryHint(selecting: selection != nil, comparing: fade != nil,
                                                         selectedCount: fade?.count ?? 0, showsCTA: !skipConfirmation) {
                            let comparison = fade.map { guide.comparisonInstruction(selectedCount: $0.count) }
                            contextualHint(event, text: event == .compare ? comparison?.text : nil,
                                           placement: event == .compare ? comparison?.placement : nil)
                        }
                    }
        .allowsHitTesting(grid && !showCompare).accessibilityHidden(!grid || showCompare)
    }

    var body: some View {
        GeometryReader { screen in
            let insets = screen.safeAreaInsets
            ZStack {
            // The same local-only grid view survives overlay review and returns.
            demoLibraryLayer(topInset: insets.top).opacity(grid || ordinaryReviewLayer ? 1 : 0).accessibilityHidden(!grid || showCompare)
            if ordinaryReviewLayer, let item = current {
                GalleryReviewMediaLayer(state: reviewLayer, reduceMotion: reduceMotion) {
                    ZStack(alignment: .top) {
                        GalleryTheme.stage
                        card(item).id(item.fingerprint).frame(maxWidth: .infinity, maxHeight: .infinity)
                        header.padding(.top, insets.top).opacity(reviewLayer.chromeOpacity)
                            .background(alignment: .top) { GalleryHeaderMaterial(darkening: 0.08).opacity(reviewLayer.chromeOpacity) }
                            .allowsHitTesting(reviewLayer.chromeOpacity > 0.98)
                    }.overlay(alignment: .bottom) {
                        if panel == .none {
                            stableReviewCarousel
                                .padding(.bottom, reviewDockHeight + 4)
                                .opacity(reviewLayer.chromeOpacity)
                                .allowsHitTesting(reviewLayer.phase == .settled)
                        }
                    }.overlay { guideOverlay.opacity(reviewLayer.chromeOpacity) }
                }.allowsHitTesting(reviewLayer.phase == .settled || reviewLayer.phase == .dragging)
                .zIndex(1)
            } else if !grid {
                VStack(spacing: 8) {
                    header
                    if burst {
                BestShotView(source: .demo(burstMedia), onClose: { burst = false }) { decision, _ in
                    guard session.ledger.recordBestShot(decision, resolvedIDs: burstMedia.map(\.id), thumbnails: [:]) else { return "The sample group changed." }
                    mark(.burst)
                    selectedID = session.media.first { session.ledger.decisions[$0.id] == nil }?.id
                    return nil
                }

                    } else if let item = current {
                        card(item).id(item.fingerprint).frame(maxWidth: .infinity, maxHeight: .infinity).padding(.horizontal, 6)
                            .overlay { guideOverlay }
                    } else {
                VStack(spacing: 14) {
                    ContentUnavailableView("Demo complete", systemImage: "checkmark.circle",
                        description: Text("Only the sample library changed. Your photos are untouched."))
                    GalleryCompletionAction(title: keptResumeID == nil ? "Review kept" : "Continue kept review", symbol: "checkmark", tint: GalleryTheme.keep, action: openKeptReview)
                        .disabled(!session.ledger.hasKept)
                        .accessibilityIdentifier("review-kept")
                    if session.ledger.undoTarget != nil {
                        GalleryCompletionAction(title: "Return last item", symbol: "arrow.uturn.backward", tint: GalleryTheme.ink, action: undo)
                            .accessibilityIdentifier("return-last-review")
                    }
                    GalleryCompletionAction(title: "Open gallery", symbol: "square.grid.2x2", tint: GalleryTheme.ink, action: openGrid)
                }.frame(maxHeight: .infinity)
            }

                    if !burst, let item = current, editing {
                        HStack(spacing: 8) {
                            ReviewDock { GallerySlidingActions(items: dockItems(item), context: "demo-edit-\(item.fingerprint)-\(editing)") }
                            modeExitTools
                        }.padding(.trailing, 12)
                    } else if !burst && current == nil { surfaceChrome(bottomSafeArea: insets.bottom + 5) }
                }.frame(maxWidth: 650, maxHeight: .infinity)
                    .padding(.top, insets.top).padding(.bottom, insets.bottom + 5).background(GalleryTheme.canvas)
            }
        }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea()
        }
        .overlay(alignment: .top) {
            VStack {
            if let progress = bulkRotation {
                HStack {
                    ProgressView("Rotating \(min(progress.saved + 1, progress.total)) of \(progress.total) · \(progress.saved) saved")
                        .font(.caption).accessibilityIdentifier("bulk-rotate-progress")
                    Button(progress.stopRequested ? "Stopping…" : "Stop", action: stopBulkRotation)
                        .frame(minHeight: 44).disabled(progress.stopRequested).accessibilityIdentifier("bulk-rotate-stop")
                }
            } else if copying {
                ProgressView("Creating demo copy…").font(.caption).accessibilityIdentifier("demo-copy-progress")
            } else if grid && session.preparingVideo {
                Label("Preparing demo clip…", systemImage: "film").font(.caption).foregroundStyle(GalleryTheme.secondary)
            } else if grid && session.videoError {
                Text("Demo clip unavailable. Reopen Demo to retry.").font(.caption).foregroundStyle(GalleryTheme.secondary)
            }

            }.padding(.top, 58).allowsHitTesting(bulkRotation != nil)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(GalleryTheme.canvas.ignoresSafeArea())
        .foregroundStyle(GalleryTheme.ink)
        .preferredColorScheme(.dark)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("demo-gallery")
        .interactiveDismissDisabled(true)
        .task { await session.makeVideo() }
        .onChange(of: current?.fingerprint, initial: true) { _, fingerprint in
            if reviewLayer.fingerprint != nil && reviewLayer.fingerprint != fingerprint { resetReviewLayer() }
            if !carouselWindow.isActive { anchorReviewLibrary() }
        }
        .onChange(of: grid) { _, active in invalidateCarouselScrub(); if !active { anchorReviewLibrary() } }
        .onChange(of: panel) { _, value in if value != .none { invalidateCarouselScrub() } }
        .onChange(of: session.ledger.decisions) { _, _ in invalidateCarouselScrub() }
        .onChange(of: scenePhase) { _, phase in if phase != .active { resetReviewLayer(); invalidateCarouselScrub() } }
        .onChange(of: selection) { _, selected in
            if selected?.isEmpty != false { restoreFullSelectionView(); if selected == nil { bulkIntent = .queue } }
            else if showingSelectedOnly && selected?.contains(scrollAnchor ?? "") != true {
                scrollAnchor = visibleSamples.last?.id
            }
        }
        .allowsHitTesting(!showCompare)
        .accessibilityHidden(showCompare)
        .fullScreenCover(isPresented: $showCompare, onDismiss: { fade = nil; pair = [] }) {
            if pair.count == 2 { FadeComparisonScreen(first: .demo(pair[0]), second: .demo(pair[1]), onClose: { showCompare = false }) }
        }
        .sheet(isPresented: $showQueue) { queueSheet }
        .sheet(isPresented: $showHistory) { historySheet }
        .confirmationDialog("Rotate selected 90° clockwise?", isPresented: $confirmBulkRotation) {
            Button("Rotate \(pendingBulkRotation.count) demo samples", action: startBulkRotation)
            Button("Cancel", role: .cancel) { pendingBulkRotation = [] }
        } message: { Text("Only disposable demo samples will change. Your Photos library is untouched.") }
        .confirmationDialog("Rate Selected", isPresented: $batchRate) {
            ForEach(0...5, id: \.self) { stars in Button(stars == 0 ? "Clear ratings" : "\(stars) stars") {
                for id in selection ?? [] { session.ledger.rate(id, stars: stars) }; selection = nil
            } }
        }
        .alert("Demo", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK") { message = nil }
        } message: { Text(message ?? "") }
    }

    private var demoPositionText: String? {
        if keptOnly, let pass = keptPass, pass.current != nil { return "\(pass.position + 1) of \(pass.count)" }
        let items = inspecting ? visibleSamples : reviewBrowseMedia
        guard let index = items.firstIndex(where: { $0.id == selectedID }) else { return nil }
        return "\(index + 1) of \(items.count)"
    }
    private var header: some View {
        HStack(spacing: 5) {
            if editing {
                Button(action: cancelEdit) { Image(systemName: "chevron.left").frame(width: 44, height: 44).galleryGlass(in: Circle()) }
                    .disabled(copying).accessibilityLabel("Back").accessibilityIdentifier("edit-back")
            }
            GalleryReviewDateTitle(date: current?.creationDate, fallback: keptOnly ? "Review kept" : "Review",
                                   counter: demoPositionText, counterIdentifier: keptOnly ? "kept-review-progress" : "review-position",
                                   caption: "Demo · " + (current?.name ?? "Complete"),
                                   remaining: inspecting ? nil : (keptOnly ? keptPass.map { max(0, $0.count - $0.position) } : session.media.filter { session.ledger.decisions[$0.id] == nil }.count))
        }.padding(.horizontal, 20).padding(.top, 6)
    }
    private func libraryHeader(topInset: CGFloat) -> some View {
        let selecting = fade != nil || selection != nil
        let title = fade.map { $0.isEmpty ? "Choose photo A" : $0.count == 1 ? "Choose photo B" : "Compare photos" } ?? "Library"
        return HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(fade != nil ? .title2.weight(.bold) : .largeTitle.weight(.bold))
                    .tracking(-0.55).lineLimit(1).minimumScaleFactor(0.58)
                    .accessibilityAddTraits(.isHeader).accessibilityIdentifier("gallery-selection-count")
                if fade == nil {
                    Text(libraryVisibleDates.isEmpty ? "Demo · \(visibleSamples.count) samples" : libraryVisibleDates)
                        .font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
                        .accessibilityIdentifier("library-visible-dates")
                }
            }.opacity(selecting ? 1 : libraryHeaderOpacity)
                .accessibilityHidden(!selecting && libraryHeaderOpacity <= 0.05).allowsHitTesting(false)
            Spacer(minLength: 4)
            if !grid || showCompare {
                GalleryLibraryFilterMenu(selected: libraryFilter, select: selectLibraryFilter, passive: true)
                GalleryHeaderTextButton(title: "Select", passive: true, action: {})
            } else if fade != nil {
                GalleryHeaderTextButton(title: "Cancel") { fade = nil; selectionPreview.invalidate() }
            } else if selection != nil {
                GalleryLibraryFilterMenu(selected: libraryFilter, select: selectLibraryFilter)
                    .disabled(true).opacity(0.42).accessibilityHint("Finish selection to change the filter")
                GalleryLibrarySelectionCancel(cancel: cancelLibrarySelection)
            } else {
                GalleryLibraryFilterMenu(selected: libraryFilter, select: selectLibraryFilter)
                GalleryHeaderTextButton(title: "Select") { beginLibrarySelection(.queue) }
                    .disabled(visibleSamples.isEmpty)
            }
        }.padding(.horizontal, 20).padding(.top, topInset + 6).padding(.bottom, 9)
            .background(alignment: .top) { GalleryHeaderMaterial() }
            .environment(\.galleryPhotoChrome, true)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                if height > 0 && abs(libraryHeaderHeight - height) > 0.5 { libraryHeaderHeight = height }
            }
    }
    private func openBlendPicker() {
        guard !editing, !copying else { return }
        if !grid { openGrid() }
        if libraryFilter == .videos || visibleSamples.count < 2 { selectLibraryFilter(.all) }
        fade = []
    }
    private func libraryContextActions(_ source: GalleryMediaSource) -> [GalleryLibraryContextAction] {
        guard case .demo(let item) = source, grid, selection == nil, fade == nil else { return [] }
        func perform(_ action: (DemoMedia) -> Void) {
            guard grid, selection == nil, fade == nil, !editing, !copying,
                  let current = visibleSamples.first(where: { $0.fingerprint == item.fingerprint }) else { return }
            action(current)
        }
        var result: [GalleryLibraryContextAction] = [
            .item(.init(symbol: "info.circle", title: "Information", identifier: "library-context-information") {
                perform { openReview($0, inspecting: true); panel = .details; mark(.info) }
            })
        ]
        if item.videoURL == nil {
            result.append(.item(.init(symbol: "circle.lefthalf.filled", title: "Blend photos", identifier: "library-context-blend") {
                perform { current in openBlendPicker(); choose(current) }
            }))
        }
        let ratings = (1...5).map { stars in
            GalleryActionItem(symbol: "star", title: LocalizedStringKey(stars == 1 ? "1 star" : "\(stars) stars"), identifier: "library-context-rating-\(stars)") {
                perform { session.ledger.rate($0.id, stars: stars) }
            }
        } + [.init(symbol: "star.slash", title: "Clear rating", identifier: "library-context-rating-0") {
            perform { session.ledger.rate($0.id, stars: 0) }
        }]
        result.append(.menu(title: "Rating", symbol: "star", items: ratings))
        result.append(.item(.init(symbol: "trash", title: "Queue for deletion", identifier: "library-context-queue", style: .delete) {
            perform { if session.ledger.decisions[$0.id] != .queued { session.ledger.record(.queued, for: $0.id) } }
        }))
        return result
    }
    private var headerItems: [GalleryActionItem] {
        var items: [GalleryActionItem] = []
        if grid {
            items.append(.init(symbol: "circle.lefthalf.filled", title: "Blend photos", identifier: "open-fade-comparison", enabled: !session.media.isEmpty && !editing && !copying, iconOnly: true, action: openBlendPicker))
        }
        items.append(.init(symbol: "trash", title: "Deletion queue", identifier: "queue", style: session.ledger.pending.isEmpty ? .standard : .delete, enabled: !editing && !copying, value: session.ledger.pending.count.formatted(), iconOnly: true,
            badge: session.ledger.pending.isEmpty ? nil : String(session.ledger.pending.count)) { showQueue = true })
        items.append(.init(symbol: "clock.arrow.circlepath", title: "Review history", identifier: "gallery-history", enabled: !editing && !copying, iconOnly: true) { showHistory = true })
        if grid {
            let enabled = !visibleSamples.isEmpty && !copying
            items += [
                .init(symbol: "crop", title: "Bulk Crop", identifier: "library-bulk-crop", enabled: enabled) { beginLibrarySelection(.crop) },
                .init(symbol: "rotate.right", title: "Bulk Rotate", identifier: "library-bulk-rotate", enabled: enabled) { beginLibrarySelection(.rotate) },
                .init(symbol: "star", title: "Bulk Rating", identifier: "library-bulk-rate", enabled: enabled) { beginLibrarySelection(.rate) }
            ]
        }
        items.append(.init(symbol: "gearshape", title: "Exit Demo", identifier: "gallery-settings", iconOnly: true, action: exit))
        return items
    }
    private func beginLibrarySelection(_ intent: GalleryBulkIntent = .queue) {
        guard grid, selection == nil, fade == nil, !copying else { return }
        bulkIntent = intent; selectionPreview.invalidate(); selection = []; mark(.select)
    }
    private var modeExitTools: some View {
        let items = headerItems.filter { $0.identifier == "queue" || $0.identifier == "gallery-settings" }.map { item in
            var result = item
            if result.identifier == "queue" { result.enabled = false }
            return result
        }
        return GalleryToolsMenu(items: items, context: "demo-mode-exit-\(editing)-\(fade != nil)-\(selection != nil)", accessibilityTitle: "Actions")
    }
    private func surfaceChrome(for item: DemoMedia? = nil, mediaTools: [GalleryActionItem] = [], libraryUnderlay: Bool = false, bottomSafeArea: CGFloat? = nil) -> some View {
        let review = item.map(dockItems) ?? []
        let returnItem = review.first { $0.identifier == "undo" && $0.enabled }
        let menu = grid || libraryUnderlay ? headerItems : headerItems.filter { $0.identifier == "queue" }
            + review.filter { $0.identifier == "rate" }
            + mediaTools.filter { $0.identifier != "open-grid" }
            + headerItems.filter { $0.identifier != "queue" }
        return GalleryReviewShell(showsActions: returnItem != nil, bottomSafeArea: bottomSafeArea, passive: libraryUnderlay) {
            navigation(libraryUnderlay: libraryUnderlay)
        } actions: {
            if let returnItem { GalleryReturnButton(item: returnItem) }
        } tools: {
            GalleryToolsMenu(items: menu,
                             context: "demo-surface-\(grid)-\(item?.fingerprint ?? "none")-\(panel)", accessibilityTitle: "Actions", passive: libraryUnderlay)
        }
    }
    private func navigation(libraryUnderlay: Bool = false) -> some View {
        let dock = GalleryRouteDock(selected: libraryUnderlay || grid || inspecting ? 1 : 0, compact: true, passive: libraryUnderlay, onReselect: { destination in
            if destination == 1 { if grid { jumpLibraryToLatest() } else if inspecting { requestDemoLibrary() } }
        }) { destination in
            if destination == 0 {
                let eligible = session.media.filter { session.ledger.decisions[$0.id] == nil }
                selectedID = eligible.first(where: { $0.id == reviewResumeID })?.id ?? eligible.first?.id
                grid = false; inspecting = false; keptOnly = false; selection = nil; fade = nil
            } else { requestDemoLibrary() }
        }
        return Group {
            if libraryUnderlay { dock.accessibilityHidden(true).allowsHitTesting(false) }
            else { dock.accessibilityElement(children: .contain).accessibilityIdentifier("gallery-navigation-dock") }
        }
    }

    private func guidePlacement(_ placement: DemoGuide.Placement) -> Alignment {
        switch placement {
        case .center: .center
        case .leading: .leading
        case .trailing: .trailing
        case .topTrailing: .topTrailing
        case .bottom: .bottom
        case .bottomLeading: .bottomLeading
        case .bottomTrailing: .bottomTrailing
        }
    }

    private func contextualHint(_ event: DemoGuide.Event, text: String? = nil, placement: DemoGuide.Placement? = nil) -> some View {
        let anchor = placement ?? event.placement
        return Text(text ?? event.hint)
            .font(.footnote.weight(.semibold))
            .multilineTextAlignment(.center)
            .padding(.horizontal, 14).padding(.vertical, 10)
            .galleryGlass(in: RoundedRectangle(cornerRadius: 18))
            .frame(maxWidth: 260)
            .accessibilityIdentifier("demo-gesture-hint")
            .accessibilityAddTraits(.updatesFrequently)
            .padding(.horizontal, 14)
            .padding(.top, anchor == .topTrailing ? 12 : 0)
            // The prompt sits clear of the tool rail and dock, never owns hits.
            .padding(.bottom, anchor == .bottom || anchor == .bottomLeading || anchor == .bottomTrailing ? 70 : 0)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: guidePlacement(anchor))
            .allowsHitTesting(false)
    }

    private var guideOverlay: some View {
        ZStack {
            if !editing && !copying {
                let event = panel == .details ? guide.hint(among: [.more]) : panel == .none ? primaryReviewHint : nil
                if let event { contextualHint(event) }
            }
            if panel == .none && !editing && !copying && currentGuideMedia.ready && !currentGuideMedia.zoomed {
                HStack {
                    if guide.showSwipeCue(.queue) {
                        Label("Queue", systemImage: "arrow.left")
                            .accessibilityIdentifier("demo-queue-cue")
                            .padding(9).galleryGlass(in: Capsule())
                    }
                    Spacer(minLength: 0)
                    if guide.showSwipeCue(.keep) {
                        Label("Keep", systemImage: "arrow.right")
                            .accessibilityIdentifier("demo-keep-cue")
                            .padding(9).galleryGlass(in: Capsule())
                    }
                }
                .font(.caption.weight(.medium)).padding(.horizontal, 16)
                .padding(.bottom, 64)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
    }

    private func carouselItems(for item: DemoMedia) -> [DemoMedia] {
        if keptOnly { return keptPass?.nearby().compactMap { id in session.media.first(where: { $0.id == id }) } ?? [item] }
        let items = inspecting ? visibleSamples : reviewBrowseMedia
        guard let index = items.firstIndex(where: { $0.id == item.id }) else { return [item] }
        return Array(items[ReviewCarouselWindow<DemoMedia>.indices(center: index, count: items.count)])
    }
    private var carouselScope: String { "\(keptOnly ? "kept" : inspecting ? "card-\(libraryFilter.rawValue)" : "review")" }

    private func updateCarouselScrub(_ active: Bool) {
        if active {
            guard ordinaryReviewLayer, panel == .none, !copying, let item = current else { carouselScrubInvalidated = true; return }
            carouselScrubInvalidated = !carouselWindow.begin(scope: carouselScope, currentID: item.id,
                items: carouselItems(for: item), identity: { $0.id })
        } else {
            carouselWindow.end(); carouselScrubInvalidated = false; anchorReviewLibrary()
        }
    }

    private func invalidateCarouselScrub() {
        if carouselWindow.isActive { carouselScrubInvalidated = true }
        carouselWindow.end()
    }

    private func selectCarouselItem(_ id: String) {
        guard !carouselScrubInvalidated, ordinaryReviewLayer, let item = current, panel == .none, !copying,
              reviewLayer.phase == .settled, let next = carouselWindow.target(id: id, scope: carouselScope, currentID: item.id,
                live: { carouselItems(for: item) }, identity: { $0.id }),
              let latest = session.media.first(where: { $0.fingerprint == next.fingerprint }) else { return }
        if keptOnly { guard keptPass?.select(matching: { $0 == id }) == true else { return } }
        if !keptOnly && !inspecting { guard session.ledger.decisions[id] == nil else { return } }
        if carouselWindow.isActive {
            // Do not call openReview's animated full route reset at every tick.
            guideMedia = nil; panel = .none; selectedID = latest.id; browseArrival = nil
        } else { openReview(latest, inspecting: inspecting) }
    }

    @ViewBuilder private var stableReviewCarousel: some View {
        if let item = current {
            let items = carouselWindow.items(scope: carouselScope, currentID: item.id,
                live: { carouselItems(for: item) }, identity: { $0.id })
            GalleryThumbnailCarousel(items: items.map { .demo($0) }, selectedID: item.id,
                onSelect: selectCarouselItem, onScrubChange: updateCarouselScrub, animateRemoval: !keptOnly && !inspecting)
        }
    }

    private func reviewSurfaceChrome(for item: DemoMedia, mediaTools: [GalleryActionItem]) -> some View {
        VStack(spacing: 4) {
            if panel == .none { Color.clear.frame(height: 44).allowsHitTesting(false).accessibilityHidden(true) }
            surfaceChrome(for: item, mediaTools: mediaTools, bottomSafeArea: 0)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                    if height > 0, abs(reviewDockHeight - height) > 0.5 { reviewDockHeight = height }
                }
        }.disabled(carouselWindow.isActive)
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
            onPreviewReady: { videoReady = $0 }, disabled: copying || carouselWindow.isActive, practiceOnly: false,
            onPresentationAppeared: { _, _ in }, onPresentationChanged: { _, _ in }, onPresentationDeparted: { _ in },
            stars: session.ledger.ratings[item.id, default: 0], panel: $panel,
            crop: { beginCrop(item) }, transformCopy: { rotate(item) },
            bestShot: item.burst && burstMedia.count >= 2 ? { burst = true } : nil,
            browseDirection: browseArrival?.fingerprint == item.fingerprint ? browseArrival?.direction : nil, browse: browse, galleryNavigationAllowed: !copying && !editing,
            showGrid: requestDemoLibrary, motion: nil, nudge: 0,
            decide: { action, _ in decide(action, id: item.id) }, rate: { session.ledger.rate(item.id, stars: $0) },
            demoGuide: { guide.toggle() }, demoGesture: mark,
            demoMediaState: { state in
                guard current?.fingerprint == item.fingerprint else { return }
                guideMedia = (item.fingerprint, state)
            }, reviewChrome: !editing ? { tools in AnyView(reviewSurfaceChrome(for: item, mediaTools: tools)) } : nil,
            dismissToLibrary: { handleReviewDismiss($0, item: item) }, reviewChromeVisibility: reviewLayer.chromeOpacity, scrubPreviewOnly: carouselWindow.isActive)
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
            .init(symbol: "xmark", title: "Queue for deletion", identifier: "delete", style: .delete, accessibilityTitle: "Queue for deletion") { decide(.queued, id: item.id) },
            .init(symbol: "arrow.uturn.backward", title: "Return", identifier: "undo",
                  enabled: keptOnly ? keptPass?.canBrowse(.previous) == true : session.ledger.undoTarget != nil,
                  accessibilityTitle: keptOnly ? "Return to previous kept item" : "Return last item", action: undo),
            .init(symbol: session.ledger.ratings[item.id] != nil || panel == .rating ? "star.fill" : "star", title: "Rating", identifier: "rate", style: .standard) { panel = panel == .rating ? .none : .rating },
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
