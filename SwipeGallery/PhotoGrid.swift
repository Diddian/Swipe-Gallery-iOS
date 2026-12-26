import Photos
import SwiftUI

/// The grid presents only caller-owned actions; the Library and Demo each keep
/// their existing decision and rating owners, including all mutation guards.
enum GalleryLibraryContextAction {
    case item(GalleryActionItem)
    case menu(title: LocalizedStringKey, symbol: String, items: [GalleryActionItem])
}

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
    var jumpToLatest: UUID? = nil
    var onScrollOffset: ((CGFloat) -> Void)? = nil
    var onVisibleDateRange: ((String) -> Void)? = nil
    var contextActions: ((GalleryMediaSource) -> [GalleryLibraryContextAction])? = nil
    var backgroundLibrary = false
    var trackedTileID: String? = nil
    var onTrackedTileFrame: ((String, CGRect) -> Void)? = nil
    var onTileActivation: ((String, CGRect) -> Void)? = nil
    var automaticDensity = false

    var body: some View {
        let items = library.map { source in
            GalleryMediaItems(count: source.count, sourceID: ObjectIdentifier(source),
                element: { .library(source.object(at: GalleryGridChronology.sourceIndex(displayIndex: $0, count: source.count))) },
                creationDate: { source.object(at: GalleryGridChronology.sourceIndex(displayIndex: $0, count: source.count)).creationDate })
        }
        GalleryMediaGrid(items: items, decisions: decisions, selection: selection,
            activate: { if let asset = $0.libraryAsset { activate(asset) } },
            select: { if let asset = $0.libraryAsset { select(asset) } },
            dragSelection: dragSelection, scrollAnchor: $scrollAnchor, motion: motion,
            matchedAssetID: matchedAssetID, allowsDragSelection: allowsDragSelection, comparisonSelection: comparisonSelection, jumpToLatest: jumpToLatest,
            onScrollOffset: onScrollOffset, onVisibleDateRange: onVisibleDateRange, contextActions: contextActions,
            backgroundLibrary: backgroundLibrary, trackedTileID: trackedTileID, onTrackedTileFrame: onTrackedTileFrame, onTileActivation: onTileActivation,
            automaticDensity: automaticDensity)
    }
}

/// Lazy indexed source, not a materialized photo library.
struct GalleryMediaItems: RandomAccessCollection {
    let count: Int
    let sourceID: ObjectIdentifier
    let element: (Int) -> GalleryMediaSource
    var creationDate: ((Int) -> Date?)? = nil
    var startIndex: Int { 0 }
    var endIndex: Int { count }
    subscript(index: Int) -> GalleryMediaSource { element(index) }

    func dateBand(at index: Int) -> String? {
        guard let creationDate else { return nil }
        let date = creationDate(index)
        if index > 0 {
            let previous = creationDate(index - 1)
            if let date, let previous, Calendar.current.isDate(date, inSameDayAs: previous) { return nil }
            if date == nil && previous == nil { return nil }
        }
        return date?.formatted(date: .abbreviated, time: .omitted) ?? String(localized: "Date unknown")
    }
}

/// Identifiers remain the asset identifiers, not display indices, across
/// chronological projection, density changes and external library refresh.
private struct GalleryGridEntries: RandomAccessCollection {
    struct Entry: Identifiable {
        let index: Int
        let asset: GalleryMediaSource
        var id: String { asset.localIdentifier }
    }
    let items: GalleryMediaItems
    var startIndex: Int { 0 }
    var endIndex: Int { items.count }
    subscript(index: Int) -> Entry { .init(index: index, asset: items[index]) }
}

/// Measurement is intentionally not published: scrolling should not cause the
/// whole lazy grid to re-evaluate merely to retain a pinch origin.
private final class GalleryScrollMeasurement: ObservableObject {
    var offset: CGFloat = 0
    var lastDateRange = ""
}

