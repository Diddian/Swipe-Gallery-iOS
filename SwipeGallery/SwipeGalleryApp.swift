import Photos
import PhotosUI
import SwiftUI

@main
struct SwipeGalleryApp: App {
    var body: some Scene {
        WindowGroup {
            GalleryView()
                .preferredColorScheme(.dark)
        }
    }
}

private struct GalleryView: View {
    @StateObject private var store = GalleryStore()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL

    @State private var fullscreen = false
    @State private var crop: CropSession?
    @State private var cropReady = false
    @State private var panel: CardPanel = .none
    @State private var comparison: [PHAsset] = []
    @State private var comparisonAnchor: PHAsset?
    @State private var choosingSimilar = false
    @State private var sheet: GallerySheet?

    var body: some View {
        VStack(spacing: fullscreen ? 5 : 12) {
            header

            if let asset = store.current, let session = Binding($crop),
               session.wrappedValue.assetID == asset.localIdentifier {
                CropEditor(asset: asset, session: session, ready: $cropReady)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.horizontal, fullscreen ? 0 : 16)
                    .disabled(store.working)
                cropActions(for: asset)
            } else if let asset = store.current {
                ReviewCard(asset: asset, fullscreen: fullscreen, disabled: store.working,
                           stars: store.ledger.ratings[asset.localIdentifier, default: 0],
                           panel: $panel, expand: toggleFullscreen, crop: { beginCrop(asset) },
                           decide: { action, image in submit(action, asset: asset, image: image) },
                           rate: { store.rate($0, for: asset) })
                    .id(asset.fingerprint)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(.horizontal, fullscreen ? 0 : 16)

                if !comparison.isEmpty && !fullscreen {
                    relatedPhotos.transition(reduceMotion ? .identity : .opacity.combined(with: .offset(y: 8)))
                }
                actions(for: asset)
            } else {
                emptyState
            }
        }
        .frame(maxWidth: fullscreen ? .infinity : 650, maxHeight: .infinity)
        .padding(.bottom, 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background((fullscreen ? Color.black : GalleryTheme.canvas).ignoresSafeArea())
        .foregroundStyle(GalleryTheme.ink)
        .task { store.open() }
        .task(id: comparisonAnchor?.fingerprint) {
            guard let anchor = comparisonAnchor else { return }
            let group = await store.similar(to: anchor)
            guard !Task.isCancelled, comparisonAnchor?.fingerprint == anchor.fingerprint else { return }
            animate { comparison = group }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && store.loaded { store.open() }
        }
        .onChange(of: store.current?.fingerprint, initial: true) { _, _ in
            if choosingSimilar {
                choosingSimilar = false
            } else {
                comparison = []
                comparisonAnchor = store.current
            }
            panel = fullscreen ? .rating : .none
            if crop?.assetID != store.current?.localIdentifier { crop = nil }
            if store.current == nil { fullscreen = false }
        }
        .onChange(of: store.deck.map(\.localIdentifier)) { _, visible in
            comparison.removeAll { !visible.contains($0.localIdentifier) }
            if comparison.count < 2 { comparison = [] }
        }
        .sheet(item: $sheet) { route in
            GallerySheetView(route: route, store: store)
        }
        .alert("Swipe Gallery", isPresented: Binding(get: { sheet == nil && store.message != nil },
                                                       set: { if !$0 { store.message = nil } })) {
            Button("OK") { store.message = nil }
        } message: {
            Text(store.message ?? "")
        }
    }

    private var header: some View {
        HStack(spacing: 5) {
            if crop != nil {
                Text("Crop").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
            } else if fullscreen {
                iconButton("chevron.down", label: "Close full screen", action: toggleFullscreen)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Swipe Gallery")
                        .font(.title2.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    if let asset = store.current {
                        Text(asset.creationLabel).font(.footnote).foregroundStyle(GalleryTheme.secondary)
                    }
                }
            }
            Spacer(minLength: 4)
            if store.status == .limited && !fullscreen && crop == nil {
                iconButton("photo.stack", label: "Manage selected photos", action: presentLimitedLibrary)
            }
            if !fullscreen && crop == nil {
                Button {
                    sheet = .queue
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "trash")
                        if !store.ledger.pending.isEmpty {
                            Text(store.ledger.pending.count, format: .number).font(.footnote.monospacedDigit())
                        }
                    }
                    .frame(minWidth: 44, minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Deletion queue")
                .accessibilityValue(store.ledger.pending.count.formatted())
                .accessibilityIdentifier("queue")
                iconButton("clock.arrow.circlepath", label: "Review history") { sheet = .history }
            }
        }
        .padding(.horizontal, 18)
        .padding(.top, 5)
    }

