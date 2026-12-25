import Photos
import SwiftUI

enum BestShotSource: Identifiable {
    case sample
    case library([PHAsset])

    var isSample: Bool {
        if case .sample = self { return true }
        return false
    }

    var ids: [String] {
        switch self {
        case .sample: ["sample-1", "sample-2", "sample-3"]
        case .library(let assets): assets.map(\.localIdentifier)
        }
    }

    var id: String {
        switch self {
        case .sample: "sample"
        case .library(let assets): assets.map(\.fingerprint).joined(separator: "|")
        }
    }
}

struct BestShotView: View {
    let source: BestShotSource
    let applyToLibrary: ((BestShotDecision, [String: Data]) -> String?)?
    let onClose: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selection: BestShotSelection
    @State private var review: BestShotDecision?
    @State private var previews: [String: UIImage] = [:]
    @State private var loading = false
    @State private var previewAttempt = 0
    @State private var sampleFinished = false
    @State private var error: String?

    init?(source: BestShotSource, onClose: @escaping () -> Void, applyToLibrary: ((BestShotDecision, [String: Data]) -> String?)? = nil) {
        guard let selection = BestShotSelection(ids: source.ids) else { return nil }
        self.source = source
        self.onClose = onClose
        self.applyToLibrary = applyToLibrary
        _selection = State(initialValue: selection)
    }

    private func plan(loaded: Set<String>) -> BestShotPreviewPlan {
        BestShotPreviewPlan(ids: selection.ids, loaded: loaded)
    }
    private var missingCount: Int { plan(loaded: Set(previews.keys)).missing.count }
    private var ready: Bool { source.isSample || plan(loaded: Set(previews.keys)).missing.isEmpty }
    private var canChoose: Bool { source.isSample || previews[selection.currentID] != nil }

    var body: some View {
        Group {
            if sampleFinished {
                VStack(spacing: 8) {
                    ContentUnavailableView("Sample complete", systemImage: "checkmark.circle",
                                           description: Text("No photos or review history changed."))
                        .frame(maxHeight: .infinity)
                    ReviewDock {
                        GallerySlidingActions(items: [
                            .init(symbol: "xmark", title: "Close", identifier: "best-shot-close", style: .delete, action: onClose), .space, .space,
                            .init(symbol: "checkmark", title: "Done", identifier: "best-shot-done", style: .keep, action: onClose)
                        ], context: "best-shot-sample-complete")
                    }
                }
            } else if let review { reviewGroup(review) }
            else { comparison }
        }
        .background(GalleryTheme.canvas)
        .foregroundStyle(GalleryTheme.ink)
        .task(id: previewAttempt) {
            guard case .library(let assets) = source else { return }
            let attempt = previewAttempt
            let missing = Set(plan(loaded: Set(previews.keys)).missing)
            guard !missing.isEmpty else { return }
            loading = true
            defer { if previewAttempt == attempt { loading = false } }
            for asset in assets where missing.contains(asset.localIdentifier) {
                guard !Task.isCancelled, previewAttempt == attempt else { return }
                // The first pass is local-only. Only the explicit retry below authorizes iCloud access.
                let image = await PhotosMedia.image(asset, edge: 900, download: attempt > 0)
                guard !Task.isCancelled, previewAttempt == attempt else { return }
                if let image { previews[asset.localIdentifier] = image }
            }
        }
    }

