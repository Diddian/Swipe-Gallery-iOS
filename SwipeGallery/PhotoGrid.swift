import Photos
import SwiftUI

struct PhotoGrid: View {
    let library: PHFetchResult<PHAsset>?
    let decisions: [String: ReviewLedger.Action]
    let selection: Set<String>?
    let activate: (PHAsset) -> Void
    let select: (PHAsset) -> Void
    let dragSelection: (GallerySelectionEvent<String>, ObjectIdentifier) -> Void
    @Binding var scrollAnchor: String?
    let motion: Namespace.ID?
    let matchedAssetID: String?
    // Comparison is an ordered, tap-only selection; never enter bulk drag mode.
    var allowsDragSelection = true
    var comparisonSelection: [String]? = nil

    var body: some View {
        let items = library.map { source in
            GalleryMediaItems(count: source.count, sourceID: ObjectIdentifier(source), element: { .library(source.object(at: $0)) })
        }
        GalleryMediaGrid(items: items, decisions: decisions, selection: selection,
            activate: { if let asset = $0.libraryAsset { activate(asset) } },
            select: { if let asset = $0.libraryAsset { select(asset) } },
            dragSelection: dragSelection, scrollAnchor: $scrollAnchor, motion: motion,
            matchedAssetID: matchedAssetID, allowsDragSelection: allowsDragSelection, comparisonSelection: comparisonSelection)
    }
}

/// Lazy indexed source, not a materialized photo library.
struct GalleryMediaItems: RandomAccessCollection {
    let count: Int
    let sourceID: ObjectIdentifier
    let element: (Int) -> GalleryMediaSource
    var startIndex: Int { 0 }
    var endIndex: Int { count }
    subscript(index: Int) -> GalleryMediaSource { element(index) }
}

struct GalleryMediaGrid: View {
    let items: GalleryMediaItems?
    let decisions: [String: ReviewLedger.Action]
    let selection: Set<String>?
    let activate: (GalleryMediaSource) -> Void
    let select: (GalleryMediaSource) -> Void
    let dragSelection: (GallerySelectionEvent<String>, ObjectIdentifier) -> Void
    @Binding var scrollAnchor: String?
    let motion: Namespace.ID?
    let matchedAssetID: String?
    var allowsDragSelection = true
    var comparisonSelection: [String]? = nil
    @Environment(\.isEnabled) private var isEnabled
    private let columns = Array(repeating: GridItem(.flexible(minimum: 1), spacing: 0), count: GalleryDragGrid.columnCount)

    var body: some View {
        if let items, items.count > 0 {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 0) {
                    ForEach(items, id: \.localIdentifier) { asset in
                        cell(asset)
                    }
                }
                .scrollTargetLayout()
                .background {
                    GallerySelectionPan(sourceID: items.sourceID, itemCount: items.count,
                                        selection: selection, enabled: selection != nil && isEnabled && allowsDragSelection) { event in
                        dragSelection(event.map { items[$0].localIdentifier }, items.sourceID)
                    }
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                }
            }
            .scrollPosition(id: $scrollAnchor)
            .accessibilityIdentifier("photo-grid")
        } else {
            ContentUnavailableView("No photos or videos", systemImage: "photo.on.rectangle")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func cell(_ asset: GalleryMediaSource) -> some View {
        let id = asset.localIdentifier
        let decision = decisions[id]
        let selected = selection?.contains(id) == true
        let video = asset.mediaType == .video
        let comparisonIndex = comparisonSelection?.firstIndex(of: id)
        let comparisonUnavailable = comparisonSelection != nil && asset.mediaType != .image

        return ZStack {
            GridMediaThumbnail(asset: asset)
                .galleryMediaMotion(id: id, in: matchedAssetID == id ? motion : nil)
        }
            .aspectRatio(1, contentMode: .fit)
            .overlay(alignment: .topLeading) {
                if selection != nil, decision == .queued || decision == .kept {
                    badge(decision == .queued ? "trash" : "checkmark")
                        .padding(4)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if video {
                    Text(Duration.seconds(asset.duration).formatted(.time(pattern: .minuteSecond)))
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.trailing, 6)
                        .padding(.bottom, 5)
                        .background(alignment: .bottomTrailing) {
                            LinearGradient(colors: [.clear, .black.opacity(0.72)], startPoint: .topLeading, endPoint: .bottomTrailing)
                                .frame(width: 61, height: 28)
                                .accessibilityHidden(true)
                        }
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .topTrailing) {
                if let comparisonIndex {
                    Text(comparisonIndex == 0 ? "A" : "B")
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.white)
                        .padding(7)
                        .background(GalleryTheme.mediaPlate.opacity(0.9), in: Circle())
                        .padding(4)
                        .allowsHitTesting(false)
                } else if selection != nil && !comparisonUnavailable {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(selected ? GalleryTheme.keep : .white)
                        .padding(3)
                        .background(GalleryTheme.mediaPlate.opacity(0.8), in: Circle())
                        .padding(4)
                        .allowsHitTesting(false)
                }
            }
            .opacity(comparisonUnavailable ? 0.45 : 1)
            .clipped()
            .contentShape(Rectangle())
            .gesture(LongPressGesture(minimumDuration: 0.4).exclusively(before: TapGesture()).onEnded { result in
                guard !comparisonUnavailable else { return }
                switch result {
                case .first: select(asset)
                case .second: activate(asset)
                }
            })
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            .accessibilityLabel("\(video ? "Video" : "Photo"), \(asset.creationLabel)")
            .accessibilityValue(comparisonSelection != nil ? (comparisonIndex.map { $0 == 0 ? "Photo A" : "Photo B" } ?? (comparisonUnavailable ? "Unavailable for photo comparison" : "Not selected")) : (selection == nil ? "" : (decision?.label ?? "")))
            .accessibilityIdentifier("grid-item")
            .accessibilityAction { if !comparisonUnavailable { activate(asset) } }
            .accessibilityAction(named: Text("Toggle selection")) { if !comparisonUnavailable { select(asset) } }
            .disabled(comparisonUnavailable)
    }

    private func badge(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.caption2.weight(.semibold))
            .frame(width: 21, height: 21)
            .background(GalleryTheme.mediaPlate.opacity(0.8), in: Circle())
    }
}


private struct GridMediaThumbnail: View {
    let asset: GalleryMediaSource
    @State private var image: UIImage?
    var body: some View {
        Group {
            if let original = asset.libraryAsset {
                AssetThumbnail(asset: original, edge: 320, download: true)
            } else {
                Color.clear.overlay {
                    if let image { Image(uiImage: image).resizable().scaledToFill() }
                    else { Color.gray }
                }.clipped()
                .task(id: asset.fingerprint) { image = await asset.image(edge: 320, download: false) }
            }
        }.accessibilityHidden(true)
    }
}
