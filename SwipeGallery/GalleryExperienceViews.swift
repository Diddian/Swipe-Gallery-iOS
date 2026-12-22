import SwiftUI
import UIKit

struct GalleryLaunchView: View {
    @AppStorage(SwipeTourProgress.persistenceKey) private var finishedTour = false

    var body: some View {
        if SwipeTourProgress.shouldPresent(hasFinished: finishedTour) {
            SwipeGestureTour { finishedTour = true }
        } else {
            GalleryView()
        }
    }
}

private struct SwipeGestureTour: View {
    let finish: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var offset: CGFloat = 0
    @State private var progress = SwipeTourProgress()
    @State private var expanded = false
    @State private var details = false
    @State private var rating = false
    @State private var toast: TutorialNudge?
    @State private var didWiggle = false
    @State private var nudge: CGFloat = 0

    private struct TutorialNudge: Identifiable {
        let id = UUID()
        let title: LocalizedStringKey
        let icon: String
    }

    var body: some View {
        Group {
            if expanded {
                VStack(spacing: 12) {
                    HStack {
                        Button { toggleFullscreen() } label: {
                            Image(systemName: "chevron.down")
                                .frame(width: 44, height: 44)
                                .galleryPlate(in: Circle(), fill: GalleryTheme.surface)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Close full screen")
                        Spacer()
                    }
                    practiceStage
                    practiceControls
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 6)
            } else {
                intro
            }
        }
        .background(GalleryTheme.canvas.ignoresSafeArea())
        .foregroundStyle(GalleryTheme.ink)
        .overlay(alignment: .top) {
            if let toast {
                GalleryToast(title: toast.title, icon: toast.icon, ringExpanded: true,
                             showRing: false)
                    .padding(.top, 5)
                    .allowsHitTesting(false)
                    .accessibilityIdentifier("practice-feedback")
                    .transition(reduceMotion ? .identity : .opacity)
                    .task(id: toast.id) {
                        try? await Task.sleep(for: .seconds(1.35))
                        guard !Task.isCancelled else { return }
                        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.15)) { self.toast = nil }
                    }
            }
        }
        .task {
            guard !reduceMotion, !didWiggle else { return }
            didWiggle = true
            try? await Task.sleep(for: .milliseconds(500))
            guard !Task.isCancelled, !expanded, !progress.hasKept, !progress.hasQueued else { return }
            withAnimation(.easeInOut(duration: 0.16)) { nudge = -6 }
            try? await Task.sleep(for: .milliseconds(160))
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.29)) { nudge = 0 }
        }
    }

    private var intro: some View {
        ScrollView {
            VStack(spacing: 18) {
                HStack {
                    Text("SWIPE GALLERY")
                        .font(.caption.weight(.bold).monospaced())
                        .tracking(2.5)
                        .foregroundStyle(GalleryTheme.secondary)
                    Spacer(minLength: 8)
                    Button("Skip", action: finish)
                        .font(.subheadline.weight(.semibold))
                        .frame(minWidth: 48, minHeight: 44)
                        .accessibilityIdentifier("skip-swipe-tour")
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text("Try a swipe")
                        .font(.largeTitle.weight(.heavy))
                        .accessibilityAddTraits(.isHeader)
                    Text("Left to queue. Right to keep.")
                        .font(.callout)
                        .foregroundStyle(GalleryTheme.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                practiceStage.frame(height: 236)
                practiceControls
                Button(action: finish) {
                    Text("Start reviewing")
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .foregroundStyle(GalleryTheme.canvas)
                        .background(GalleryTheme.keep, in: RoundedRectangle(cornerRadius: 14))
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("finish-swipe-tour")
                .disabled(!progress.isComplete)
                .opacity(progress.isComplete ? 1 : 0.45)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 12)
            .frame(maxWidth: 480)
            .frame(maxWidth: .infinity)
        }
    }

    private var practiceStage: some View {
        GeometryReader { geo in
            ZStack(alignment: .topTrailing) {
                sample
                    .offset(x: reduceMotion ? 0 : offset * 0.3 + nudge)
                    .animation(reduceMotion ? nil : .spring(response: 0.26, dampingFraction: 0.85),
                               value: offset == 0)
                    .gesture(DragGesture(minimumDistance: ReviewSwipePolicy.startDistance)
                        .updating($offset) { drag, state, _ in
                            state = ReviewSwipePolicy.displayOffset(x: drag.translation.width,
                                                                   y: drag.translation.height)
                        }
                        .onEnded { drag in
                            if let direction = ReviewSwipePolicy.direction(
                                width: geo.size.width,
                                x: drag.translation.width, y: drag.translation.height,
                                predictedX: drag.predictedEndTranslation.width,
                                predictedY: drag.predictedEndTranslation.height
                            ) { practice(direction) }
                        })
                    .accessibilityHidden(true)
                HStack(spacing: 5) {
                    demoIcon("exclamationmark.circle", label: "Show practice details") {
                        details.toggle()
                        if details { showToast("Practice image", symbol: "info") }
                    }
                    if !expanded {
                        demoIcon("arrow.up.left.and.arrow.down.right", label: "Open full screen", action: toggleFullscreen)
                    }
                }
                .padding(9)
                if rating {
                    Text("Rating preview")
                        .font(.subheadline.weight(.semibold))
                        .padding(12)
                        .galleryPlate(in: Capsule(), fill: GalleryTheme.mediaPlate)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        .padding(.bottom, 40)
                        .allowsHitTesting(false)
                }
            }
        }
    }

    private var practiceControls: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 6) { practiceButtons }
            VStack(spacing: 6) {
                HStack(spacing: 6) { practiceTools }
                HStack(spacing: 6) { practiceDecisions }
            }
        }
    }

    private var sample: some View {
        ZStack(alignment: .bottomLeading) {
            LinearGradient(colors: [Color(red: 0.20, green: 0.13, blue: 0.33),
                                    Color(red: 0.53, green: 0.28, blue: 0.24), GalleryTheme.stage],
                           startPoint: .topTrailing, endPoint: .bottomLeading)
            Circle()
                .fill(GalleryTheme.keep)
                .frame(width: 92, height: 92)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(32)
            Rectangle()
                .fill(GalleryTheme.stage.opacity(0.94))
                .frame(height: 39)
            Text("PRACTICE ONLY")
                .font(.caption2.weight(.heavy).monospaced())
                .tracking(1.7)
                .padding(12)
        }
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .contentShape(Rectangle())
    }

    @ViewBuilder private var practiceButtons: some View {
        practiceButton("Queue", symbol: "arrow.left", practiced: progress.hasQueued, tint: GalleryTheme.delete) {
            practice(.left)
        }
        practiceTools
        practiceButton("Keep", symbol: "arrow.right", practiced: progress.hasKept, tint: GalleryTheme.keep) {
            practice(.right)
        }
    }

    @ViewBuilder private var practiceTools: some View {
        demoIcon("arrow.uturn.backward", label: "Undo practice") {
            progress.undoLast()
            showToast("Practice returned", symbol: "arrow.uturn.backward")
        }
        demoIcon(rating ? "star.fill" : "star", label: "Practice rating") {
            rating.toggle()
        }
    }

    @ViewBuilder private var practiceDecisions: some View {
        practiceButton("Queue", symbol: "arrow.left", practiced: progress.hasQueued, tint: GalleryTheme.delete) {
            practice(.left)
        }
        practiceButton("Keep", symbol: "arrow.right", practiced: progress.hasKept, tint: GalleryTheme.keep) {
            practice(.right)
        }
    }

    private func demoIcon(_ symbol: String, label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .frame(width: 44, height: 48)
                .galleryPlate(in: RoundedRectangle(cornerRadius: 12), fill: GalleryTheme.surface)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(label))
    }

    private func toggleFullscreen() {
        expanded.toggle()
        rating = false
        details = false
    }

    private func practiceButton(_ title: LocalizedStringKey, symbol: String, practiced: Bool,
                                tint: Color, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: practiced ? "checkmark" : symbol)
                .font(.subheadline.weight(.semibold))
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 48)
                .foregroundStyle(tint)
                .galleryPlate(in: RoundedRectangle(cornerRadius: 14), fill: GalleryTheme.surface)
        }
        .buttonStyle(.plain)
        .accessibilityValue(practiced ? "Practiced" : "Not practiced")
        .accessibilityIdentifier(symbol == "arrow.left" ? "practice-queue" : "practice-keep")
    }

    private func practice(_ direction: ReviewSwipePolicy.Direction) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { progress.record(direction) }
        if direction == .left { showToast("Queued in practice", symbol: "arrow.left") }
        else { showToast("Kept in practice", symbol: "checkmark") }
    }

    private func showToast(_ title: LocalizedStringKey, symbol: String) {
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) {
            toast = TutorialNudge(title: title, icon: symbol)
        }
    }
}

private struct GalleryToast: View {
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
