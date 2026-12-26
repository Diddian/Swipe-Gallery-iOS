import AVKit
import Combine
import Photos
import SwiftUI
import UniformTypeIdentifiers

enum GalleryTheme {
    // Black gallery stock, warm paper type and high-contrast film-review controls.
    static let canvas = Color(red: 0.080, green: 0.080, blue: 0.084)
    static let stage = canvas
    static let surface = Color(red: 0.142, green: 0.131, blue: 0.160)
    static let mediaPlate = Color(red: 0.080, green: 0.072, blue: 0.098)
    static let ink = Color(red: 0.97, green: 0.95, blue: 0.93)
    static let secondary = Color(red: 0.75, green: 0.71, blue: 0.78)
    static let hairline = Color.white.opacity(0.19)
    static let keep = Color(red: 0.91, green: 0.97, blue: 0.59)
    static let delete = Color(red: 1, green: 0.75, blue: 0.70)
    static let star = Color(red: 1, green: 0.83, blue: 0.55)
    static let stageRadius: CGFloat = 21
    static let viewfinderRadius: CGFloat = 0
}

enum CardPanel {
    case none, rating, details
}

struct ReviewCard: View {
    let asset: GalleryMediaSource
    let cropEdit: ReviewCropBinding?
    let photoCropWaitingToReload: Bool
    let photoCropReceiptUnconfirmed: Bool
    let photoCropFeedback: String?
    let transformEdit: ReviewMediaTransform?
    let transformSessionID: UUID?
    let onCycleVideoTemplate: (() -> Void)?
    let onRotateVideoCrop: (() -> Void)?
    let onVideoFreeform: ((CGRect) -> Void)?
    let videoCropReady: Bool
    let transformCopyBlocked: Bool
    let quickRotationTurns: Int
    let onPreviewReady: (Bool) -> Void
    let disabled: Bool
    let practiceOnly: Bool
    let onPresentationAppeared: (UUID, Bool) -> Void
    let onPresentationChanged: (UUID, Bool) -> Void
    let onPresentationDeparted: (UUID) -> Void
    let stars: Int
    @Binding var panel: CardPanel
    let crop: (() -> Void)?
    let transformCopy: (() -> Void)?
    let bestShot: (() -> Void)?
    let browseDirection: ReviewBrowseDirection?
    let browse: (ReviewBrowseDirection) -> Bool
    let galleryNavigationAllowed: Bool
    let showGrid: () -> Void
    let motion: Namespace.ID?
    let nudge: CGFloat
    let decide: (ReviewLedger.Action, UIImage?) -> Void
    let rate: (Int) -> Void
    var demoGuide: (() -> Void)? = nil
    var demoGesture: ((DemoGuide.Event) -> Void)? = nil
    var demoMediaState: ((DemoGuide.MediaState) -> Void)? = nil
    // The parent supplies route/decision chrome; this card still owns actual
    // zoom and crop tool callbacks. No closure reflection or shadow state.
    var reviewChrome: (([GalleryActionItem]) -> AnyView)? = nil
    // The route owner renders one underlying Library and handles the exact
    // asset identity; this card only publishes the current touch lifetime.
    var dismissToLibrary: ((ReviewLibraryDismissEvent) -> Void)? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var offset: CGFloat = 0
    @State private var presentationToken = UUID()
    @State private var browseArrived = false
    @State private var zoom = ReviewZoomViewport()
    @State private var photo: UIImage?
    @State private var loadingPreview: UIImage?
    @State private var player: AVPlayer?
    @State private var videoPreview: (demand: ReviewTransformPreviewDemand, source: ReviewVideoPreview)?
    @State private var activeVideoPreparation: ReviewTransformPreviewDemand?
    @State private var previewFailureDemand: ReviewTransformPreviewDemand?
    @State private var previewAttempt = 0
    @State private var latestTransform: ReviewMediaTransform?
    @State private var appliedVideoTransform: ReviewMediaTransform?
    @State private var muted = true
    @State private var playing = true
    @State private var scrubTime: Double?
    @State private var seekQueue = ReviewVideoSeekQueue()
    @State private var loadingFailed = false
    @State private var details: [MediaMetadataField] = []
    @State private var detailsFingerprint: String?
    @State private var embeddedDetails: MediaMetadataReport?
    @State private var metadataFingerprint: String?
    @State private var metadataCopyReceipt = false
    @State private var metadataExpanded = false
    @AppStorage(MediaMetadataPreferences.storageKey) private var metadataPreferenceStorage = ""
    @Environment(\.accessibilityReduceTransparency) private var metadataReduceTransparency
    @Environment(\.colorSchemeContrast) private var metadataContrast
    @State private var reload = 0

    #if DEBUG && targetEnvironment(simulator)
    @State private var simulatorVideoReleased = false
    @State private var simulatorBlankReleased = false
    private var simulatorHoldsBlankVideo: Bool {
        simulatorHoldsVideo && !simulatorBlankReleased
            && ProcessInfo.processInfo.environment["SWIPE_GALLERY_TEST_HOLD_BLANK_VIDEO"] == "1"
    }
    private var simulatorHoldsVideo: Bool {
        !asset.isDemo && asset.mediaType == .video && !simulatorVideoReleased
            && ProcessInfo.processInfo.environment["SWIPE_GALLERY_TEST_HOLD_VIDEO"] == "1"
    }
    #endif

    private static let transportHeight: CGFloat = 44

    private var editing: Bool { cropEdit != nil || photoCropWaitingToReload || transformEdit != nil }
    private var hasVisibleMedia: Bool { photo != nil || player != nil || loadingPreview != nil }
    private var canDecideMedia: Bool {
        !disabled && !editing && panel == .none && scenePhase == .active
            && !zoom.isZoomed && (practiceOnly || hasVisibleMedia)
    }
    private var arrivalOffset: CGFloat {
        browseArrived ? 0 : GalleryMotion.arrivalOffset(for: browseDirection, reduceMotion: reduceMotion)
    }

    private var transformPreviewDemand: ReviewTransformPreviewDemand {
        ReviewTransformPreviewDemand(sessionID: transformSessionID,
                                     itemID: player?.currentItem.map(ObjectIdentifier.init),
                                     attempt: previewAttempt, foreground: scenePhase != .background)
    }

    var reviewChromeVisibility: Double = 1
    var scrubPreviewOnly = false
    @State private var fullyLoadedReload: Int?
    @State private var floatingChromeHeight: CGFloat = 0

