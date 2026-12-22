import Photos
import SwiftUI

struct PhotoGrid: View {
    let library: PHFetchResult<PHAsset>?
    let decisions: [String: ReviewLedger.Action]
    let selection: Set<String>?
    let activate: (PHAsset) -> Void
    let select: (PHAsset) -> Void
    @Binding var scrollAnchor: String?
    let motion: Namespace.ID?
    let matchedAssetID: String?

    private let columns = Array(repeating: GridItem(.flexible(minimum: 1), spacing: 8), count: 3)

    var body: some View {
        if let library, library.count > 0 {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(LibraryAssets(items: library), id: \.localIdentifier) { asset in
                        cell(asset)
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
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

        return ZStack {
            AssetThumbnail(asset: asset, edge: 320, download: true)
                .galleryMediaMotion(id: id, in: matchedAssetID == id ? motion : nil)
        }
            .aspectRatio(1, contentMode: .fit)
            .overlay(alignment: .topLeading) {
                if selection != nil, decision == .queued || decision == .kept {
                    badge(decision == .queued ? "trash" : "checkmark")
                        .padding(4)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if video {
                    Text(Duration.seconds(asset.duration).formatted(.time(pattern: .minuteSecond)))
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .padding(.horizontal, 4)
                        .padding(.vertical, 3)
                        .galleryPlate(in: RoundedRectangle(cornerRadius: 4), fill: GalleryTheme.mediaPlate)
                        .padding(4)
                }
            }
            .overlay(alignment: .topTrailing) {
                if selection != nil {
                    Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(selected ? GalleryTheme.keep : .white)
                        .padding(3)
                        .galleryPlate(in: Circle(), fill: GalleryTheme.mediaPlate)
                        .padding(4)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 5))
            .padding(5)
            .background(GalleryTheme.surface, in: RoundedRectangle(cornerRadius: 9))
            .overlay {
                RoundedRectangle(cornerRadius: 9)
                    .strokeBorder(selected ? GalleryTheme.keep : GalleryTheme.hairline,
                                  lineWidth: selected ? 2 : 1)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .contentShape(Rectangle())
            .gesture(LongPressGesture(minimumDuration: 0.4).exclusively(before: TapGesture()).onEnded { result in
                switch result {
                case .first: select(asset)
                case .second: activate(asset)
                }
            })
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            .accessibilityLabel("\(video ? "Video" : "Photo"), \(asset.creationLabel)")
            .accessibilityValue(selection == nil ? "" : (decision?.label ?? ""))
            .accessibilityIdentifier("grid-item")
            .accessibilityAction { activate(asset) }
            .accessibilityAction(named: Text("Toggle selection")) { select(asset) }
    }

    private func badge(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.caption2.weight(.semibold))
            .frame(width: 21, height: 21)
            .galleryPlate(in: Circle(), fill: GalleryTheme.mediaPlate)
    }
}

private struct LibraryAssets: RandomAccessCollection {
    let items: PHFetchResult<PHAsset>
    var startIndex: Int { 0 }
    var endIndex: Int { items.count }
    subscript(index: Int) -> PHAsset { items.object(at: index) }
}
