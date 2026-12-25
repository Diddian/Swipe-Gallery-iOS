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

    @Environment(\.isEnabled) private var isEnabled
    private let columns = Array(repeating: GridItem(.flexible(minimum: 1), spacing: 0), count: GalleryDragGrid.columnCount)

    var body: some View {
        if let library, library.count > 0 {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 0) {
                    ForEach(LibraryAssets(items: library), id: \.localIdentifier) { asset in
                        cell(asset)
                    }
                }
                .scrollTargetLayout()
                .background {
                    GallerySelectionPan(sourceID: ObjectIdentifier(library), itemCount: library.count,
                                        selection: selection, enabled: selection != nil && isEnabled && allowsDragSelection) { event in
                        dragSelection(event.map { library.object(at: $0).localIdentifier }, ObjectIdentifier(library))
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

    private func cell(_ asset: PHAsset) -> some View {
        let id = asset.localIdentifier
        let decision = decisions[id]
        let selected = selection?.contains(id) == true
        let video = asset.mediaType == .video
        let comparisonIndex = comparisonSelection?.firstIndex(of: id)
        let comparisonUnavailable = comparisonSelection != nil && asset.mediaType != .image

        return ZStack {
            AssetThumbnail(asset: asset, edge: 320, download: true)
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

private struct LibraryAssets: RandomAccessCollection {
    let items: PHFetchResult<PHAsset>
    var startIndex: Int { 0 }
    var endIndex: Int { items.count }
    subscript(index: Int) -> PHAsset { items.object(at: index) }
}