    private var comparison: some View {
        VStack(spacing: 0) {
            if source.isSample {
                Text("Practice only. No library access needed.")
                    .font(.footnote.weight(.medium)).foregroundStyle(GalleryTheme.secondary)
                    .padding(.horizontal, 12).padding(.bottom, 8)
            }
            TabView(selection: Binding(get: { selection.currentID }, set: { selection.browse(to: $0) })) {
                ForEach(Array(selection.ids.enumerated()), id: \.element) { index, id in
                    picture(id, crop: false)
                        .accessibilityLabel("Shot \(index + 1) of \(selection.ids.count)")
                        .tag(id)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .accessibilityIdentifier("best-shot-stage")
            .frame(maxHeight: .infinity)
            .background(Color.black.opacity(0.35))
            filmstrip
            VStack(spacing: 6) {
                if !ready {
                    if loading {
                        ProgressView(value: Double(selection.ids.count - missingCount), total: Double(selection.ids.count)) {
                            Text("Loading photos")
                        } currentValueLabel: {
                            Text("\(selection.ids.count - missingCount) of \(selection.ids.count)")
                                .monospacedDigit()
                        }
                        .font(.footnote)
                        .accessibilityIdentifier("best-shot-preview-progress")
                    } else {
                        Text("\(missingCount) of \(selection.ids.count) previews unavailable. May download from iCloud.")
                            .font(.footnote).foregroundStyle(GalleryTheme.secondary)
                            .multilineTextAlignment(.center)
                        Button {
                            guard !loading, missingCount > 0 else { return }
                            loading = true
                            previewAttempt &+= 1
                        } label: {
                            Text("Load missing photos").frame(minHeight: 44)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityIdentifier("best-shot-load-missing")
                    }
                }
            }
            .padding(.horizontal, 16)
            comparisonActions
        }
        .background(GalleryTheme.canvas)
    }

    private var dockPlaceholder: some View {
        Color.clear.frame(minWidth: 44, maxWidth: .infinity, minHeight: 55)
            .accessibilityHidden(true).allowsHitTesting(false)
    }

    private var comparisonActions: some View {
        let isKeeper = selection.currentID == selection.keeperID
        return ReviewDock {
            GallerySlidingActions(items: [
                .init(symbol: "xmark", title: "Cancel", identifier: "best-shot-close", style: .delete, action: onClose),
                .init(symbol: "chevron.left", title: "Previous", identifier: "best-shot-previous", enabled: selection.currentID != selection.ids.first) {
                    guard let current = selection.ids.firstIndex(of: selection.currentID), current > 0 else { return }
                    selection.browse(to: selection.ids[current - 1])
                },
                .init(symbol: isKeeper ? "checkmark.circle.fill" : "star", title: isKeeper ? "Keeper" : "Pick keeper", identifier: "best-shot-keeper", style: .favourite, enabled: canChoose && !isKeeper) { selection.chooseCurrent() },
                .init(symbol: "list.bullet", title: "Review choices", identifier: "best-shot-review", style: .keep, enabled: selection.decision != nil && ready) {
                    guard ready else { return }; review = selection.decision
                }
            ], context: "best-shot-\(selection.currentID)-\(selection.keeperID ?? "none")")
        }
    }

    private var filmstrip: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal) {
                HStack(spacing: 8) {
                    ForEach(Array(selection.ids.enumerated()), id: \.element) { index, id in
                        Button {
                            selection.browse(to: id)
                        } label: {
                            picture(id, crop: true)
                                .frame(width: 56, height: 48)
                                .clipShape(RoundedRectangle(cornerRadius: 5))
                                .overlay {
                                    RoundedRectangle(cornerRadius: 5).strokeBorder(
                                        selection.currentID == id ? GalleryTheme.ink : Color.clear, lineWidth: 2)
                                }
                                .overlay(alignment: .bottomTrailing) {
                                    if selection.keeperID == id {
                                        Image(systemName: "checkmark.circle.fill")
                                            .foregroundStyle(GalleryTheme.keep, GalleryTheme.canvas)
                                            .padding(3).accessibilityHidden(true)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Shot \(index + 1)")
                        .accessibilityValue(selection.keeperID == id ? "Keeper" : "")
                        .accessibilityAddTraits(selection.currentID == id ? .isSelected : [])
                        .accessibilityIdentifier("best-shot-frame-\(index + 1)")
                        .id(id)
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 8)
            }
            .scrollIndicators(.hidden)
            .onChange(of: selection.currentID) { _, id in
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) { reader.scrollTo(id, anchor: .center) }
            }
        }
    }

    private func reviewGroup(_ decision: BestShotDecision) -> some View {
        VStack(spacing: 8) {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                Text("Keep 1").font(.headline).accessibilityAddTraits(.isHeader)
                picture(decision.keeperID, crop: false)
                    .frame(height: 180)
                    .accessibilityLabel("Keeper, shot \((selection.ids.firstIndex(of: decision.keeperID) ?? 0) + 1)")
                Text("Queue \(decision.queueIDs.count)").font(.headline).accessibilityAddTraits(.isHeader)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 94), spacing: 8, alignment: .center)], spacing: 8) {
                    ForEach(decision.queueIDs, id: \.self) { id in
                        picture(id, crop: true)
                            .frame(height: 100).clipped()
                            .accessibilityLabel("Queue shot \((selection.ids.firstIndex(of: id) ?? 0) + 1)")
                    }
                }
                Text(source.isSample ? "Practice only." : "Nothing is deleted.")
                    .font(.footnote).foregroundStyle(GalleryTheme.secondary)
                if let error { Text(error).font(.footnote).accessibilityAddTraits(.updatesFrequently) }
            }
            .padding(16)
        }
            ReviewDock {
                GallerySlidingActions(items: [
                    .init(symbol: "xmark", title: "Cancel", identifier: "best-shot-close", style: .delete, action: onClose),
                    .init(symbol: "chevron.left", title: "Back", identifier: "best-shot-back", action: back), .space,
                    .init(symbol: "checkmark", title: source.isSample ? "Confirm sample" : "Queue others", identifier: "best-shot-confirm", style: .keep) { commit(decision) }
                ], context: "best-shot-confirm-\(decision.keeperID)-\(decision.queueIDs.joined(separator: "|"))")
            }
        }
    }

    private func back() {
        review = nil
        error = nil
    }

    @ViewBuilder private func picture(_ id: String, crop: Bool) -> some View {
        if source.isSample {
            SampleBurstFrame(index: selection.ids.firstIndex(of: id) ?? 0)
                .aspectRatio(4.0 / 3, contentMode: crop ? .fill : .fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
        } else {
            Color.clear.overlay {
                if let image = previews[id] {
                    Image(uiImage: image).resizable().aspectRatio(contentMode: crop ? .fill : .fit)
                } else {
                    Image(systemName: "photo").foregroundStyle(GalleryTheme.secondary)
                }
            }
            .clipped()
        }
    }

    private func commit(_ decision: BestShotDecision) {
        guard decision == selection.decision, decision == review, ready else { return }
        if source.isSample {
            review = nil
            sampleFinished = true
            return
        }
        guard let applyToLibrary else { return }
        let images = previews.compactMapValues { PhotosMedia.preview($0) }
        error = applyToLibrary(decision, images)
        if error == nil { onClose() }
    }
}

