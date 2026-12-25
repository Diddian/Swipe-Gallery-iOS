import Photos
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import UIKit
#if DEBUG && targetEnvironment(simulator)
import CryptoKit
#endif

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

    #if DEBUG && targetEnvironment(simulator)
    static var demoProofEnabled: Bool {
        let env = ProcessInfo.processInfo.environment
        return env["SWIPE_GALLERY_TEST_DISPOSABLE_PHOTOS"] == "1" && env["SWIPE_GALLERY_TEST_DEMO_ISOLATION"] == "1"
    }
    static func clearDemoProof() {
        guard demoProofEnabled, let target = file?.deletingLastPathComponent().appendingPathComponent("demo-isolation-receipt.json") else { return }
        try? FileManager.default.removeItem(at: target)
    }
    static func writeDemoProof(_ gates: [String: Bool]) {
        guard demoProofEnabled, let target = file?.deletingLastPathComponent().appendingPathComponent("demo-isolation-receipt.json"),
              let data = try? JSONSerialization.data(withJSONObject: gates, options: [.sortedKeys]) else { return }
        do {
            try data.write(to: target, options: .atomic)
            record(gates.values.allSatisfy { $0 } ? "demo.real-state.unchanged" : "demo.real-state.changed")
        } catch { record("demo.real-state.proof-unavailable") }
    }
    #endif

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
    private enum Route: Equatable { case review, grid, card, kept }
    private enum InlineMode {
        case transform(ReviewMediaEditRequest)
        case bestShot(BestShotSource)
    }

    @State private var route = Route.review
    @State private var inspectedAsset: PHAsset?
    @State private var keptPass: KeptReviewPass<PHAsset>?
    @State private var keptResumeID: String?
    @State private var selection: Set<String>?
    @State private var selectionPreview = GallerySelectionPreview<String>()

    private var displayedSelection: Set<String>? {
        guard selection != nil else { return nil }
        return selectionPreview.selected ?? selection
    }
    private var canSubmitSelection: Bool {
        route == .grid && !selectionPreview.isActive && !store.working && selection?.isEmpty == false
    }
    @State private var scrollAnchor: String?
    @State private var showBatchRating = false
    @State private var batch: CropBatch?
    @State private var crop: CropSession?
    @State private var cropInput: CropPreparation?
    @State private var panel: CardPanel = .none
    @State private var comparison: [PHAsset] = []
    @State private var comparisonAnchor: PHAsset?
    @State private var inlineMode: InlineMode?
    @State private var transformSelection = ReviewMediaTransform()
    @State private var draftLifecycle = ReviewTransformDraftLifecycle()
    @State private var quickRotation = ReviewQuickRotation<PHAsset>()
    @State private var rotationWake: Task<Void, Never>?
    @State private var rotationClockOrigin = ContinuousClock().now
    @State private var transformPreviewReady = false
    @State private var sheet: GallerySheet?
    @State private var demoRequested = false
    @State private var demoPresented = false
    #if DEBUG && targetEnvironment(simulator)
    private struct DemoIsolationFixtureState {
        let store: GalleryStore.DemoSafetySnapshot
        let route: Route
        let selection: Set<String>?
        let scrollAnchor: String?
        let displayedFingerprint: String?
        let keptResumeID: String?
        let preferences: [String]
    }
    @State private var demoIsolationBefore: DemoIsolationFixtureState?
    private func demoIsolationSnapshot() -> DemoIsolationFixtureState? {
        guard GalleryDiagnostics.demoProofEnabled, let storeProof = store.demoSafetySnapshot() else { return nil }
        let keys = [ComparisonPreferences.timingKey, ComparisonPreferences.skipConfirmationKey,
                    MediaMetadataPreferences.storageKey, "comparisonPhotoImportUnconfirmed", SwipeTourProgress.persistenceKey]
        // Compare persisted owner values, not AppStorage's registered defaults.
        guard let domain = Bundle.main.bundleIdentifier else { return nil }
        let persisted = UserDefaults.standard.persistentDomain(forName: domain) ?? [:]
        let prefs = keys.map { key -> String in
            guard let value = persisted[key] else { return "absent" }
            guard let data = try? PropertyListSerialization.data(fromPropertyList: [value], format: .binary, options: 0) else { return "unavailable" }
            return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        }
        return .init(store: storeProof, route: route, selection: selection, scrollAnchor: scrollAnchor,
                     displayedFingerprint: displayedAsset?.fingerprint, keptResumeID: keptResumeID, preferences: prefs)
    }
    #endif
    @State private var deletionIntent: QueueDeletionIntent?
    @State private var matchedAssetID: String?
    @State private var reviewPresentation = ReviewPresentationReceipt()
    @State private var browseArrival: (fingerprint: String, direction: ReviewBrowseDirection)?
    @Namespace private var mediaMotion

    private var displayedAsset: PHAsset? {
        switch route {
        case .review: store.current
        case .grid: nil
        case .card: inspectedAsset
        case .kept: keptPass?.current
        }
    }

    @AppStorage(ComparisonPreferences.skipConfirmationKey) private var skipFadeConfirmation = false
    @State private var fadePicking = false
    @State private var fadeAssets: [PHAsset] = []
    @State private var fadePresented = false
    // Hold the original PHAsset pair while the full-screen cover animates out.
    // Photo library changes may refresh the picker, never the active stage.
    @State private var fadePresentedAssets: [PHAsset] = []

    private func pickFadeAsset(_ asset: PHAsset) {
        guard fadePicking, asset.mediaType == .image, !store.working else { return }
        if let index = fadeAssets.firstIndex(where: { $0.localIdentifier == asset.localIdentifier }) {
            fadeAssets.remove(at: index)
        } else if fadeAssets.count < 2 {
            fadeAssets.append(asset)
            if skipFadeConfirmation && fadeAssets.count == 2 { presentFadePair() }
        }
    }

    private func presentFadePair() {
        guard route == .grid, fadePicking, fadeAssets.count == 2,
              fadeAssets[0].localIdentifier != fadeAssets[1].localIdentifier,
              fadeAssets.allSatisfy({ $0.mediaType == .image }),
              fadePresentedAssets.isEmpty, !fadePresented, !store.working else { return }
        fadePresentedAssets = fadeAssets
        fadePresented = true
    }

    private func requestCloseFade() {
        if fadePresented { GalleryDiagnostics.record("comparison.close.parent.request") }
        // Clear picker UI before changing the presentation binding; keep the
        // stage pair alive until SwiftUI has actually finished dismissal.
        fadePicking = false
        fadePresented = false
    }

    private func finishCloseFade() {
        GalleryDiagnostics.record("comparison.close.parent.finish")
        requestCloseFade()
        fadeAssets = []
        fadePresentedAssets = []
    }

    private func cancelFade() {
        requestCloseFade()
        // Cancel before presentation has no cover callback. If one exists,
        // including external invalidation, let onDismiss finalize the pair.
        if fadePresentedAssets.isEmpty { fadeAssets = [] }
    }

    private var showsActions: Bool {
        !showingBestShot && (route == .grid ? selection != nil : displayedAsset != nil)
    }

    private var showsNavigation: Bool {
        !showingBestShot && store.canRead && (route == .grid || route == .review)
    }

    private var navigationDock: some View {
        GalleryRouteDock(selected: route == .review ? 0 : 1) { destination in
            if destination == 0 {
                guard route != .review else { return }
                cancelFade()
                animate { selectionPreview.invalidate(); selection = nil; route = .review }
            } else if route != .grid {
                openGrid()
            }
        }
        .frame(maxWidth: 240)
        .padding(.horizontal, 16)
        .disabled(store.working)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("gallery-navigation-dock")
    }

    private var showingBestShot: Bool {
        if case .bestShot = inlineMode { return true }
        return false
    }

    private var transformRequest: ReviewMediaEditRequest? {
        if case .transform(let request) = inlineMode { return request }
        return nil
    }

    var body: some View {
        completionContent
            .fullScreenCover(isPresented: $fadePresented, onDismiss: finishCloseFade) {
                if fadePresentedAssets.count == 2 {
                    FadeComparisonScreen(first: .library(fadePresentedAssets[0]), second: .library(fadePresentedAssets[1]),
                                         onClose: requestCloseFade)
                }
            }
            .fullScreenCover(isPresented: $demoPresented, onDismiss: resumeAfterDemo) {
                DemoGalleryView(onClose: { demoPresented = false })
            }
            .sheet(item: $sheet, onDismiss: presentRequestedDemo) { route in
                if route == .settings {
                    GallerySettingsView(canOpenDemo: canStartDemo) {
                        guard canStartDemo else { return }
                        demoRequested = true; sheet = nil
                    }
                } else {
                    GallerySheetView(route: route, store: store)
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
    }

    private var galleryLayout: some View {
        VStack(spacing: 8) {
            header.disabled(store.working)
            if case .bestShot(let source) = inlineMode {
                inlineBestShot(source)
            } else if route == .grid {
                PhotoGrid(library: store.library, decisions: store.ledger.decisions, selection: fadePicking ? Set(fadeAssets.map(\.localIdentifier)) : displayedSelection,
                          activate: { asset in if fadePicking { pickFadeAsset(asset) } else { activateGridItem(asset) } },
                          select: { asset in if fadePicking { pickFadeAsset(asset) } else { selectGridItem(asset) } },
                          dragSelection: { event, source in if !fadePicking { handleDraggedGridSelection(event, source: source) } }, scrollAnchor: $scrollAnchor,
                          motion: reduceMotion ? nil : mediaMotion, matchedAssetID: matchedAssetID,
                          allowsDragSelection: !fadePicking,
                          comparisonSelection: fadePicking ? fadeAssets.map(\.localIdentifier) : nil)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .disabled(store.working)
                    // Inset the ordinary grid's scroll safe area, rather than
                    // clipping its viewport above the glass navigation pill.
                    .safeAreaInset(edge: .bottom, spacing: 0) {
                        if !fadePicking && !showsActions && showsNavigation {
                            navigationDock.transition(dockTransition)
                        }
                    }
            } else if let asset = displayedAsset {
                ZStack {
                    card(for: asset)
                        .transition(dockTransition)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                emptyState
            }

            if fadePicking && route == .grid {
                GalleryComparisonStartButton(enabled: fadeAssets.count == 2 && !store.working, action: presentFadePair)
            } else if showsActions {
                footer
                    .transition(dockTransition)
            } else if showsNavigation && route != .grid {
                navigationDock
                    .transition(dockTransition)
            }
        }
        .frame(maxWidth: route == .grid ? .infinity : 650, maxHeight: .infinity)
        .padding(.bottom, route == .grid && selection == nil ? 0 : 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(GalleryTheme.canvas.ignoresSafeArea())
        .foregroundStyle(GalleryTheme.ink)
        // Saving feedback is not part of the layout: it must not move the canvas or dock.
        .overlay(alignment: .top) { copyStatus.padding(.top, 52) }
    }

    @ViewBuilder private func inlineBestShot(_ source: BestShotSource) -> some View {
        switch source {
        case .demo:
            EmptyView() // Dedicated demo view owns the disposable decision sink.
        case .library(let snapshots):
            BestShotView(source: source, onClose: closeInlineMode) { decision, thumbnails in
                store.saveBestShot(decision, snapshots: snapshots, thumbnails: thumbnails)
            }
        }
    }

    private func closeInlineMode() {
        if let request = transformRequest { draftLifecycle.discard(session: request.sessionID) }
        animate { inlineMode = nil }
        scheduleQuickRotation()
    }
    private var canStartDemo: Bool {
        !store.working && !mediaCopyJob.isActive && quickRotation.nextDeadline == nil
            && crop == nil && inlineMode == nil && batch == nil && fadePresentedAssets.isEmpty
    }
    private func presentRequestedDemo() {
        guard demoRequested else { return }
        demoRequested = false
        guard canStartDemo, store.suspendForDemo() else { return }
        #if DEBUG && targetEnvironment(simulator)
        if GalleryDiagnostics.demoProofEnabled {
            GalleryDiagnostics.clearDemoProof()
            demoIsolationBefore = demoIsolationSnapshot()
        }
        #endif
        demoPresented = true
    }
    private func resumeAfterDemo() {
        store.resumeAfterDemo()
        #if DEBUG && targetEnvironment(simulator)
        if GalleryDiagnostics.demoProofEnabled {
            guard let before = demoIsolationBefore, let after = demoIsolationSnapshot() else {
                GalleryDiagnostics.writeDemoProof(["snapshotAvailable": false]); return
            }
            demoIsolationBefore = nil
            let a = before.store, b = after.store
            GalleryDiagnostics.writeDemoProof([
                "snapshotAvailable": a.readable && b.readable,
                "ledgerUnchanged": a.ledger == b.ledger,
                "archiveUnchanged": a.archive == b.archive,
                "receiptFilesUnchanged": a.photoReceipts == b.photoReceipts && a.transformReceipts == b.transformReceipts,
                "photosCountUnchanged": a.photosCount == b.photosCount,
                "currentIdentityUnchanged": a.currentFingerprint == b.currentFingerprint && before.displayedFingerprint == after.displayedFingerprint,
                "routeStateUnchanged": before.route == after.route && before.selection == after.selection && before.scrollAnchor == after.scrollAnchor && before.keptResumeID == after.keptResumeID,
                "preferencesUnchanged": !before.preferences.contains("unavailable") && !after.preferences.contains("unavailable") && before.preferences == after.preferences
            ])
        }
        #endif
    }

    private var headerEditing: Bool { crop != nil || inlineMode != nil }

    private var canCancelCurrentEdit: Bool {
        guard !store.working, headerEditing else { return false }
        if let request = transformRequest {
            return draftLifecycle.active?.session != request.sessionID
        }
        return true
    }

    /// The Back arrow and dock Cancel/Skip share the same user exit policy.
    /// Completion and recovery still own closeInlineMode independently.
    private func cancelCurrentEdit() {
        guard canCancelCurrentEdit else { return }
        if crop != nil {
            if batch != nil { endCrop("skip"); advanceBatch() }
            else { endCrop("cancel") }
        } else if inlineMode != nil {
            closeInlineMode()
        }
    }

    private var editBackButton: some View {
        iconButton("chevron.left", label: crop != nil && batch != nil ? "Skip crop" : showingBestShot ? "Close Best Shot" : "Cancel edit", action: cancelCurrentEdit)
            .galleryGlass(in: Circle(), interactive: true)
            .disabled(!canCancelCurrentEdit)
            .accessibilityIdentifier("edit-back")
    }

    @ViewBuilder private var copyStatus: some View {
        if let receipt = visibleTransformReceipt {
            VStack(alignment: .leading, spacing: 2) {
                Text("Photos didn’t confirm the prior copy. Check Photos before choosing. Your original is unchanged.")
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(GalleryTheme.delete)
                HStack {
                    GalleryControlGroup {
                        GallerySlidingActions(items: [
                            .init(symbol: "checkmark.circle", title: "Copy found", identifier: "media-transform-copy-found", enabled: store.canResolveTransformCopyReceipt(receipt)) { resolveTransformReceipt(receipt, copyFound: true) },
                            .init(symbol: "xmark.circle", title: "No copy found", identifier: "media-transform-no-copy-found", enabled: store.canResolveTransformCopyReceipt(receipt)) { resolveTransformReceipt(receipt, copyFound: false) }
                        ], context: "copy-receipt-\(receipt.sourceFingerprint)")
                    }
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 4)
            .galleryPlate(in: RoundedRectangle(cornerRadius: 8), fill: GalleryTheme.surface)
            .padding(.horizontal, 16)
            .accessibilityIdentifier("media-transform-receipt")
        } else if store.loaded, displayedAsset?.supportsTransformCopy == true,
                  store.transformCopyReceipts == nil, !mediaCopyJob.isActive {
            HStack(spacing: 8) {
                Text("Copy safety records unavailable. No new copy can be sent.")
                    .font(.footnote.weight(.medium))
                Spacer(minLength: 4)
                Button("Check again") { store.open() }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("media-transform-recheck-storage")
            }
            .padding(.horizontal, 12).padding(.vertical, 4)
            .galleryPlate(in: RoundedRectangle(cornerRadius: 8), fill: GalleryTheme.surface)
            .padding(.horizontal, 16)
        } else if let failure = visibleRotationFailure {
            // The currently viewed asset owns this receipt, not the last job.
            VStack(alignment: .leading, spacing: 2) {
                Text(failure.message).font(.footnote).foregroundStyle(GalleryTheme.delete)
                GalleryControlGroup {
                    GallerySlidingActions(items: rotationFailureActions(failure), context: "rotation-receipt-\(failure.intent.snapshot.fingerprint)-\(failure.retryable)")
                }
            }
            .padding(.horizontal, 12).padding(.vertical, 4)
            .galleryPlate(in: RoundedRectangle(cornerRadius: 8), fill: GalleryTheme.surface)
            .padding(.horizontal, 16)
            .accessibilityIdentifier("media-copy-error")
        } else {
            switch mediaCopyJob.status {
            case .idle: EmptyView()
            case .rendering, .stopping, .addingToPhotos:
                let canStop = mediaCopyJob.status == .rendering
                let progressTitle: LocalizedStringKey = canStop ? "Making a copy…"
                    : mediaCopyJob.status == .stopping ? "Stopping copy…" : "Adding copy to Photos…"
                HStack(spacing: 8) {
                    ProgressView().tint(GalleryTheme.ink).accessibilityHidden(true)
                    Text(progressTitle).font(.footnote.weight(.medium))
                    Spacer(minLength: 4)
                    if canStop {
                        Button(action: mediaCopyJob.stopBeforeImport) {
                            Text("Stop copy").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
                        }
                        .accessibilityIdentifier("media-copy-stop")
                    }
                }
                .padding(.horizontal, 12).padding(.vertical, canStop ? 0 : 7)
                .galleryPlate(in: RoundedRectangle(cornerRadius: 8), fill: GalleryTheme.surface)
                .padding(.horizontal, 16)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("media-copy-in-progress")
                .allowsHitTesting(canStop)
            case .saved:
                copyReceipt("Copy saved to Photos", symbol: "checkmark.circle.fill", tint: GalleryTheme.keep,
                            identifier: "media-copy-saved", status: .saved)
            case .stopped:
                copyReceipt("Copy stopped", symbol: "stop.circle", tint: GalleryTheme.ink,
                            identifier: "media-copy-stopped", status: .stopped)
            case .failed(let error):
                HStack(spacing: 8) {
                    Text(error).font(.footnote).foregroundStyle(GalleryTheme.delete)
                    Spacer(minLength: 4)
                    Button("Dismiss", action: dismissCopyStatus).frame(minHeight: 44)
                }
                .padding(.horizontal, 12).padding(.vertical, 4)
                .galleryPlate(in: RoundedRectangle(cornerRadius: 8), fill: GalleryTheme.surface)
                .padding(.horizontal, 16)
                .accessibilityIdentifier("media-copy-error")
            }
        }
    }

    private func rotationFailureActions(_ failure: ReviewQuickRotation<PHAsset>.Failure) -> [GalleryActionItem] {
        if failure.retryable {
            var result: [GalleryActionItem] = []
            if let intent = visibleRotationRetry {
                result.append(.init(symbol: "arrow.clockwise", title: "Retry rotation", identifier: "media-rotation-retry") { retryQuickRotation(intent) })
            }
            result.append(.init(symbol: "xmark", title: "Dismiss", identifier: "media-rotation-dismiss") { dismissRotationFailure(failure) })
            return result
        }
        return [
            .init(symbol: "checkmark.circle", title: "Copy found", identifier: "media-rotation-copy-found") { resolveRotationReceipt(failure, copyFound: true) },
            .init(symbol: "xmark.circle", title: "No copy found", identifier: "media-rotation-no-copy-found") { resolveRotationReceipt(failure, copyFound: false) }
        ]
    }

    private func copyReceipt(_ text: LocalizedStringKey, symbol: String, tint: Color,
                             identifier: String, status: ReviewMediaCopyJob.Status) -> some View {
        Label(text, systemImage: symbol)
            .font(.footnote.weight(.medium))
            .foregroundStyle(tint)
            .accessibilityIdentifier(identifier)
            .allowsHitTesting(false)
            .task(id: identifier) {
                try? await Task.sleep(for: .seconds(4))
                if !Task.isCancelled && mediaCopyJob.status == status { mediaCopyJob.dismissStatus() }
            }
    }

    private var observedGallery: some View {
        galleryLayout
        .task {
            GalleryDiagnostics.start()
            store.open()
            keptResumeID = store.validSavedKeptReviewID()
        }
        .task(id: demoPresented ? nil : comparisonAnchor?.fingerprint) {
            guard !demoPresented, let anchor = comparisonAnchor else { return }
            let group = await store.similar(to: anchor)
            guard !Task.isCancelled, !demoPresented, comparisonAnchor?.fingerprint == anchor.fingerprint else { return }
            animate { comparison = group }
        }
        .onChange(of: scenePhase) { _, phase in
            guard !demoPresented else { return }
            if phase != .active { selectionPreview.invalidate() }
            if phase == .active && store.loaded {
                store.open()
                scheduleQuickRotation()
            } else if phase == .background && route == .kept {
                checkpointCurrentKeptReview()
            }
        }
        .onChange(of: displayedAsset?.fingerprint, initial: true) { _, fingerprint in
            if browseArrival?.fingerprint != fingerprint { browseArrival = nil }
            comparison = []
            comparisonAnchor = route == .review ? displayedAsset : nil
            if let crop, crop.assetID != displayedAsset?.localIdentifier {
                endCrop("asset changed")
            }
            panel = .none
            if case .transform(let request) = inlineMode,
               request.asset.fingerprint != displayedAsset?.fingerprint { closeInlineMode() }
        }
        .onChange(of: store.deck.map(\.localIdentifier)) { _, visible in
            comparison.removeAll { !visible.contains($0.localIdentifier) }
            if comparison.count < 2 { comparison = [] }
        }
        .onChange(of: route) { _, destination in
            if destination != .grid && fadePicking { cancelFade() }
        }
        .onChange(of: store.library) { _, _ in selectionPreview.invalidate(); reconcileLibrary() }
        .onChange(of: store.working) { _, working in if working { selectionPreview.invalidate() } }
        .onChange(of: store.canRead) { _, allowed in
            if !allowed { reconcileLibrary() }
            else if route == .review { keptResumeID = store.validSavedKeptReviewID() }
        }
    }

    private var completionContent: some View {
        observedGallery
            .confirmQueueDeletion($deletionIntent) { ids in await store.emptyQueue(expectedIDs: ids) }
    }

    private func videoCropEditing(_ asset: PHAsset) -> Bool {
        guard let request = transformRequest else { return false }
        return request.enteringCrop && asset.mediaType == .video && request.asset.fingerprint == asset.fingerprint
    }

    private func canChangeVideoCrop(session: UUID?, asset: PHAsset) -> Bool {
        guard let session, transformRequest?.sessionID == session,
              transformRequest?.asset.fingerprint == asset.fingerprint else { return false }
        return videoCropEditing(asset) && !store.working && !mediaCopyJob.isActive && !transformCopyBlocked(for: asset)
    }

    private func transformBinding(for request: ReviewMediaEditRequest) -> Binding<ReviewMediaTransform> {
        Binding(get: { transformSelection }, set: { updated in
            guard transformRequest?.sessionID == request.sessionID,
                  transformRequest?.asset.fingerprint == request.asset.fingerprint,
                  !mediaCopyJob.isActive, !transformCopyBlocked(for: request.asset) else { return }
            transformSelection = updated
        })
    }

    private func presentationKey(for asset: PHAsset, practiceOnly: Bool) -> String {
        "\(route):\(asset.fingerprint):\(practiceOnly)"
    }

    private func canDecideDisplayedAsset(_ asset: PHAsset, practiceOnly: Bool) -> Bool {
        guard !store.working, route != .grid, crop == nil, inlineMode == nil,
              displayedAsset?.fingerprint == asset.fingerprint else { return false }
        return !practiceOnly
            && reviewPresentation.isVisible(presentationKey: presentationKey(for: asset, practiceOnly: false))
    }

    private func card(for asset: PHAsset) -> some View {
        let photoCrop: ReviewCropBinding? = crop.flatMap { snapshot in
            guard snapshot.acceptsSource(assetID: asset.localIdentifier, fingerprint: asset.fingerprint) else { return nil }
            return ReviewCropBinding(session: cropBinding(for: snapshot),
                                     prepared: cropPreparationBinding(for: snapshot.sessionID))
        }
        let practiceOnly = false
        let presentedKey = presentationKey(for: asset, practiceOnly: practiceOnly)
        let canCrop = asset.supportsCrop || (asset.mediaType == .video && asset.supportsTransformCopy)
        let canCompare = route == .review && comparison.count >= 2
        let previewSession = transformRequest?.sessionID
        return ReviewCard(asset: .library(asset), cropEdit: photoCrop,
                          photoCropWaitingToReload: crop?.assetID == asset.localIdentifier && photoCrop == nil,
                          photoCropReceiptUnconfirmed: !store.working && (crop.map { store.photoCropReceipts?.blocks($0.sourceFingerprint) == true } ?? false),
                          photoCropFeedback: crop.flatMap { cropFeedback(for: $0) },
                          transformEdit: previewSession == nil ? nil : transformSelection,
                          transformSessionID: previewSession,
                          onCycleVideoTemplate: videoCropEditing(asset) ? {
                              guard canChangeVideoCrop(session: previewSession, asset: asset) else { return }
                              transformSelection.cycleFraming()
                          } : nil,
                          onRotateVideoCrop: videoCropEditing(asset) ? {
                              guard canChangeVideoCrop(session: previewSession, asset: asset) else { return }
                              transformSelection.rotateClockwise()
                          } : nil,
                          onVideoFreeform: videoCropEditing(asset) ? { rect in
                              guard canChangeVideoCrop(session: previewSession, asset: asset) else { return }
                              transformSelection.setFreeformRect(rect)
                          } : nil,
                          videoCropReady: transformPreviewReady && !mediaCopyJob.isActive && !transformCopyBlocked(for: asset),
                          transformCopyBlocked: transformCopyBlocked(for: asset),
                          quickRotationTurns: quickRotation.previewTurns(for: asset.fingerprint),
                          onPreviewReady: { ready in
                              if let previewSession, transformRequest?.sessionID == previewSession,
                                 transformRequest?.asset.fingerprint == asset.fingerprint {
                                  transformPreviewReady = ready
                              }
                          }, disabled: store.working, practiceOnly: practiceOnly,
                          onPresentationAppeared: { token, visible in
                              guard displayedAsset?.fingerprint == asset.fingerprint,
                                    presentationKey(for: asset, practiceOnly: false) == presentedKey else { return }
                              reviewPresentation.begin(presentationKey: presentedKey, token: token, visible: visible)
                          },
                          onPresentationChanged: { token, visible in
                              reviewPresentation.publish(presentationKey: presentedKey, token: token, visible: visible)
                          },
                          onPresentationDeparted: { token in reviewPresentation.end(token: token) },
                          stars: store.ledger.ratings[asset.localIdentifier, default: 0],
                          panel: $panel, crop: canCrop ? { beginCrop(asset) } : nil,
                          transformCopy: asset.supportsTransformCopy ? { rotateImmediately(asset) } : nil,
                          bestShot: canCompare ? openBestShot : nil,
                          browseDirection: browseArrival?.fingerprint == asset.fingerprint ? browseArrival?.direction : nil,
                          browse: { direction in browse(direction, from: asset) },
                          galleryNavigationAllowed: store.canRead && !store.working && !headerEditing && !mediaCopyJob.isActive,
                          showGrid: { openGrid(from: asset) }, motion: reduceMotion ? nil : mediaMotion,
                          nudge: 0,
                          decide: { action, image in submit(action, asset: asset, image: image, practiceOnly: practiceOnly) },
                          rate: { stars in
                              if canDecideDisplayedAsset(asset, practiceOnly: false) { store.rate(stars, for: [asset.localIdentifier]) }
                          })
            .id(presentedKey)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 6)
    }

    private func cropFeedback(for crop: CropSession) -> String? {
        if store.photoCropReceipts == nil { return "Crop saves are unavailable because their Photos receipts couldn’t be read." }
        if let issue = store.photoCropIssue, issue.sessionID == crop.sessionID { return issue.text }
        return nil
    }

    // An unwrapped optional Binding can read nil during view teardown. Keep
    // a safe snapshot for the retiring view and reject all stale writes.
    private func cropBinding(for snapshot: CropSession) -> Binding<CropSession> {
        Binding(get: {
            if let current = crop, current.sessionID == snapshot.sessionID { return current }
            return snapshot
        }, set: { updated in
            guard !store.working, crop?.sessionID == snapshot.sessionID,
                  store.photoCropReceipts?.blocks(snapshot.sourceFingerprint) != true,
                  updated.sessionID == snapshot.sessionID, let asset = displayedAsset,
                  snapshot.acceptsSource(assetID: asset.localIdentifier, fingerprint: asset.fingerprint) else { return }
            crop = updated
        })
    }

    private func cropPreparationBinding(for id: UUID) -> Binding<CropPreparation?> {
        Binding(get: {
            crop?.sessionID == id ? cropInput : nil
        }, set: { updated in
            guard let crop, crop.sessionID == id, let asset = displayedAsset,
                  crop.acceptsSource(assetID: asset.localIdentifier, fingerprint: asset.fingerprint),
                  updated == nil || updated?.fingerprint == crop.sourceFingerprint else { return }
            cropInput = updated
        })
    }

    private var header: some View {
        HStack(spacing: 5) {
            if let batch {
                if headerEditing { editBackButton }
                Text("Crop \(batch.position) of \(batch.count)")
                    .font(.title2.weight(.semibold).monospacedDigit())
                    .tracking(-0.45)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("batch-crop-progress")
                Spacer(minLength: 4)
                headerTextButton("Done", action: openGrid).disabled(headerEditing)
            } else if route == .grid {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 5) { gridHeaderTitle.fixedSize(horizontal: true, vertical: false); Spacer(minLength: 4); gridHeaderControls }
                    VStack(alignment: .leading, spacing: 4) {
                        gridHeaderTitle
                        HStack(spacing: 5) { Spacer(minLength: 0); gridHeaderControls }
                    }
                }
                .frame(maxWidth: .infinity)
                .disabled(headerEditing)
            } else if route == .kept, let keptPass {
                if headerEditing {
                    editBackButton
                } else {
                    iconButton("chevron.left", label: "Leave kept review", action: closeKeptReview)
                        .galleryGlass(in: Circle(), interactive: true)
                        .accessibilityIdentifier("end-kept-review")
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text("Review kept")
                        .font(.title2.weight(.bold))
                        .tracking(-0.45)
                        .accessibilityAddTraits(.isHeader)
                    Text("\(keptPass.position + 1) of \(keptPass.count)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(GalleryTheme.secondary)
                        .accessibilityIdentifier("kept-review-progress")
                }
                Spacer(minLength: 4)
                GalleryControlGroup {
                    GallerySlidingActions(items: headerActions(gallery: false, keptOnly: true), context: "kept-header-\(displayedAsset?.fingerprint ?? "none")", compact: true)
                }
                .disabled(headerEditing)
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 5) { reviewHeaderTitle.fixedSize(horizontal: true, vertical: false); Spacer(minLength: 4); reviewHeaderControls }
                    VStack(alignment: .leading, spacing: 4) {
                        reviewHeaderTitle
                        HStack(spacing: 5) { Spacer(minLength: 0); reviewHeaderControls }
                    }
                }
                .frame(maxWidth: .infinity)

            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 5)
    }

    private var gridHeaderTitle: some View {
        Text(fadePicking ? (fadeAssets.isEmpty ? "Choose photo A" : fadeAssets.count == 1 ? "Choose photo B" : "Compare photos") : (displayedSelection.map { "\($0.count) selected" } ?? "Gallery"))
            .font(.title2.weight(.bold).monospacedDigit())
            .accessibilityIdentifier("gallery-selection-count")
            .tracking(-0.45).lineLimit(1).minimumScaleFactor(0.58)
            .accessibilityAddTraits(.isHeader)
    }

    @ViewBuilder private var gridHeaderControls: some View {
        if fadePicking {
            headerTextButton("Cancel", action: cancelFade)
        } else if selection == nil {
            GalleryControlGroup {
                GallerySlidingActions(items: headerActions(gallery: true), context: "gallery-header", compact: true)
            }
            .fixedSize(horizontal: true, vertical: false)
            headerTextButton("Select") { animate { selectionPreview.invalidate(); selection = [] } }
                .disabled(store.library?.count == 0)
        } else {
            headerTextButton("Cancel") { animate { selectionPreview.invalidate(); selection = nil } }
        }
    }

    private var reviewHeaderTitle: some View {
        HStack(spacing: 5) {
            if headerEditing {
                editBackButton
            } else if route == .card {
                iconButton("chevron.left", label: "Back to gallery", action: openGrid)
                    .galleryGlass(in: Circle(), interactive: true).disabled(store.working)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text("Review").font(.title2.weight(.bold)).tracking(-0.45).lineLimit(1)
                    .minimumScaleFactor(0.6).accessibilityAddTraits(.isHeader)
                if let asset = displayedAsset {
                    Text(asset.creationLabel).font(.caption.monospacedDigit())
                        .foregroundStyle(GalleryTheme.secondary).lineLimit(1).minimumScaleFactor(0.65)
                }
            }
        }
    }

    private var reviewHeaderControls: some View {
        GalleryControlGroup {
            GallerySlidingActions(items: headerActions(gallery: false), context: "review-header-\(displayedAsset?.fingerprint ?? "none")", compact: true)
        }
        .fixedSize(horizontal: true, vertical: false)
        .disabled(headerEditing)
    }

    private func headerActions(gallery: Bool, keptOnly: Bool = false) -> [GalleryActionItem] {
        var result: [GalleryActionItem] = []
        if !gallery && !keptOnly && store.status == .limited {
            result.append(.init(symbol: "photo.stack", title: "Manage selected photos", identifier: "manage-selected-photos", iconOnly: true, action: presentLimitedLibrary))
        }
        if gallery {
            result.append(.init(symbol: "circle.lefthalf.filled", title: "Blend photos", identifier: "open-fade-comparison", enabled: !store.working && store.canRead && store.library?.count != 0 && fadePresentedAssets.isEmpty, iconOnly: true) {
                guard fadePresentedAssets.isEmpty, !store.working, store.canRead else { return }
                selectionPreview.invalidate(); fadeAssets = []; fadePicking = true
            })
        } else if displayedAsset != nil {
            result.append(.init(symbol: "info.circle", title: panel == .details ? "Hide information" : "Show information", identifier: "metadata", iconOnly: true) {
                animate { panel = panel == .details ? .none : .details }
            })
        }
        result.append(.init(symbol: "trash", title: "Deletion queue", identifier: "queue", style: store.ledger.pending.isEmpty ? .standard : .delete,
                            value: store.ledger.pending.count.formatted(), iconOnly: true,
                            badge: store.ledger.pending.isEmpty ? nil : store.ledger.pending.count.formatted()) {
            sheet = .queue
        })
        if !keptOnly {
            result.append(.init(symbol: "clock.arrow.circlepath", title: "Review history", identifier: "gallery-history", iconOnly: true) { sheet = .history })
            result.append(.init(symbol: "gearshape", title: "Settings", identifier: "gallery-settings", iconOnly: true) { sheet = .settings })
        }
        return result
    }

    private func headerTextButton(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        GalleryHeaderTextButton(title: title, action: action).disabled(store.working)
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
                        GalleryCompletionAction(title: store.status == .notDetermined ? "Allow Photos access" : "Open Settings",
                                                symbol: "photo.on.rectangle", tint: GalleryTheme.keep) {
                            if store.status == .notDetermined { Task { await store.authorize() } }
                            else if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        }
                        .frame(maxWidth: 246)
                    }
                } else {
                    Image(systemName: "checkmark.circle").font(.largeTitle).accessibilityHidden(true)
                    Text("You’re caught up").font(.title2.weight(.semibold))
                    if store.ledger.pending.isEmpty {
                        Text("New photos and videos will appear here.").foregroundStyle(GalleryTheme.secondary)
                    }
                    VStack(spacing: 8) {
                        if !store.ledger.pending.isEmpty {
                            GalleryCompletionAction(title: "Delete queued items…", symbol: "trash", tint: GalleryTheme.delete,
                                                    action: promptToDeleteReviewedItems)
                        }
                        if store.ledger.hasKept {
                            GalleryCompletionAction(title: keptResumeID == nil ? "Review kept" : "Continue kept review",
                                                    symbol: "photo.on.rectangle.angled", action: openKeptReview)
                                .accessibilityIdentifier("review-kept")
                        }
                        if store.canReturnLastDecision {
                            GalleryCompletionAction(title: store.canUndoBestShotGroup ? "Return Best Shot group" : "Return last item",
                                                    symbol: "arrow.uturn.backward") { store.undo() }
                                .accessibilityIdentifier("return-last-review")
                        }
                    }
                    .frame(maxWidth: 246)
                    .accessibilityIdentifier("completion-actions")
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
        if let intent = store.accessibleQueueDeletionIntent() {
            deletionIntent = intent
        } else {
            // The queue is the recovery surface for hidden or missing items.
            // Never open a confirmation that this account cannot complete.
            deletionIntent = nil
            sheet = .queue
        }
    }

    private func openBestShot() {
        guard route == .review, !store.working, comparison.count >= 2,
              let anchor = displayedAsset,
              comparison.contains(where: { $0.fingerprint == anchor.fingerprint }) else { return }
        panel = .none
        inlineMode = .bestShot(.library([anchor] + comparison.filter { $0.localIdentifier != anchor.localIdentifier }))
    }

    private var footer: some View {
        ReviewDock {
            ZStack {
                if let request = transformRequest {
                    let attempt = ReviewTransformDraftLifecycle.Attempt(session: request.sessionID, edit: transformSelection)
                    ReviewMediaEditor(request: request, close: cancelCurrentEdit,
                                      previewReady: transformPreviewReady && !transformCopyBlocked(for: request.asset),
                                      copyBusy: mediaCopyJob.isActive,
                                      ownCopyBusy: draftLifecycle.active?.session == request.sessionID,
                                      submissionUncertain: draftLifecycle.isBlocked(attempt) || store.transformCopyReceipts?.receipt(for: request.asset.fingerprint) != nil,
                                      selection: transformBinding(for: request)) { asset, source, edit in
                        startTransformCopy(request: request, asset: asset, source: source, edit: edit)
                    }
                    .id(request.sessionID)
                    .transition(dockTransition)
                } else {
                    Group {
                        if route == .grid {
                            GallerySlidingActions(items: bulkItems, context: "bulk-\(displayedSelection?.sorted().joined(separator: "|") ?? "none")")
                        } else if let asset = displayedAsset {
                            if crop == nil {
                                GallerySlidingActions(items: reviewItems(for: asset), context: "review-\(asset.fingerprint)-\(panel)")
                            } else {
                                GallerySlidingActions(items: cropItems(for: asset), context: "crop-\(crop?.sessionID.uuidString ?? "none")-\(asset.fingerprint)-\(crop?.placement.mode.label ?? "none")")
                            }
                        }
                    }
                    .id(crop?.sessionID)
                    .transition(dockTransition)
                }
            }
        }
        .disabled(store.working)
    }

    private var dockTransition: AnyTransition { reduceMotion ? .identity : .opacity }

    private var bulkItems: [GalleryActionItem] {
        [
            .init(symbol: "xmark", title: "Remove", identifier: "bulk-delete", style: .delete, enabled: canSubmitSelection) { submitSelection(.queued) },
            .init(symbol: "crop", title: "Crop", identifier: "bulk-crop", enabled: canSubmitSelection, action: startBatch),
            .init(symbol: "star", title: "Rate", identifier: "bulk-rate", style: .favourite, enabled: canSubmitSelection) { if canSubmitSelection { showBatchRating = true } },
            .init(symbol: "checkmark", title: "Keep", identifier: "bulk-keep", style: .keep, enabled: canSubmitSelection) { submitSelection(.kept) }
        ]
    }

    private func reviewItems(for asset: PHAsset) -> [GalleryActionItem] {
        let practiceOnly = false
        let canDecide = canDecideDisplayedAsset(asset, practiceOnly: practiceOnly)
        let canUndo = store.canReturnLastDecision
        let rated = store.ledger.ratings[asset.localIdentifier] != nil
        return [
            .init(symbol: "xmark", title: "Delete", identifier: "delete", style: .delete, enabled: canDecide, accessibilityTitle: "Queue for deletion") {
                submit(.queued, asset: asset, practiceOnly: practiceOnly)
            },
            .init(symbol: "arrow.uturn.backward", title: "Return", identifier: "undo", enabled: canUndo,
                  accessibilityTitle: store.canUndoBestShotGroup ? "Return Best Shot group" : "Return last item") {
                if let restored = store.undo() {
                    if route == .card { inspectedAsset = restored }
                    if route == .kept { refreshKeptCurrent() }
                }
            },
            .init(symbol: rated || panel == .rating ? "star.fill" : "star", title: "Favourite", identifier: "rate", style: .favourite, enabled: canDecide) {
                guard canDecideDisplayedAsset(asset, practiceOnly: practiceOnly) else { return }
                animate { panel = panel == .rating ? .none : .rating }
            },
            .init(symbol: "checkmark", title: "Keep", identifier: "keep", style: .keep, enabled: canDecide) {
                submit(.kept, asset: asset, practiceOnly: practiceOnly)
            }
        ]
    }

    private func cropItems(for asset: PHAsset) -> [GalleryActionItem] {
        var result: [GalleryActionItem] = [
            .init(symbol: "xmark", title: batch == nil ? "Cancel" : "Skip", identifier: "cancel-crop", style: .delete, glyphOnlyTint: true, action: cancelCurrentEdit)
        ]
        if let crop, !crop.acceptsSource(assetID: asset.localIdentifier, fingerprint: asset.fingerprint) {
            result.append(.init(symbol: "arrow.clockwise", title: "Reload photo", identifier: "reload-crop-source", enabled: asset.supportsCrop && asset.pixelWidth > 0 && asset.pixelHeight > 0,
                                hint: "Starts a new crop on the current photo. The previous crop will not be applied.") {
                guard !store.working, self.crop?.sessionID == crop.sessionID,
                      displayedAsset?.fingerprint == asset.fingerprint else { return }
                beginCrop(asset)
            })
        } else if !store.working, let crop, store.photoCropReceipts?.blocks(crop.sourceFingerprint) == true {
            result.append(.init(symbol: "photo.on.rectangle", title: "Check again", identifier: "check-photo-crop-receipt", hint: "Rechecks the Photos version without saving or changing anything.") {
                store.checkPhotoCropInPhotos(); reconcileLibrary()
            })
        } else {
            let mode = crop?.placement.mode ?? .locked
            result.append(.init(symbol: "arrow.uturn.backward", title: "Return", identifier: "undo-crop", enabled: crop?.canUndo == true) {
                crop?.undo(); GalleryDiagnostics.record("crop.undo")
            })
            result.append(.init(symbol: mode == .locked ? "lock" : mode == .freeform ? "crop" : "aspectratio", title: LocalizedStringKey(mode.label), identifier: "crop-ratio", style: mode == .locked ? .favourite : .standard,
                                accessibilityTitle: "Crop frame options", value: mode.label, hint: "Switch to \(mode.next.label)", glyphOnlyTint: true) {
                animate { crop?.cycleFrameMode() }
                if let crop { GalleryDiagnostics.record("crop.frame \(crop.placement.mode.label)") }
            })
            result.append(.init(symbol: "checkmark", title: store.working ? "Saving" : "Save", identifier: "save-crop", style: .keep, enabled: cropInput != nil && store.photoCropReceipts != nil) {
            guard let crop, let cropInput, !store.working,
                  store.photoCropReceipts?.blocks(crop.sourceFingerprint) == false,
                  crop.acceptsSource(assetID: asset.localIdentifier, fingerprint: asset.fingerprint),
                  crop.acceptsSource(assetID: asset.localIdentifier, fingerprint: cropInput.fingerprint) else { return }
            GalleryDiagnostics.record("crop.save.request ratio=\(crop.ratioLabel)")
            Task {
                guard self.crop?.sessionID == crop.sessionID else { return }
                let saved = await store.saveCrop(crop, for: asset, preparation: cropInput)
                GalleryDiagnostics.record(saved ? "crop.save.success" : "crop.save.failed")
                guard self.crop?.sessionID == crop.sessionID else { return }
                guard saved else {
                    reconcileLibrary()
                    return
                }
                endCrop("saved")
                if batch != nil {
                    advanceBatch()
                } else if route == .card {
                    reconcileLibrary()
                }
            }
            })
        }
        return result
    }

    private var rotationNow: Duration { rotationClockOrigin.duration(to: ContinuousClock().now) }

    private func transformCopyBlocked(for asset: PHAsset) -> Bool {
        guard let receipts = store.transformCopyReceipts else { return true }
        return receipts.receipt(for: asset.fingerprint) != nil
    }

    private var visibleTransformReceipt: TransformCopyReceipts.Receipt? {
        guard !mediaCopyJob.isActive, !store.working, let asset = displayedAsset else { return nil }
        return store.transformCopyReceipts?.receipt(for: asset.fingerprint)
    }

    private func resolveTransformReceipt(_ receipt: TransformCopyReceipts.Receipt, copyFound: Bool) {
        guard let visible = visibleTransformReceipt, visible == receipt, let asset = displayedAsset,
              store.resolveTransformCopyReceipt(receipt, for: asset) else { return }
        quickRotation.reconcileReceipt(receipt, snapshot: asset, copyFound: copyFound)
        if transformRequest?.asset.fingerprint == receipt.sourceFingerprint { closeInlineMode() }
        dismissCopyStatus()
    }

    private var visibleRotationFailure: ReviewQuickRotation<PHAsset>.Failure? {
        guard !mediaCopyJob.isActive, !store.working, crop == nil, inlineMode == nil,
              let asset = displayedAsset, !transformCopyBlocked(for: asset),
              let failure = quickRotation.failure(for: asset.fingerprint),
              failure.intent.snapshot.fingerprint == asset.fingerprint else { return nil }
        return failure
    }

    private var visibleRotationRetry: ReviewQuickRotation<PHAsset>.Intent? {
        guard let failure = visibleRotationFailure, failure.retryable,
              displayedAsset?.fingerprint == failure.intent.snapshot.fingerprint,
              quickRotation.canRetry(failure.intent) else { return nil }
        return failure.intent
    }

    private func dismissRotationFailure(_ failure: ReviewQuickRotation<PHAsset>.Failure) {
        guard let visible = visibleRotationFailure, visible.retryable, visible.intent.matches(failure.intent) else { return }
        quickRotation.dismissFailure(for: failure.intent.snapshot.fingerprint)
        dismissCopyStatus()
    }

    private func resolveRotationReceipt(_ failure: ReviewQuickRotation<PHAsset>.Failure, copyFound: Bool) {
        guard let visible = visibleRotationFailure, !visible.retryable, visible.intent.matches(failure.intent) else { return }
        quickRotation.resolveUncertain(failure.intent, copyFound: copyFound)
        dismissCopyStatus()
    }

    private func retryQuickRotation(_ intent: ReviewQuickRotation<PHAsset>.Intent) {
        guard let visible = visibleRotationRetry, visible.matches(intent),
              quickRotation.retry(intent, at: rotationNow) else { return }
        dismissCopyStatus()
        scheduleQuickRotation()
    }

    private func dismissCopyStatus() {
        mediaCopyJob.dismissStatus()
    }

    private func rotateImmediately(_ asset: PHAsset) {
        guard !store.working, crop == nil, inlineMode == nil, asset.supportsTransformCopy,
              !transformCopyBlocked(for: asset), displayedAsset?.fingerprint == asset.fingerprint else { return }
        // Only the rendered angle changes now. No route or dock state is mutated.
        // An uncertain copy stays blocked by the source ledger until explicitly checked.
        quickRotation.tap(asset.fingerprint, snapshot: asset, at: rotationNow)
        scheduleQuickRotation()
    }

    private func scheduleQuickRotation() {
        rotationWake?.cancel()
        rotationWake = nil
        guard !demoPresented, !mediaCopyJob.isActive, crop == nil, transformRequest == nil,
              let deadline = quickRotation.nextDeadline else { return }
        rotationWake = Task { @MainActor in
            let wait = deadline - rotationNow
            if wait > .zero {
                do { try await Task.sleep(for: wait) }
                catch { return }
            }
            guard !Task.isCancelled, !demoPresented, !mediaCopyJob.isActive, crop == nil, transformRequest == nil else { return }
            guard let intent = quickRotation.takeDue(at: rotationNow) else {
                scheduleQuickRotation()
                return
            }
            let original = intent.snapshot
            var edit = ReviewMediaTransform()
            for _ in 0..<intent.turns { edit.rotateClockwise() }
            let started = mediaCopyJob.start(asset: original, selection: edit, prepare: {
                // Capture the tapped source, never the currently displayed card.
                try await ReviewCopySource.prepare(original)
            }, verifySource: store.verifyTransformSource, save: { asset, file, selection, willSubmit in
                try await saveAssetCopy(asset, file, selection, willSubmit, quickRotation: true)
            }, finished: { saved in
                if mediaCopyJob.status == .stopped || mediaCopyJob.sourceUnavailable {
                    quickRotation.cancel(intent)
                } else {
                    if !saved, case .failed(let message) = mediaCopyJob.status,
                       mediaCopyJob.preImportRetryAllowed || mediaCopyJob.didSubmitToPhotos {
                        let failure = ReviewQuickRotation<PHAsset>.Failure(
                            intent: intent, message: message, retryable: mediaCopyJob.preImportRetryAllowed
                        )
                        quickRotation.complete(intent, saved: false, failure: failure)
                    } else {
                        quickRotation.complete(intent, saved: saved)
                    }
                }
                scheduleQuickRotation()
            })
            if !started {
                quickRotation.complete(intent, saved: false)
                scheduleQuickRotation()
            }
        }
    }

    private func startTransformCopy(request: ReviewMediaEditRequest, asset: PHAsset,
                                    source: ReviewCopySource, edit: ReviewMediaTransform) {
        let attempt = ReviewTransformDraftLifecycle.Attempt(session: request.sessionID, edit: edit)
        guard !mediaCopyJob.isActive, transformRequest?.sessionID == attempt.session,
              !transformCopyBlocked(for: asset), displayedAsset?.fingerprint == asset.fingerprint, draftLifecycle.begin(attempt) else { return }
        let started = mediaCopyJob.start(asset: asset, source: source, selection: edit,
                                         verifySource: store.verifyTransformSource, save: { asset, file, selection, willSubmit in
            try await saveAssetCopy(asset, file, selection, willSubmit, quickRotation: false)
        }) { saved in
            let outcome = draftLifecycle.complete(attempt, currentSession: transformRequest?.sessionID,
                                                  saved: saved, submitted: mediaCopyJob.didSubmitToPhotos)
            if outcome == .close { closeInlineMode() }
            else if mediaCopyJob.sourceUnavailable, transformRequest?.sessionID == attempt.session {
                reconcileLibrary()
                closeInlineMode()
            } else { scheduleQuickRotation() }
        }
        if !started {
            _ = draftLifecycle.complete(attempt, currentSession: transformRequest?.sessionID,
                                        saved: false, submitted: false)
        }
    }

    private func saveAssetCopy(_ asset: PHAsset, _ file: URL, _ selection: ReviewMediaTransform,
                               _ willSubmit: @MainActor () -> Void, quickRotation: Bool) async throws {
        try await store.saveTransformCopy(for: asset, file: file, selection: selection, quickRotation: quickRotation, willSubmit: willSubmit)
    }

    private func beginTransformCopy(_ asset: PHAsset, enteringCrop: Bool = false) {
        guard !store.working, asset.supportsTransformCopy, !transformCopyBlocked(for: asset) else { return }
        transformSelection = ReviewMediaTransform()
        transformPreviewReady = false
        animate { inlineMode = .transform(ReviewMediaEditRequest(asset: asset, enteringCrop: enteringCrop)) }
        scheduleQuickRotation()
    }

    private func beginCrop(_ asset: PHAsset) {
        if asset.mediaType == .video {
            beginTransformCopy(asset, enteringCrop: true)
            return
        }
        guard !store.working, asset.supportsCrop, asset.pixelWidth > 0, asset.pixelHeight > 0 else {
            store.message = "This photo is not currently editable."
            return
        }
        cropInput = nil
        animate {
            crop = CropSession(assetID: asset.localIdentifier,
                               sourceSize: CGSize(width: asset.pixelWidth, height: asset.pixelHeight),
                               sourceFingerprint: asset.fingerprint)
        }
        scheduleQuickRotation()
        GalleryDiagnostics.record("crop.open \(batch == nil ? "single" : "batch")")
    }

    private func endCrop(_ reason: String) {
        guard crop != nil else { return }
        GalleryDiagnostics.record("crop.close.begin \(reason) prepared=\(cropInput != nil)")
        animate { crop = nil }
        cropInput = nil
        GalleryDiagnostics.record("crop.close.end \(reason)")
        scheduleQuickRotation()
    }

    private func iconButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.body.weight(.medium)).frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(GalleryPressStyle())
        .accessibilityLabel(label)
    }

    private func submit(_ action: ReviewLedger.Action, asset: PHAsset, image: UIImage? = nil,
                        practiceOnly: Bool) {
        // A stale/imported practice callback can never reach the live ledger.
        guard !SwipeTourProgress.blocksLiveAction(startedInPractice: practiceOnly, coachActive: false) else { return }
        guard canDecideDisplayedAsset(asset, practiceOnly: false) else { return }
        if route == .kept {
            guard !store.working, keptPass?.current?.localIdentifier == asset.localIdentifier else { return }
            let id = asset.localIdentifier
            guard store.ledger.decisions[id] == .kept else { refreshKeptCurrent(); return }
            if store.ledger.canAdvanceKeptWithoutWrite(action, for: id) {
                advanceKeptReview()
            } else if action == .queued || action == .kept {
                Task {
                    guard route == .kept, keptPass?.current?.localIdentifier == id else { return }
                    if await store.decide(action, ids: [id], image: image),
                       route == .kept, keptPass?.current?.localIdentifier == id {
                        if action == .queued { keptPass?.removeCurrent(); refreshKeptCurrent() }
                        else { advanceKeptReview() }
                    }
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
        let resumeID = keptResumeID
        let pass = KeptReviewPass(store.keptAssets(), resumeMatching: { $0.localIdentifier == resumeID })
        guard pass.current != nil else {
            keptResumeID = nil
            store.message = "No kept items are in the accessible Photos library."
            return
        }
        animate {
            keptPass = pass
            route = .kept
            panel = .none
        }
    }

    private func advanceKeptReview() {
        keptPass?.advance()
        refreshKeptCurrent()
    }

    private func currentKeptAsset(_ id: String) -> PHAsset? {
        guard store.ledger.decisions[id] == .kept else { return nil }
        return store.assets(for: [id]).first
    }

    private func refreshKeptCurrent() {
        while let id = keptPass?.current?.localIdentifier {
            if let latest = currentKeptAsset(id) {
                keptPass?.replaceCurrent(with: latest)
                return
            }
            keptPass?.removeCurrent()
        }
        closeKeptReview()
    }

    private func saveKeptReviewCheckpoint(_ id: String?) {
        keptResumeID = id
        store.checkpointKeptReview(id)
    }

    private func checkpointCurrentKeptReview() {
        let currentID = keptPass?.current?.localIdentifier
        keptResumeID = currentID.flatMap { currentKeptAsset($0)?.localIdentifier }
        saveKeptReviewCheckpoint(keptResumeID)
    }

    private func closeKeptReview() {
        checkpointCurrentKeptReview()
        animate {
            endCrop("kept review ended")
            keptPass = nil
            route = .review
            panel = .none
        }
    }

    private func openGrid() { openGrid(from: displayedAsset) }

    private func openGrid(from asset: PHAsset?) {
        guard !store.working else { return }
        if route == .kept { checkpointCurrentKeptReview() }
        animate {
            browseArrival = nil
            matchedAssetID = asset?.localIdentifier
            if let matchedAssetID { scrollAnchor = matchedAssetID }
            route = .grid
            keptPass = nil
            inspectedAsset = nil
            selectionPreview.invalidate()
            selection = nil
            batch = nil
            endCrop("grid")
            panel = .none
        }
    }

    private func browse(_ direction: ReviewBrowseDirection, from asset: PHAsset) -> Bool {
        guard !store.working, crop == nil, inlineMode == nil, displayedAsset?.localIdentifier == asset.localIdentifier else { return false }
        // A successful browse carries direction only to its incoming media.
        // The surrounding dock, edit state, and scroll geometry are not shifted.
        return withAnimation(reduceMotion ? nil : .easeInOut(duration: GalleryMotion.quickFadeSeconds)) {
            let moved: Bool
            switch route {
            case .review: moved = store.browseReview(direction)
            case .grid: return false
            case .card:
                guard let neighbor = store.libraryNeighbor(from: asset, direction: direction) else { return false }
                inspectedAsset = neighbor
                moved = true
            case .kept:
                guard var pass = keptPass else { return false }
                var resolved: PHAsset?
                moved = pass.browse(direction, retaining: { item in
                    resolved = currentKeptAsset(item.localIdentifier)
                    return resolved != nil
                })
                // Publish stale removals even when there was no reachable neighbour.
                if let resolved { pass.replaceCurrent(with: resolved) }
                keptPass = pass
            }
            guard moved, let fingerprint = displayedAsset?.fingerprint, fingerprint != asset.fingerprint else { return moved }
            browseArrival = (fingerprint, direction)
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
        selectionPreview.invalidate()
        animate {
            var selected = selection ?? []
            if selected.remove(id) == nil { selected.insert(id) }
            selection = selected
        }
    }

    private func handleDraggedGridSelection(_ event: GallerySelectionEvent<String>, source: ObjectIdentifier) {
        // Teardown may arrive long after the previous configuration detached.
        // Never roll back actual taps/committed selection or a newer gesture.
        if case .cancelled(let token) = event {
            selectionPreview.cancel(token)
            return
        }
        guard route == .grid, scenePhase == .active, !store.working, !showBatchRating,
              let current = selection, let library = store.library,
              ObjectIdentifier(library) == source else {
            // Do not cancel a newer active preview on a stale update from a detached source.
            return
        }
        switch event {
        case .began(let token):
            selectionPreview.begin(token, committed: current)
        case .changed(let token, let adding, let removing):
            selectionPreview.change(token, adding: adding, removing: removing)
        case .ended(let token):
            if let committed = selectionPreview.finish(token) { selection = committed }
        case .cancelled:
            break
        }
    }

    private func submitSelection(_ action: ReviewLedger.Action) {
        guard canSubmitSelection, let selection else { return }
        Task {
            if await store.decide(action, ids: selection.sorted()) {
                animate { self.selection = nil }
                if action == .queued { sheet = .queue }
            } else {
                reconcileGridSelection()
            }
        }
    }

    private func rateSelection(_ stars: Int) {
        guard canSubmitSelection, let selection else { return }
        if store.rate(stars, for: selection.sorted()) {
            animate { self.selection = nil }
        } else {
            reconcileGridSelection()
        }
    }

    private func reconcileGridSelection() {
        guard route == .grid, let current = selection, !current.isEmpty else { return }
        let accessible = store.assets(for: current.sorted()).map(\.localIdentifier)
        let retained = ReviewSelectionAccess.retaining(current, accessible: accessible)
        if retained != current {
            selection = retained
            selectionPreview.invalidate()
            showBatchRating = false // A pending rating must not apply to a changed selection.
            UIAccessibility.post(notification: .announcement, argument: String(localized: "\(retained.count) selected"))
        }
    }

    private func startBatch() {
        guard canSubmitSelection, let selection else { return }
        guard let accessible = store.exactAccessibleAssets(for: selection.sorted()) else {
            reconcileGridSelection()
            return
        }
        let candidates = accessible.filter { $0.supportsCrop && $0.pixelWidth > 0 && $0.pixelHeight > 0 }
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
            cancelFade()
            if case .bestShot(.library) = inlineMode { closeInlineMode() }
            if case .transform = inlineMode { closeInlineMode() }
            if route == .kept { saveKeptReviewCheckpoint(nil) }
            route = .review
            keptPass = nil
            keptResumeID = nil
            inspectedAsset = nil
            matchedAssetID = nil
            comparison = []
            comparisonAnchor = nil
            selectionPreview.invalidate()
            selection = nil
            showBatchRating = false
            rotationWake?.cancel()
            rotationWake = nil
            quickRotation = ReviewQuickRotation<PHAsset>()
            mediaCopyJob.stopBeforeImport()
            batch = nil
            endCrop("access lost")
            panel = .none
        } else if route == .grid {
            if fadePicking {
                let selectedIDs = fadeAssets.map(\.localIdentifier)
                let current = Dictionary(uniqueKeysWithValues: store.assets(for: selectedIDs).map { ($0.localIdentifier, $0) })
                // Never reorder the user's picks according to library fetch order.
                let refreshed = selectedIDs.compactMap { current[$0] }.filter { $0.mediaType == .image }
                if refreshed.count != fadeAssets.count && fadePresented { cancelFade() }
                else { fadeAssets = refreshed }
            }
            reconcileGridSelection()
        } else if route == .kept, !store.working {
            refreshKeptCurrent()
        } else if route == .card, let inspectedAsset, !store.working {
            if let latest = store.assets(for: [inspectedAsset.localIdentifier]).first {
                self.inspectedAsset = latest
            } else if batch != nil {
                advanceBatch()
            } else {
                openGrid(from: nil)
            }
        }
    }

    private func animate(_ updates: () -> Void) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: GalleryMotion.quickFadeSeconds), updates)
    }

    private func presentLimitedLibrary() {
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive }),
              let controller = scene.keyWindow?.rootViewController else { return }
        PHPhotoLibrary.shared().presentLimitedLibraryPicker(from: controller)
    }
}

