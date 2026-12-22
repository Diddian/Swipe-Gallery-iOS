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

    var body: some View {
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

                GeometryReader { geo in
                    sample
                        .offset(x: reduceMotion ? 0 : offset * 0.3)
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
                }
                .frame(height: 236)
                .accessibilityHidden(true)

                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 8) { practiceButtons }
                    VStack(spacing: 8) { practiceButtons }
                }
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
        .background(GalleryTheme.canvas.ignoresSafeArea())
        .foregroundStyle(GalleryTheme.ink)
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
        practiceButton("Keep", symbol: "arrow.right", practiced: progress.hasKept, tint: GalleryTheme.keep) {
            practice(.right)
        }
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
                HStack(spacing: 11) {
                    Image(systemName: "checkmark")
                        .font(.body.weight(.heavy))
                        .foregroundStyle(GalleryTheme.canvas)
                        .frame(width: 35, height: 35)
                        .background(GalleryTheme.keep, in: Circle())
                        .overlay {
                            if !reduceMotion {
                                Circle().strokeBorder(GalleryTheme.keep, lineWidth: 2)
                                    .scaleEffect(expanded ? 1.65 : 0.85)
                                    .opacity(expanded ? 0 : 0.8)
                            }
                        }
                    Text("Queue cleared")
                        .font(.headline)
                        .foregroundStyle(GalleryTheme.ink)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .galleryPlate(in: Capsule(), fill: GalleryTheme.surface)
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
