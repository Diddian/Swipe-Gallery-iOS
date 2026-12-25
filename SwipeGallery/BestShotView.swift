import Photos
import SwiftUI

enum BestShotSource: Identifiable {
    case library([PHAsset])
    case demo([DemoMedia])

    var ids: [String] {
        switch self {
        case .library(let assets): assets.map(\.localIdentifier)
        case .demo(let items): items.map(\.id)
        }
    }

    var id: String {
        switch self {
        case .library(let assets): assets.map(\.fingerprint).joined(separator: "|")
        case .demo(let items): items.map(\.fingerprint).joined(separator: "|")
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
    @State private var error: String?

    init?(source: BestShotSource, onClose: @escaping () -> Void, applyToLibrary: ((BestShotDecision, [String: Data]) -> String?)? = nil) {
        guard let selection = BestShotSelection(ids: source.ids) else { return nil }
        self.source = source
        self.onClose = onClose
        self.applyToLibrary = applyToLibrary
        _selection = State(initialValue: selection)
        if case .demo(let items) = source { _previews = State(initialValue: Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0.image) })) }
    }

    private func plan(loaded: Set<String>) -> BestShotPreviewPlan {
        BestShotPreviewPlan(ids: selection.ids, loaded: loaded)
    }
    private var missingCount: Int { plan(loaded: Set(previews.keys)).missing.count }
    private var ready: Bool { plan(loaded: Set(previews.keys)).missing.isEmpty }
    private var canChoose: Bool { previews[selection.currentID] != nil }

    var body: some View {
        Group {
            if let review { reviewGroup(review) }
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
                Text("Nothing is deleted.")
                    .font(.footnote).foregroundStyle(GalleryTheme.secondary)
                if let error { Text(error).font(.footnote).accessibilityAddTraits(.updatesFrequently) }
            }
            .padding(16)
        }
            ReviewDock {
                GallerySlidingActions(items: [
                    .init(symbol: "xmark", title: "Cancel", identifier: "best-shot-close", style: .delete, action: onClose),
                    .init(symbol: "chevron.left", title: "Back", identifier: "best-shot-back", action: back), .space,
                    .init(symbol: "checkmark", title: "Queue others", identifier: "best-shot-confirm", style: .keep) { commit(decision) }
                ], context: "best-shot-confirm-\(decision.keeperID)-\(decision.queueIDs.joined(separator: "|"))")
            }
        }
    }

    private func back() {
        review = nil
        error = nil
    }

    @ViewBuilder private func picture(_ id: String, crop: Bool) -> some View {
        Color.clear.overlay {
            if let image = previews[id] {
                Image(uiImage: image).resizable().aspectRatio(contentMode: crop ? .fill : .fit)
            } else {
                Image(systemName: "photo").foregroundStyle(GalleryTheme.secondary)
            }
        }
        .clipped()
    }

    private func commit(_ decision: BestShotDecision) {
        guard decision == selection.decision, decision == review, ready else { return }
        guard let applyToLibrary else { return }
        let images: [String: Data]
        if case .demo = source { images = [:] } else { images = previews.compactMapValues { PhotosMedia.preview($0) } }
        error = applyToLibrary(decision, images)
        if error == nil { onClose() }
    }
}