private struct GalleryScrollOffsetKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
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
    var jumpToLatest: UUID? = nil
    var onScrollOffset: ((CGFloat) -> Void)? = nil
    var onVisibleDateRange: ((String) -> Void)? = nil
    var contextActions: ((GalleryMediaSource) -> [GalleryLibraryContextAction])? = nil
    var backgroundLibrary = false
    var trackedTileID: String? = nil
    var onTrackedTileFrame: ((String, CGRect) -> Void)? = nil
    var onTileActivation: ((String, CGRect) -> Void)? = nil
    var automaticDensity = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var columnCount = 5
    @State private var pinchOrigin: Int?
    @State private var pinchAnchor: String?
    @State private var pinchUnitAnchor = UnitPoint.top
    @State private var densityTicket = UUID()
    @GestureState private var pinching = false
    @State private var viewportSize = CGSize.zero
    @StateObject private var measurement = GalleryScrollMeasurement()
    @StateObject private var tileFrames = GalleryTileFrameCache()
    @Namespace private var scrollSpace
    private var presentedColumns: Int {
        GalleryGridChronology.presentationColumns(preferred: columnCount,
            selectedCount: automaticDensity ? (items?.count ?? 0) : nil)
    }
    private var columns: [GridItem] { Array(repeating: GridItem(.flexible(minimum: 1), spacing: 0), count: presentedColumns) }

    var body: some View {
        if let items, items.count > 0 {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 0) {
                        ForEach(GalleryGridEntries(items: items)) { entry in
                            cell(entry.asset, dateBand: items.dateBand(at: entry.index))
                        }
                    }
                    .scrollTargetLayout()
                    .background {
                        GallerySelectionPan(sourceID: items.sourceID, itemCount: items.count, columns: presentedColumns,
                                            selection: selection, enabled: selection != nil && isEnabled && allowsDragSelection && !pinching) { event in
                            dragSelection(event.map { items[$0].localIdentifier }, items.sourceID)
                        }
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }
                    .background {
                        GeometryReader { geometry in
                            Color.clear.preference(key: GalleryScrollOffsetKey.self,
                                value: -geometry.frame(in: .named(scrollSpace)).minY)
                        }.allowsHitTesting(false).accessibilityHidden(true)
                    }
                }
                .coordinateSpace(name: scrollSpace)
                .defaultScrollAnchor(automaticDensity ? .top : .bottom)
                .scrollPosition(id: $scrollAnchor)
                .onGeometryChange(for: CGSize.self) { $0.size } action: { size in
                    viewportSize = size
                    publishDateRange(items)
                }
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                    tileFrames.viewport = frame
                    if let id = trackedTileID { onTrackedTileFrame?(id, tileFrames.frame(id) ?? .zero) }
                }
                .onPreferenceChange(GalleryScrollOffsetKey.self) { offset in
                    measurement.offset = offset
                    onScrollOffset?(offset)
                    publishDateRange(items)
                }
                .simultaneousGesture(densityGesture(items, proxy: proxy))
                .onChange(of: automaticDensity) { _, _ in
                    // A suspended pinch must not later reposition the restored full library.
                    densityTicket = UUID(); pinchOrigin = nil; pinchAnchor = nil
                    measurement.lastDateRange = ""; publishDateRange(items)
                }
                .onChange(of: pinching) { _, active in
                    if !active { pinchOrigin = nil; pinchAnchor = nil }
                }
                .onChange(of: items.sourceID) { _, _ in
                    densityTicket = UUID(); pinchOrigin = nil; pinchAnchor = nil
                    measurement.lastDateRange = ""; publishDateRange(items)
                }
                .onChange(of: jumpToLatest) { _, token in
                    guard token != nil, let latest = items.last?.localIdentifier else { return }
                    densityTicket = UUID()
                    scrollAnchor = latest
                    withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) { proxy.scrollTo(latest, anchor: .bottom) }
                }
                .accessibilityIdentifier(backgroundLibrary ? "library-backdrop" : "photo-grid")
                .accessibilityValue("\(presentedColumns) columns")
                .accessibilityActions {
                    if !backgroundLibrary && !automaticDensity {
                        Button("Larger photos") { changeDensity(max(1, columnCount - 1), anchor: scrollAnchor, proxy: proxy) }
                        Button("Smaller photos") { changeDensity(min(5, columnCount + 1), anchor: scrollAnchor, proxy: proxy) }
                    }
                }
                .accessibilityHidden(backgroundLibrary)
                .allowsHitTesting(!backgroundLibrary)
            }
        } else {
            ContentUnavailableView("No photos or videos", systemImage: "photo.on.rectangle")
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func publishDateRange(_ items: GalleryMediaItems) {
        guard let callback = onVisibleDateRange, let date = items.creationDate,
              let range = GalleryGridChronology.visibleIndices(offset: measurement.offset, viewport: viewportSize,
                  columns: presentedColumns, count: items.count) else { return }
        let first = date(range.lowerBound)?.formatted(date: .abbreviated, time: .omitted)
        let last = date(range.upperBound)?.formatted(date: .abbreviated, time: .omitted)
        let label: String
        switch (first, last) {
        case let (a?, b?) where a != b: label = a + " – " + b
        case let (a?, _): label = a
        case let (_, b?): label = b
        default: label = String(localized: "Date unknown")
        }
        if label != measurement.lastDateRange { measurement.lastDateRange = label; callback(label) }
    }

    private func densityGesture(_ items: GalleryMediaItems, proxy: ScrollViewProxy) -> some Gesture {
        MagnifyGesture(minimumScaleDelta: 0.02)
            .updating($pinching) { _, state, _ in state = true }
            .onChanged { sample in
                guard isEnabled, !automaticDensity else { return }
                if pinchOrigin == nil {
                    pinchOrigin = columnCount
                    let origin = sample.startAnchor
                    let focused = GalleryGridChronology.focusedIndex(anchor: CGPoint(x: origin.x, y: origin.y),
                        offset: measurement.offset, viewport: viewportSize, columns: columnCount, count: items.count)
                    pinchAnchor = focused.map { items[$0].localIdentifier } ?? scrollAnchor ?? items.last?.localIdentifier
                    pinchUnitAnchor = focused == nil ? .top : UnitPoint(x: 0.5, y: min(1, max(0, origin.y)))
                }
                let next = GalleryGridChronology.columns(from: pinchOrigin ?? columnCount, magnification: sample.magnification)
                changeDensity(next, anchor: pinchAnchor, focus: pinchUnitAnchor, proxy: proxy)
            }
            .onEnded { _ in pinchOrigin = nil; pinchAnchor = nil }
    }

    private func changeDensity(_ next: Int, anchor: String?, focus: UnitPoint = .top, proxy: ScrollViewProxy) {
        guard !automaticDensity, next != columnCount else { return }
        let ticket = UUID(); densityTicket = ticket
        let animation: Animation? = reduceMotion ? nil : .interactiveSpring(response: 0.24, dampingFraction: 0.88)
        withAnimation(animation) { columnCount = next }
        // Discrete identity-preserving layout steps, not an expensive
        // continuous grid resize.
        // Selection is retained by IDs; in-flight rectangles are cancelled by
        // the native geometry owner when the column count changes.
        guard let anchor else { return }
        scrollAnchor = anchor
        Task { @MainActor in
            await Task.yield()
            guard densityTicket == ticket else { return }
            scrollAnchor = anchor
            withAnimation(animation) { proxy.scrollTo(anchor, anchor: focus) }
        }
    }

    private func activateTile(_ asset: GalleryMediaSource) {
        if selection == nil, comparisonSelection == nil, let frame = tileFrames.frame(asset.localIdentifier) {
            onTileActivation?(asset.localIdentifier, frame)
        }
        activate(asset)
    }

    private func cell(_ asset: GalleryMediaSource, dateBand: String?) -> some View {
        let id = asset.localIdentifier
        let decision = decisions[id]
        let selected = selection?.contains(id) == true
        let video = asset.mediaType == .video
        let comparisonIndex = comparisonSelection?.firstIndex(of: id)
        let comparisonUnavailable = comparisonSelection != nil && asset.mediaType != .image
        let bulkSelecting = selection != nil && comparisonSelection == nil

        let tile = ZStack {
            GridMediaThumbnail(asset: asset, download: !backgroundLibrary)
                .galleryMediaMotion(id: id, in: matchedAssetID == id ? motion : nil)
                .overlay {
                    if bulkSelecting && selected { Color.black.opacity(0.13).allowsHitTesting(false) }
                }
        }
            .aspectRatio(1, contentMode: .fit)
            .overlay(alignment: .topLeading) {
                if selection == nil, comparisonSelection == nil, decision == .queued || decision == .kept {
                    badge(decision == .queued ? "trash" : "checkmark")
                        .padding(4)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: video ? .topLeading : .bottomLeading) {
                if let dateBand {
                    Text(dateBand).font(.caption2.weight(.semibold))
                        .lineLimit(1).minimumScaleFactor(0.65)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 4).padding(.vertical, 3)
                        .background(.black.opacity(0.78), in: Capsule())
                        .padding(3)
                        .padding(.top, video && selection == nil && comparisonSelection == nil && (decision == .queued || decision == .kept) ? 24 : 0)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .overlay(alignment: bulkSelecting ? .bottomLeading : .bottomTrailing) {
                if video {
                    Text(Duration.seconds(asset.duration).formatted(.time(pattern: .minuteSecond)))
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(bulkSelecting ? .leading : .trailing, 6)
                        .padding(.bottom, 5)
                        .background(alignment: bulkSelecting ? .bottomLeading : .bottomTrailing) {
                            LinearGradient(colors: [.clear, .black.opacity(0.72)], startPoint: bulkSelecting ? .topTrailing : .topLeading, endPoint: bulkSelecting ? .bottomLeading : .bottomTrailing)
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
                } else if comparisonSelection != nil && selection != nil && !comparisonUnavailable {
                    Image(systemName: "circle")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(3)
                        .background(GalleryTheme.mediaPlate.opacity(0.8), in: Circle())
                        .padding(4)
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if bulkSelecting && selected {
                    Image(systemName: "checkmark")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: 17, height: 17)
                        .background(Color.blue, in: Circle())
                        .padding(4)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .opacity(comparisonUnavailable ? 0.45 : 1)
            .clipped()
            .contentShape(Rectangle())
        return cellInteraction(tile, asset: asset, comparisonUnavailable: comparisonUnavailable)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
                tileFrames.record(id, frame: frame)
                if trackedTileID == id { onTrackedTileFrame?(id, tileFrames.isVisible(frame) ? frame : .zero) }
            }
            .onChange(of: trackedTileID, initial: true) { _, target in
                if target == id { onTrackedTileFrame?(id, tileFrames.frame(id) ?? .zero) }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
            .accessibilityLabel("\(video ? "Video" : "Photo"), \(asset.creationLabel)")
            .accessibilityValue(comparisonSelection != nil ? (comparisonIndex.map { $0 == 0 ? "Photo A" : "Photo B" } ?? (comparisonUnavailable ? "Unavailable for photo comparison" : "Not selected")) : (selection == nil ? "" : (decision?.label ?? "")))
            .accessibilityIdentifier(backgroundLibrary ? "" : "grid-item")
            .accessibilityAction { if !backgroundLibrary && !comparisonUnavailable { activateTile(asset) } }
            .accessibilityAction(named: Text("Toggle selection")) { if !backgroundLibrary && !comparisonUnavailable { select(asset) } }
            .accessibilityHidden(backgroundLibrary)
            .disabled(comparisonUnavailable || backgroundLibrary)
    }

    @ViewBuilder private func cellInteraction<Content: View>(_ content: Content, asset: GalleryMediaSource, comparisonUnavailable: Bool) -> some View {
        if backgroundLibrary {
            content.allowsHitTesting(false)
        } else if selection == nil && comparisonSelection == nil {
            // Normal Library holds belong exclusively to the native menu. Do not
            // start Select mode or stack a second competing long-press gesture.
            if let contextActions, isEnabled, !pinching {
                content.onTapGesture { activateTile(asset) }
                    .contextMenu(menuItems: {
                        let actions = contextActions(asset)
                        ForEach(actions.indices, id: \.self) { index in
                            switch actions[index] {
                            case .item(let item): contextButton(item)
                            case .menu(let title, let symbol, let items):
                                Menu {
                                    ForEach(items.indices, id: \.self) { contextButton(items[$0]) }
                                } label: { Label(title, systemImage: symbol) }
                            }
                        }
                    }, preview: { GalleryLibraryContextPreview(asset: asset) })
            } else {
                content.onTapGesture { if isEnabled && !pinching { activateTile(asset) } }
            }
        } else {
            content.gesture(LongPressGesture(minimumDuration: 0.4).exclusively(before: TapGesture()).onEnded { result in
                guard isEnabled, !pinching, !comparisonUnavailable else { return }
                switch result {
                case .first: select(asset)
                case .second: activateTile(asset)
                }
            })
        }
    }

    private func contextButton(_ item: GalleryActionItem) -> some View {
        Button(role: item.identifier == "library-context-queue" ? .destructive : nil, action: item.action) { Label(item.title, systemImage: item.symbol) }
            .accessibilityIdentifier(item.identifier)
            .disabled(!item.enabled)
    }

    private func badge(_ symbol: String) -> some View {
        Image(systemName: symbol)
            .font(.caption2.weight(.semibold))
            .frame(width: 21, height: 21)
            .background(GalleryTheme.mediaPlate.opacity(0.8), in: Circle())
    }
}


/// Native preview asks only for on-device pixels. iCloud-only items still
/// open with a truthful placeholder; a menu never changes Photos permissions.
private struct GalleryLibraryContextPreview: View {
    let asset: GalleryMediaSource
    @State private var image: UIImage?
    private var size: CGSize {
        let aspect = CGFloat(max(1, asset.pixelWidth)) / CGFloat(max(1, asset.pixelHeight))
        return CGSize(width: min(310, 350 * aspect), height: min(350, 310 / aspect))
    }
    var body: some View {
        ZStack {
            Color.black
            if let image { Image(uiImage: image).resizable().scaledToFit() }
            else { Image(systemName: asset.mediaType == .video ? "video" : "photo").font(.title).foregroundStyle(.secondary) }
        }
        .frame(width: max(80, size.width), height: max(80, size.height))
        .clipped()
        .task(id: asset.fingerprint) { image = await asset.image(edge: 900, download: false) }
    }
}

private struct GridMediaThumbnail: View {
    let asset: GalleryMediaSource
    var download = true
    @State private var image: UIImage?
    var body: some View {
        Group {
            if let original = asset.libraryAsset {
                AssetThumbnail(asset: original, edge: 320, download: download)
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

/// Nonpublished and bounded: visible lazy cells update geometry, not the app
/// state graph. The selected tile alone publishes a transition destination.
private final class GalleryTileFrameCache: ObservableObject {
    private var frames: [String: CGRect] = [:]
    private var order: [String] = []
    var viewport: CGRect = .zero
    func isVisible(_ frame: CGRect) -> Bool { !viewport.isEmpty && viewport.intersection(frame).width >= frame.width * 0.6 && viewport.intersection(frame).height >= frame.height * 0.6 }
    func frame(_ id: String) -> CGRect? {
        guard let frame = frames[id], isVisible(frame) else { return nil }
        return frame
    }
    func record(_ id: String, frame: CGRect) {
        guard !frame.isEmpty, frame.origin.x.isFinite, frame.origin.y.isFinite else { return }
        if frames[id] == nil {
            order.append(id)
            if order.count > 96 { frames.removeValue(forKey: order.removeFirst()) }
        }
        frames[id] = frame
    }
}