    private var decoratedStage: some View {
        stage
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .bottom) {
                if panel == .none {
                    if reviewChrome == nil || editing { toolRail.padding(.bottom, 8) }
                } else if panel == .rating {
                    rating.padding(12)
                        .galleryPlate(in: RoundedRectangle(cornerRadius: 16), fill: GalleryTheme.surface)
                        .padding(8).transition(panelTransition)
                } else {
                    GeometryReader { area in
                        VStack(spacing: 0) {
                            Spacer(minLength: 0)
                            metadata.frame(height: max(1, metadataExpanded ? area.size.height * 0.82 : min(178, area.size.height * 0.38))).padding(8)
                        }
                    }.transition(panelTransition)
                }
            }
    }

    var body: some View {
        Group {
            if let reviewChrome, !editing {
                // Only media ignores safe areas. Floating native controls keep
                // their own safe area and never subtract from media geometry.
                ZStack(alignment: .bottom) {
                    stage.ignoresSafeArea()
                    if panel == .rating {
                        VStack {
                            Spacer(minLength: 0)
                            rating.padding(12).galleryPlate(in: RoundedRectangle(cornerRadius: 16), fill: GalleryTheme.surface)
                                .padding(8).padding(.bottom, floatingChromeHeight)
                        }.transition(panelTransition)
                    } else if panel == .details {
                        GeometryReader { area in
                            VStack(spacing: 0) {
                                Spacer(minLength: 0)
                                let available = max(1, area.size.height - floatingChromeHeight)
                                metadata.frame(height: max(1, metadataExpanded ? available * 0.82 : min(178, available * 0.38))).padding(8)
                            }.padding(.bottom, floatingChromeHeight)
                        }.transition(panelTransition)
                    }
                    VStack(spacing: 4) {
                        if asset.mediaType == .video { videoTransportSlot }
                        reviewChrome(toolItems)
                    }.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height in
                        if abs(floatingChromeHeight-height) > 0.5 { floatingChromeHeight = height }
                    }
                    .opacity(reviewChromeVisibility)
                    .allowsHitTesting(reviewChromeVisibility > 0.98)
                    .accessibilityHidden(reviewChromeVisibility <= 0.02)
                }
            } else {
                VStack(spacing: 4) {
                    decoratedStage
                    if asset.mediaType == .video { videoTransportSlot }
                }
            }
        }
        #if DEBUG && targetEnvironment(simulator)
        .overlay(alignment: .topLeading) {
            if simulatorHoldsBlankVideo {
                Button("Release synthetic poster") {
                    simulatorBlankReleased = true
                    reload += 1
                }
                .accessibilityIdentifier("qa-release-synthetic-poster")
            } else if simulatorHoldsVideo && loadingPreview != nil {
                Button("Release synthetic video") {
                    simulatorVideoReleased = true
                    reload += 1
                }
                .accessibilityIdentifier("qa-release-synthetic-video")
            }
        }
        #endif
        .task(id: "\(reload)-\(scrubPreviewOnly)") { await load() }
        .task(id: panel == .details ? asset.fingerprint : nil) {
            guard panel == .details else { return }
            let fingerprint = asset.fingerprint
            if detailsFingerprint != fingerprint {
                details = asset.metadataSummary
                detailsFingerprint = fingerprint
            }
        }
        // Basic Photos library details appear without reading the original.
        // Read embedded metadata only once the user asks for More; cancellation
        // on collapse or asset change cannot leak a previous result into this panel.
        .task(id: panel == .details && metadataExpanded ? asset.fingerprint : nil) {
            guard panel == .details, metadataExpanded else { return }
            let fingerprint = asset.fingerprint
            guard metadataFingerprint != fingerprint else { return }
            metadataCopyReceipt = false
            embeddedDetails = nil
            let result = await asset.localMetadata()
            guard !Task.isCancelled, panel == .details, metadataExpanded, asset.fingerprint == fingerprint else { return }
            embeddedDetails = result
            metadataFingerprint = fingerprint
        }
        .onChange(of: panel) { _, _ in
            metadataCopyReceipt = false
            metadataExpanded = false
        }
        .onAppear { onPresentationAppeared(presentationToken, hasVisibleMedia) }
        .onChange(of: DemoGuide.MediaState(zoomed: zoom.isZoomed, ready: hasVisibleMedia), initial: true) { _, state in
            demoMediaState?(state)
        }
        .onChange(of: hasVisibleMedia, initial: true) { _, visible in
            onPresentationChanged(presentationToken, visible)
            guard visible, !browseArrived else { return }
            withAnimation(reduceMotion || browseDirection == nil ? nil : .easeOut(duration: GalleryMotion.quickFadeSeconds)) {
                browseArrived = true
            }
        }
        .onChange(of: asset.fingerprint) { _, _ in
            resetZoom()
            details = []
            detailsFingerprint = nil
            embeddedDetails = nil
            metadataFingerprint = nil
            metadataCopyReceipt = false
            metadataExpanded = false
        }
        .task(id: transformPreviewDemand) {
            await synchronizeTransformPreparation(transformPreviewDemand)
        }
        .onChange(of: transformEdit, initial: true) { _, edit in
            latestTransform = edit
            updateLiveVideo(edit, for: transformPreviewDemand)
        }
        .onChange(of: photo) { _, photo in
            if transformEdit != nil, asset.mediaType != .video { onPreviewReady(photo != nil) }
        }
        .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime)) { notice in
            guard let player, let ended = notice.object as? AVPlayerItem, ended === player.currentItem,
                  scrubTime == nil, !seekQueue.isSeeking else { return }
            requestSeek(0, precision: .exact, player: player)
        }
        .onChange(of: scenePhase) { _, phase in
            if let player { updatePlayback(player) }
        }
        .onDisappear {
            onPresentationDeparted(presentationToken)
            seekQueue.reset()
            scrubTime = nil
            player?.currentItem?.cancelPendingSeeks()
            player?.pause()
        }
    }

    private var stage: some View {
        GeometryReader { geometry in
            let threshold = ReviewSwipePolicy.settleDistance(width: geometry.size.width)
            ZStack {
                Rectangle().fill(GalleryTheme.stage)
                let cropGeometry = cropEdit.map {
                    CropGuideGeometry(session: $0.session.wrappedValue, media: zoomMediaSize, in: geometry.size)
                }
                mountedMedia(in: geometry.size, crop: cropGeometry)
                    .galleryMediaMotion(id: asset.localIdentifier, in: motion)
                    .offset(x: editing ? 0 : nudge + (hasVisibleMedia ? arrivalOffset : 0))
                    .accessibilityHidden(true)
                gestureSurface(geometry.size)
                    .allowsHitTesting(!editing && panel == .none)
                    .accessibilityHidden(editing || panel != .none)
                if let cropEdit, let cropGeometry, photo != nil {
                    CropEditor(asset: asset.libraryAsset, session: cropEdit.session, prepared: cropEdit.prepared,
                               photoSize: photo?.size, geometry: cropGeometry)
                        .id(cropEdit.session.wrappedValue.sessionID)
                        .disabled(disabled || photoCropReceiptUnconfirmed)
                        .allowsHitTesting(!disabled && !photoCropReceiptUnconfirmed)
                }
                if let edit = transformEdit, edit.frameMode == .freeform,
                   let update = onVideoFreeform, let prepared = videoPreview,
                   prepared.demand == transformPreviewDemand,
                   let full = edit.uncroppedPresentation.videoGeometry(natural: prepared.source.naturalSize,
                                                                        preferred: prepared.source.preferred) {
                    VideoFreeformCropGuide(selection: edit.freeformRect, sourceSize: full.renderedSize,
                                           viewport: geometry.size, update: update)
                        .id("video-freeform-\(edit.quarterTurns)-\(geometry.size.width)-\(geometry.size.height)")
                        .disabled(!videoCropReady || disabled)
                        .allowsHitTesting(videoCropReady && !disabled)
                }
                if let feedback = photoCropStageFeedback, !disabled {
                    Text(feedback)
                        .font(.footnote.weight(.medium))
                        .multilineTextAlignment(.center)
                        .padding(12)
                        .galleryPlate(in: RoundedRectangle(cornerRadius: 8), fill: GalleryTheme.surface)
                        .accessibilityIdentifier(photoCropStageFeedbackID)
                } else if loadingFailed {
                    Button("Media unavailable · Retry") { loadingFailed = false; reload += 1 }
                        .buttonStyle(.bordered)
                }
                if previewFailureDemand == transformPreviewDemand {
                    Button("Preview unavailable · Retry") { previewAttempt &+= 1 }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("retry-video-crop-preview")
                }
                if !editing && offset.magnitude > ReviewSwipePolicy.startDistance {
                    let isKeep = offset > 0
                    Label(isKeep ? "Keep" : "Queue deletion", systemImage: isKeep ? "checkmark" : "xmark")
                        .font(.headline)
                        .foregroundStyle(GalleryTheme.canvas)
                        .padding(.horizontal, 15).padding(.vertical, 9)
                        .background(isKeep ? GalleryTheme.keep : GalleryTheme.delete, in: Capsule())
                        .opacity(min(1, offset.magnitude / threshold))
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .clipped()
            .rotationEffect(.degrees(reduceMotion ? 0 : Double(offset / 25)))
            .offset(x: reduceMotion ? 0 : offset * 0.64)
            .animation(reduceMotion ? nil : .spring(response: 0.27, dampingFraction: 0.79), value: offset == 0)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("review-canvas")
        .accessibilityValue(orientationDescription)
    }

    private var photoCropStageFeedback: String? {
        if photoCropReceiptUnconfirmed {
            return photoCropWaitingToReload
                ? "Photos didn’t confirm the earlier crop. Check the photo in Photos. Reload starts a new crop on its current version."
                : "Photos didn’t confirm the crop. Check the photo in Photos. This version won’t be submitted again."
        }
        if photoCropWaitingToReload { return "This photo changed in Photos. Reload it to start a new crop." }
        return photoCropFeedback
    }

    private var photoCropStageFeedbackID: String {
        if photoCropReceiptUnconfirmed { return "photo-crop-receipt-unconfirmed" }
        return photoCropWaitingToReload ? "photo-crop-source-changed" : "photo-crop-preflight-feedback"
    }

    private var orientationDescription: String {
        let turns = cropEdit?.session.wrappedValue.placement.quarterTurns ?? transformEdit?.quarterTurns ?? quickRotationTurns
        return turns == 0 ? "Original orientation" : "\(turns * 90) degrees clockwise"
    }

    private func gestureSurface(_ viewport: CGSize) -> some View {
        let surface = ReviewStageGesture(disabled: disabled || editing || panel != .none || scenePhase != .active,
            zoomed: zoom.isZoomed, decisionAvailable: canDecideMedia, contextID: asset.fingerprint,
            metadataAvailable: hasVisibleMedia && !practiceOnly,
            libraryDismissAvailable: canDecideMedia && hasVisibleMedia && !practiceOnly && galleryNavigationAllowed && dismissToLibrary != nil,
            libraryDismiss: { event in
                if case .committed = event { player?.pause() }
                dismissToLibrary?(event)
            }, tap: { location in
            if let direction = ReviewBrowseDirection.at(x: location.x, width: viewport.width) { navigate(direction) }
        }, hold: openCompactInformation, pinch: { factor, location in
            guard hasVisibleMedia else { return }
            let next = zoom.magnified(by: factor, around: location, in: viewport, media: zoomMediaSize)
            if next != zoom { demoGesture?(.zoom) }
            zoom = next
        }, pan: { delta in
            let next = zoom.panned(by: delta, in: viewport, media: zoomMediaSize)
            if next != zoom { demoGesture?(.pan) }
            zoom = next
        }, reviewDrag: { change in
            guard canDecideMedia else { offset = 0; return }
            offset = ReviewSwipePolicy.displayOffset(x: change.width, y: change.height)
        }, reviewEnd: { change, prediction in
            guard canDecideMedia else { return }
            guard let direction = ReviewSwipePolicy.direction(width: viewport.width,
                x: change.width, y: change.height, predictedX: prediction.width, predictedY: prediction.height) else { return }
            decide(direction == .right ? .kept : .queued, photo)
        })
        let level = hasVisibleMedia ? Double(zoom.scale).formatted(.percent.precision(.fractionLength(0)))
            : (loadingFailed ? String(localized: "Media unavailable") : String(localized: "Loading media"))
        let described = surface
            .onChange(of: viewport) { _, size in
                guard !editing else { return }
                zoom = zoom.clamped(in: size, media: zoomMediaSize)
            }
            .onChange(of: zoomMediaSize) { _, size in
                guard !editing else { return }
                zoom = zoom.clamped(in: viewport, media: size)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Review media")
            .accessibilityValue(level)
            .accessibilityIdentifier("media")
        let navigation = described
            .accessibilityAction(named: Text("Previous item")) { navigate(.previous) }
            .accessibilityAction(named: Text("Next item")) { navigate(.next) }
            .accessibilityAction(named: Text("Open gallery grid")) { presentGrid() }
            .accessibilityAction(named: Text("Show information")) { openCompactInformation() }
        return navigation
            .accessibilityAction(named: Text("Zoom in")) { changeZoom(by: 1.5, viewport: viewport) }
            .accessibilityAction(named: Text("Zoom out")) { changeZoom(by: 1 / 1.5, viewport: viewport) }
            .accessibilityAction(named: Text("Reset zoom")) { resetZoom() }
            .accessibilityActions {
                if canDecideMedia {
                    Button("Keep") { if canDecideMedia { decide(.kept, photo) } }
                    Button("Queue for deletion") { if canDecideMedia { decide(.queued, photo) } }
                }
            }
    }

    private var zoomMediaSize: CGSize {
        let media: CGSize
        if let size = player?.currentItem?.presentationSize, size.width > 0 && size.height > 0 { media = size }
        else { media = photo?.size ?? loadingPreview?.size ?? CGSize(width: asset.pixelWidth, height: asset.pixelHeight) }
        let turns = cropEdit != nil || (player != nil && transformEdit != nil)
            ? 0 : (transformEdit?.quarterTurns ?? quickRotationTurns)
        return turns % 2 == 0 ? media : CGSize(width: media.height, height: media.width)
    }

    private func changeZoom(by factor: CGFloat, viewport: CGSize) {
        guard !disabled, !editing, hasVisibleMedia else { return }
        let next = zoom.magnified(by: factor, around: CGPoint(x: viewport.width / 2, y: viewport.height / 2),
                                  in: viewport, media: zoomMediaSize)
        if next != zoom { demoGesture?(.zoom) }
        zoom = next
    }

    private func resetZoom() { zoom = ReviewZoomViewport() }

    private func navigate(_ direction: ReviewBrowseDirection) {
        guard !disabled, !editing else { return }
        player?.pause()
        if !browse(direction), let player { updatePlayback(player) }
    }

    private func openCompactInformation() {
        guard !disabled, !editing, panel == .none, hasVisibleMedia, !practiceOnly else { return }
        metadataExpanded = false
        demoGesture?(.info)
        withAnimation(reduceMotion ? nil : .easeInOut(duration: GalleryMotion.quickFadeSeconds)) { panel = .details }
    }

    private func presentGrid() {
        guard !disabled, !editing, panel == .none else { return }
        guard galleryNavigationAllowed else { return }
        player?.pause()
        showGrid()
    }

    @ViewBuilder private func mountedMedia(in viewport: CGSize, crop: CropGuideGeometry?) -> some View {
        let middle = CGPoint(x: viewport.width / 2, y: viewport.height / 2)
        if let player {
            let videoZoom = zoom.videoPresentation(isEditing: transformEdit != nil)
            // The same native player remains mounted; quick rotate only changes display geometry.
            let turns = transformEdit == nil ? quickRotationTurns : 0
            let swapped = turns % 2 == 1
            NativeVideo(player: player).allowsHitTesting(false)
                .frame(width: swapped ? viewport.height : viewport.width,
                       height: swapped ? viewport.width : viewport.height)
                .rotationEffect(.degrees(Double(turns) * 90))
                .frame(width: viewport.width, height: viewport.height)
                .scaleEffect(videoZoom.scale)
                .offset(videoZoom.offset)
        } else if let photo {
            let fit = ReviewZoomViewport.fittedContent(media: photo.size, in: viewport)
            let turns = cropEdit?.session.wrappedValue.placement.quarterTurns ?? transformEdit?.quarterTurns ?? quickRotationTurns
            let swapped = turns % 2 == 1
            let turned = swapped ? CGSize(width: photo.size.height, height: photo.size.width) : photo.size
            let orientedFit = ReviewZoomViewport.fittedContent(media: turned, in: viewport)
            let display = turns == 0 ? fit : swapped
                ? CGSize(width: orientedFit.height, height: orientedFit.width) : orientedFit
            Image(uiImage: photo)
                .resizable()
                .frame(width: crop.map { swapped ? $0.imageSize.height : $0.imageSize.width } ?? display.width * zoom.scale,
                       height: crop.map { swapped ? $0.imageSize.width : $0.imageSize.height } ?? display.height * zoom.scale)
                .rotationEffect(.degrees(Double(turns) * 90))
                .position(x: crop?.imageCenter.x ?? middle.x + zoom.offset.width,
                          y: crop?.imageCenter.y ?? middle.y + zoom.offset.height)
        } else if let poster = loadingPreview {
            let posterZoom = zoom.previewPresentation(isEditing: editing, media: zoomMediaSize, in: viewport)
            let turns = transformEdit?.quarterTurns ?? quickRotationTurns
            let swapped = turns % 2 == 1
            Image(uiImage: poster)
                .resizable().scaledToFit()
                .frame(width: swapped ? viewport.height : viewport.width,
                       height: swapped ? viewport.width : viewport.height)
                .rotationEffect(.degrees(Double(turns) * 90))
                .scaleEffect(posterZoom.scale)
                .offset(posterZoom.offset)
                .position(x: middle.x, y: middle.y)
                .accessibilityHidden(true)
        } else if !loadingFailed {
            ProgressView().tint(GalleryTheme.ink)
        }
    }

    private func synchronizeTransformPreparation(_ demand: ReviewTransformPreviewDemand) async {
        guard !Task.isCancelled else { return }
        activeVideoPreparation = demand
        previewFailureDemand = nil
        guard demand.sessionID != nil else {
            videoPreview = nil
            appliedVideoTransform = nil
            player?.currentItem?.videoComposition = nil
            return
        }
        // Backgrounding cancels in-flight work without throwing away a
        // successful preview or the draft's selection. Reuse an exact ready
        // item on resume; only loading/failed work is attempted again.
        guard demand.foreground else { return }
        if asset.mediaType != .video {
            onPreviewReady(photo != nil)
            return
        }
        guard let item = player?.currentItem else { return }
        if videoPreview?.demand == demand {
            updateLiveVideo(latestTransform, for: demand)
            return
        }
        appliedVideoTransform = nil
        onPreviewReady(false)
        do {
            #if DEBUG && targetEnvironment(simulator)
            if ProcessInfo.processInfo.environment["SWIPE_GALLERY_TEST_FAIL_VIDEO_PREVIEW"] == "1",
               demand.attempt == 0 { throw ReviewMediaRenderError.unavailable }
            #endif
            let preview = try await ReviewVideoPreview.prepare(item.asset, audioMix: item.audioMix)
            guard demand.owns(activeVideoPreparation, cancelled: Task.isCancelled),
                  player?.currentItem === item else { return }
            videoPreview = (demand, preview)
            updateLiveVideo(latestTransform, for: demand)
        } catch {
            guard demand.owns(activeVideoPreparation, cancelled: Task.isCancelled),
                  player?.currentItem === item else { return }
            previewFailureDemand = demand
            onPreviewReady(false)
        }
    }

    private func updateLiveVideo(_ edit: ReviewMediaTransform?, for demand: ReviewTransformPreviewDemand) {
        guard let item = player?.currentItem else { return }
        guard let edit else {
            appliedVideoTransform = nil
            item.videoComposition = nil
            return
        }
        guard demand.owns(activeVideoPreparation, cancelled: false), let prepared = videoPreview,
              prepared.demand == demand, demand.itemID == ObjectIdentifier(item) else { return }
        let previewEdit = edit.previewPresentation
        // Freeform handle changes update only guide geometry. The AV player
        // composition changes only when presentation/rotation actually changes.
        if appliedVideoTransform == previewEdit && previewFailureDemand == nil { return }
        do {
            item.videoComposition = previewEdit.hasChanges ? try prepared.source.composition(for: previewEdit) : nil
            appliedVideoTransform = previewEdit
            previewFailureDemand = nil
            onPreviewReady(true)
        } catch {
            appliedVideoTransform = nil
            previewFailureDemand = demand
            onPreviewReady(false)
        }
    }

    private var toolRail: some View {
        HStack(spacing: 0) {
            Spacer(minLength: 0)
            if !toolItems.isEmpty {
                GalleryControlGroup {
                    GallerySlidingActions(items: toolItems, context: "review-tools-\(asset.fingerprint)-\(cropEdit?.session.wrappedValue.sessionID.uuidString ?? "none")-\(transformSessionID?.uuidString ?? "none")", compact: true)
                }
                .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(.horizontal, 16)
        .opacity(transformEdit == nil || onCycleVideoTemplate != nil ? 1 : 0)
        .accessibilityHidden(transformEdit != nil && onCycleVideoTemplate == nil)
        .disabled(disabled || (transformEdit != nil && onCycleVideoTemplate == nil))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("review-tool-rail")
    }

    private var toolItems: [GalleryActionItem] {
        if let cropEdit, !photoCropReceiptUnconfirmed {
            let draft = cropEdit.session
            let canFlip = draft.wrappedValue.canFlipOrientation
            return [
                canFlip ? .init(symbol: draft.wrappedValue.placement.landscape ? "rectangle.portrait" : "rectangle", title: "Switch crop to \(draft.wrappedValue.nextOrientationLabel)", identifier: "crop-orientation", value: draft.wrappedValue.orientationLabel, iconOnly: true) {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: GalleryMotion.quickFadeSeconds)) { draft.wrappedValue.flipOrientation() }
                } : .space,
                .init(symbol: "aspectratio", title: "Next ratio template", identifier: "crop-template", value: draft.wrappedValue.templateControlAccessibilityValue,
                      hint: draft.wrappedValue.placement.mode != .locked ? "Applies this preset and locks the crop" : nil,
                      iconOnly: true, textIcon: draft.wrappedValue.templateControlLabel, alternateTitle: "Flip template orientation", alternateAction: {
                          if draft.wrappedValue.canFlipOrientation { draft.wrappedValue.flipOrientation() }
                      }) {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: GalleryMotion.quickFadeSeconds)) { draft.wrappedValue.cycleTemplate() }
                },
                .init(symbol: "rotate.right", title: "Rotate crop clockwise", identifier: "rotate-crop", iconOnly: true) {
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: GalleryMotion.quickFadeSeconds)) { draft.wrappedValue.rotateClockwise() }
                }
            ]
        }
        if let transformEdit, let onCycleVideoTemplate, let onRotateVideoCrop {
            return [
                .init(symbol: "aspectratio", title: "Next ratio template", identifier: "video-copy-ratio", enabled: videoCropReady,
                      value: transformEdit.templateControlAccessibilityValue, hint: transformEdit.frameMode != .locked ? "Applies this preset and locks the crop" : nil,
                      iconOnly: true, textIcon: transformEdit.templateControlLabel, action: onCycleVideoTemplate),
                .init(symbol: "rotate.right", title: "Rotate video clockwise", identifier: "rotate-media-copy", enabled: videoCropReady, iconOnly: true, action: onRotateVideoCrop)
            ]
        }
        guard !photoCropWaitingToReload, !photoCropReceiptUnconfirmed else { return [] }
        var result: [GalleryActionItem] = []
        if let demoGuide { result.append(.init(symbol: "questionmark.circle", title: "Toggle gesture guide", identifier: "demo-guide", iconOnly: true, action: demoGuide)) }
        if let bestShot { result.append(.init(symbol: "square.on.square", title: "Best Shot", identifier: "open-best-shot", iconOnly: true, action: bestShot)) }
        if zoom.isZoomed { result.append(.init(symbol: "arrow.down.right.and.arrow.up.left", title: "Reset zoom", identifier: "reset-review-zoom", iconOnly: true, action: resetZoom)) }
        if let crop { result.append(.init(symbol: "crop", title: "Crop", identifier: "crop", enabled: !(asset.mediaType == .video && transformCopyBlocked), iconOnly: true, action: crop)) }
        if let transformCopy { result.append(.init(symbol: "rotate.right", title: "Rotate", identifier: "transform-media-copy", enabled: !transformCopyBlocked, iconOnly: true, action: transformCopy)) }
        return result
    }

    /// Reserve the same row while the incoming video's thumbnail is visible,
    /// while PhotoKit loads/retries, and after the AVPlayer is mounted. A late
    /// transport must not resize the canvas halfway through its entry motion.
    private var videoTransportSlot: some View {
        ZStack {
            if let player {
                playbackBar(player)
            } else if !loadingFailed {
                Capsule()
                    .fill(GalleryTheme.secondary.opacity(0.20))
                    .frame(height: 3)
                    .padding(.horizontal, Self.transportHeight + 4)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity)
        .frame(height: Self.transportHeight)
    }

    private func playbackBar(_ player: AVPlayer) -> some View {
        HStack(spacing: 0) {
            transportButton(playing ? "pause.fill" : "play.fill", title: playing ? "Pause video" : "Play video",
                            id: "video-playback") {
                playing.toggle()
                updatePlayback(player)
            }
            videoTimeline(player).frame(maxWidth: .infinity)
            transportButton(muted ? "speaker.slash.fill" : "speaker.wave.2.fill",
                            title: muted ? "Unmute video" : "Mute video", id: "video-mute") {
                muted.toggle()
                player.isMuted = muted
            }
        }
        .padding(.horizontal, 4)
        .disabled(disabled)
        .accessibilityIdentifier("video-transport")
    }

    private func transportButton(_ symbol: String, title: LocalizedStringKey, id: String,
                                 action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold))
                .frame(width: 44, height: Self.transportHeight).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
        .accessibilityIdentifier(id)
    }

    private func videoTimeline(_ player: AVPlayer) -> some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { _ in
            let itemDuration = player.currentItem?.duration.seconds ?? 0
            let duration = itemDuration.isFinite && itemDuration > 0 ? itemDuration : asset.duration
            if duration.isFinite && duration > 0 {
                let value = videoSliderValue(player, duration: duration)
                VStack(spacing: -7) {
                    Slider(value: Binding(get: {
                        videoSliderValue(player, duration: duration)
                    }, set: { seconds in
                        guard seconds.isFinite else { return }
                        let target = ReviewVideoSeekQueue.clampedTime(seconds, duration: duration)
                        if scrubTime != nil {
                            scrubTime = target
                            requestSeek(target, precision: .preview, player: player)
                        } else {
                            // Native accessibility adjustment may not begin a touch drag.
                            requestSeek(target, precision: .exact, player: player)
                        }
                    }), in: 0...duration, onEditingChanged: { editing in
                        if editing {
                            scrubTime = videoSliderValue(player, duration: duration)
                            updatePlayback(player)
                        } else if let target = scrubTime {
                            scrubTime = nil
                            requestSeek(target, precision: .exact, player: player)
                        }
                    })
                    .tint(GalleryTheme.ink)
                    .accessibilityLabel("Video playback position")
                    .accessibilityValue("\(videoTimeLabel(value)) of \(videoTimeLabel(duration))")
                    .accessibilityIdentifier("video-scrubber")
                    HStack {
                        Text(videoTimeLabel(value))
                        Spacer()
                        Text(videoTimeLabel(duration))
                    }
                    .font(.system(size: 9, design: .monospaced))
                    .foregroundStyle(GalleryTheme.secondary)
                    .accessibilityHidden(true)
                }
            } else {
                Color.clear
            }
        }
    }

    private func videoSliderValue(_ player: AVPlayer, duration: Double) -> Double {
        ReviewVideoSeekQueue.clampedTime(scrubTime ?? seekQueue.targetSeconds ?? player.currentTime().seconds,
                                         duration: duration)
    }

    private func updatePlayback(_ player: AVPlayer) {
        if playing && scenePhase == .active && scrubTime == nil && !seekQueue.isSeeking && !scrubPreviewOnly { player.play() }
        else { player.pause() }
    }

    private func requestSeek(_ seconds: Double, precision: ReviewVideoSeekQueue.Precision, player: AVPlayer) {
        guard self.player === player else { return }
        if let dispatch = seekQueue.request(seconds, precision: precision) {
            updatePlayback(player)
            dispatchSeek(dispatch, player: player)
        }
    }

    private func dispatchSeek(_ dispatch: ReviewVideoSeekQueue.Dispatch, player: AVPlayer) {
        let time = CMTime(seconds: dispatch.target.seconds, preferredTimescale: 600)
        let tolerance = dispatch.target.precision == .exact ? CMTime.zero
            : CMTime(seconds: 0.1, preferredTimescale: 600)
        player.seek(to: time, toleranceBefore: tolerance, toleranceAfter: tolerance) { [weak player] _ in
            Task { @MainActor in
                guard let player, self.player === player, seekQueue.acceptsCompletion(dispatch) else { return }
                if let following = seekQueue.finish(dispatch) {
                    dispatchSeek(following, player: player)
                } else {
                    updatePlayback(player)
                }
            }
        }
    }

    private func videoTimeLabel(_ seconds: Double) -> String {
        Duration.seconds(seconds).formatted(.time(pattern: .minuteSecond))
    }

    private var rating: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Rating").font(.subheadline.weight(.semibold))
                Spacer()
                Text(stars == 0 ? "Unrated" : "\(stars) / 5")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(GalleryTheme.secondary)
                    .accessibilityHidden(true)
            }
            Slider(value: Binding(get: { Double(stars) }, set: { rate(Int($0)) }), in: 0...5, step: 1)
                .tint(GalleryTheme.star)
                .accessibilityLabel("Rating")
                .accessibilityValue(stars == 0 ? "Unrated" : "\(stars) out of 5")
                .accessibilityIdentifier("rating")
        }
        .padding(.horizontal, 4)
        .disabled(disabled)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("rating-panel")
    }

    private var metadataSummaryRows: [MediaMetadataField] {
        detailsFingerprint == asset.fingerprint ? details : []
    }

    private var metadataRows: [MediaMetadataField] {
        let embedded = metadataFingerprint == asset.fingerprint ? embeddedDetails?.fields ?? [] : []
        return MediaMetadataPresentation.expandedRows(summary: metadataSummaryRows, embedded: embedded,
            preferences: asset.isDemo ? .defaults : MediaMetadataPreferences.decode(metadataPreferenceStorage))
    }

    private var metadataBasicRows: [MediaMetadataField] {
        MediaMetadataPresentation.basicRows(metadataSummaryRows)
    }

    private func basicMetadataValue(_ title: String) -> String? {
        metadataBasicRows.first { $0.title == title }?.value
    }

    private func setMetadataExpanded(_ expanded: Bool) {
        if expanded { demoGesture?(.more) }
        guard metadataExpanded != expanded else { return }
        withAnimation(reduceMotion ? nil : .spring(response: 0.30, dampingFraction: 0.85)) {
            metadataExpanded = expanded
            if !expanded { metadataCopyReceipt = false }
        }
    }

    private var metadata: some View {
        VStack(alignment: .leading, spacing: 5) {
            Capsule()
                .fill(GalleryTheme.secondary.opacity(0.55))
                .frame(width: 32, height: 4)
                .frame(maxWidth: .infinity, minHeight: 12)
                .contentShape(Rectangle())
                .accessibilityHidden(true)
                .gesture(DragGesture(minimumDistance: 12).onEnded { value in
                    if value.translation.height < -24 { setMetadataExpanded(true) }
                    else if value.translation.height > 24 { setMetadataExpanded(false) }
                })
            HStack(spacing: 6) {
                Text("Information").font(.headline)
                Spacer(minLength: 4)
                GallerySlidingActions(items: metadataHeaderItems,
                    context: "metadata-\(asset.fingerprint)-\(metadataExpanded)-\(metadataFingerprint == asset.fingerprint)", compact: true)
                .padding(GalleryDockMetrics.navigationPadding)
                .fixedSize(horizontal: true, vertical: false)
            }
            if metadataExpanded {
                expandedMetadata
            } else {
                compactMetadata
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .modifier(MetadataInformationSurface(reduceTransparency: metadataReduceTransparency,
                                             contrast: metadataContrast))
        .contentShape(Rectangle())
        .simultaneousGesture(DragGesture(minimumDistance: 18).onEnded { value in
            guard !metadataExpanded, value.translation.height < -24,
                  abs(value.translation.height) > abs(value.translation.width) else { return }
            setMetadataExpanded(true)
        })
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("media-details-panel")
    }

    private var metadataHeaderItems: [GalleryActionItem] {
        var items: [GalleryActionItem] = []
        if metadataExpanded {
            items.append(.init(symbol: "doc.on.doc", title: "Copy all", identifier: "media-details-copy-all",
                enabled: !metadataRows.isEmpty && metadataFingerprint == asset.fingerprint,
                accessibilityTitle: "Copy all information", iconOnly: true) {
                    copyMetadata(metadataRows.map { $0.title + ": " + $0.value }.joined(separator: "\n"))
                })
        }
        items.append(.init(symbol: metadataExpanded ? "chevron.down" : "chevron.up",
            title: metadataExpanded ? "Less" : "More", identifier: metadataExpanded ? "media-details-less" : "media-details-more",
            accessibilityTitle: metadataExpanded ? "Less information" : "More information") {
                setMetadataExpanded(!metadataExpanded)
            })
        items.append(.init(symbol: "xmark", title: "Close", identifier: "media-details-close",
            accessibilityTitle: "Close information", iconOnly: true) {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: GalleryMotion.quickFadeSeconds)) { panel = .none }
            })
        return items
    }

    private var compactMetadata: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(verbatim: basicMetadataValue("Filename") ?? (asset.mediaType == .video ? "Video" : "Photo"))
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(GalleryTheme.ink)
                .lineLimit(1)
                .accessibilityIdentifier("media-details-filename")
            Text(verbatim: basicMetadataValue("Created") ?? asset.creationLabel)
                .font(.caption)
                .foregroundStyle(GalleryTheme.secondary)
                .lineLimit(1)
                .accessibilityIdentifier("media-details-created")
            HStack(spacing: 9) {
                Text(verbatim: basicMetadataValue("Dimensions") ?? "\(asset.pixelWidth) × \(asset.pixelHeight) px")
                    .accessibilityIdentifier("media-details-dimensions")
                if let type = basicMetadataValue("File type") { Text(verbatim: type) }
                if let duration = basicMetadataValue("Duration") { Text(verbatim: duration) }
            }
            .font(.caption.monospacedDigit())
            .foregroundStyle(GalleryTheme.secondary)
            .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("media-details-compact")
    }

    private var expandedMetadata: some View {
        VStack(alignment: .leading, spacing: 8) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(metadataRows.enumerated()), id: \.offset) { index, field in
                        HStack(alignment: .top, spacing: 8) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(verbatim: field.title)
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(GalleryTheme.secondary)
                                // Bound rendering, not the explicitly copied original.
                                let preview = String(field.value.prefix(16_384))
                                Text(verbatim: preview)
                                    .font(.footnote)
                                    .foregroundStyle(GalleryTheme.ink)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .accessibilityIdentifier("media-metadata-value-\(index)")
                                if preview != field.value {
                                    Text("Long field · Copy full text")
                                        .font(.caption)
                                        .foregroundStyle(GalleryTheme.secondary)
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            Button {
                                copyMetadata(field.value)
                            } label: {
                                Image(systemName: "doc.on.doc")
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Copy " + field.title)
                            .accessibilityIdentifier("media-metadata-copy-\(index)")
                        }
                    }
                    if metadataFingerprint != asset.fingerprint {
                        ProgressView("Reading local metadata…")
                            .font(.footnote)
                            .accessibilityIdentifier("media-details-loading")
                    } else {
                        Text(verbatim: embeddedDetails?.note ?? "Local metadata loaded.")
                            .font(.footnote)
                            .foregroundStyle(GalleryTheme.secondary)
                            .accessibilityIdentifier("media-details-source-status")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityIdentifier("media-details")
            if metadataCopyReceipt {
                Label("Copied", systemImage: "checkmark")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(GalleryTheme.keep)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Copied")
                    .accessibilityIdentifier("media-details-copy-status")
            }
        }
    }

    private func copyMetadata(_ text: String) {
        guard !text.isEmpty else { return }
        // Copy only on explicit tap, local pasteboard, no diagnostic payload.
        UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier: text]], options: [.localOnly: true])
        metadataCopyReceipt = true
    }

    private var panelTransition: AnyTransition {
        reduceMotion ? .identity : .move(edge: .bottom).combined(with: .opacity)
    }

    private func load() async {
        if scrubPreviewOnly {
            player?.pause()
            guard photo == nil, player == nil, loadingPreview == nil else { return }
            let frame = await asset.image(edge: 560, download: false, fast: true)
            guard !Task.isCancelled else { return }
            loadingPreview = frame
            return
        }
        if fullyLoadedReload == reload, hasVisibleMedia {
            if let player { updatePlayback(player) }
            return
        }
        #if DEBUG && targetEnvironment(simulator)
        if simulatorHoldsBlankVideo { return }
        if simulatorHoldsVideo {
            let frame = await asset.image(edge: 560, download: false, fast: true)
            if !Task.isCancelled { loadingPreview = frame }
            return // Test advances this task explicitly, never based on a race with a timer.
        }
        #endif
        // Only this asset's local thumbnail may stand in while high quality
        // media loads. Never show the previous photo under a new asset ID.
        let previewTask = Task { @MainActor in
            let preview = await asset.image(edge: 560, download: false, fast: true)
            guard !Task.isCancelled, photo == nil, player == nil else { return }
            loadingPreview = preview
        }
        defer { previewTask.cancel() }
        if asset.mediaType == .video {
            guard let item = await asset.video(), !Task.isCancelled else {
                if !Task.isCancelled { loadingFailed = true }
                return
            }
            let video = AVPlayer(playerItem: item)
            video.isMuted = muted
            player = video
            fullyLoadedReload = reload
            loadingPreview = nil
            updatePlayback(video)
        } else {
            let image = await asset.image(edge: 2048, download: true)
            guard !Task.isCancelled else { return }
            photo = image
            if image != nil { loadingPreview = nil; fullyLoadedReload = reload }
            loadingFailed = image == nil
        }
    }
}