private enum GallerySheet: String, Identifiable {
    case history, queue, settings
    var id: String { rawValue }
    var title: String {
        switch self {
        case .history: "Review history"
        case .queue: "Deletion queue"
        case .settings: "Settings"
        }
    }
}

private struct GallerySheetView: View {
    let route: GallerySheet
    @ObservedObject var store: GalleryStore
    @Environment(\.dismiss) private var dismiss
    @State private var unavailableCleanup: QueueUnavailableIntent?
    @State private var deletionIntent: QueueDeletionIntent?
    @State private var deletionPreflightFailed = false
    @State private var copiedLog = false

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
                    if deletionPreflightFailed {
                        Text("The queue or Photos access changed. Review available items before deleting.")
                            .foregroundStyle(GalleryTheme.secondary)
                            .accessibilityIdentifier("queue-delete-preflight-feedback")
                    }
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
                    if store.status == .authorized {
                        Section {
                            Button("Clear unavailable entries") {
                                unavailableCleanup = store.unavailableQueueCleanupIntent()
                            }
                            .accessibilityIdentifier("prepare-unavailable-cleanup")
                        } footer: {
                            Text("\(unavailable) queued items can’t be found with full Photos access. Clearing these entries only updates the queue.")
                        }
                    } else {
                        Section {
                            Text("\(unavailable) queued items aren’t visible with your current Photos access. Their queue entries are kept.")
                                .foregroundStyle(GalleryTheme.secondary)
                                .accessibilityIdentifier("hidden-queue-items")
                        }
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if !accessible.isEmpty {
                GalleryCompletionAction(title: "Review deletion of \(accessible.count)",
                                        symbol: "trash", tint: GalleryTheme.delete) {
                    deletionIntent = store.accessibleQueueDeletionIntent()
                    deletionPreflightFailed = deletionIntent == nil
                }
                .disabled(store.working || unavailable > 0)
                .frame(maxWidth: 280)
                .padding()
            }
        }
        .disabled(store.working)
        .confirmQueueDeletion($deletionIntent) { ids in await store.emptyQueue(expectedIDs: ids) }
        .confirmationDialog("Clear unavailable queue entries?", isPresented: Binding(
            get: { unavailableCleanup != nil },
            set: { if !$0 { unavailableCleanup = nil } }
        ), titleVisibility: .visible, presenting: unavailableCleanup) { intent in
            let count = intent.unavailableIDs.count
            Button(count == 1 ? "Clear 1 entry" : "Clear \(count) entries", role: .destructive) {
                unavailableCleanup = nil
                store.clearUnavailable(expected: intent)
            }
        } message: { _ in
            Text("This changes only Swipe Gallery’s queue. It does not delete media from Photos.")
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


/// The comparison command uses a checkerboard transparency symbol rather than a generic dot grid.
struct FadeBlendIcon: View {
    private static let opticalSize: CGFloat = 17

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 3.6)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.65, lineJoin: .round))
            FadeBlendPattern()
        }
        .frame(width: Self.opticalSize, height: Self.opticalSize)
        .accessibilityHidden(true)
    }
}

