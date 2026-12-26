import SwiftUI
import UIKit

struct GalleryToast: View {
    let title: LocalizedStringKey
    let icon: String
    let ringExpanded: Bool
    let showRing: Bool

    var body: some View {
        HStack(spacing: 11) {
            Image(systemName: icon)
                .font(.body.weight(.heavy))
                .foregroundStyle(GalleryTheme.canvas)
                .frame(width: 35, height: 35)
                .background(GalleryTheme.keep, in: Circle())
                .overlay {
                    if showRing {
                        Circle().strokeBorder(GalleryTheme.keep, lineWidth: 2)
                            .scaleEffect(ringExpanded ? 1.65 : 0.85)
                            .opacity(ringExpanded ? 0 : 0.8)
                    }
                }
                .accessibilityHidden(true)
            Text(title).font(.headline).foregroundStyle(GalleryTheme.ink)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .galleryPlate(in: Capsule(), fill: GalleryTheme.surface)
    }
}

extension View {
    func queueClearFeedback(_ receipt: QueueDeletionReceipt?, active: Bool = true) -> some View {
        modifier(QueueClearFeedback(receipt: receipt, active: active))
    }
}

private struct QueueClearFeedback: ViewModifier {
    let receipt: QueueDeletionReceipt?
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var visible: QueueDeletionReceipt?
    @State private var expanded = false

    func body(content: Content) -> some View {
        content.overlay(alignment: .top) {
            if let visible {
                GalleryToast(title: "Queue cleared", icon: "checkmark", ringExpanded: expanded, showRing: !reduceMotion)
                .padding(.top, 8)
                .accessibilityLabel("Queue cleared, \(visible.count) items moved to Recently Deleted")
                .accessibilityIdentifier("queue-cleared-feedback")
                .allowsHitTesting(false)
                .transition(reduceMotion ? .identity : .scale(scale: 0.94, anchor: .top).combined(with: .opacity))
                .task(id: visible.id) {
                    if !reduceMotion {
                        withAnimation(.easeOut(duration: 0.55)) { expanded = true }
                    }
                    try? await Task.sleep(for: .seconds(2.2))
                    guard !Task.isCancelled else { return }
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { self.visible = nil }
                }
            }
        }
        .onChange(of: receipt) { _, value in
            guard active, let value else { return }
            expanded = false
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { visible = value }
            UIAccessibility.post(notification: .announcement, argument: String(localized: "Queue cleared"))
        }
        .onChange(of: active) { _, isActive in
            if !isActive { visible = nil }
        }
    }
}

extension View {
    @ViewBuilder func galleryMediaMotion(id: String, in namespace: Namespace.ID?) -> some View {
        if let namespace { matchedGeometryEffect(id: id, in: namespace, properties: .frame) }
        else { self }
    }

    func confirmQueueDeletion(_ intent: Binding<QueueDeletionIntent?>,
                              confirm: @escaping (Set<String>) async -> Void) -> some View {
        confirmationDialog("Delete reviewed items?", isPresented: Binding(
            get: { intent.wrappedValue != nil },
            set: { if !$0 { intent.wrappedValue = nil } }
        ), titleVisibility: .visible, presenting: intent.wrappedValue) { snapshot in
            Button("Move \(snapshot.ids.count) to Recently Deleted", role: .destructive) {
                Task { await confirm(snapshot.ids) }
            }
            Button("Cancel", role: .cancel) { intent.wrappedValue = nil }
        } message: { snapshot in
            Text("Only the \(snapshot.ids.count) queued items will be moved. Kept items stay in Photos.")
        }
    }
}

/// Shared dimensions for navigation, review, comparison and compact header pills.
enum GalleryDockMetrics {
    static let itemHeight: CGFloat = 50
    static let navigationPadding: CGFloat = 3
    /// Photos bottom anchors share the same 61-point exterior diameter.
    static let bottomAnchorDiameter: CGFloat = 61
    static let bottomItemHeight = bottomAnchorDiameter - 2 * navigationPadding
    // Measured native Photos reference (430pt-wide iPhone): the leading
    // route capsule is 187pt wide, both outer anchors sit 20pt from edges.
    static let bottomHorizontalInset: CGFloat = 20
    static let bottomControlSpacing: CGFloat = 12
    static let compactRouteItemWidth: CGFloat = 90.5
    static let bottomPhysicalInset: CGFloat = 20

    /// A root-captured system inset is the sole vertical placement authority.
    /// 34pt safe area -> -14pt layout padding -> 20pt physical bottom.
    /// No inset yet means keep the safe-area default rather than guessing.
    static func bottomPadding(safeArea: CGFloat?) -> CGFloat {
        guard let safeArea, safeArea.isFinite else { return 0 }
        return bottomPhysicalInset - max(0, safeArea)
    }
}

/// The chrome is one material. Buttons are content, never separate glass tiles.
struct GalleryControlGroup<Content: View>: View {
    var fullHeight = false
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(spacing: 0, content: content)
            .padding(.horizontal, GalleryDockMetrics.navigationPadding)
            .padding(.vertical, fullHeight ? 0 : GalleryDockMetrics.navigationPadding)
            .galleryGlass(in: Capsule(), interactive: true)
    }
}

