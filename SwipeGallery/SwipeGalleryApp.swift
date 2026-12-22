import Photos
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

// Local, bounded diagnostic breadcrumbs. Never include a filename, photo ID,
// GPS metadata, image, account detail or raw error description.
@MainActor
enum GalleryDiagnostics {
    private static let limit = 120
    private static let formatter = ISO8601DateFormatter()
    private static let file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
        .first?.appendingPathComponent("Swipe Gallery", isDirectory: true)
        .appendingPathComponent("diagnostics.txt")
    private static var events: [String] = {
        guard let file, let data = try? Data(contentsOf: file),
              let previous = String(data: data, encoding: .utf8) else { return [] }
        return previous.split(whereSeparator: \.isNewline).suffix(limit).map(String.init)
    }()
    private static var started = false
    private static var storageOK = true

    static func start() {
        guard !started else { return }
        started = true
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "unknown"
        record("launch build=\(build) os=\(ProcessInfo.processInfo.operatingSystemVersionString)")
    }

    static func record(_ event: String) {
        events.append("\(formatter.string(from: Date())) \(String(event.prefix(160)))")
        if events.count > limit { events.removeFirst(events.count - limit) }
        guard let file else { storageOK = false; return }
        do {
            var directory = file.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try directory.setResourceValues(values)
            try Data(events.joined(separator: "\n").utf8).write(to: file, options: .atomic)
            storageOK = true
        } catch {
            storageOK = false
        }
    }

    static func report() -> String {
        "Swipe Gallery diagnostic log v1\nLocal breadcrumbs, not an iOS crash stack.\nPersistence: \(storageOK ? "OK" : "unavailable")\n\n"
            + events.joined(separator: "\n")
    }
}

@main
struct SwipeGalleryApp: App {
    var body: some Scene {
        WindowGroup {
            GalleryView()
                .preferredColorScheme(.dark)
        }
    }
}