struct AssetThumbnail: View {
    let asset: PHAsset
    var edge: CGFloat = 168
    var download = false
    @State private var image: UIImage?

    var body: some View {
        Color.clear.overlay {
            if let image { Image(uiImage: image).resizable().scaledToFill() }
            else { Image(systemName: asset.mediaType == .video ? "video" : "photo").foregroundStyle(GalleryTheme.secondary) }
        }
        .background(GalleryTheme.surface)
        .clipped()
        .task(id: "\(asset.fingerprint)-\(download)") {
            let result = await PhotosMedia.image(asset, edge: edge, download: download)
            if !Task.isCancelled { image = result }
        }
        .accessibilityHidden(true)
    }
}

/// Exact normalized frame above the full oriented video; its mask never
/// changes the AV composition, and its drag targets cannot reach review taps.
private struct VideoFreeformCropGuide: View {
    let selection: CGRect
    let sourceSize: CGSize
    let viewport: CGSize
    let update: (CGRect) -> Void

    private var full: CGRect {
        let fit = ReviewZoomViewport.fittedContent(media: sourceSize, in: viewport)
        return CGRect(x: (viewport.width - fit.width) / 2, y: (viewport.height - fit.height) / 2,
                      width: fit.width, height: fit.height)
    }

    private var frame: CGRect {
        CGRect(x: full.minX + selection.minX * full.width, y: full.minY + selection.minY * full.height,
               width: selection.width * full.width, height: selection.height * full.height)
    }

