import SwiftUI

extension View {
    /// Opaque control backing keeps foreground icons legible over bright photos.
    /// The border adds no layout size, hit target or accessibility element.
    func galleryPlate(in shape: some InsettableShape, fill: Color) -> some View {
        background(fill, in: shape)
            .overlay {
                shape.strokeBorder(GalleryTheme.hairline)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }

    func galleryGlass(in shape: some InsettableShape, interactive: Bool = false) -> some View {
        modifier(GalleryLiquidGlass(shape: shape, interactive: interactive))
    }
}

private struct GalleryLiquidGlass<ControlShape: InsettableShape>: ViewModifier {
    let shape: ControlShape
    let interactive: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @ViewBuilder func body(content: Content) -> some View {
        if #available(iOS 26, *), !reduceTransparency, contrast != .increased {
            content.glassEffect(.regular.interactive(interactive && !reduceMotion), in: shape)
        } else {
            content.galleryPlate(in: shape, fill: GalleryTheme.surface)
        }
    }
}

/// A thin moving selection lens inside the native outer glass. Apple
/// advises against glass sampling other glass: this transparent,
/// adaptive specular overlay adds no second blur or refraction surface.
struct GalleryNavigationLens: View {
    let lifted: Bool
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.colorScheme) private var colorScheme

    @ViewBuilder var body: some View {
        if #available(iOS 26, *), !reduceTransparency, contrast != .increased {
            Capsule()
                .fill(Color.primary.opacity(lifted ? 0.14 : 0.08))
                .overlay {
                    Capsule().fill(LinearGradient(
                        colors: [.white.opacity(lifted ? 0.18 : 0.07), .clear],
                        startPoint: .topLeading, endPoint: .bottomTrailing))
                }
                .overlay {
                    Capsule().strokeBorder(LinearGradient(
                        colors: [.white.opacity(lifted ? 0.38 : 0.14),
                                 .white.opacity(colorScheme == .dark ? 0.03 : 0.09)],
                        startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.75)
                }
        } else {
            Capsule().fill(GalleryTheme.ink.opacity(contrast == .increased ? 0.24 : 0.14))
        }
    }
}