struct GalleryView: View {
    @StateObject private var store = GalleryStore()
    @StateObject private var mediaCopyJob = ReviewMediaCopyJob()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.openURL) private var openURL
    @AppStorage(SwipeTourProgress.persistenceKey) private var finishedCoach = false
    @State private var coachProgress = SwipeTourProgress()
    @State private var coachNotice: GalleryPracticeNotice?
    @State private var coachNudge: CGFloat = 0
    @State private var didNudge = false
    @State private var practiceRating = 0

    private enum Route { case review, grid, card, kept }

    @State private var route = Route.review
    @State private var inspectedAsset: PHAsset?
    @State private var keptPass: KeptReviewPass<PHAsset>?
    @State private var selection: Set<String>?
    @State private var scrollAnchor: String?
    @State private var showBatchRating = false
    @State private var batch: CropBatch?
    @State private var fullscreen = false
    @State private var crop: CropSession?
    @State private var cropInput: CropPreparation?
    @State private var panel: CardPanel = .none
    @State private var comparison: [PHAsset] = []
    @State private var comparisonAnchor: PHAsset?
    @State private var bestShot: BestShotSource?
    @State private var sheet: GallerySheet?
    @State private var mediaEditor: ReviewMediaEditRequest?
    @State private var deletionIntent: QueueDeletionIntent?
    @State private var matchedAssetID: String?
    @Namespace private var mediaMotion

    private var displayedAsset: PHAsset? {
        switch route {
        case .review: store.current
        case .grid: nil
        case .card: inspectedAsset
        case .kept: keptPass?.current
        }
    }

    private var showsActions: Bool {
        route == .grid ? selection != nil : displayedAsset != nil
    }

    private var coachActive: Bool {
        SwipeTourProgress.shouldPresent(hasFinished: finishedCoach) && route == .review && displayedAsset != nil
    }

    var body: some View {
        completionContent
            .sheet(item: $sheet) { route in
                GallerySheetView(route: route, store: store)
            }
            .sheet(item: $bestShot) { source in
                switch source {
                case .sample:
                    BestShotView(source: source)
                case .library(let snapshots):
                    BestShotView(source: source) { decision, thumbnails in
                        store.saveBestShot(decision, snapshots: snapshots, thumbnails: thumbnails)
                    }
                }
            }
            .sheet(item: $mediaEditor) { request in
                ReviewMediaEditor(asset: request.asset) { asset, source, edit in
                    mediaCopyJob.start(asset: asset, source: source, selection: edit) { asset, file in
                        try await store.saveTransformCopy(for: asset, file: file)
                    }
                }
            }
            .confirmationDialog("Rate selected items", isPresented: $showBatchRating, titleVisibility: .visible) {
                ForEach(1...5, id: \.self) { stars in
                    Button(stars == 1 ? "1 star" : "\(stars) stars") { rateSelection(stars) }
                }
                Button("Clear ratings") { rateSelection(0) }
            }
            .alert("Swipe Gallery", isPresented: Binding(get: { sheet == nil && store.message != nil },
                                                           set: { if !$0 { store.message = nil } })) {
                Button("OK") { store.message = nil }
            } message: {
                Text(store.message ?? "")
            }
            .queueClearFeedback(store.deletionReceipt, active: sheet == nil)
            .galleryPracticeFeedback($coachNotice)
            .task(id: coachActive) {
                guard coachActive, !didNudge, !reduceMotion else { return }
                didNudge = true
                try? await Task.sleep(for: .milliseconds(520))
                guard !Task.isCancelled, coachActive, !fullscreen, !coachProgress.hasKept,
                      !coachProgress.hasQueued else { return }
                withAnimation(.easeInOut(duration: 0.16)) { coachNudge = -6 }
                try? await Task.sleep(for: .milliseconds(160))
                guard !Task.isCancelled else { return }
                withAnimation(.easeInOut(duration: 0.29)) { coachNudge = 0 }
            }
    }

    private var galleryLayout: some View {
        VStack(spacing: fullscreen ? 5 : 8) {
            header.disabled(store.working)
            copyStatus
            if coachActive {
                HStack(spacing: 8) {
                    Text("Practice here. Left queues, right keeps.")
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(GalleryTheme.secondary)
                    Spacer(minLength: 4)
                    Button("Skip") { finishCoach() }
                        .font(.footnote.weight(.semibold))
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityIdentifier("skip-swipe-coach")
                }
                .padding(.horizontal, 12)
                .galleryPlate(in: RoundedRectangle(cornerRadius: 12), fill: GalleryTheme.surface)
                .padding(.horizontal, 16)
                .accessibilityIdentifier("review-coach")
            }

            if route == .grid {
                PhotoGrid(library: store.library, decisions: store.ledger.decisions, selection: selection,
                          activate: activateGridItem, select: selectGridItem, scrollAnchor: $scrollAnchor,
                          motion: reduceMotion ? nil : mediaMotion, matchedAssetID: matchedAssetID)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .disabled(store.working)
            } else if let asset = displayedAsset {
                if mediaEditor == nil { card(for: asset) }
                else { Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity) }
            } else {
                emptyState
            }

            if showsActions {
                footer
                    .padding(.horizontal, 16)
                    .padding(.top, 2)
                    .transition(reduceMotion ? .identity : .move(edge: .bottom).combined(with: .opacity))
            }
        }
        .frame(maxWidth: fullscreen || route == .grid ? .infinity : 650, maxHeight: .infinity)
        .padding(.bottom, route == .grid && selection == nil ? 0 : 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(GalleryTheme.canvas.ignoresSafeArea())
        .foregroundStyle(GalleryTheme.ink)
    }

    @ViewBuilder private var copyStatus: some View {
        switch mediaCopyJob.status {
        case .idle: EmptyView()
        case .rendering, .addingToPhotos:
            HStack(spacing: 8) {
                ProgressView().tint(GalleryTheme.ink)
                Text(mediaCopyJob.status == .rendering ? "Making a copy…" : "Adding copy to Photos…")
                    .font(.footnote.weight(.medium))
                Spacer()
            }
            .padding(.horizontal, 12).padding(.vertical, 7)
            .galleryPlate(in: RoundedRectangle(cornerRadius: 8), fill: GalleryTheme.surface)
            .padding(.horizontal, 16)
            .accessibilityIdentifier("media-copy-in-progress")
        case .saved:
            Label("Copy saved to Photos", systemImage: "checkmark.circle.fill")
                .font(.footnote.weight(.medium))
                .foregroundStyle(GalleryTheme.keep)
                .accessibilityIdentifier("media-copy-saved")
                .task {
                    try? await Task.sleep(for: .seconds(4))
                    if !Task.isCancelled && mediaCopyJob.status == .saved { mediaCopyJob.dismissStatus() }
                }
        case .failed(let error):
            HStack(spacing: 8) {
                Text(error).font(.footnote).foregroundStyle(GalleryTheme.delete)
                Spacer(minLength: 4)
                Button("Dismiss", action: mediaCopyJob.dismissStatus)
                    .frame(minHeight: 44)
            }
            .padding(.horizontal, 16)
            .accessibilityIdentifier("media-copy-error")
        }
    }

    private var observedGallery: some View {
        galleryLayout
        .task { GalleryDiagnostics.start(); store.open() }
        .task(id: comparisonAnchor?.fingerprint) {
            guard let anchor = comparisonAnchor else { return }
            let group = await store.similar(to: anchor)
            guard !Task.isCancelled, comparisonAnchor?.fingerprint == anchor.fingerprint else { return }
            animate { comparison = group }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active && store.loaded { store.open() }
        }
        .onChange(of: displayedAsset?.fingerprint, initial: true) { _, _ in
            comparison = []
            comparisonAnchor = route == .review ? displayedAsset : nil
            if let crop, crop.assetID != displayedAsset?.localIdentifier {
                endCrop("asset changed")
            }
            panel = .none
            if displayedAsset == nil { fullscreen = false }
        }
        .onChange(of: store.deck.map(\.localIdentifier)) { _, visible in
            comparison.removeAll { !visible.contains($0.localIdentifier) }
            if comparison.count < 2 { comparison = [] }
        }
        .onChange(of: store.library) { _, _ in reconcileLibrary() }
    }

    private var completionContent: some View {
        observedGallery
            .confirmQueueDeletion($deletionIntent) { ids in await store.emptyQueue(expectedIDs: ids) }
    }

    @ViewBuilder private func card(for asset: PHAsset) -> some View {
        if let snapshot = crop, snapshot.assetID == asset.localIdentifier {
            CropEditor(asset: asset, session: cropBinding(for: snapshot),
                       prepared: cropPreparationBinding(for: snapshot.sessionID))
                .id(snapshot.sessionID)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, fullscreen ? 0 : 16)
                .disabled(store.working)
        } else {
            let practiceOnly = coachActive
            ReviewCard(asset: asset, fullscreen: fullscreen, disabled: store.working,
                       stars: practiceOnly ? practiceRating : store.ledger.ratings[asset.localIdentifier, default: 0],
                       panel: $panel, expand: toggleFullscreen, crop: { beginCrop(asset) },
                       transformCopy: { beginTransformCopy(asset) },
                       browse: { direction in browse(direction, from: asset) },
                       showGrid: { openGrid(from: asset) }, motion: reduceMotion ? nil : mediaMotion,
                       nudge: coachActive && !reduceMotion ? coachNudge : 0,
                       decide: { action, image in submit(action, asset: asset, image: image, practiceOnly: practiceOnly) },
                       rate: { stars in
                           if practiceOnly || coachActive { practiceRating = stars }
                           else { store.rate(stars, for: [asset.localIdentifier]) }
                       })
                .id(asset.fingerprint + (practiceOnly ? ":coach" : ":review"))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, fullscreen ? 0 : 6)

            if route == .review && comparison.count >= 2 && !fullscreen && !coachActive {
                bestShotButton.transition(reduceMotion ? .identity : .opacity.combined(with: .offset(y: 8)))
            }
        }
    }

    // An unwrapped optional Binding can read nil during view teardown. Keep
    // a safe snapshot for the retiring view and reject all stale writes.
    private func cropBinding(for snapshot: CropSession) -> Binding<CropSession> {
        Binding(get: {
            if let current = crop, current.sessionID == snapshot.sessionID { return current }
            return snapshot
        }, set: { updated in
            guard crop?.sessionID == snapshot.sessionID,
                  updated.sessionID == snapshot.sessionID else { return }
            crop = updated
        })
    }

    private func cropPreparationBinding(for id: UUID) -> Binding<CropPreparation?> {
        Binding(get: {
            crop?.sessionID == id ? cropInput : nil
        }, set: { updated in
            guard crop?.sessionID == id else { return }
            cropInput = updated
        })
    }

    private var header: some View {
        HStack(spacing: 5) {
            if let batch {
                Text("Crop \(batch.position) of \(batch.count)")
                    .font(.title2.weight(.semibold).monospacedDigit())
                    .tracking(-0.45)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("batch-crop-progress")
                Spacer(minLength: 4)
                headerTextButton("Done", action: openGrid)
            } else if crop != nil {
                Text("Crop").font(.title2.weight(.semibold)).tracking(-0.45).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 4)
            } else if route == .grid {
                if selection == nil {
                    iconButton("chevron.left", label: "Back to review") {
                        animate { route = .review }
                    }
                    .galleryGlass(in: Circle(), interactive: true)
                    .disabled(store.working)
                }
                Text(selection.map { "\($0.count) selected" } ?? "Gallery")
                    .font(.largeTitle.weight(.heavy).monospacedDigit())
                    .tracking(-1.6)
                    .minimumScaleFactor(0.58)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 4)
                if selection == nil {
                    headerTextButton("Select") { animate { selection = [] } }
                        .disabled(store.library?.count == 0)
                } else {
                    headerTextButton("Cancel") { animate { selection = nil } }
                }
            } else if fullscreen {
                iconButton("chevron.down", label: "Close full screen", action: toggleFullscreen)
                    .galleryGlass(in: Circle(), interactive: true)
                Spacer(minLength: 4)
            } else if route == .kept, let keptPass {
                iconButton("chevron.left", label: "End kept review", action: closeKeptReview)
                    .galleryGlass(in: Circle(), interactive: true)
                    .accessibilityIdentifier("end-kept-review")
                VStack(alignment: .leading, spacing: 2) {
                    Text("Review kept")
                        .font(.title2.weight(.heavy))
                        .accessibilityAddTraits(.isHeader)
                    Text("\(keptPass.position + 1) of \(keptPass.count)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(GalleryTheme.secondary)
                        .accessibilityIdentifier("kept-review-progress")
                }
                Spacer(minLength: 4)
                queueButton
            } else {
                if route == .card {
                    iconButton("chevron.left", label: "Back to gallery", action: openGrid)
                        .galleryGlass(in: Circle(), interactive: true)
                        .disabled(store.working)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Review")
                        .font((route == .card && store.status == .limited ? Font.title2 : .largeTitle).weight(.heavy))
                        .tracking(-1.6)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .accessibilityAddTraits(.isHeader)
                    if let asset = displayedAsset {
                        Text(asset.creationLabel)
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(GalleryTheme.secondary)
                            .lineLimit(1)
                    }
                }
                Spacer(minLength: 4)
                HStack(spacing: 2) {
                    if store.status == .limited {
                        iconButton("photo.stack", label: "Manage selected photos", action: presentLimitedLibrary)
                    }
                    queueButton
                    iconButton("clock.arrow.circlepath", label: "Review history") { sheet = .history }
                    iconButton("square.grid.3x3", label: "Open gallery grid", action: openGrid)
                        .accessibilityIdentifier("open-grid")
                        .disabled(!store.canRead || store.working)
                        .opacity(store.canRead ? 1 : 0.4)
                        .foregroundStyle(GalleryTheme.ink)
                        .galleryPlate(in: RoundedRectangle(cornerRadius: 12), fill: GalleryTheme.surface)
                }
                .fixedSize(horizontal: true, vertical: false)
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 5)
    }

    private var queueButton: some View {
        Button {
            if coachActive {
                showPractice("Practice won’t change your queue", icon: "info")
                return
            }
            sheet = .queue
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "trash")
                    .foregroundStyle(store.ledger.pending.isEmpty ? GalleryTheme.ink : GalleryTheme.delete)
                if !store.ledger.pending.isEmpty {
                    Text(store.ledger.pending.count, format: .number)
                        .font(.caption.weight(.semibold).monospacedDigit())
                        .foregroundStyle(GalleryTheme.delete)
                }
            }
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Deletion queue")
        .accessibilityValue(store.ledger.pending.count.formatted())
        .accessibilityIdentifier("queue")
    }

    private func headerTextButton(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .galleryGlass(in: Capsule(), interactive: true)
        .disabled(store.working)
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
                        Button("Delete queued items…", action: promptToDeleteReviewedItems).buttonStyle(.bordered)
                    } else {
                        Text("New photos and videos will appear here.").foregroundStyle(GalleryTheme.secondary)
                    }
                    if store.ledger.hasKept {
                        Button(action: openKeptReview) {
                            Label("Review kept", systemImage: "photo.on.rectangle.angled")
                                .font(.subheadline.weight(.semibold))
                                .frame(minHeight: 44)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(GalleryTheme.keep)
                        .foregroundStyle(GalleryTheme.canvas)
                        .accessibilityIdentifier("review-kept")
                    }
                    if store.ledger.undoTarget != nil {
                        Button(store.canUndoBestShotGroup ? "Return Best Shot group" : "Return last item") { store.undo() }.buttonStyle(.bordered)
                    }
                }
                if store.loaded {
                    Button("Try sample burst") { bestShot = .sample }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("try-best-shot-sample")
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

    private func promptToDeleteReviewedItems() {
        guard !store.ledger.pending.isEmpty, !store.working else { return }
        deletionIntent = QueueDeletionIntent(ids: store.ledger.pending)
    }

    private var bestShotButton: some View {
        Button {
            guard route == .review, !coachActive, !store.working, comparison.count >= 2,
                  let anchor = displayedAsset,
                  comparison.contains(where: { $0.fingerprint == anchor.fingerprint }) else { return }
            bestShot = .library([anchor] + comparison.filter { $0.localIdentifier != anchor.localIdentifier })
        } label: {
            HStack(spacing: 10) {
                Image(systemName: "square.on.square")
                Text("Best Shot").font(.subheadline.weight(.semibold))
                Spacer()
                Text("\(comparison.count) similar").font(.caption.monospacedDigit())
                    .foregroundStyle(GalleryTheme.secondary)
                Image(systemName: "chevron.right").font(.caption.weight(.semibold))
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 12)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .galleryPlate(in: RoundedRectangle(cornerRadius: 8), fill: GalleryTheme.surface)
        .padding(.horizontal, 16)
        .disabled(store.working)
        .accessibilityIdentifier("open-best-shot")
    }

    private var footer: some View {
        Group {
            if route != .grid, crop == nil, let asset = displayedAsset {
                HStack(spacing: 6) { actions(for: asset) }
                    .padding(.top, 6)
                    .overlay(alignment: .top) {
                        Rectangle().fill(GalleryTheme.hairline).frame(height: 1)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
            } else {
                HStack(spacing: 3) {
                    if route == .grid { bulkActions }
                    else if let asset = displayedAsset { cropActions(for: asset) }
                }
                .padding(3)
                .galleryPlate(in: Capsule(), fill: GalleryTheme.surface)
            }
        }
        .disabled(store.working)
    }

    private var bulkActions: some View {
        Group {
            actionButton("xmark", text: "Remove", tint: GalleryTheme.delete, id: "bulk-delete") {
                submitSelection(.queued)
            }
            actionButton("crop", text: "Crop", tint: GalleryTheme.ink, id: "bulk-crop", action: startBatch)
            actionButton("star", text: "Rate", tint: GalleryTheme.star, id: "bulk-rate") { showBatchRating = true }
            actionButton("checkmark", text: "Keep", tint: GalleryTheme.keep, id: "bulk-keep", emphasized: true) {
                submitSelection(.kept)
            }
        }
        .disabled(selection?.isEmpty != false)
        .opacity(selection?.isEmpty == false ? 1 : 0.4)
    }

    @ViewBuilder private func actions(for asset: PHAsset) -> some View {
        let practiceOnly = coachActive
        decisionPad("arrow.left", text: "Queue", tint: GalleryTheme.delete, id: "delete") {
            submit(.queued, asset: asset, practiceOnly: practiceOnly)
        }
        .accessibilityLabel("Queue for deletion")
        if route != .kept {
            let canUndo = coachActive ? (coachProgress.hasKept || coachProgress.hasQueued) : store.ledger.undoTarget != nil
            reviewTool("arrow.uturn.backward", text: "Return", tint: GalleryTheme.ink, id: "undo") {
                if coachActive {
                    coachProgress.undoLast()
                    showPractice("Returned in practice", icon: "arrow.uturn.backward")
                } else if let restored = store.undo(), route == .card { inspectedAsset = restored }
            }
            .accessibilityLabel(!coachActive && store.canUndoBestShotGroup ? "Return Best Shot group" : "Return")
            .disabled(!canUndo)
            .opacity(canUndo ? 1 : 0.4)
        }
        let rated = store.ledger.ratings[asset.localIdentifier] != nil
        reviewTool(rated || panel == .rating ? "star.fill" : "star", text: "Rate",
                     tint: GalleryTheme.star, id: "rate") {
            animate { panel = panel == .rating ? .none : .rating }
        }
        decisionPad("arrow.right", text: "Keep", tint: GalleryTheme.keep, id: "keep") {
            submit(.kept, asset: asset, practiceOnly: practiceOnly)
        }
    }

    private func decisionPad(_ symbol: String, text: LocalizedStringKey, tint: Color,
                             id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    Image(systemName: symbol).accessibilityHidden(true)
                    Text(text).fixedSize()
                }
                VStack(spacing: 2) {
                    Image(systemName: symbol).accessibilityHidden(true)
                    Text(text).lineLimit(1).minimumScaleFactor(0.65)
                }
            }
            .font(.subheadline.weight(.bold))
            .padding(.horizontal, 4)
            .padding(.vertical, 7)
            .frame(minWidth: 44, maxWidth: .infinity, minHeight: 55)
            .foregroundStyle(GalleryTheme.canvas)
            .background(tint, in: RoundedRectangle(cornerRadius: 14))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(text))
        .accessibilityIdentifier(id)
    }

    private func reviewTool(_ symbol: String, text: LocalizedStringKey, tint: Color,
                            id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(tint)
                .frame(width: 44, height: 55)
                .galleryPlate(in: RoundedRectangle(cornerRadius: 14), fill: GalleryTheme.surface)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(text))
        .accessibilityIdentifier(id)
    }

    @ViewBuilder private func cropActions(for asset: PHAsset) -> some View {
        actionButton("xmark", text: batch == nil ? "Cancel" : "Skip", tint: GalleryTheme.delete, id: "cancel-crop") {
            guard !store.working else { return }
            if batch != nil {
                endCrop("skip")
                advanceBatch()
            } else {
                endCrop("cancel")
            }
        }
        actionButton("arrow.uturn.backward", text: "Return", tint: GalleryTheme.ink, id: "undo-crop") {
            crop?.undo()
            GalleryDiagnostics.record("crop.undo")
        }
        .disabled(crop?.canUndo != true)
        .opacity(crop?.canUndo == true ? 1 : 0.4)
        let landscape = crop?.placement.landscape == true
        actionButton(landscape ? "rectangle" : "rectangle.portrait",
                     text: landscape ? "Landscape" : "Portrait", tint: GalleryTheme.ink, id: "crop-orientation") {
            crop?.flipOrientation()
            if let crop { GalleryDiagnostics.record("crop.orientation \(crop.orientationLabel) ratio=\(crop.ratioLabel)") }
        }
        .accessibilityLabel("Crop orientation")
        .accessibilityValue(landscape ? "Landscape" : "Portrait")
        .accessibilityHint("Switch between landscape and portrait")
        .disabled(crop?.canFlipOrientation != true)
        .opacity(crop?.canFlipOrientation == true ? 1 : 0.4)
        actionButton("checkmark", text: store.working ? "Saving" : "Save", tint: GalleryTheme.keep, id: "save-crop", emphasized: true) {
            guard let crop, let cropInput, !store.working else { return }
            GalleryDiagnostics.record("crop.save.request ratio=\(crop.ratioLabel)")
            Task {
                guard self.crop?.sessionID == crop.sessionID else { return }
                let saved = await store.saveCrop(crop, for: asset, preparation: cropInput)
                GalleryDiagnostics.record(saved ? "crop.save.success" : "crop.save.failed")
                guard saved, self.crop?.sessionID == crop.sessionID else { return }
                endCrop("saved")
                if batch != nil {
                    advanceBatch()
                } else if route == .card {
                    reconcileLibrary()
                }
            }
        }
        .disabled(cropInput == nil)
        .opacity(cropInput == nil ? 0.4 : 1)
    }

    private func beginTransformCopy(_ asset: PHAsset) {
        if coachActive {
            showPractice("Skip practice to edit", icon: "rotate.right")
            return
        }
        guard !store.working, asset.supportsTransformCopy else { return }
        if mediaCopyJob.isActive {
            showPractice("One copy at a time", icon: "clock")
            return
        }
        // Remove the review card (and its video player) while the editor owns playback.
        mediaEditor = ReviewMediaEditRequest(asset: asset)
    }

    private func beginCrop(_ asset: PHAsset) {
        if coachActive {
            showPractice("Skip practice to edit", icon: "crop")
            return
        }
        guard !store.working, asset.supportsCrop, asset.pixelWidth > 0, asset.pixelHeight > 0 else {
            store.message = "This photo is not currently editable."
            return
        }
        panel = .none
        cropInput = nil
        crop = CropSession(assetID: asset.localIdentifier,
                           sourceSize: CGSize(width: asset.pixelWidth, height: asset.pixelHeight))
        GalleryDiagnostics.record("crop.open \(batch == nil ? "single" : "batch")")
    }

    private func endCrop(_ reason: String) {
        guard crop != nil else { return }
        GalleryDiagnostics.record("crop.close.begin \(reason) prepared=\(cropInput != nil)")
        crop = nil
        cropInput = nil
        panel = .none
        GalleryDiagnostics.record("crop.close.end \(reason)")
    }

    private func actionButton(_ symbol: String, text: String, tint: Color, id: String,
                              emphasized: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.body.weight(.semibold))
                    .frame(width: 40, height: 27)
                    .foregroundStyle(emphasized ? GalleryTheme.canvas : tint)
                    .background(emphasized ? tint : Color.clear, in: Capsule())
                Text(text)
                    .font(.caption.weight(emphasized ? .semibold : .medium))
                    .foregroundStyle(emphasized ? tint : GalleryTheme.ink)
                    .lineLimit(1).minimumScaleFactor(0.72)
            }
            .frame(maxWidth: .infinity, minHeight: 57)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    private func iconButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.body.weight(.medium)).frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func finishCoach() {
        coachNudge = 0
        practiceRating = 0
        panel = .none
        finishedCoach = true
    }

    private func showPractice(_ title: LocalizedStringKey, icon: String) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
            coachNotice = GalleryPracticeNotice(title: title, icon: icon)
        }
    }

    private func submit(_ action: ReviewLedger.Action, asset: PHAsset, image: UIImage? = nil,
                        practiceOnly: Bool) {
        if SwipeTourProgress.blocksLiveAction(startedInPractice: practiceOnly, coachActive: coachActive) {
            guard coachActive, action == .queued || action == .kept else { return }
            coachProgress.record(action == .kept ? .right : .left)
            if coachProgress.isComplete {
                finishCoach()
                showPractice("Practice complete", icon: "checkmark")
            } else if action == .kept { showPractice("Kept in practice", icon: "checkmark") }
            else { showPractice("Queued in practice", icon: "arrow.left") }
            return
        }
        if route == .kept {
            guard !store.working, keptPass?.current?.localIdentifier == asset.localIdentifier else { return }
            let id = asset.localIdentifier
            if store.ledger.canAdvanceKeptWithoutWrite(action, for: id) {
                advanceKeptReview()
            } else if action == .queued || action == .kept {
                Task {
                    guard route == .kept, keptPass?.current?.localIdentifier == id else { return }
                    if await store.decide(action, ids: [id], image: image),
                       route == .kept, keptPass?.current?.localIdentifier == id { advanceKeptReview() }
                }
            }
            return
        }
        Task {
            if await store.decide(action, ids: [asset.localIdentifier], image: image), route == .card {
                openGrid()
            }
        }
    }

    private func openKeptReview() {
        guard route == .review, displayedAsset == nil, !store.working else { return }
        let pass = KeptReviewPass(store.keptAssets())
        guard pass.current != nil else {
            store.message = "No kept items are in the accessible Photos library."
            return
        }
        animate {
            keptPass = pass
            route = .kept
            fullscreen = false
            panel = .none
        }
    }

    private func advanceKeptReview() {
        keptPass?.advance()
        refreshKeptCurrent()
    }

    private func refreshKeptCurrent() {
        while let id = keptPass?.current?.localIdentifier {
            if let latest = store.assets(for: [id]).first {
                keptPass?.replaceCurrent(with: latest)
                return
            }
            keptPass?.advance()
        }
        closeKeptReview()
    }

    private func closeKeptReview() {
        animate {
            endCrop("kept review ended")
            keptPass = nil
            route = .review
            fullscreen = false
            panel = .none
        }
    }

    private func openGrid() { openGrid(from: nil) }

    private func openGrid(from asset: PHAsset?) {
        guard !store.working else { return }
        animate {
            if coachActive { finishCoach() }
            matchedAssetID = asset?.localIdentifier
            if let matchedAssetID { scrollAnchor = matchedAssetID }
            route = .grid
            keptPass = nil
            inspectedAsset = nil
            selection = nil
            batch = nil
            endCrop("grid")
            fullscreen = false
            panel = .none
        }
    }

    private func browse(_ direction: ReviewBrowseDirection, from asset: PHAsset) -> Bool {
        guard !store.working, crop == nil, displayedAsset?.localIdentifier == asset.localIdentifier else { return false }
        switch route {
        case .review: return store.browseReview(direction)
        case .grid: return false
        case .card:
            guard let neighbor = store.libraryNeighbor(from: asset, direction: direction) else { return false }
            inspectedAsset = neighbor
            return true
        case .kept:
            guard keptPass?.browse(direction) == true else { return false }
            refreshKeptCurrent()
            return true
        }
    }

    private func activateGridItem(_ asset: PHAsset) {
        guard !store.working else { return }
        if selection != nil {
            selectGridItem(asset)
        } else {
            inspectedAsset = asset
            animate {
                matchedAssetID = asset.localIdentifier
                route = .card
            }
        }
    }

    private func selectGridItem(_ asset: PHAsset) {
        guard !store.working else { return }
        let id = asset.localIdentifier
        animate {
            var selected = selection ?? []
            if selected.remove(id) == nil { selected.insert(id) }
            selection = selected
        }
    }

    private func submitSelection(_ action: ReviewLedger.Action) {
        guard let selection, !selection.isEmpty else { return }
        Task {
            if await store.decide(action, ids: selection.sorted()) {
                animate { self.selection = nil }
                if action == .queued { sheet = .queue }
            }
        }
    }

    private func rateSelection(_ stars: Int) {
        guard let selection else { return }
        let ids = store.assets(for: selection.sorted()).map(\.localIdentifier)
        if store.rate(stars, for: ids) {
            animate { self.selection = nil }
        }
    }

    private func startBatch() {
        guard let selection, !selection.isEmpty, !store.working else { return }
        let candidates = store.assets(for: selection.sorted())
            .filter { $0.supportsCrop && $0.pixelWidth > 0 && $0.pixelHeight > 0 }
            .sorted { ($0.creationDate ?? .distantPast) > ($1.creationDate ?? .distantPast) }
        guard !candidates.isEmpty else {
            store.message = "Crop is available for editable still photos."
            return
        }
        if candidates.count < selection.count {
            store.message = "The crop queue includes the editable still photos in your selection."
        }
        batch = CropBatch(ids: candidates.map(\.localIdentifier))
        self.selection = nil
        showBatchItem()
    }

    private func advanceBatch() {
        batch?.advance()
        showBatchItem()
    }

    private func showBatchItem() {
        while let id = batch?.currentID {
            if let asset = store.assets(for: [id]).first,
               asset.supportsCrop, asset.pixelWidth > 0, asset.pixelHeight > 0 {
                inspectedAsset = asset
                beginCrop(asset)
                animate { route = .card }
                return
            }
            batch?.advance()
        }
        openGrid()
    }

    private func reconcileLibrary() {
        if !store.canRead {
            route = .review
            keptPass = nil
            inspectedAsset = nil
            selection = nil
            batch = nil
            endCrop("access lost")
            fullscreen = false
            panel = .none
        } else if route == .kept, !store.working {
            refreshKeptCurrent()
        } else if route == .card, let inspectedAsset, !store.working {
            if let latest = store.assets(for: [inspectedAsset.localIdentifier]).first {
                self.inspectedAsset = latest
            } else if batch != nil {
                advanceBatch()
            } else {
                openGrid()
            }
        }
    }

    private func toggleFullscreen() {
        animate {
            fullscreen.toggle()
            panel = .none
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
    @State private var deletionIntent: QueueDeletionIntent?
    @State private var copiedLog = false
    @State private var showSampleBurst = false

    var body: some View {
        NavigationStack {
            Group {
                if route == .queue { queue }
                else { history }
            }
            .navigationTitle(route.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if route == .history {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(copiedLog ? "Copied" : "Copy Log") {
                            GalleryDiagnostics.record("diagnostics.copy")
                            UIPasteboard.general.setItems(
                                [[UTType.utf8PlainText.identifier: GalleryDiagnostics.report()]],
                                options: [.localOnly: true]
                            )
                            copiedLog = true
                        }
                        .accessibilityIdentifier("copy-diagnostic-log")
                    }
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .queueClearFeedback(store.deletionReceipt, active: route == .queue)
        .sheet(isPresented: $showSampleBurst) { BestShotView(source: .sample) }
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
                                Text(asset.creationLabel).font(.subheadline.monospacedDigit())
                                Text(asset.mediaType == .video ? "Video" : "Photo")
                                    .font(.caption).foregroundStyle(GalleryTheme.secondary)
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
                    deletionIntent = QueueDeletionIntent(ids: accessible.map(\.localIdentifier))
                } label: {
                    Text("Review deletion of \(accessible.count)")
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
        .confirmQueueDeletion($deletionIntent) { ids in await store.emptyQueue(expectedIDs: ids) }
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
            Button {
                showSampleBurst = true
            } label: {
                Label("Try sample burst", systemImage: "square.on.square")
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("try-best-shot-sample")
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
                            Text(entry.action.label).font(.subheadline.weight(.semibold))
                            Text(entry.date, format: .dateTime.day().month().hour().minute())
                                .font(.caption.monospacedDigit()).foregroundStyle(GalleryTheme.secondary)
                        }
                    }
                }
            } else if !store.ledger.history.isEmpty {
                ContentUnavailableView("Photos access required", systemImage: "lock")
            }
        }
    }
}