struct GalleryPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.62 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

/// Shared selection and comparison controls for the live and sandbox sources.
struct GalleryHeaderTextButton: View {
    let title: LocalizedStringKey
    var passive = false
    let action: () -> Void
    private var label: some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 18)
            .frame(minHeight: 44)
            .contentShape(Capsule())
    }
    var body: some View {
        if passive {
            label.galleryGlass(in: Capsule(), interactive: false)
                .allowsHitTesting(false).accessibilityHidden(true)
        } else {
            Button(action: action) { label }
                .buttonStyle(GalleryPressStyle())
                .galleryGlass(in: Capsule(), interactive: true)
        }
    }
}

struct GalleryComparisonStartButton: View {
    let enabled: Bool
    let action: () -> Void
    var body: some View {
        GalleryControlGroup(fullHeight: true) {
            Button(action: action) {
                Text("Compare A and B")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: GalleryDockMetrics.bottomAnchorDiameter)
                    .foregroundStyle(.white)
                    .background(Color.accentColor, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(GalleryPressStyle())
            .opacity(enabled ? 1 : 0.38)
            .disabled(!enabled)
            .accessibilityIdentifier("start-fade-comparison")
        }
        .frame(maxWidth: 240)
        .padding(.horizontal, 16)
    }
}

struct ReviewDock<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        GalleryControlGroup { content() }
            .frame(maxWidth: 420)
            .padding(.horizontal, 16)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("review-dock")
    }
}

/// Ordinary Review and Library use the same bottom edge. Existing modes
/// (crop, transform, batch and Best Shot) keep their own action layouts.
/// Width fallback stacks the actions without shrinking any touch target.
struct GalleryReviewShell<Routes: View, Actions: View, Tools: View>: View {
    var showsActions = true
    var bottomSafeArea: CGFloat? = nil
    var passive = false
    @ViewBuilder let routes: () -> Routes
    @ViewBuilder let actions: () -> Actions
    @ViewBuilder let tools: () -> Tools
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if passive {
            shell.allowsHitTesting(false).accessibilityHidden(true)
        } else {
            shell.accessibilityElement(children: .contain)
                .accessibilityIdentifier("gallery-bottom-shell")
        }
    }

    private var shell: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) {
                routeGroup
                Spacer(minLength: GalleryDockMetrics.bottomControlSpacing)
                trailingGroup
            }
            // Only unusual compact widths require a second row. The route
            // and Actions anchors stay at the same leading/trailing edges.
            VStack(spacing: 8) {
                if showsActions { actionGroup.frame(maxWidth: .infinity, alignment: .trailing) }
                HStack(spacing: 0) {
                    routeGroup
                    Spacer(minLength: GalleryDockMetrics.bottomControlSpacing)
                    tools().fixedSize(horizontal: true, vertical: false)
                }
            }
        }
        .padding(.horizontal, GalleryDockMetrics.bottomHorizontalInset)
        .padding(.bottom, GalleryDockMetrics.bottomPadding(safeArea: bottomSafeArea))
        .environment(\.galleryPhotoChrome, true)
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: showsActions)
    }

    private var routeGroup: some View {
        routes().fixedSize(horizontal: true, vertical: false)
    }

    private var trailingGroup: some View {
        HStack(spacing: GalleryDockMetrics.bottomControlSpacing) {
            if showsActions { actionGroup }
            tools().fixedSize(horizontal: true, vertical: false)
        }
    }

    private var actionGroup: some View {
        // A single conditional anchor, not a second glass group or a hidden
        // disabled placeholder. The route and tools stay at opposite edges.
        actions().fixedSize(horizontal: true, vertical: false)
            .transition(reduceMotion ? .identity : .opacity.combined(with: .offset(x: 6)))
    }
}

/// The only ordinary-review decision control in the bottom shell.
/// Its enabled state comes from the same existing Return action owner.
struct GalleryReturnButton: View {
    let item: GalleryActionItem

    var body: some View {
        Button {
            guard item.enabled else { return }
            UISelectionFeedbackGenerator().selectionChanged()
            item.action()
        } label: {
            Image(systemName: item.symbol)
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(Color.white)
                .frame(width: GalleryDockMetrics.bottomAnchorDiameter,
                       height: GalleryDockMetrics.bottomAnchorDiameter)
                .contentShape(Circle())
                .galleryGlass(in: Circle(), interactive: true)
        }
        .buttonStyle(GalleryPressStyle())
        .disabled(!item.enabled)
        .accessibilityLabel(Text(item.accessibilityTitle ?? item.title))
        .accessibilityValue(item.value ?? "")
        .accessibilityHint(item.hint ?? "")
        .accessibilityIdentifier(item.identifier)
    }
}