struct SampleBurstFrame: View {
    let index: Int

    var body: some View {
        Canvas { context, canvas in
            func point(_ x: Double, _ y: Double) -> CGPoint {
                CGPoint(x: x * canvas.width, y: y * canvas.height)
            }
            func silhouette(_ points: [(Double, Double)], _ fill: Color) {
                guard let first = points.first else { return }
                var path = Path()
                path.move(to: point(first.0, first.1))
                for (x, y) in points.dropFirst() { path.addLine(to: point(x, y)) }
                path.closeSubpath()
                context.fill(path, with: .color(fill))
            }
            let colors = [Color(red: 0.17, green: 0.31, blue: 0.43), Color(red: 0.79, green: 0.47, blue: 0.37)]
            let canvasPath = Path(CGRect(origin: .zero, size: canvas))
            context.fill(canvasPath, with: .linearGradient(Gradient(colors: colors),
                                                          startPoint: .zero, endPoint: point(0, 0.85)))
            let sun = CGRect(x: canvas.width * 0.70, y: canvas.height * 0.26,
                             width: canvas.width * 0.16, height: canvas.width * 0.16)
            context.fill(Path(ellipseIn: sun), with: .color(Color(red: 0.98, green: 0.75, blue: 0.51)))
            silhouette([(0, 0.79), (0.25, 0.49), (0.50, 0.77), (0.66, 0.60), (1, 0.76), (1, 1), (0, 1)],
                       Color(red: 0.27, green: 0.33, blue: 0.42))
            silhouette([(0, 0.8), (0.23, 0.88), (0.62, 0.73), (0.85, 0.85), (1, 0.82), (1, 1), (0, 1)],
                       Color(red: 0.10, green: 0.15, blue: 0.19))
            let birdX = [0.43, 0.56, 0.76][index]
            let birdY = [0.42, 0.38, 0.41][index]
            let wing = [0.02, 0.095, 0.04][index]
            silhouette([(birdX - 0.11, birdY - wing), (birdX - 0.03, birdY - 0.027),
                        (birdX, birdY), (birdX + 0.038, birdY - 0.038), (birdX + 0.12, birdY - wing),
                        (birdX + 0.05, birdY - 0.005), (birdX, birdY + 0.024),
                        (birdX - 0.04, birdY + 0.012)], Color(red: 0.08, green: 0.10, blue: 0.14))
        }
    }
}