    var body: some View {
        if full.width > 0, full.height > 0 {
            ZStack(alignment: .topLeading) {
                Path { path in
                    path.addRect(full)
                    path.addRect(frame)
                }
                .fill(.black.opacity(0.52), style: FillStyle(eoFill: true))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                Rectangle().strokeBorder(.white, lineWidth: 1.5)
                    .frame(width: frame.width, height: frame.height)
                    .position(x: frame.midX, y: frame.midY)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)

                VideoCropDragTarget(selection: selection, sourceFrame: full, transform: ReviewMediaTransform.movedFreeform,
                                    update: update) {
                    Rectangle().fill(.clear).contentShape(Rectangle())
                }
                .frame(width: frame.width, height: frame.height)
                .position(x: frame.midX, y: frame.midY)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Move crop frame")
                .accessibilityAction(named: Text("Move left")) { move(width: -0.02, height: 0) }
                .accessibilityAction(named: Text("Move right")) { move(width: 0.02, height: 0) }
                .accessibilityAction(named: Text("Move up")) { move(width: 0, height: -0.02) }
                .accessibilityAction(named: Text("Move down")) { move(width: 0, height: 0.02) }

                ForEach(ReviewMediaTransform.Corner.allCases, id: \.self) { corner in
                    VideoCropDragTarget(selection: selection, sourceFrame: full,
                                        transform: { rect, translation in
                                            ReviewMediaTransform.resizedFreeform(rect, corner: corner, translation: translation)
                                        }, update: update) {
                        ZStack {
                            Circle().fill(.black.opacity(0.58)).frame(width: 20, height: 20)
                            Circle().strokeBorder(.white, lineWidth: 2).frame(width: 16, height: 16)
                        }
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                    }
                    .position(x: clampedHandle(corner.left ? frame.minX : frame.maxX, extent: viewport.width),
                              y: clampedHandle(corner.top ? frame.minY : frame.maxY, extent: viewport.height))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Crop \(corner.top ? "top" : "bottom") \(corner.left ? "left" : "right") corner")
                    .accessibilityIdentifier("video-freeform-corner-\(corner.rawValue)")
                    .accessibilityAdjustableAction { direction in
                        switch direction {
                        case .increment: resize(corner: corner, amount: 0.02)
                        case .decrement: resize(corner: corner, amount: -0.02)
                        @unknown default: break
                        }
                    }
                }
            }
            .frame(width: viewport.width, height: viewport.height)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("video-freeform-crop-guide")
            .accessibilityValue("\(Int(selection.width * 100))% width, \(Int(selection.height * 100))% height")
        }
    }

    private func clampedHandle(_ position: CGFloat, extent: CGFloat) -> CGFloat {
        let inset = min(22, extent / 2)
        return min(extent - inset, max(inset, position))
    }

    private func move(width: CGFloat, height: CGFloat) {
        update(ReviewMediaTransform.movedFreeform(selection, translation: CGSize(width: width, height: height)))
    }

    private func resize(corner: ReviewMediaTransform.Corner, amount: CGFloat) {
        update(ReviewMediaTransform.resizedFreeform(selection, corner: corner,
            translation: CGSize(width: corner.left ? -amount : amount, height: corner.top ? -amount : amount)))
    }
}