/// Normalized vector cells; no raster screenshot, background color, or image asset.
private struct FadeBlendPattern: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let rows: [(y: CGFloat, size: CGFloat, centers: [CGFloat])] = [
            (0.50, 0.058, [0.28, 0.50, 0.72]),
            (0.61, 0.085, [0.17, 0.39, 0.61, 0.83]),
            (0.72, 0.105, [0.28, 0.50, 0.72]),
            (0.85, 0.145, [0.17, 0.39, 0.61, 0.83])
        ]
        for row in rows {
            for x in row.centers {
                let w = rect.width * row.size
                let h = rect.height * row.size
                path.addRect(CGRect(x: rect.minX + rect.width * x - w / 2,
                                    y: rect.minY + rect.height * row.y - h / 2,
                                    width: w, height: h))
            }
        }
        return path
    }
}

struct FadeComparisonScreen: View {
    let first: GalleryMediaSource
    let second: GalleryMediaSource
    let onClose: () -> Void
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var a: UIImage?
    @State private var b: UIImage?
    @State private var loadID = UUID()
    @State private var failed = false
    @State private var heldOpacity: Double?
    @State private var accessibleOverlay = false
    @State private var previewStart: Date?
    @State private var settings: ComparisonTimeline.Settings
    @State private var showOptions = false
    @State private var hudHidden = false
    @State private var zoomReset = UUID()
    @State private var swappedOrder = false
    @State private var exportTask: Task<Void, Never>?
    @State private var exportID: UUID?
    @State private var visible = true
    @State private var progress = 0.0
    @State private var pendingVideo: URL?
    @State private var saving = false
    @State private var status: String?
    @State private var saved = false
    // Survives scene dismissal and relaunch if Photos import was interrupted.
    @AppStorage("comparisonPhotoImportUnconfirmed") private var liveUncertainSave = false
    private var demoMode: Bool { first.isDemo && second.isDemo }
    private var uncertainSave: Bool {
        get { demoMode ? false : liveUncertainSave }
        nonmutating set { if !demoMode { liveUncertainSave = newValue } }
    }
    @State private var comparisonHint = true