/// Photos-style title: date is real media metadata, in the user's locale.
/// Missing timestamps are never replaced with an invented creation date.
struct GalleryReviewDateTitle: View {
    let date: Date?
    var fallback: String = "Review"
    var counter: String? = nil
    var counterIdentifier = "review-position"
    var caption: String? = nil
    var remaining: Int? = nil

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: fallback)
                    .font(.largeTitle.weight(.bold)).tracking(-0.55)
                    .accessibilityAddTraits(.isHeader).accessibilityIdentifier("review-title")
                    .lineLimit(1).minimumScaleFactor(0.58)
                if let date {
                    Text(date, format: .dateTime.day().month(.abbreviated).year())
                        .font(.subheadline.weight(.semibold)).foregroundStyle(GalleryTheme.ink)
                        .lineLimit(1).minimumScaleFactor(0.75)
                        .accessibilityIdentifier("review-date")
                }
                if let caption {
                    Text(verbatim: caption).font(.caption.monospacedDigit()).foregroundStyle(GalleryTheme.secondary)
                        .lineLimit(1).minimumScaleFactor(0.7).accessibilityIdentifier("demo-current-name")
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            if let counter {
                VStack(alignment: .trailing, spacing: 2) {
                    Text(verbatim: counter)
                        .font(.largeTitle.weight(.bold).monospacedDigit()).tracking(-0.55)
                        .lineLimit(1).minimumScaleFactor(0.5)
                        .multilineTextAlignment(.trailing)
                        .accessibilityIdentifier(counterIdentifier)
                    if let remaining, remaining >= 0 {
                        Text("\(remaining.formatted()) remaining")
                            .font(.subheadline.weight(.semibold).monospacedDigit())
                            .foregroundStyle(GalleryTheme.ink)
                            .lineLimit(1).minimumScaleFactor(0.65)
                            .accessibilityIdentifier("review-remaining")
                    }
                }
                .layoutPriority(1)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// One contextual navigation row, with the live route as its only selection
/// owner. Preview geometry, touch lifecycle and lens motion stay local.
struct GalleryRouteDock: View {
    let selected: Int
    var compact = false
    var passive = false
    var onReselect: ((Int) -> Void)? = nil
    let onSelect: (Int) -> Void
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.galleryPhotoChrome) private var photoChrome
    @State private var rowSize: CGSize = .zero
    @GestureState private var touch: DragGesture.Value? = nil
    @State private var originSize: CGSize?
    @State private var didMove = false
    @State private var invalidated = false

    private var geometry: GalleryNavigationMotion {
        GalleryNavigationMotion(size: rowSize, count: 2)
    }
    private var sample: GalleryNavigationMotion.Sample? {
        guard isEnabled, !invalidated, scenePhase == .active, let touch else { return nil }
        return geometry.sample(start: touch.startLocation, location: touch.location)
    }
    private var preview: Int { sample?.candidate ?? selected }
    private var lensAnimation: Animation? { reduceMotion ? nil : .spring(duration: 0.28, bounce: 0.18) }

    var body: some View {
        HStack(spacing: 0) {
            item("Review", symbol: "rectangle.stack.fill", identifier: "Back to review", index: 0)
            if compact {
                item("Library", symbol: "square.grid.2x2.fill", identifier: "open-grid", index: 1)
            } else {
                item("Gallery", symbol: "square.grid.2x2.fill", identifier: "open-grid", index: 1)
            }
        }
        .background {
            GeometryReader { measured in
                let visibleGeometry = GalleryNavigationMotion(size: measured.size, count: 2)
                let pressed = sample != nil
                let center = reduceMotion
                    ? visibleGeometry.center(for: preview)
                    : sample?.center ?? visibleGeometry.center(for: selected)
                GalleryNavigationLens(lifted: pressed && !reduceMotion)
                    .frame(width: max(0, visibleGeometry.slotWidth - 2), height: max(0, measured.size.height - 2 - (compact ? 2 * GalleryDockMetrics.navigationPadding : 0)))
                    .scaleEffect(x: pressed && !reduceMotion ? 1.04 : 1,
                                 y: pressed && !reduceMotion ? 1.12 : 1)
                    .position(x: center, y: measured.size.height / 2)
                    .offset(y: pressed && !reduceMotion ? -2 : 0)
                    .animation(lensAnimation, value: pressed)
                    .animation(lensAnimation, value: selected)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .contentShape(Rectangle())
        .onGeometryChange(for: CGSize.self) { $0.size } action: { updated in
            if let originSize, originSize != updated { invalidated = true }
            rowSize = updated
        }
        // Capture at touch-down. Standard Buttons still support VoiceOver,
        // keyboard and pointer activation independently from the drag gesture.
        .highPriorityGesture(navigationTouch, including: isEnabled && !passive && !voiceOver ? .all : .subviews)
        .onChange(of: touch != nil) { _, active in
            if !active { cancelTouchIfNeeded() }
        }
        .onChange(of: isEnabled) { _, enabled in
            if !enabled && originSize != nil { invalidated = true }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active && originSize != nil { invalidated = true }
        }
        .onDisappear { cancelTouchIfNeeded() }
        .padding(.horizontal, GalleryDockMetrics.navigationPadding)
        .padding(.vertical, compact ? 0 : GalleryDockMetrics.navigationPadding)
        .galleryGlass(in: Capsule(), interactive: !passive && !reduceMotion)
    }

    @ViewBuilder private func item(_ title: LocalizedStringKey, symbol: String, identifier: String, index: Int) -> some View {
        if passive {
            itemLabel(title, symbol: symbol, index: index)
                .allowsHitTesting(false).accessibilityHidden(true)
        } else {
            Button { select(index) } label: { itemLabel(title, symbol: symbol, index: index) }
                .buttonStyle(GalleryPressStyle())
                .accessibilityIdentifier(identifier)
                .accessibilityAddTraits(selected == index ? .isSelected : [])
        }
    }

    private func itemLabel(_ title: LocalizedStringKey, symbol: String, index: Int) -> some View {
        VStack(spacing: 3) {
            Image(systemName: symbol).font(.body.weight(.semibold))
                .accessibilityHidden(true)
            Text(title).font(.caption.weight(preview == index ? .semibold : .medium))
                .lineLimit(1).minimumScaleFactor(0.75)
        }
        .foregroundStyle(photoChrome
            ? (preview == index ? Color.white : Color.white.opacity(0.92))
            : (preview == index ? Color(uiColor: .systemBlue) : GalleryTheme.secondary))
        .frame(minWidth: compact ? GalleryDockMetrics.compactRouteItemWidth : 56,
               idealWidth: compact ? GalleryDockMetrics.compactRouteItemWidth : 72,
               maxWidth: compact ? GalleryDockMetrics.compactRouteItemWidth : .infinity,
               minHeight: compact ? GalleryDockMetrics.bottomAnchorDiameter : GalleryDockMetrics.itemHeight)
        .contentShape(Rectangle())
    }

    private var navigationTouch: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .updating($touch) { value, state, transaction in
                transaction.animation = nil
                state = value
            }
            .onChanged { value in
                guard isEnabled, scenePhase == .active else { invalidated = true; return }
                if originSize == nil { originSize = rowSize }
                if !didMove, GalleryNavigationMotion.moved(from: value.startLocation, to: value.location) {
                    didMove = true
                    recordFixtureDrag(.begin)
                }
            }
            .onEnded { value in
                let moved = GalleryNavigationMotion.moved(from: value.startLocation, to: value.location)
                let sameGeometry = originSize == rowSize || (originSize == nil && !moved)
                let destination = isEnabled && !invalidated && scenePhase == .active && sameGeometry
                    ? geometry.release(start: value.startLocation, location: value.location) : nil
                if didMove {
                    recordFixtureDrag(destination == nil ? .cancel : .commit)
                }
                clearTouch()
                if let destination { select(destination, direct: !moved) }
            }
    }

    private enum FixtureDragEvent: String {
        case begin = "navigation.drag.begin"
        case commit = "navigation.drag.commit"
        case cancel = "navigation.drag.cancel"
    }

    private func recordFixtureDrag(_ event: FixtureDragEvent) {
        #if DEBUG && targetEnvironment(simulator)
        guard ProcessInfo.processInfo.environment["SWIPE_GALLERY_TEST_DISPOSABLE_PHOTOS"] == "1" else { return }
        GalleryDiagnostics.record(event.rawValue)
        #endif
    }

    private func select(_ index: Int, direct: Bool = true) {
        guard isEnabled, !passive, scenePhase == .active else { return }
        if index == selected {
            // A stationary tap/accessibility action can scroll or exit an
            // inspected item; sliding within the current route never does.
            if direct { onReselect?(index) }
            return
        }
        UISelectionFeedbackGenerator().selectionChanged()
        onSelect(index)
    }

    private func clearTouch() {
        originSize = nil
        didMove = false
        invalidated = false
    }

    private func cancelTouchIfNeeded() {
        if didMove { recordFixtureDrag(.cancel) }
        clearTouch()
    }
}

/// A momentary action never owns a selected route. The lens previews only;
/// an action is dispatched once, on release inside the same enabled context.
struct GalleryActionItem {
    let symbol: String
    let title: LocalizedStringKey
    let identifier: String
    var style = Style.standard
    var enabled = true
    var accessibilityTitle: LocalizedStringKey? = nil
    var value: String? = nil
    var hint: String? = nil
    var iconOnly = false
    var badge: String? = nil
    var placeholder = false
    var textIcon: String? = nil
    var glyphOnlyTint = false
    var alternateTitle: String? = nil
    var alternateAction: (() -> Void)? = nil
    let action: () -> Void

    enum Style {
        case standard, favourite, delete, keep

        var tint: Color {
            switch self {
            case .standard: GalleryTheme.ink
            case .favourite: GalleryTheme.star
            case .delete: GalleryTheme.delete
            case .keep: GalleryTheme.keep
            }
        }

    }

    static var space: Self { .init(symbol: "circle", title: "", identifier: "placeholder", enabled: false, placeholder: true, action: {}) }
}

/// One native Photos-style tools menu, anchored by the same circular liquid
/// glass on Review, Library and practice media. Menu rows remain real Buttons;
/// opening, cancelling and scrolling the menu never dispatches an action.
/// Asset and route identity are supplied by the owning view to discard stale menus.
struct GalleryToolsMenu: View {
    let items: [GalleryActionItem]
    let context: String
    var identifier = "gallery-tools"
    var accessibilityTitle: LocalizedStringKey = "Tools"
    var queueCount: String? = nil
    var passive = false

    private var availableItems: [GalleryActionItem] { items.filter { !$0.placeholder } }

    var body: some View {
        if passive {
            triggerLabel.galleryGlass(in: Circle(), interactive: false)
                .allowsHitTesting(false).accessibilityHidden(true)
        } else {
            activeMenu
        }
    }
    private var triggerLabel: some View {
        Image(systemName: "ellipsis")
            .font(.system(size: 20, weight: .semibold))
            .foregroundStyle(GalleryTheme.ink)
            .frame(width: GalleryDockMetrics.bottomAnchorDiameter, height: GalleryDockMetrics.bottomAnchorDiameter)
            .contentShape(Circle())
            .accessibilityHidden(true)
    }
    private var activeMenu: some View {
        Menu {
            ForEach(availableItems, id: \.identifier) { item in
                Button(role: item.identifier == "delete" ? .destructive : nil) {
                    guard item.enabled else { return }
                    item.action()
                } label: {
                    Label {
                        if let value = item.value, !value.isEmpty {
                            // Include the current ratio/queue count in the visible
                            // native label, not a second floating badge or tile.
                            Text(item.title) + Text(verbatim: " · " + value)
                        } else {
                            Text(item.title)
                        }
                    } icon: {
                        Image(systemName: item.symbol)
                    }
                }
                .disabled(!item.enabled)
                .accessibilityLabel(Text(item.accessibilityTitle ?? item.title))
                .accessibilityValue(item.value ?? "")
                .accessibilityHint(item.hint ?? "")
                .accessibilityIdentifier(item.identifier)
                if let title = item.alternateTitle, let action = item.alternateAction {
                    Button(role: nil) {
                        guard item.enabled else { return }
                        action()
                    } label: {
                        Label(title, systemImage: "arrow.left.arrow.right")
                    }
                    .disabled(!item.enabled)
                    .accessibilityIdentifier(item.identifier + "-alternate")
                }
            }
        } label: {
            triggerLabel
        }
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        // Native system menus retain explicit contextual row order, including Settings last.
        .menuOrder(.fixed)
        .fixedSize(horizontal: true, vertical: true)
        .tint(GalleryTheme.ink)
        .galleryGlass(in: Circle(), interactive: true)
        .disabled(availableItems.allSatisfy { !$0.enabled })
        .accessibilityLabel(Text(accessibilityTitle))
        .accessibilityValue(queueCount ?? availableItems.first(where: { $0.identifier == "queue" })?.value ?? "")
        .accessibilityIdentifier(identifier)
        .id(context)
    }
}

/// The same lens, spring and touch geometry as GalleryRouteDock, but no
/// latched selection. The initiating context and enabled mask must survive.
struct GallerySlidingActions: View {
    let items: [GalleryActionItem]
    let context: String
    var compact = false
    var fullHeight = false
    var onSlide: (() -> Void)? = nil
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var size: CGSize = .zero
    @GestureState private var touch: DragGesture.Value? = nil
    @State private var origin: GalleryActionReleaseContext?
    @State private var invalidated = false

    private var current: GalleryActionReleaseContext {
        .init(identity: context, geometry: .init(size: size, count: items.count),
              enabled: items.map { $0.enabled && !$0.placeholder }, identifiers: items.map { $0.identifier + "|" + $0.symbol + "|" + ($0.value ?? "") + "|" + ($0.textIcon ?? "") })
    }
    private var sample: GalleryNavigationMotion.Sample? {
        guard isEnabled, scenePhase == .active, !invalidated, let touch,
              origin == nil || origin == current,
              let originIndex = current.geometry.release(start: touch.startLocation, location: touch.startLocation),
              current.enabled.indices.contains(originIndex), current.enabled[originIndex],
              let sample = current.geometry.sample(start: touch.startLocation, location: touch.location),
              sample.isInside, current.enabled[sample.candidate] else { return nil }
        return sample
    }
    private var animation: Animation? { reduceMotion ? nil : .spring(duration: 0.28, bounce: 0.18) }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(items.indices, id: \.self) { index in
                let item = items[index]
                if item.placeholder {
                    Color.clear.frame(minWidth: 44, maxWidth: .infinity, minHeight: fullHeight ? GalleryDockMetrics.bottomAnchorDiameter : GalleryDockMetrics.itemHeight)
                        .allowsHitTesting(false).accessibilityHidden(true)
                } else {
                    withAlternateAction(item) {
                    Button { activate(index) } label: {
                        VStack(spacing: 3) {
                            HStack(spacing: 2) {
                                if let text = item.textIcon {
                                    Text(verbatim: text).font(.system(size: 13, weight: .semibold, design: .monospaced)).lineLimit(1).minimumScaleFactor(0.65)
                                } else if item.identifier == "open-fade-comparison" {
                                    FadeBlendIcon()
                                } else {
                                    Image(systemName: item.symbol).font(compact ? .subheadline.weight(.bold) : .body.weight(.semibold))
                                }
                                if let badge = item.badge {
                                    Text(badge).font(.caption2.weight(.semibold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.65)
                                }
                            }.accessibilityHidden(true)
                            if !item.iconOnly {
                                Text(item.title).font(.caption.weight(sample?.candidate == index ? .semibold : .medium)).lineLimit(1).minimumScaleFactor(0.65)
                                    .foregroundStyle(item.glyphOnlyTint ? GalleryTheme.ink : item.style.tint)
                            }
                        }
                        .foregroundStyle(item.style.tint)
                        .opacity(item.enabled && isEnabled ? 1 : 0.38)
                        .frame(minWidth: 44, maxWidth: compact ? 44 : .infinity, minHeight: fullHeight ? GalleryDockMetrics.bottomAnchorDiameter : (compact ? 44 : GalleryDockMetrics.itemHeight))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(GalleryPressStyle())
                    .disabled(!item.enabled)
                    .accessibilityLabel(Text(item.accessibilityTitle ?? item.title))
                    .accessibilityValue(item.value ?? "")
                    .accessibilityHint(item.hint ?? "")
                    .accessibilityIdentifier(item.identifier)
                    }
                }
            }
        }
        .background {
            GeometryReader { measured in
                if let sample {
                    let geometry = GalleryNavigationMotion(size: measured.size, count: items.count)
                    GalleryNavigationLens(lifted: !reduceMotion)
                        .frame(width: max(0, geometry.slotWidth - 2), height: max(0, measured.size.height - 2))
                        .scaleEffect(x: reduceMotion ? 1 : 1.04, y: reduceMotion ? 1 : 1.12)
                        .position(x: reduceMotion ? geometry.center(for: sample.candidate) : sample.center,
                                  y: measured.size.height / 2)
                        .offset(y: reduceMotion ? 0 : -2)
                        .allowsHitTesting(false).accessibilityHidden(true)
                        .transition(reduceMotion ? .identity : .opacity)
                }
            }
        }
        .animation(animation, value: sample != nil)
        .contentShape(Rectangle())
        .onGeometryChange(for: CGSize.self) { $0.size } action: { updated in
            if origin != nil && size != updated { invalidated = true }
            size = updated
        }
        .highPriorityGesture(actionTouch, including: isEnabled && !voiceOver ? .all : .subviews)
        .onChange(of: current) { _, _ in if origin != nil { invalidated = true } }
        .onChange(of: touch != nil) { _, active in if !active { cancelTouch() } }
        .onChange(of: isEnabled) { _, active in if !active && origin != nil { invalidated = true } }
        .onChange(of: scenePhase) { _, phase in if phase != .active && origin != nil { invalidated = true } }
        .onDisappear { cancelTouch() }
    }

    @ViewBuilder private func withAlternateAction<Content: View>(_ item: GalleryActionItem, @ViewBuilder content: () -> Content) -> some View {
        if let title = item.alternateTitle, let action = item.alternateAction {
            content().accessibilityAction(named: Text(title), action)
        } else { content() }
    }

    private var actionTouch: some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .updating($touch) { value, state, transaction in transaction.animation = nil; state = value }
            .onChanged { _ in
                guard isEnabled, scenePhase == .active else { invalidated = true; return }
                if origin == nil { origin = current; recordActionSlide("action.slide.preview") }
            }
            .onEnded { value in
                let destination = isEnabled && scenePhase == .active && !invalidated
                    ? current.release(origin: origin, start: value.startLocation, location: value.location) : nil
                if origin != nil { recordActionSlide(destination == nil ? "action.slide.cancel" : "action.slide.commit") }
                clear()
                if let destination {
                    if abs(value.translation.width) > 12 { onSlide?() }
                    activate(destination, fromSlide: true)
                }
            }
    }

    private func recordActionSlide(_ event: String) {
        #if DEBUG && targetEnvironment(simulator)
        guard ProcessInfo.processInfo.environment["SWIPE_GALLERY_TEST_DISPOSABLE_PHOTOS"] == "1",
              ProcessInfo.processInfo.environment["SWIPE_GALLERY_TEST_ACTION_BARS"] == "1" else { return }
        GalleryDiagnostics.record(event)
        #endif
    }

    private func activate(_ index: Int, fromSlide: Bool = false) {
        guard isEnabled, scenePhase == .active, items.indices.contains(index),
              items[index].enabled, !items[index].placeholder else { return }
        recordActionSlide(fromSlide ? "action.slide.dispatch" : "action.slide.direct")
        UISelectionFeedbackGenerator().selectionChanged()
        items[index].action()
    }

    private func cancelTouch() {
        if origin != nil { recordActionSlide("action.slide.cancel") }
        clear()
    }
    private func clear() { origin = nil; invalidated = false }
}

struct GalleryCompletionAction: View {
    let title: LocalizedStringKey
    let symbol: String
    var tint = GalleryTheme.ink
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .font(.subheadline.weight(.semibold))
                    .frame(width: 20)
                    .accessibilityHidden(true)
                Text(title).font(.subheadline.weight(.medium))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
            .contentShape(Capsule())
            .foregroundStyle(tint)
        }
        .buttonStyle(GalleryPressStyle())
        .galleryGlass(in: Capsule())
    }
}

