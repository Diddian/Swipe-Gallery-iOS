import Photos
import SwiftUI

struct CropControl: View {
    let ratio: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "crop")
                if let ratio { Text(ratio).monospacedDigit() }
            }
            .font(.subheadline.weight(.semibold))
            .padding(.horizontal, 12)
            .frame(minWidth: 46, minHeight: 46)
            .foregroundStyle(GalleryTheme.ink)
            .galleryPlate(in: Capsule(), fill: GalleryTheme.mediaPlate)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(ratio == nil ? "Crop photo" : "Next crop ratio")
        .accessibilityValue(ratio ?? "")
        .accessibilityIdentifier(ratio == nil ? "crop" : "crop-ratio")
    }
}

struct CropEditor: View {
    let asset: PHAsset
    @Binding var session: CropSession
    @Binding var prepared: CropPreparation?

    @State private var image: UIImage?
    @State private var failed = false
    @State private var preparationFailed = false
    @State private var reload = 0
    @State private var gestureOrigin: CropPlacement?

    var body: some View {
        GeometryReader { geometry in
            let width = min(max(1, geometry.size.width - 34), max(1, geometry.size.height - 70) * session.aspect)
            let frame = CGSize(width: width, height: width / session.aspect)
            let center = CGPoint(x: geometry.size.width / 2, y: geometry.size.height / 2 - 9)

            ZStack(alignment: .bottomTrailing) {
                GalleryTheme.stage

                if let image {
                    ZStack {
                        preview(image, frame: frame, center: center)
                            .blur(radius: 13)
                            .opacity(0.51)
                        preview(image, frame: frame, center: center)
                            .mask { Rectangle().frame(width: frame.width, height: frame.height).position(center) }
                        Rectangle().strokeBorder(GalleryTheme.ink, lineWidth: 1.5)
                            .frame(width: frame.width, height: frame.height)
                            .position(center)
                            .allowsHitTesting(false)
                    }
                    .contentShape(Rectangle())
                    .gesture(cropGesture(frame: frame))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Crop frame")
                    .accessibilityIdentifier("crop-frame")
                    .accessibilityValue("\(Int((session.placement.zoom * 100).rounded())) percent zoom")
                    .accessibilityAdjustableAction { direction in
                        switch direction {
                        case .increment: adjust(by: 1.2, frame: frame)
                        case .decrement: adjust(by: 1 / 1.2, frame: frame)
                        @unknown default: break
                        }
                    }
                } else {
                    if failed {
                        Button("Retry loading photo") { failed = false; reload += 1 }
                            .buttonStyle(.bordered)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                }

                CropControl(ratio: session.ratioLabel) {
                    session.cycleRatio()
                    GalleryDiagnostics.record("crop.ratio \(session.ratioLabel)")
                }
                    .padding(12)
                    .zIndex(2)

                if image != nil && preparationFailed {
                    Button("Retry preparing photo") {
                        preparationFailed = false
                        reload += 1
                    }
                    .buttonStyle(.bordered)
                    .padding(12)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: GalleryTheme.stageRadius))
        .task(id: reload) {
            // Restore the original preview path. Editing input can take much longer
            // (for example with iCloud photos), and must not gate entry into Crop.
            GalleryDiagnostics.record("crop.preview.start")
            prepared = nil
            if image == nil {
                let preview = await PhotosMedia.image(asset, edge: 2048, download: true)
                guard !Task.isCancelled else {
                    GalleryDiagnostics.record("crop.preview.cancelled")
                    return
                }
                if let preview, preview.size.width > 0, preview.size.height > 0 {
                    session.sourceSize = preview.size
                    image = preview
                }
            }

            GalleryDiagnostics.record("crop.input.start preview=\(image != nil)")
            guard let preparation = await PhotosMedia.prepareCrop(asset), !Task.isCancelled else {
                if !Task.isCancelled {
                    failed = image == nil
                    preparationFailed = image != nil
                    GalleryDiagnostics.record("crop.input.unavailable")
                } else {
                    GalleryDiagnostics.record("crop.input.cancelled")
                }
                return
            }
            guard !Task.isCancelled, session.assetID == asset.localIdentifier else { return }
            // When available, use the display image paired with the full-size input.
            // Do not enable Save until an actual editable input and preview exist.
            if let display = preparation.input.displaySizeImage,
               display.size.width > 0, display.size.height > 0 {
                session.sourceSize = display.size
                image = display
            }
            if image != nil {
                prepared = preparation
                preparationFailed = false
                failed = false
                GalleryDiagnostics.record("crop.input.ready")
            } else {
                failed = true
                GalleryDiagnostics.record("crop.preview.unavailable")
            }
        }
        .onDisappear { GalleryDiagnostics.record("crop.editor.disappear") }
    }

    private func preview(_ image: UIImage, frame: CGSize, center: CGPoint) -> some View {
        let selection = session.selection
        let width = frame.width / selection.width
        let height = frame.height / selection.height
        return Image(uiImage: image)
            .resizable()
            .frame(width: width, height: height)
            .position(x: center.x + (0.5 - selection.midX) * width,
                      y: center.y + (0.5 - selection.midY) * height)
    }

    private func adjust(by factor: CGFloat, frame: CGSize) {
        let origin = session.placement
        session.move(from: origin, magnification: factor, translation: .zero, frame: frame)
        session.finishStep(from: origin)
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