/// A gesture captures a stable normalized origin and the global touch travel.
/// Layout/handle movement during the drag cannot feed back as another delta.
private struct VideoCropDragTarget<Content: View>: View {
    let selection: CGRect
    let sourceFrame: CGRect
    let transform: (CGRect, CGSize) -> CGRect
    let update: (CGRect) -> Void
    let content: () -> Content

    init(selection: CGRect, sourceFrame: CGRect, transform: @escaping (CGRect, CGSize) -> CGRect,
         update: @escaping (CGRect) -> Void, @ViewBuilder content: @escaping () -> Content) {
        self.selection = selection
        self.sourceFrame = sourceFrame
        self.transform = transform
        self.update = update
        self.content = content
    }

    @State private var origin: CGRect?
    @GestureState private var dragging = false

    var body: some View {
        content()
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                .updating($dragging) { _, state, _ in state = true }
                .onChanged { value in
                    guard sourceFrame.width > 0, sourceFrame.height > 0 else { return }
                    if origin == nil { origin = selection }
                    guard let origin else { return }
                    update(transform(origin, CGSize(width: value.translation.width / sourceFrame.width,
                                                    height: value.translation.height / sourceFrame.height)))
                }
                .onEnded { _ in origin = nil })
            .onChange(of: dragging) { _, active in if !active { origin = nil } }
    }
}


// Information uses the same native glass renderer as navigation, with a
// system-material fallback rather than the previous opaque purple plate.
private struct MetadataInformationSurface: ViewModifier {
    let reduceTransparency: Bool
    let contrast: ColorSchemeContrast

    @ViewBuilder func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 22)
        if #available(iOS 26, *), !reduceTransparency, contrast != .increased {
            content.galleryGlass(in: shape)
        } else if reduceTransparency || contrast == .increased {
            content.background(Color(uiColor: .secondarySystemBackground), in: shape)
        } else {
            content.background(.regularMaterial, in: shape)
        }
    }
}