struct GallerySettingsView: View {
    @AppStorage(ComparisonPreferences.skipConfirmationKey) private var skipFadeConfirmation = false
    let canOpenDemo: Bool
    var openDemo: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Open comparison after selecting two photos", isOn: $skipFadeConfirmation)
                        .accessibilityIdentifier("gallery-settings-comparison-skip-confirmation")
                } header: {
                    Text("Comparison")
                } footer: {
                    Text("Skip the Compare A and B step. Does not change your review queue.")
                }
                Section {
                    NavigationLink {
                        GalleryMetadataSettingsView()
                    } label: {
                        Label("Information fields", systemImage: "info.circle")
                    }
                    .accessibilityIdentifier("gallery-settings-metadata")
                } header: {
                    Text("Information")
                } footer: {
                    Text("Choose the fields and order shown after More. Basic photo information stays available.")
                }
                Section {
                    Button(action: openDemo) {
                        Label("Demo", systemImage: "rectangle.stack")
                    }
                    .disabled(!canOpenDemo)
                    .accessibilityIdentifier("gallery-settings-demo")
                } footer: {
                    Text("Try Gallery and Review in an isolated sample library. The Settings gear exits Demo. Your photos and review history stay unchanged.")
                }
                Section("About") {
                    LabeledContent("Maintainer", value: "@Diddian")
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(Text("Maintainer"))
                        .accessibilityValue(Text("@Diddian"))
                        .accessibilityIdentifier("gallery-settings-maintainer")
                    Link(destination: URL(string: "https://github.com/Diddian/Swipe-Gallery-iOS")!) {
                        Label("Source on GitHub", systemImage: "chevron.left.forwardslash.chevron.right")
                    }
                    .accessibilityLabel(Text("Source on GitHub"))
                    .accessibilityIdentifier("gallery-settings-source")
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }

}