    init(first: GalleryMediaSource, second: GalleryMediaSource, onClose: @escaping () -> Void) {
        self.first = first; self.second = second; self.onClose = onClose
        _settings = State(initialValue: first.isDemo && second.isDemo ? .init() : ComparisonPreferences.loadTiming())
    }
    private var ready: Bool { a != nil && b != nil && !failed }
    private var busy: Bool { exportTask != nil || saving }
    private var requiresHUD: Bool { busy || uncertainSave || status != nil }
    private var hidesHUD: Bool { hudHidden && !requiresHUD }

    var body: some View {
        ZStack {
            GalleryTheme.canvas.ignoresSafeArea()
            if let a, let b, !failed {
                TimelineView(.animation(paused: previewStart == nil)) { context in
                    let opacity = displayedOpacity(at: context.date)
                    FadeComparisonCanvas(a: a, b: b, opacity: opacity,
                                         animated: previewStart == nil && !reduceMotion,
                                         holdActive: heldOpacity != nil,
                                         enableHold: !busy && previewStart == nil && scenePhase == .active,
                                         reset: zoomReset,
                                         onHold: { value in
                                             if value != nil { accessibleOverlay = false }
                                             heldOpacity = value
                                             if demoMode, let value, value > 0 && value < 1 { comparisonHint = false }
                                         })
                        .ignoresSafeArea()
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Photo comparison")
                        .accessibilityValue(opacity > 0.99 ? "B" : opacity < 0.01 ? "A" : "Blend")
                        .accessibilityHint("Hold to see B, drag in either direction to show more A, return toward your starting point to see B, and release to return to A. Use Compare button as an alternative.")
                        .accessibilityIdentifier("hold-fade")
                        .accessibilityAction(named: Text("Toggle comparison")) { toggleComparison() }
                }
            } else if failed {
                VStack(spacing: 12) {
                    Image(systemName: "photo.badge.exclamationmark").font(.largeTitle)
                    Text("Couldn't load both photos.").font(.headline)
                    Text("An original may be unavailable or still in iCloud.")
                        .font(.footnote).foregroundStyle(GalleryTheme.secondary)
                    Button("Retry") { loadID = UUID() }.buttonStyle(.bordered)
                        .accessibilityIdentifier("comparison-retry-load")
                }
                .padding()
            } else {
                ProgressView("Loading photos…").tint(GalleryTheme.ink)
                    .accessibilityIdentifier("comparison-loading")
            }

            VStack(spacing: 0) {
                HStack(spacing: 8) {
                    if !hidesHUD {
                        HStack(spacing: 8) {
                            control("Close comparison", icon: "xmark", identifier: "comparison-close") {
                                guard !busy else { return }
                                GalleryDiagnostics.record("comparison.close.action")
                                onClose()
                            }
                            .disabled(busy)
                            Spacer(minLength: 0)
                            if ready {
                                GalleryControlGroup {
                                    GallerySlidingActions(items: [
                                        .init(symbol: "arrow.up.left.and.arrow.down.right", title: "Reset zoom", identifier: "comparison-reset-zoom", iconOnly: true) { heldOpacity = nil; zoomReset = UUID() },
                                        .init(symbol: "arrow.left.arrow.right", title: "Swap A and B", identifier: "comparison-stage-swap", enabled: !busy, value: swappedOrder ? "Original B then A" : "Original A then B", iconOnly: true) {
                                            let previousA = a
                                            a = b; b = previousA
                                            swappedOrder.toggle()
                                            stopPreview(); zoomReset = UUID(); discardTemp(); if !uncertainSave { status = nil }
                                        }
                                    ], context: "comparison-header-\(swappedOrder)-\(busy)", compact: true)
                                }
                                .fixedSize(horizontal: true, vertical: false)
                            }
                        }
                        .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                    } else {
                        Spacer(minLength: 0)
                    }
                    if ready {
                        control(hidesHUD ? "Show controls" : "Hide controls",
                                icon: hidesHUD ? "arrow.down.left.and.arrow.up.right" : "arrow.up.right.and.arrow.down.left",
                                identifier: "comparison-toggle-hud") {
                            guard !requiresHUD else { return }
                            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                                hudHidden.toggle()
                            }
                        }
                        .accessibilityValue(hidesHUD ? "Hidden" : "Visible")
                        .disabled(requiresHUD)
                    }
                }
                .frame(minHeight: 44)
                // The centered title is passive, never another glass control.
                // Keep it inside the gap between the 44pt Close and the three
                // 44pt trailing targets; on narrow windows it shifts rather than overlaps.
                .overlay {
                    if ready && !hidesHUD {
                        GeometryReader { proxy in
                            let width = min(CGFloat(84), max(1, proxy.size.width - 214))
                            let centerX = min(max(proxy.size.width / 2, 52 + width / 2),
                                              proxy.size.width - 162 - width / 2)
                            let title = Text(previewStart != nil ? "Preview" :
                                (heldOpacity.map { $0 > 0.99 ? "B" : $0 < 0.01 ? "A" : "Blend" }
                                 ?? (accessibleOverlay ? "B" : "A")))
                                .font(.headline.monospaced())
                                .lineLimit(1)
                                .minimumScaleFactor(0.5)
                                .frame(width: width)
                            let outlineDirections: [CGSize] = [
                                .init(width: 1, height: 0), .init(width: -1, height: 0),
                                .init(width: 0, height: 1), .init(width: 0, height: -1),
                                .init(width: 0.71, height: 0.71), .init(width: -0.71, height: 0.71),
                                .init(width: 0.71, height: -0.71), .init(width: -0.71, height: -0.71)
                            ]
                            ZStack {
                                // Hollow, sub-point two-tone glyph edge, not a
                                // bubble. Knock out the glyph interior so the
                                // difference fill still sees the real photograph.
                                ZStack {
                                    ForEach(outlineDirections.indices, id: \.self) { i in
                                        title.foregroundStyle(.black)
                                            .offset(x: outlineDirections[i].width * 1.25,
                                                    y: outlineDirections[i].height * 1.25)
                                    }
                                    ForEach(outlineDirections.indices, id: \.self) { i in
                                        title.foregroundStyle(.white)
                                            .offset(x: outlineDirections[i].width * 0.6,
                                                    y: outlineDirections[i].height * 0.6)
                                    }
                                    title.foregroundStyle(.white).blendMode(.destinationOut)
                                }
                                .compositingGroup()
                                // Adapt per rendered pixel, including blended
                                // and zoomed images, without sampling or exporting
                                // any private photo pixels. The edge remains
                                // legible even where difference is mid-gray.
                                title.foregroundStyle(.white).blendMode(.difference)
                            }
                            .position(x: centerX, y: proxy.size.height / 2)
                            .accessibilityHidden(true)
                            .allowsHitTesting(false)
                        }
                        .accessibilityHidden(true)
                        .allowsHitTesting(false)
                        .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
                    }
                }
                .padding(.horizontal, 12).padding(.top, 8)
                Spacer(minLength: 0)
                if demoMode && comparisonHint && ready && !hidesHUD {
                    Text("Demo · Hold to see B, drag to blend, release for A. Use the Show or Hide controls button.")
                        .font(.footnote.weight(.medium)).padding(8).galleryGlass(in: Capsule())
                        .padding(.horizontal, 12).allowsHitTesting(false)
                }
                if ready && !hidesHUD {
                    bottomControls
                        .padding(.horizontal, 12).padding(.bottom, 8)
                        .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                }
            }
        }
        .foregroundStyle(GalleryTheme.ink)
        .preferredColorScheme(.dark)
        .task(id: loadID) {
            let ticket = loadID
            failed = false; a = nil; b = nil; swappedOrder = false
            guard first.isDemo == second.isDemo else { failed = true; return }
            let firstImage = await first.image(edge: 2048, download: true)
            guard !Task.isCancelled, loadID == ticket else { return }
            let secondImage = await second.image(edge: 2048, download: true)
            guard !Task.isCancelled, loadID == ticket else { return }
            a = firstImage; b = secondImage
            failed = a == nil || b == nil
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { stopPreview() }
        }
        .onChange(of: settings) { _, newSettings in
            if !demoMode { ComparisonPreferences.saveTiming(newSettings) }
            discardTemp(); if !uncertainSave { status = nil }
            if previewStart != nil { previewStart = .now }
        }
        .onChange(of: requiresHUD) { _, required in
            if required { hudHidden = false }
        }
        .onAppear { visible = true }
        .onDisappear {
            GalleryDiagnostics.record("comparison.close.stage.disappear")
            visible = false
            stopPreview()
            if !saving { exportTask?.cancel(); discardTemp() }
        }
    }

    private func displayedOpacity(at date: Date) -> Double {
        guard scenePhase == .active else { return 0 }
        if let previewStart {
            let timeline = ComparisonTimeline(settings: settings)
            let elapsed = max(0, date.timeIntervalSince(previewStart))
            let frame = Int(elapsed * Double(timeline.framesPerSecond)) % max(1, timeline.frameCount)
            return timeline.opacity(atFrame: frame)
        }
        return heldOpacity ?? (accessibleOverlay ? 1 : 0)
    }

    private var bottomControls: some View {
        VStack(spacing: 10) {
            if uncertainSave && !busy {
                Text("Previous save status unconfirmed. Check Photos before exporting again.")
                    .font(.footnote.weight(.medium))
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("comparison-status")
                Button("I checked Photos") {
                    uncertainSave = false
                    discardTemp()
                    status = "Ready to export again if needed."
                }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("comparison-acknowledge-save")
            } else if let status {
                Text(status)
                    .font(.footnote.weight(.medium))
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("comparison-status")
            }
            if busy {
                HStack(spacing: 12) {
                    if saving {
                        ProgressView()
                    } else {
                        ProgressView(value: progress)
                    }
                    Text(saving ? "Saving to Photos…" : "Creating video… \(Int(progress * 100))%")
                        .accessibilityIdentifier("comparison-export-progress")
                        .font(.caption.monospacedDigit())
                    if !saving {
                        Button("Cancel") { exportTask?.cancel() }
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier("comparison-cancel-export")
                    }
                }
            } else if showOptions {
                ScrollView {
                    exportOptions
                }
                .frame(maxHeight: 300)
                .accessibilityIdentifier("comparison-timing-scroll")
            }
            GalleryControlGroup {
                GallerySlidingActions(items: [
                    .init(symbol: "circle.lefthalf.filled", title: accessibleOverlay ? "Show A" : "Compare", identifier: "comparison-toggle", enabled: !busy && previewStart == nil, action: toggleComparison),
                    .init(symbol: previewStart == nil ? "play.fill" : "stop.fill", title: previewStart == nil ? "Preview" : "Stop", identifier: "comparison-preview", enabled: !busy, action: togglePreview),
                    .init(symbol: "slider.horizontal.3", title: "Video", identifier: "comparison-options", enabled: !busy) {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.16)) { showOptions.toggle() }
                    },
                    .init(symbol: "square.and.arrow.down", title: pendingVideo == nil ? "Save video" : "Retry save", identifier: "comparison-export", enabled: !busy && !saved && !uncertainSave, action: beginExport)
                ], context: "comparison-\(swappedOrder)-\(showOptions)-\(previewStart != nil)-\(busy)")
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("comparison-action-dock")
            if !showOptions && !busy {
                Text("Hold and drag to blend · Pinch to zoom")
                    .font(.caption).foregroundStyle(GalleryTheme.secondary)
                    .accessibilityHidden(true)
            }
        }
        .padding(8)
        .background {
            if showOptions || busy || status != nil || uncertainSave {
                RoundedRectangle(cornerRadius: 20).fill(GalleryTheme.canvas)
            }
        }
    }

    private var exportOptions: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Video timing").font(.subheadline.weight(.semibold))
            Text("A → Blend → B → Loop")
                .font(.caption).foregroundStyle(GalleryTheme.secondary)
            timingSlider("A hold", value: $settings.baseHold, range: 0...30, step: 0.1, id: "comparison-a-hold")
            timingSlider("Fade to blend", value: $settings.fadeToBlend, range: ComparisonPreferences.timingFadeRange, step: 1.0 / 30, id: "comparison-fade-to-blend")
            HStack {
                Text("Blend opacity").frame(width: 92, alignment: .leading)
                Slider(value: $settings.blendOpacity, in: 0.4...0.6, step: 0.01)
                    .accessibilityLabel("Blend opacity")
                    .accessibilityValue("\(Int((settings.blendOpacity * 100).rounded()))%")
                    .accessibilityIdentifier("comparison-blend-opacity")
                Text("\(Int((settings.blendOpacity * 100).rounded()))%")
                    .monospacedDigit().frame(minWidth: 46, alignment: .trailing)
            }
            .font(.footnote)
            timingSlider("Blend hold", value: $settings.blendHold, range: 0...30, step: 0.1, id: "comparison-mid-hold")
            timingSlider("Fade to B", value: $settings.fadeToFull, range: ComparisonPreferences.timingFadeRange, step: 1.0 / 30, id: "comparison-fade-to-full")
            timingSlider("B hold", value: $settings.fullHold, range: 0...30, step: 0.1, id: "comparison-final-hold")
            timingSlider("Fade to A", value: $settings.fadeBack, range: ComparisonPreferences.timingFadeRange, step: 1.0 / 30, id: "comparison-fade-back")
            HStack {
                Text("Silent video · New item only")
                    .font(.caption).foregroundStyle(GalleryTheme.secondary)
                Spacer()
                Button("Reset") { settings = .init() }
                    .font(.footnote.weight(.medium))
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("comparison-reset-timing")
            }
        }
        .padding(.horizontal, 6)
    }

    private func timingSlider(_ label: String, value: Binding<Double>, range: ClosedRange<Double>,
                              step: Double, id: String) -> some View {
        HStack {
            Text(label).frame(width: 92, alignment: .leading)
            Slider(value: value, in: range, step: step)
                .accessibilityLabel(label)
                .accessibilityValue("\(value.wrappedValue.formatted(.number.precision(.fractionLength(2)))) s")
                .accessibilityIdentifier(id)
            Text("\(value.wrappedValue.formatted(.number.precision(.fractionLength(2)))) s")
                .monospacedDigit().frame(minWidth: 46, alignment: .trailing)
        }
        .font(.footnote)
    }

    private func control(_ title: String, icon: String, identifier: String,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.body.weight(.semibold))
                .frame(width: 44, height: 44)
                .galleryGlass(in: Circle(), interactive: true)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityIdentifier(identifier)
    }

    private func bottomLabel(_ title: String, icon: String) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon).font(.body.weight(.semibold)).accessibilityHidden(true)
            Text(title).font(.caption2.weight(.medium)).lineLimit(1).minimumScaleFactor(0.75)
        }
        .frame(minWidth: 44, maxWidth: .infinity, minHeight: 48)
        .contentShape(Rectangle())
    }

    private func toggleComparison() {
        guard !busy, previewStart == nil, ready else { return }
        heldOpacity = nil
        accessibleOverlay.toggle()
    }

    private func togglePreview() {
        heldOpacity = nil; accessibleOverlay = false
        previewStart = previewStart == nil ? .now : nil
    }

    private func stopPreview() {
        heldOpacity = nil; accessibleOverlay = false; previewStart = nil
    }

    private func beginExport() {
        guard first.isDemo == second.isDemo, !busy, !saved, !uncertainSave, let a, let b else { return }
        stopPreview(); status = nil; progress = 0
        let timing = settings
        let jobID = UUID(); exportID = jobID
        exportTask = Task { @MainActor in
            var beganPhotosTransaction = false
            defer {
                exportTask = nil; exportID = nil
                if !visible { discardTemp() }
            }
            do {
                let url: URL
                if let pendingVideo {
                    url = pendingVideo
                } else {
                    url = try await PhotoComparisonExporter.export(a: a, b: b, settings: timing) { fraction in
                        Task { @MainActor in
                            if exportID == jobID { progress = min(1, max(progress, fraction)) }
                        }
                    }
                    pendingVideo = url
                }
                try Task.checkCancellation()
                if demoMode {
                    // Local output is real, but the sandbox never requests or
                    // writes to Photos. Discard the temporary video on exit.
                    progress = 1; status = "Demo video created. Nothing added to Photos."
                    saved = true
                    return
                }
                let permission = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
                try Task.checkCancellation()
                guard permission == .authorized || permission == .limited else {
                    status = "Allow adding photos in Settings, then retry saving the video."
                    return
                }
                // After this atomic Photos transaction begins, cancellation
                // cannot promise undo; only rendering is cancellable.
                beganPhotosTransaction = true
                uncertainSave = true
                saving = true
                defer { saving = false }
                try await PHPhotoLibrary.shared().performChanges {
                    let request = PHAssetCreationRequest.forAsset()
                    request.addResource(with: .video, fileURL: url, options: nil)
                }
                uncertainSave = false
                discardTemp()
                status = "Video saved to Photos."
                saved = true
            } catch {
                if Task.isCancelled && !beganPhotosTransaction {
                    discardTemp()
                    status = "Cancelled. Nothing was saved."
                } else if Task.isCancelled && beganPhotosTransaction {
                    status = "Save status unconfirmed. Check Photos before exporting again."
                    uncertainSave = true
                } else {
                    if beganPhotosTransaction { uncertainSave = false }
                    status = pendingVideo == nil ? "Couldn't create the video. Try again."
                        : "Photos couldn't save the video. Retry without recreating it."
                }
                GalleryDiagnostics.record("comparison export failed")
            }
        }
    }

    private func discardTemp() {
        if let url = pendingVideo { try? FileManager.default.removeItem(at: url) }
        pendingVideo = nil
        saved = false
    }
}

