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