/// Native List handles reorder accessibility, drag affordance and scrolling.
private struct GalleryMetadataSettingsView: View {
    @AppStorage(MediaMetadataPreferences.storageKey) private var stored = ""

    @State private var showAll = false
    @State private var editMode: EditMode = .inactive
    private var preferences: MediaMetadataPreferences { .decode(stored) }
    private var expandedList: Bool { showAll || editMode.isEditing }
    private var listedFields: [String] { expandedList ? preferences.order : Array(preferences.order.prefix(12)) }
    private func visibility(_ title: String) -> Binding<Bool> {
        Binding(get: { preferences.isVisible(title) }, set: { visible in
            var next = preferences
            next.setVisible(visible, title: title)
            stored = next.encoded
        })
    }

    var body: some View {
        List {
            Section {
                Button(showAll ? "Show fewer fields" : "Show all \(MediaMetadataPreferences.defaultOrder.count) fields") {
                    showAll.toggle()
                }
                .disabled(editMode.isEditing)
                .accessibilityIdentifier("metadata-fields-show-all")
                Button("Reset to default order and visibility") {
                    stored = MediaMetadataPreferences.defaults.encoded
                    showAll = false
                    editMode = .inactive
                }
                .accessibilityIdentifier("metadata-fields-reset")
            }
            Section {
                ForEach(listedFields, id: \.self) { title in
                    Toggle(title, isOn: visibility(title))
                        .accessibilityIdentifier("metadata-field-" + title)
                }
                .onMove { offsets, destination in
                    var next = preferences
                    guard expandedList else { return }
                    next.move(from: offsets, to: destination)
                    stored = next.encoded
                }
            } header: {
                Text("Show and reorder")
            } footer: {
                Text("Tap Edit to see all fields and drag them into your preferred order. Only available fields appear in More; copied values remain unchanged.")
            }
        }
        .navigationTitle("Information fields")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .primaryAction) { EditButton().accessibilityIdentifier("metadata-fields-edit") } }
        .environment(\.editMode, $editMode)
    }
}


