import Photos
import SwiftUI

struct ReviewCropBinding {
    let session: Binding<CropSession>
    let prepared: Binding<CropPreparation?>
}

/// The guide owns crop gestures and preparation only; it never creates another image.
struct CropEditor: View {
    let asset: PHAsset
    @Binding var session: CropSession
    @Binding var prepared: CropPreparation?
    let photoSize: CGSize?
    let geometry: CropGuideGeometry

    @State private var preparationFailed = false
    @State private var reload = 0
    @State private var gestureOrigin: CropPlacement?

    var body: some View {
        let frame = geometry.guide.size
        Color.clear
            .overlay {
                Canvas { context, canvas in
                    var shade = Path(CGRect(origin: .zero, size: canvas))
                    shade.addRect(geometry.guide)
                    context.fill(shade, with: .color(.black.opacity(0.47)),
                                 style: FillStyle(eoFill: true))
                    context.stroke(Path(geometry.guide), with: .color(GalleryTheme.ink), lineWidth: 1.5)
                }
                .allowsHitTesting(false)
            }
            .contentShape(Rectangle())
            .gesture(cropGesture(frame: frame))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Crop frame")
            .accessibilityIdentifier("crop-frame")
            .accessibilityValue("\(Int((session.placement.zoom * 100).rounded())) percent zoom")
            .accessibilityAdjustableAction { direction in
                let origin = session.placement
                switch direction {
                case .increment: session.move(from: origin, magnification: 1.2, translation: .zero, frame: frame)
                case .decrement: session.move(from: origin, magnification: 1 / 1.2, translation: .zero, frame: frame)
                @unknown default: return
                }
                session.finishStep(from: origin)
            }
            .overlay(alignment: .top) {
                if preparationFailed {
                    Button("Retry preparing photo") {
                        preparationFailed = false
                        reload += 1
                    }.buttonStyle(.bordered).padding(10)
                }
            }
            .onChange(of: photoSize, initial: true) { _, size in
                if let size, size.width > 0, size.height > 0, session.sourceSize != size { session.sourceSize = size }
            }
            .task(id: reload) {
                let snapshot = session.sessionID
                prepared = nil
                let preparation = await PhotosMedia.prepareCrop(asset)
                guard !Task.isCancelled, session.sessionID == snapshot else { return }
                if let preparation {
                    prepared = preparation
                    preparationFailed = false
                    GalleryDiagnostics.record("crop.input.ready")
                } else {
                    preparationFailed = true
                    GalleryDiagnostics.record("crop.input.unavailable")
                }
            }
    }

    private func cropGesture(frame: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 4).simultaneously(with: MagnifyGesture())
            .onChanged { value in
                let origin = gestureOrigin ?? session.placement
                gestureOrigin = origin
                session.move(from: origin, magnification: value.second?.magnification ?? 1,
                             translation: value.first?.translation ?? .zero, frame: frame)
            }
            .onEnded { _ in
                if let gestureOrigin {
                    session.finishStep(from: gestureOrigin)
                    GalleryDiagnostics.record("crop.gesture.end")
                }
                gestureOrigin = nil
            }
    }
}