/// One opaque A-defined canvas; both layers share one native zoom/pan transform.
/// No loading, review mutation, permissions or export ownership in this view.
private struct FadeComparisonCanvas: UIViewRepresentable {
    let a: UIImage
    let b: UIImage
    let opacity: Double
    let animated: Bool
    let holdActive: Bool
    let enableHold: Bool
    let reset: UUID
    let onHold: (Double?) -> Void

    func makeUIView(context: Context) -> FadeComparisonScrollView { FadeComparisonScrollView(frame: .zero) }

    func updateUIView(_ view: FadeComparisonScrollView, context: Context) {
        view.onHold = onHold
        view.configure(a: a, b: b, canvasSize: PhotoComparisonExporter.canvasSize(for: a),
                       opacity: CGFloat(opacity), animated: animated, holdActive: holdActive,
                       enableHold: enableHold, reset: reset)
    }

    static func dismantleUIView(_ view: FadeComparisonScrollView, coordinator: ()) {
        view.onHold = nil
    }
}

private final class FadeComparisonScrollView: UIScrollView, UIScrollViewDelegate, UIGestureRecognizerDelegate {
    private let canvas = UIView()
    private let aLayer = UIImageView()
    private let bLayer = UIImageView()
    private let matte = UIColor(red: 0.080, green: 0.080, blue: 0.084, alpha: 1)
    private var resetToken: UUID?
    private var aspect: CGFloat = 1
    private var fittedViewport = CGSize.zero
    private var presentedOpacity: CGFloat = 0
    private var presentedHoldActive = false
    private var scrub = ComparisonScrubState()
    private var didLogBlend = false
    var onHold: ((Double?) -> Void)?

