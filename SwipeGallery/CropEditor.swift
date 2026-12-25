import Photos
import SwiftUI

struct ReviewCropBinding {
    let session: Binding<CropSession>
    let prepared: Binding<CropPreparation?>
}

/// The guide owns crop gestures and preparation only; it never creates another image.
struct CropEditor: View {
    let asset: PHAsset?
    @Binding var session: CropSession
    @Binding var prepared: CropPreparation?
    let photoSize: CGSize?
    let geometry: CropGuideGeometry

    @State private var preparationFailed = false
    @State private var reload = 0
    @State private var gestureOrigin: CropPlacement?
    @State private var resizeOrigin: CropPlacement?
    @State private var resizeStartSize: CGSize?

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
            .accessibilityValue("\(Int((session.mediaZoom * 100).rounded())) percent zoom")
            .accessibilityAdjustableAction { direction in
                let origin = session.placement
                switch direction {
                case .increment: session.move(from: origin, magnification: 1.2, translation: .zero, frame: frame)
                case .decrement: session.move(from: origin, magnification: 1 / 1.2, translation: .zero, frame: frame)
                @unknown default: return
                }
                session.finishStep(from: origin)
            }
            .overlay {
                if session.placement.mode == .freeform {
                    GeometryReader { proxy in
                        freeformHandle(frame: frame)
                            .position(x: max(22, min(proxy.size.width - 22, geometry.guide.maxX)),
                                      y: max(22, min(proxy.size.height - 22, geometry.guide.maxY)))
                    }
                }
            }
            .coordinateSpace(name: "crop-canvas")
            .onChange(of: session.placement.mode) { _, _ in
                resizeOrigin = nil
                resizeStartSize = nil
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
                guard let asset else { preparationFailed = false; return }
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

    private func freeformHandle(frame: CGSize) -> some View {
        Image(systemName: "arrow.up.left.and.arrow.down.right")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(GalleryTheme.ink)
            .frame(width: 32, height: 32)
            .galleryGlass(in: Circle(), interactive: true)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("crop-canvas"))
                .onChanged { value in
                    let origin = resizeOrigin ?? session.placement
                    let startingSize = resizeStartSize ?? frame
                    resizeOrigin = origin
                    resizeStartSize = startingSize
                    session.reshapeFreeform(from: origin, translation: value.translation, frame: startingSize)
                }
                .onEnded { _ in
                    if let origin = resizeOrigin { session.finishStep(from: origin) }
                    resizeOrigin = nil
                    resizeStartSize = nil
                })
            .accessibilityLabel("Resize freeform crop")
            .accessibilityHint("Drag the corner to resize the frame")
            .accessibilityIdentifier("crop-freeform-handle")
            .accessibilityAdjustableAction { direction in
                let origin = session.placement
                let step: CGFloat
                switch direction {
                case .increment: step = 18
                case .decrement: step = -18
                @unknown default: return
                }
                session.reshapeFreeform(from: origin, translation: CGSize(width: step, height: 0), frame: frame)
                session.finishStep(from: origin)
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
