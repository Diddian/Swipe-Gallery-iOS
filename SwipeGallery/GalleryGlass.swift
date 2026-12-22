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

    @ViewBuilder
    func galleryGlass(in shape: some Shape, interactive: Bool = false) -> some View {
        if #available(iOS 26, *) {
            glassEffect(.regular.interactive(interactive), in: shape)
        } else {
            background(.regularMaterial, in: shape)
        }
    }
}
