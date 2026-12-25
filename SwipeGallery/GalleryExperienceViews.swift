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

struct GalleryPracticeNotice: Identifiable {
    let id = UUID()
    let title: LocalizedStringKey
    let icon: String
}

private struct GalleryPracticeFeedback: ViewModifier {
    @Binding var notice: GalleryPracticeNotice?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content.overlay(alignment: .top) {
            if let notice {
                GalleryToast(title: notice.title, icon: notice.icon, ringExpanded: true, showRing: false)
                    .padding(.top, 8)
                    .accessibilityIdentifier("practice-feedback")
                    .allowsHitTesting(false)
                    .transition(reduceMotion ? .identity : .opacity)
                    .task(id: notice.id) {
                        try? await Task.sleep(for: .seconds(1.35))
                        guard !Task.isCancelled else { return }
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) { self.notice = nil }
                    }
            }
        }
    }
}

extension View {
    func galleryPracticeFeedback(_ notice: Binding<GalleryPracticeNotice?>) -> some View {
        modifier(GalleryPracticeFeedback(notice: notice))
    }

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

/// Shared dimensions for the ordinary navigation and comparison entry pills.
enum GalleryDockMetrics {
    static let itemHeight: CGFloat = 50
    static let navigationPadding: CGFloat = 3
    static let actionPadding: CGFloat = 4
}

/// The chrome is one material. Buttons are content, never separate glass tiles.
struct GalleryControlGroup<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        HStack(spacing: 0, content: content)
            .padding(GalleryDockMetrics.navigationPadding)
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

struct ReviewDock<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .padding(GalleryDockMetrics.actionPadding)
            .galleryGlass(in: Capsule(), interactive: true)
            .frame(maxWidth: 420)
            .padding(.horizontal, 16)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("review-dock")
    }
}