    private lazy var holdRecognizer: UILongPressGestureRecognizer = {
        let recognizer = UILongPressGestureRecognizer(target: self, action: #selector(holdChanged(_:)))
        recognizer.minimumPressDuration = 0.12
        recognizer.allowableMovement = 12
        recognizer.numberOfTouchesRequired = 1
        recognizer.cancelsTouchesInView = false
        recognizer.delegate = self
        return recognizer
    }()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = matte
        delegate = self
        minimumZoomScale = 1; maximumZoomScale = 5
        bouncesZoom = true
        showsHorizontalScrollIndicator = false; showsVerticalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        delaysContentTouches = false
        canvas.backgroundColor = matte
        for layer in [aLayer, bLayer] {
            layer.backgroundColor = matte
            layer.contentMode = .scaleAspectFit
            layer.clipsToBounds = true
            canvas.addSubview(layer)
        }
        bLayer.alpha = 0
        addSubview(canvas)
        addGestureRecognizer(holdRecognizer)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func configure(a: UIImage, b: UIImage, canvasSize: CGSize, opacity: CGFloat,
                   animated: Bool, holdActive: Bool, enableHold: Bool, reset: UUID) {
        let newPair = aLayer.image !== a || bLayer.image !== b
        if newPair {
            aLayer.image = a; bLayer.image = b
            aspect = max(0.001, canvasSize.width / max(canvasSize.height, 1))
            fittedViewport = .zero
        }
        if newPair || resetToken != reset {
            scrub.cancel()
            resetToken = reset
            setZoomScale(1, animated: false)
            fittedViewport = .zero
            setNeedsLayout()
        }
        if holdRecognizer.isEnabled != enableHold {
            // SwiftUI owns the visible held flag; suppress reentrant callbacks
            // during updateUIView as that state is already reset by its owner.
            let callback = onHold
            onHold = nil
            holdRecognizer.isEnabled = enableHold
            if !enableHold { scrub.cancel() }
            onHold = callback
        }
        let animateTransition = ComparisonScrubState.shouldAnimateTransition(
            animationsAllowed: animated, wasHolding: presentedHoldActive, isHolding: holdActive)
        presentedHoldActive = holdActive
        guard abs(presentedOpacity - opacity) > 0.0001 else { return }
        presentedOpacity = opacity
        if animateTransition {
            UIView.animate(withDuration: 0.13, delay: 0,
                           options: [.beginFromCurrentState, .allowUserInteraction, .curveEaseOut]) {
                self.bLayer.alpha = opacity
            }
        } else {
            bLayer.layer.removeAllAnimations()
            bLayer.alpha = opacity
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0 else { return }
        if fittedViewport != bounds.size {
            let oldZoom = zoomScale
            if oldZoom != 1 { setZoomScale(1, animated: false) }
            let width = min(bounds.width, bounds.height * aspect)
            let height = width / aspect
            canvas.frame = CGRect(x: 0, y: 0, width: width, height: height)
            aLayer.frame = canvas.bounds; bLayer.frame = canvas.bounds
            contentSize = canvas.bounds.size
            fittedViewport = bounds.size
            if oldZoom != 1 { setZoomScale(oldZoom, animated: false) }
        }
        centerCanvas()
    }

    private func centerCanvas() {
        let x = max(0, (bounds.width - contentSize.width) / 2)
        let y = max(0, (bounds.height - contentSize.height) / 2)
        let insets = UIEdgeInsets(top: y, left: x, bottom: y, right: x)
        if contentInset != insets { contentInset = insets }
        if zoomScale <= 1.001, !isDragging, !isZooming {
            let centered = CGPoint(x: -x, y: -y)
            if contentOffset != centered { setContentOffset(centered, animated: false) }
        }
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { canvas }
    func scrollViewDidZoom(_ scrollView: UIScrollView) { centerCanvas() }
    func scrollViewWillBeginZooming(_ scrollView: UIScrollView, with view: UIView?) { cancelScrub() }
    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) { cancelScrub() }

    @objc private func holdChanged(_ gesture: UILongPressGestureRecognizer) {
        let pinch = pinchGestureRecognizer?.state
        guard pinch != .began && pinch != .changed else { cancelScrub(); return }
        // A viewport (rather than scroll content) coordinate is stable while zoomed.
        let x = Double(gesture.location(in: self).x - bounds.minX)
        let previous = scrub.opacity
        switch gesture.state {
        case .began:
            didLogBlend = false
            scrub.begin(x: x, viewportWidth: Double(bounds.width))
            if scrub.opacity != nil { recordFixtureScrub("begin") }
        case .changed:
            scrub.move(x: x)
            if let value = scrub.opacity, value > 0.05 && value < 0.95 && !didLogBlend {
                didLogBlend = true
                recordFixtureScrub("blend")
            }
        case .ended, .cancelled, .failed:
            scrub.cancel()
            if previous != nil { recordFixtureScrub("end") }
        default:
            break
        }
        if scrub.opacity != previous { onHold?(scrub.opacity) }
    }

    private func cancelScrub() {
        let wasActive = scrub.opacity != nil
        scrub.cancel()
        if wasActive {
            recordFixtureScrub("end")
            onHold?(nil)
        }
    }

    private func recordFixtureScrub(_ phase: String) {
#if DEBUG
        // At most three fixed milestones in a disposable UI test. No production
        // image data, coordinates, identifiers, per-frame logs or disk churn.
        if ProcessInfo.processInfo.environment["SWIPE_GALLERY_TEST_DISPOSABLE_PHOTOS"] == "1" {
            GalleryDiagnostics.record("comparison.scrub." + phase)
        }
#endif
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        // A stationary hold claims its subsequent horizontal movement; an
        // immediate drag can still pan a zoomed image. Pinch may interrupt
        // either gesture and its delegate resets the preview to A.
        let holdAndPan = (gestureRecognizer === holdRecognizer && otherGestureRecognizer === panGestureRecognizer) ||
                         (otherGestureRecognizer === holdRecognizer && gestureRecognizer === panGestureRecognizer)
        return !holdAndPan
    }
}