    private var emptyState: some View {
        ScrollView {
            VStack(spacing: 14) {
                if !store.loaded {
                    ProgressView("Opening gallery").tint(GalleryTheme.ink)
                } else if !store.canRead {
                    Image(systemName: "photo.on.rectangle").font(.largeTitle).accessibilityHidden(true)
                    Text("Open your photo library").font(.title2.weight(.semibold))
                    Text("Review your photos and videos here. Swipe left to queue deletion or right to keep.")
                        .font(.body).foregroundStyle(GalleryTheme.secondary)
                    if store.status == .restricted {
                        Text("Photos access is restricted on this device.").foregroundStyle(GalleryTheme.secondary)
                    } else {
                        Button(store.status == .notDetermined ? "Allow Photos access" : "Open Settings") {
                            if store.status == .notDetermined { Task { await store.authorize() } }
                            else if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(GalleryTheme.keep)
                        .foregroundStyle(GalleryTheme.canvas)
                    }
                } else {
                    Image(systemName: "checkmark.circle").font(.largeTitle).accessibilityHidden(true)
                    Text("You’re caught up").font(.title2.weight(.semibold))
                    if !store.ledger.pending.isEmpty {
                        Button("Review deletion queue") { sheet = .queue }.buttonStyle(.bordered)
                    } else {
                        Text("New photos and videos will appear here.").foregroundStyle(GalleryTheme.secondary)
                    }
                    if store.ledger.undoTarget != nil {
                        Button("Return last item", action: store.undo).buttonStyle(.bordered)
                    }
                }
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: 360)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .defaultScrollAnchor(.center)
        .scrollBounceBehavior(.basedOnSize)
    }

    private var relatedPhotos: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Similar photos").font(.footnote.weight(.semibold)).foregroundStyle(GalleryTheme.secondary)
                .padding(.horizontal, 18)
                .accessibilityAddTraits(.isHeader)
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(Array(comparison.enumerated()), id: \.element.localIdentifier) { index, asset in
                        let selected = store.current?.localIdentifier == asset.localIdentifier
                        Button {
                            guard !selected else { return }
                            choosingSimilar = true
                            store.select(asset)
                        } label: {
                            AssetThumbnail(asset: asset)
                                .frame(width: 56, height: 46)
                                .clipShape(RoundedRectangle(cornerRadius: 7))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 7)
                                        .strokeBorder(selected ? GalleryTheme.keep : .clear, lineWidth: 2)
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Similar photo \(index + 1)")
                        .accessibilityAddTraits(selected ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 18)
            }
            .scrollIndicators(.hidden)
        }
        .disabled(store.working)
    }

    private func actions(for asset: PHAsset) -> some View {
        HStack(spacing: 7) {
            actionButton("xmark", text: "Delete", tint: GalleryTheme.delete, id: "delete") {
                submit(.queued, asset: asset)
            }
            .accessibilityLabel("Queue for deletion")
            actionButton("arrow.uturn.backward", text: "Return", tint: GalleryTheme.ink, id: "undo", action: store.undo)
                .disabled(store.ledger.undoTarget == nil)
                .opacity(store.ledger.undoTarget == nil ? 0.4 : 1)
            let rated = store.ledger.ratings[asset.localIdentifier] != nil
            actionButton(rated || panel == .rating ? "star.fill" : "star", text: "Rate",
                         tint: GalleryTheme.star, id: "rate") {
                animate { panel = panel == .rating ? .none : .rating }
            }
            actionButton("checkmark", text: "Keep", tint: GalleryTheme.keep, id: "keep") {
                submit(.kept, asset: asset)
            }
        }
        .disabled(store.working)
        .padding(.horizontal, 16)
        .padding(.top, 2)
    }

    private func cropActions(for asset: PHAsset) -> some View {
        HStack(spacing: 7) {
            actionButton("xmark", text: "Cancel", tint: GalleryTheme.delete, id: "cancel-crop") {
                crop = nil
            }
            actionButton("arrow.uturn.backward", text: "Return", tint: GalleryTheme.ink, id: "undo-crop") {
                crop?.undo()
            }
            .disabled(crop?.canUndo != true)
            .opacity(crop?.canUndo == true ? 1 : 0.4)
            actionButton("star", text: "Rate", tint: GalleryTheme.star, id: "rate-crop") {}
                .disabled(true)
                .opacity(0.35)
            actionButton("checkmark", text: store.working ? "Saving" : "Save", tint: GalleryTheme.keep, id: "save-crop") {
                guard let crop else { return }
                Task {
                    if await store.saveCrop(crop, for: asset) { self.crop = nil }
                }
            }
            .disabled(!cropReady)
            .opacity(cropReady ? 1 : 0.4)
        }
        .disabled(store.working)
        .padding(.horizontal, 16)
        .padding(.top, 2)
    }