// Bounded, local-only filmstrip. The caller supplies its authoritative route
// window; this component does not fetch or enumerate Photos, or make decisions.
struct GalleryThumbnailCarousel: View {
    let items: [GalleryMediaSource]
    let selectedID: String
    let onSelect: (String) -> Void
    var onScrubChange: ((Bool) -> Void)? = nil
    var animateRemoval = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scrollID: String?
    @State private var userScrolling = false
    @State private var widthAnchor: String?
    @State private var lastSentID: String?
    private let cellHeight: CGFloat = 44
    private let gap: CGFloat = 2

    // The parent freezes this exact route window until native scrolling settles.
    private var bounded: [GalleryMediaSource] { Array(items.prefix(15)) }
    private var visibleIDs: [String] { bounded.map(\.localIdentifier) }
    private var anchorID: String { userScrolling ? (widthAnchor ?? selectedID) : selectedID }

    private func beginScrub() {
        guard !userScrolling else { return }
        widthAnchor = selectedID
        lastSentID = selectedID
        userScrolling = true
        onScrubChange?(true)
    }

    private func choose(_ id: String?) {
        guard userScrolling, let id, visibleIDs.contains(id), id != lastSentID else { return }
        lastSentID = id
        if id != selectedID { onSelect(id) }
    }

