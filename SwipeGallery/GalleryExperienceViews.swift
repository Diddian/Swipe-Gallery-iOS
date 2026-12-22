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

/// Shared full-width dock; mode changes never move the four thumb positions.
struct ReviewDock<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        groupedControls
            .padding(.top, 6)
            .overlay(alignment: .top) {
                Rectangle().fill(GalleryTheme.hairline).frame(height: 1)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 16)
            .accessibilityIdentifier("review-dock")
    }

    @ViewBuilder private var groupedControls: some View {
        if #available(iOS 26, *), !reduceTransparency, contrast != .increased {
            GlassEffectContainer(spacing: 4) { HStack(spacing: 6, content: content) }
        } else {
            HStack(spacing: 6, content: content)
        }
    }
}

struct ReviewDockButton: View {
    let symbol: String
    let title: LocalizedStringKey
    let identifier: String
    var style = Style.standard
    var iconOnly = false
    var accessibilityTitle: LocalizedStringKey? = nil
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled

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

        var filled: Bool { self == .delete || self == .keep }
    }

    var body: some View {
        Button(action: action) {
            materialLabel
                .opacity(enabled ? 1 : 0.42)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(accessibilityTitle ?? title))
        .accessibilityIdentifier(identifier)
    }

    @ViewBuilder private var materialLabel: some View {
        if style.filled {
            label.galleryPlate(in: RoundedRectangle(cornerRadius: 12), fill: style.tint)
        } else {
            label.galleryGlass(in: RoundedRectangle(cornerRadius: 12), interactive: enabled)
        }
    }

    private var label: some View {
        VStack(spacing: 3) {
            Image(systemName: symbol)
                .font(.subheadline.weight(.bold))
                .accessibilityHidden(true)
            if !iconOnly {
                Text(title).font(.caption.weight(.semibold))
                    .lineLimit(1).minimumScaleFactor(0.65)
            }
        }
        .padding(.horizontal, 3)
        .frame(minWidth: 44, maxWidth: .infinity, minHeight: 55)
        .foregroundStyle(style.filled ? GalleryTheme.canvas : style.tint)
    }
}