/// One contextual navigation row, with the live route as its only selection
/// owner. Preview geometry, touch lifecycle and lens motion stay local.
struct GalleryRouteDock: View {
    let selected: Int
    let onSelect: (Int) -> Void
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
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
            item("Gallery", symbol: "square.grid.2x2.fill", identifier: "open-grid", index: 1)
        }
        .background {
            GeometryReader { measured in
                let visibleGeometry = GalleryNavigationMotion(size: measured.size, count: 2)
                let pressed = sample != nil
                let center = reduceMotion
                    ? visibleGeometry.center(for: preview)
                    : sample?.center ?? visibleGeometry.center(for: selected)
                GalleryNavigationLens(lifted: pressed && !reduceMotion)
                    .frame(width: max(0, visibleGeometry.slotWidth - 2), height: max(0, measured.size.height - 2))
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
        .highPriorityGesture(navigationTouch, including: isEnabled && !voiceOver ? .all : .subviews)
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
        .padding(GalleryDockMetrics.navigationPadding)
        .galleryGlass(in: Capsule(), interactive: !reduceMotion)
    }

    private func item(_ title: LocalizedStringKey, symbol: String, identifier: String, index: Int) -> some View {
        Button { select(index) } label: {
            VStack(spacing: 3) {
                Image(systemName: symbol).font(.body.weight(.semibold))
                    .accessibilityHidden(true)
                Text(title).font(.caption.weight(preview == index ? .semibold : .medium))
                    .lineLimit(1).minimumScaleFactor(0.75)
            }
            .foregroundStyle(preview == index ? Color(uiColor: .systemBlue) : GalleryTheme.secondary)
            .frame(minWidth: 56, idealWidth: 72, maxWidth: .infinity, minHeight: GalleryDockMetrics.itemHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(GalleryPressStyle())
        .accessibilityIdentifier(identifier)
        // The highlight may preview a destination; accessibility selection
        // changes only when the real route actually changes.
        .accessibilityAddTraits(selected == index ? .isSelected : [])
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
                if let destination { select(destination) }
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

    private func select(_ index: Int) {
        guard isEnabled, scenePhase == .active, index != selected else { return }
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

/// The same lens, spring and touch geometry as GalleryRouteDock, but no
/// latched selection. The initiating context and enabled mask must survive.
struct GallerySlidingActions: View {
    let items: [GalleryActionItem]
    let context: String
    var compact = false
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
                    Color.clear.frame(minWidth: 44, maxWidth: .infinity, minHeight: GalleryDockMetrics.itemHeight)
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
                                    Image(systemName: item.symbol).font(.subheadline.weight(.bold))
                                }
                                if let badge = item.badge {
                                    Text(badge).font(.caption2.weight(.semibold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.65)
                                }
                            }.accessibilityHidden(true)
                            if !item.iconOnly {
                                Text(item.title).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.65)
                                    .foregroundStyle(item.glyphOnlyTint ? GalleryTheme.ink : item.style.tint)
                            }
                        }
                        .foregroundStyle(item.style.tint)
                        .opacity(item.enabled && isEnabled ? 1 : 0.38)
                        .frame(minWidth: 44, maxWidth: compact ? 44 : .infinity, minHeight: compact ? 44 : GalleryDockMetrics.itemHeight)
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
                if let destination { activate(destination, fromSlide: true) }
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
    @Binding var showSwipeGuide: Bool
    @AppStorage(ComparisonPreferences.skipConfirmationKey) private var skipFadeConfirmation = false
    var openSampleBurst: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("Show swipe guide", isOn: $showSwipeGuide)
                } header: {
                    Text("Review")
                } footer: {
                    Text("Show the practice guide when a photo is available. You can skip it anytime.")
                }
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
                    NavigationLink {
                        advanced
                    } label: {
                        Label("Advanced", systemImage: "slider.horizontal.3")
                    }
                    .accessibilityIdentifier("gallery-settings-advanced")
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

    private var advanced: some View {
        List {
            Section {
                NavigationLink {
                    GallerySamplePhotoReview()
                } label: {
                    Label("Practice photo swipes", systemImage: "rectangle.stack")
                }
                .accessibilityIdentifier("try-photo-sample")
                Button(action: openSampleBurst) {
                    Label("Try sample burst", systemImage: "square.stack.3d.up")
                }
                .accessibilityIdentifier("try-best-shot-sample")
            } header: {
                Text("Practice")
            } footer: {
                Text("Uses sample artwork. No Photos access, library changes or review history.")
            }
        }
        .navigationTitle("Advanced")
        .navigationBarTitleDisplayMode(.inline)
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

/// A disposable session with no GalleryStore, PHAsset, or Photos writer.
private struct GallerySamplePhotoReview: View {
    private static let frames = 3
    @State private var decisions: [ReviewSwipePolicy.Direction] = []
    @GestureState private var offset: CGFloat = 0

    var body: some View {
        VStack(spacing: 16) {
            if decisions.count < Self.frames {
                VStack(spacing: 5) {
                    Text("Sample \(decisions.count + 1) of \(Self.frames)")
                        .font(.headline.monospacedDigit())
                        .accessibilityIdentifier("sample-photo-progress")
                    Text("Left to queue, right to keep. This is only practice.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                GeometryReader { proxy in
                    SampleBurstFrame(index: decisions.count)
                        .clipShape(RoundedRectangle(cornerRadius: 22))
                        .offset(x: offset)
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: ReviewSwipePolicy.startDistance)
                            .updating($offset) { drag, value, _ in
                                value = ReviewSwipePolicy.displayOffset(x: drag.translation.width,
                                                                       y: drag.translation.height)
                            }
                            .onEnded { drag in
                                if let direction = ReviewSwipePolicy.direction(
                                    width: proxy.size.width,
                                    x: drag.translation.width, y: drag.translation.height,
                                    predictedX: drag.predictedEndTranslation.width,
                                    predictedY: drag.predictedEndTranslation.height
                                ) { record(direction) }
                            })
                        .accessibilityLabel("Practice photo")
                        .accessibilityIdentifier("sample-photo-card")
                }
                .aspectRatio(4.0 / 5.0, contentMode: .fit)
                HStack {
                    Button { record(.left) } label: { Label("Queue", systemImage: "trash") }
                        .accessibilityIdentifier("sample-photo-queue")
                    Spacer()
                    Button { record(.right) } label: { Label("Keep", systemImage: "checkmark") }
                        .accessibilityIdentifier("sample-photo-keep")
                }
                .buttonStyle(.bordered)
            } else {
                ContentUnavailableView("Practice complete", systemImage: "checkmark.circle",
                                       description: Text("No photos or review history changed."))
                Button("Start over") { decisions.removeAll() }
                    .buttonStyle(.bordered)
            }
            if !decisions.isEmpty {
                Button("Undo last sample choice") { decisions.removeLast() }
                    .buttonStyle(.plain)
                    .frame(minHeight: 44)
            }
            Spacer(minLength: 0)
        }
        .padding()
        .frame(maxWidth: 420)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("Practice swipes")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func record(_ direction: ReviewSwipePolicy.Direction) {
        guard decisions.count < Self.frames else { return }
        decisions.append(direction)
    }
}