    private func finishScrub() {
        guard userScrolling else { return }
        userScrolling = false
        widthAnchor = nil
        lastSentID = nil
        onScrubChange?(false)
    }

    private func center(_ id: String) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: GalleryMotion.quickFadeSeconds)) { scrollID = id }
    }

    var body: some View {
        if visibleIDs.contains(selectedID) {
            GeometryReader { proxy in
                let rail = ScrollView(.horizontal) {
                    LazyHStack(spacing: gap) {
                        ForEach(bounded, id: \.localIdentifier) { source in
                            let selected = source.localIdentifier == selectedID
                            // Keep the laid-out widths stable during a physical scrub.
                            // The selected visual is wider at rest, and bright while moving.
                            let width: CGFloat = source.localIdentifier == anchorID ? 30 : 20
                            Button {
                                finishScrub()
                                if !selected { onSelect(source.localIdentifier) }
                            } label: {
                                GalleryCarouselThumbnail(source: source, selected: selected, width: width, height: 30)
                                    .frame(width: width, height: cellHeight)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(GalleryPressStyle())
                            .accessibilityLabel(Text(source.mediaType == .video ? "Video, \(source.creationLabel)" : "Photo, \(source.creationLabel)"))
                            .accessibilityAddTraits(selected ? .isSelected : [])
                            .accessibilityValue(selected ? "Current" : "")
                            .accessibilityIdentifier("review-carousel-item")
                            .id(source.localIdentifier)
                            .transition(.opacity)
                        }
                    }
                    .scrollTargetLayout()
                    .animation(animateRemoval && !reduceMotion && !userScrolling ? .easeInOut(duration: GalleryMotion.quickFadeSeconds) : nil, value: visibleIDs)
                }
                .contentMargins(.horizontal, max(0, (proxy.size.width - 30) / 2), for: .scrollContent)
                .scrollIndicators(.hidden)
                .scrollTargetBehavior(.viewAligned)
                .scrollPosition(id: $scrollID, anchor: .center)
                .onAppear { scrollID = selectedID }
                .onDisappear { finishScrub() }
                .onChange(of: scrollID) { _, id in choose(id) }
                .onChange(of: selectedID) { _, selected in
                    // Parent selection changes continuously during scrub. Never
                    // recenter in response, or the next physical target jumps.
                    guard !userScrolling else { return }
                    center(selected)
                }
                .onChange(of: visibleIDs) { _, ids in
                    guard ids.contains(selectedID), !userScrolling else { return }
                    scrollID = selectedID
                }
                if #available(iOS 18.0, *) {
                    rail.onScrollPhaseChange { _, phase in
                        if phase == .interacting { beginScrub() }
                        guard phase == .idle, userScrolling else { return }
                        choose(scrollID)
                        finishScrub()
                    }
                } else {
                    // Older systems support native scroll positioning plus taps.
                    // Do not infer a review decision from an unfinished scroll.
                    rail
                }
            }
            .frame(height: cellHeight)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Nearby media")
            .accessibilityIdentifier("review-carousel")
        }
    }
}

private struct GalleryCarouselThumbnail: View {
    let source: GalleryMediaSource
    let selected: Bool
    let width: CGFloat
    let height: CGFloat
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 5).fill(GalleryTheme.surface)
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Image(systemName: source.mediaType == .video ? "video" : "photo")
                    .font(.caption).foregroundStyle(GalleryTheme.secondary)
            }
        }
        .frame(width: width, height: height)
        .clipped()
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .opacity(selected ? 1 : 0.85)
        .accessibilityHidden(true)
        .task(id: source.fingerprint) {
            image = nil
            let loaded = await source.image(edge: 144, download: false, fast: true)
            guard !Task.isCancelled else { return }
            image = loaded
        }
    }
}
