import AVKit
import Photos
import SwiftUI

struct ReviewMediaEditRequest: Identifiable {
    let asset: PHAsset
    var id: String { asset.localIdentifier }
}

struct ReviewMediaEditor: View {
    let asset: PHAsset
    let saveCopy: (PHAsset, URL) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    private enum Prepared {
        case still(CropPreparation, UIImage)
        case video(ReviewVideoPreview)
    }

    @State private var preparation: Prepared?
    @State private var player: AVPlayer?
    @State private var selection = ReviewMediaTransform()
    @State private var error: String?
    @State private var saved = false
    @State private var saving = false
    @State private var generation = 0

    var body: some View {
        NavigationStack {
            VStack(spacing: 14) {
                preview.frame(maxHeight: .infinity)
                if let error {
                    Text(error).font(.footnote.weight(.medium))
                        .foregroundStyle(GalleryTheme.delete)
                        .accessibilityIdentifier("media-copy-error")
                }
                controls
                Text("Saves a copy. The original stays untouched.")
                    .font(.footnote)
                    .foregroundStyle(GalleryTheme.secondary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(GalleryTheme.canvas)
            .foregroundStyle(GalleryTheme.ink)
            .navigationTitle(asset.mediaType == .video ? "Edit video" : "Rotate photo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(saved ? "Done" : "Cancel") { dismiss() }
                        .disabled(saving)
                        .accessibilityIdentifier("cancel-media-copy")
                }
                ToolbarItem(placement: .confirmationAction) {
                    if saving {
                        ProgressView().accessibilityLabel("Saving copy")
                    } else if saved {
                        Label("Copy saved", systemImage: "checkmark").foregroundStyle(GalleryTheme.keep)
                    } else {
                        Button("Save copy") { Task { await apply() } }
                            .disabled(preparation == nil || !selection.hasChanges || error != nil)
                            .accessibilityIdentifier("save-media-copy")
                    }
                }
            }
        }
        .interactiveDismissDisabled(saving)
        .task(id: generation) { await prepare() }
        .onChange(of: selection) { _, _ in
            if !saved { error = nil; updatePlayerComposition() }
        }
        .onChange(of: scenePhase) { _, phase in if phase != .active { player?.pause() } }
        .onDisappear { player?.pause() }
    }

    @ViewBuilder private var preview: some View {
        if let player {
            VideoPlayer(player: player)
                .accessibilityIdentifier("transformed-video-preview")
        } else if let preparation, case .still(_, let image) = preparation {
            GeometryReader { area in
                let swapped = selection.quarterTurns % 2 == 1
                let direction = swapped ? CGSize(width: image.size.height, height: image.size.width) : image.size
                if let crop = selection.cropRect(in: direction) {
                    let scale = min(area.size.width / crop.width, area.size.height / crop.height)
                    Image(uiImage: image)
                        .resizable()
                        .frame(width: image.size.width * scale, height: image.size.height * scale)
                        .rotationEffect(.degrees(Double(selection.quarterTurns) * 90))
                        .frame(width: crop.width * scale, height: crop.height * scale)
                        .clipped()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityLabel("Rotated photo preview")
                }
            }
        } else if error == nil {
            ProgressView("Loading preview").frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Button("Retry") { generation += 1 }
                .buttonStyle(.bordered)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var controls: some View {
        HStack(spacing: 10) {
            if asset.mediaType == .video {
                Menu {
                    ForEach(ReviewMediaTransform.Framing.allCases, id: \.self) { framing in
                        Button {
                            selection.framing = framing
                        } label: {
                            Label(framing.label, systemImage: selection.framing == framing ? "checkmark" : "crop")
                        }
                    }
                } label: {
                    Label(selection.framing.label, systemImage: "crop")
                        .frame(minHeight: 44)
                        .padding(.horizontal, 12)
                        .galleryPlate(in: RoundedRectangle(cornerRadius: 12), fill: GalleryTheme.surface)
                }
                .accessibilityLabel("Video crop ratio")
                .accessibilityValue(selection.framing.label)
            }
            Button {
                withAnimation(reduceMotion || asset.mediaType == .video ? nil : .easeInOut(duration: 0.18)) {
                    selection.rotateClockwise()
                }
            } label: {
                Label("Rotate", systemImage: "rotate.right")
                    .frame(minHeight: 44)
                    .padding(.horizontal, 12)
                    .galleryPlate(in: RoundedRectangle(cornerRadius: 12), fill: GalleryTheme.surface)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Rotate clockwise")
            .accessibilityIdentifier("rotate-media-copy")
        }
        .disabled(preparation == nil || saving || saved)
    }

    private func prepare() async {
        error = nil
        do {
            if asset.mediaType == .video {
                guard let source = await PhotosMedia.videoSource(asset) else { throw ReviewMediaRenderError.unavailable }
                let video = try await ReviewVideoPreview.prepare(source.asset, audioMix: source.audioMix)
                let item = AVPlayerItem(asset: video.source)
                item.audioMix = video.audioMix
                preparation = .video(video)
                player = AVPlayer(playerItem: item)
                updatePlayerComposition()
            } else {
                guard let source = await PhotosMedia.prepareCrop(asset),
                      let image = await PhotosMedia.image(asset, edge: 1600, download: true)
                else { throw ReviewMediaRenderError.unavailable }
                try Task.checkCancellation()
                preparation = .still(source, image)
            }
        } catch {
            if !Task.isCancelled { self.error = (error as? LocalizedError)?.errorDescription ?? "The original couldn’t be loaded." }
        }
    }

    private func updatePlayerComposition() {
        guard let preparation, case .video(let source) = preparation else { return }
        do { player?.currentItem?.videoComposition = try source.composition(for: selection) }
        catch { self.error = "The video preview isn’t available." }
    }

    private func apply() async {
        guard let preparation, selection.hasChanges, !saving, !saved, error == nil else { return }
        saving = true
        player?.pause()
        let edit = selection
        let isVideo = asset.mediaType == .video
        let scratch = FileManager.default.temporaryDirectory
            .appendingPathComponent("swipe-copy-" + UUID().uuidString, isDirectory: true)
        defer { saving = false; try? FileManager.default.removeItem(at: scratch) }

        do {
            try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: false)
            let output = scratch.appendingPathComponent(isVideo ? "Copy.mov" : "Copy.jpg")
            switch preparation {
            case .video(let source):
                try await source.exportCopy(selection: edit, to: output)
            case .still(let prepared, _):
                guard let source = prepared.input.fullSizeImageURL else { throw ReviewMediaRenderError.unavailable }
                try await Task.detached(priority: .userInitiated) {
                    try ReviewImageCopy.export(source, selection: edit, to: output)
                }.value
            }
            try Task.checkCancellation()
            try await saveCopy(asset, output)
            saved = true
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription
                ?? "The copy couldn’t be saved. Your original is unchanged."
        }
    }
}
