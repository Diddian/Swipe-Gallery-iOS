import AVKit
import Photos
import SwiftUI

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
    let asset: PHAsset
    let disabled: Bool
    let stars: Int
    @Binding var panel: CardPanel
    let crop: (() -> Void)?
    let transformCopy: (() -> Void)?
    let bestShot: (() -> Void)?
    let browse: (ReviewBrowseDirection) -> Bool
    let showGrid: () -> Void
    let motion: Namespace.ID?
    let nudge: CGFloat
    let decide: (ReviewLedger.Action, UIImage?) -> Void
    let rate: (Int) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase
    @State private var offset: CGFloat = 0
    @State private var zoom = ReviewZoomViewport()
    @State private var photo: UIImage?
    @State private var player: AVPlayer?
    @State private var looper: AVPlayerLooper?
    @State private var muted = true
    @State private var playing = true
    @State private var scrubTime: Double?
    @State private var loadingFailed = false
    @State private var details: [String] = []
    @State private var reload = 0

    var body: some View {
        VStack(spacing: 4) {
            stage
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if let player { playbackBar(player) }
            if panel == .rating { rating.transition(panelTransition) }
            if panel == .details { metadata.transition(panelTransition) }
            toolRail
        }
        .task(id: reload) { await load() }
        .onChange(of: asset.fingerprint) { _, _ in resetZoom() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && playing && scrubTime == nil { player?.play() }
            else { player?.pause() }
        }
        .onDisappear {
            player?.pause()
            looper = nil
        }
    }

    private var stage: some View {
        GeometryReader { geometry in
            let threshold = ReviewSwipePolicy.settleDistance(width: geometry.size.width)
            ZStack {
                Rectangle().fill(GalleryTheme.stage)
                media
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .scaleEffect(zoom.scale)
                    .offset(zoom.offset)
                    .galleryMediaMotion(id: asset.localIdentifier, in: motion)
                    .offset(x: nudge)
                    .accessibilityHidden(true)
                gestureSurface(geometry.size)
                if loadingFailed {
                    Button("Media unavailable · Retry") { loadingFailed = false; reload += 1 }
                        .buttonStyle(.bordered)
                }
                if offset.magnitude > ReviewSwipePolicy.startDistance {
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
    }

    private func gestureSurface(_ viewport: CGSize) -> some View {
        let surface = ReviewStageGesture(disabled: disabled, zoomed: zoom.isZoomed, tap: { location in
            if let direction = ReviewBrowseDirection.at(x: location.x, width: viewport.width) { navigate(direction) }
        }, hold: presentGrid, pinch: { factor, location in
            guard photo != nil || player != nil else { return }
            zoom = zoom.magnified(by: factor, around: location, in: viewport, media: zoomMediaSize)
        }, pan: { delta in
            zoom = zoom.panned(by: delta, in: viewport, media: zoomMediaSize)
        }, reviewDrag: { change in
            offset = ReviewSwipePolicy.displayOffset(x: change.width, y: change.height)
        }, reviewEnd: { change, prediction in
            guard let direction = ReviewSwipePolicy.direction(width: viewport.width,
                x: change.width, y: change.height, predictedX: prediction.width, predictedY: prediction.height) else { return }
            decide(direction == .right ? .kept : .queued, photo)
        })
        let level = Double(zoom.scale).formatted(.percent.precision(.fractionLength(0)))
        let described = surface
            .onChange(of: viewport) { _, size in zoom = zoom.clamped(in: size, media: zoomMediaSize) }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Review media")
            .accessibilityValue(level)
            .accessibilityIdentifier("media")
        let navigation = described
            .accessibilityAction(named: Text("Previous item")) { navigate(.previous) }
            .accessibilityAction(named: Text("Next item")) { navigate(.next) }
            .accessibilityAction(named: Text("Open gallery grid")) { presentGrid() }
        return navigation
            .accessibilityAction(named: Text("Zoom in")) { changeZoom(by: 1.5, viewport: viewport) }
            .accessibilityAction(named: Text("Zoom out")) { changeZoom(by: 1 / 1.5, viewport: viewport) }
            .accessibilityAction(named: Text("Reset zoom")) { resetZoom() }
            .accessibilityAction(named: Text("Keep")) { if !disabled { decide(.kept, photo) } }
            .accessibilityAction(named: Text("Queue for deletion")) { if !disabled { decide(.queued, photo) } }
    }

    private var zoomMediaSize: CGSize {
        if let size = player?.currentItem?.presentationSize, size.width > 0 && size.height > 0 { return size }
        return photo?.size ?? CGSize(width: asset.pixelWidth, height: asset.pixelHeight)
    }

    private func changeZoom(by factor: CGFloat, viewport: CGSize) {
        guard !disabled, photo != nil || player != nil else { return }
        zoom = zoom.magnified(by: factor, around: CGPoint(x: viewport.width / 2, y: viewport.height / 2),
                              in: viewport, media: zoomMediaSize)
    }

    private func resetZoom() { zoom = ReviewZoomViewport() }

    private func navigate(_ direction: ReviewBrowseDirection) {
        guard !disabled else { return }
        player?.pause()
        if !browse(direction), playing && scenePhase == .active && scrubTime == nil { player?.play() }
    }

    private func presentGrid() {
        guard !disabled else { return }
        player?.pause()
        showGrid()
    }

    @ViewBuilder private var media: some View {
        if let player {
            NativeVideo(player: player).allowsHitTesting(false)
        } else if let photo {
            Image(uiImage: photo).resizable().scaledToFit()
        } else if !loadingFailed {
            ProgressView().tint(GalleryTheme.ink)
        }
    }

    private var toolRail: some View {
        HStack(spacing: 3) {
            tool("chevron.left", title: "Previous photo", id: "previous-photo", iconOnly: true) { navigate(.previous) }
            Spacer(minLength: 0)
            if zoom.isZoomed {
                tool("arrow.down.right.and.arrow.up.left", title: "Reset zoom",
                     id: "reset-review-zoom", iconOnly: true, action: resetZoom)
            }
            if let crop { tool("crop", title: "Crop", id: "crop", action: crop) }
            if let transformCopy { tool("rotate.right", title: "Rotate", id: "transform-media-copy", action: transformCopy) }
            if let bestShot { tool("square.on.square", title: "Best Shot", id: "open-best-shot", action: bestShot) }
        }
        .padding(.horizontal, 10)
        .disabled(disabled)
        .accessibilityIdentifier("review-tool-rail")
    }

    private func tool(_ symbol: String, title: LocalizedStringKey, id: String,
                      iconOnly: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol).accessibilityHidden(true)
                if !iconOnly { Text(title).lineLimit(1).minimumScaleFactor(0.7) }
            }
            .font(.footnote.weight(.semibold))
            .padding(.horizontal, 5)
            .frame(minWidth: 44, minHeight: 44)
            .foregroundStyle(GalleryTheme.ink)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
        .accessibilityIdentifier(id)
    }

    private func playbackBar(_ player: AVPlayer) -> some View {
        HStack(spacing: 3) {
            tool(playing ? "pause.fill" : "play.fill", title: playing ? "Pause video" : "Play video",
                 id: "video-playback", iconOnly: true) {
                playing.toggle()
                if playing && scenePhase == .active && scrubTime == nil { player.play() } else { player.pause() }
            }
            tool(muted ? "speaker.slash.fill" : "speaker.wave.2.fill", title: muted ? "Unmute video" : "Mute video",
                 id: "video-mute", iconOnly: true) {
                muted.toggle()
                player.isMuted = muted
            }
            videoTimeline(player)
        }
        .padding(.horizontal, 10)
        .disabled(disabled)
    }

    private func videoTimeline(_ player: AVPlayer) -> some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { _ in
            let itemDuration = player.currentItem?.duration.seconds ?? 0
            let duration = itemDuration.isFinite && itemDuration > 0 ? itemDuration : asset.duration
            if duration.isFinite && duration > 0 {
                let time = clampedVideoTime(player.currentTime().seconds, duration: duration)
                let value = clampedVideoTime(scrubTime ?? time, duration: duration)
                VStack(spacing: 0) {
                    Slider(value: Binding(get: {
                        clampedVideoTime(scrubTime ?? player.currentTime().seconds, duration: duration)
                    }, set: { seconds in
                        let target = clampedVideoTime(seconds, duration: duration)
                        if scrubTime != nil { scrubTime = target }
                        player.seek(to: CMTime(seconds: target, preferredTimescale: 600))
                    }), in: 0...duration, onEditingChanged: { editing in
                        if editing {
                            scrubTime = clampedVideoTime(player.currentTime().seconds, duration: duration)
                            player.pause()
                        } else {
                            if let target = scrubTime {
                                player.seek(to: CMTime(seconds: target, preferredTimescale: 600),
                                            toleranceBefore: .zero, toleranceAfter: .zero)
                            }
                            scrubTime = nil
                            if playing && scenePhase == .active { player.play() }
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
                    .font(.caption2.monospacedDigit())
                    .accessibilityHidden(true)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .galleryPlate(in: RoundedRectangle(cornerRadius: 12), fill: GalleryTheme.mediaPlate)
                .disabled(disabled)
            }
        }
    }

    private func clampedVideoTime(_ seconds: Double, duration: Double) -> Double {
        seconds.isFinite ? min(duration, max(0, seconds)) : 0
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
        .padding(.horizontal, 16)
        .disabled(disabled)
    }

    private var metadata: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(Array(details.enumerated()), id: \.offset) { index, value in
                Text(value)
                    .font(index == 0 ? .subheadline.weight(.semibold) : .footnote)
                    .foregroundStyle(index == 0 ? GalleryTheme.ink : GalleryTheme.secondary)
                    .lineLimit(index == 0 ? 2 : 1)
                    .textSelection(.enabled)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .accessibilityIdentifier("media-details")
    }

    private var panelTransition: AnyTransition {
        reduceMotion ? .identity : .move(edge: .bottom).combined(with: .opacity)
    }

    private func load() async {
        details = asset.details
        if asset.mediaType == .video {
            guard let item = await PhotosMedia.video(asset), !Task.isCancelled else {
                if !Task.isCancelled { loadingFailed = true }
                return
            }
            let video = AVQueuePlayer()
            looper = AVPlayerLooper(player: video, templateItem: item)
            video.isMuted = muted
            player = video
            if scenePhase == .active && playing { video.play() }
        } else {
            let image = await PhotosMedia.image(asset, edge: 2048, download: true)
            guard !Task.isCancelled else { return }
            photo = image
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
        .task(id: asset.fingerprint) {
            let result = await PhotosMedia.image(asset, edge: edge, download: download)
            if !Task.isCancelled { image = result }
        }
        .accessibilityHidden(true)
    }
}