    private func beginCrop(_ asset: PHAsset) {
        guard asset.supportsCrop, asset.pixelWidth > 0, asset.pixelHeight > 0 else { return }
        cropReady = false
        crop = CropSession(assetID: asset.localIdentifier,
                           sourceSize: CGSize(width: asset.pixelWidth, height: asset.pixelHeight))
    }

    private func actionButton(_ symbol: String, text: String, tint: Color, id: String,
                              action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol).font(.title3.weight(.semibold)).frame(height: 27)
                Text(text).font(.caption.weight(.medium)).lineLimit(1).minimumScaleFactor(0.72)
            }
            .frame(maxWidth: .infinity, minHeight: 57)
            .foregroundStyle(tint)
            .background(GalleryTheme.surface, in: RoundedRectangle(cornerRadius: 15))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    private func iconButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.body.weight(.medium)).frame(width: 44, height: 44)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func submit(_ action: ReviewLedger.Action, asset: PHAsset, image: UIImage? = nil) {
        Task { await store.decide(action, asset: asset, image: image) }
    }

    private func toggleFullscreen() {
        animate {
            fullscreen.toggle()
            panel = fullscreen ? .rating : .none
        }
    }

    private func animate(_ updates: () -> Void) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.23), updates)
    }

    private func presentLimitedLibrary() {
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive }),
              let controller = scene.keyWindow?.rootViewController else { return }
        PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: controller)
    }
}

private enum GallerySheet: String, Identifiable {
    case history, queue
    var id: String { rawValue }
    var title: String { self == .queue ? "Deletion queue" : "Review history" }
}

private struct GallerySheetView: View {
    let route: GallerySheet
    @ObservedObject var store: GalleryStore
    @Environment(\.dismiss) private var dismiss
    @State private var confirmClear = false

    var body: some View {
        NavigationStack {
            Group {
                if route == .queue { queue }
                else { history }
            }
            .navigationTitle(route.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }

    private var queue: some View {
        let accessible = store.pendingAssets()
        let unavailable = store.ledger.pending.count - accessible.count
        return List {
            if store.ledger.pending.isEmpty {
                ContentUnavailableView("Nothing queued", systemImage: "trash",
                                       description: Text("Left swipes and Delete add items here."))
            } else {
                Section {
                    ForEach(accessible, id: \.localIdentifier) { asset in
                        HStack {
                            AssetThumbnail(asset: asset).frame(width: 48, height: 48)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                            VStack(alignment: .leading, spacing: 3) {
                                Text(asset.creationLabel)
                                Text(asset.mediaType == .video ? "Video" : "Photo")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Return") { store.returnPending(asset) }
                                .buttonStyle(.borderless)
                        }
                    }
                } footer: {
                    Text("Return restores an item to the deck. Photos asks for confirmation before moving queued items to Recently Deleted.")
                }

                if unavailable > 0 {
                    Section {
                        Button("Clear unavailable entries") { confirmClear = true }
                    } footer: {
                        Text("\(unavailable) queued items are outside your accessible library. Clearing these entries only updates the queue.")
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if !accessible.isEmpty {
                Button(role: .destructive) {
                    Task { await store.emptyQueue() }
                } label: {
                    Text("Move \(accessible.count) to Recently Deleted")
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent)
                .tint(GalleryTheme.delete)
                .foregroundStyle(GalleryTheme.canvas)
                .disabled(store.working || unavailable > 0)
                .padding()
                .background(.regularMaterial)
            }
        }
        .disabled(store.working)
        .confirmationDialog("Clear unavailable queue entries?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear entries", role: .destructive, action: store.clearUnavailable)
        }
        .alert("Swipe Gallery", isPresented: Binding(get: { store.message != nil },
                                                       set: { if !$0 { store.message = nil } })) {
            Button("OK") { store.message = nil }
        } message: {
            Text(store.message ?? "")
        }
    }

    private var history: some View {
        List {
            if store.ledger.history.isEmpty {
                ContentUnavailableView("No reviews yet", systemImage: "clock",
                                       description: Text("Your recent decisions will appear here."))
            }
            if store.canRead {
                ForEach(store.ledger.history.reversed()) { entry in
                    HStack(spacing: 12) {
                        Group {
                            if store.status == .authorized, let data = entry.thumbnail, let image = UIImage(data: data) {
                                Image(uiImage: image).resizable().scaledToFill()
                            } else {
                                Image(systemName: "photo").foregroundStyle(.secondary)
                            }
                        }
                        .frame(width: 48, height: 48)
                        .background(GalleryTheme.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .accessibilityHidden(true)

                        VStack(alignment: .leading, spacing: 4) {
                            Text(entry.action.label)
                            Text(entry.date, format: .dateTime.day().month().hour().minute())
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                }
            } else if !store.ledger.history.isEmpty {
                ContentUnavailableView("Photos access required", systemImage: "lock")
            }
        }
    }
}
