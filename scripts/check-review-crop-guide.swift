import Foundation
import CoreGraphics

@main
struct ReviewCropGuideRegression {
    static func main() {
        let cases = [
            (CGSize(width: 440, height: 640), CGSize(width: 4032, height: 3024)),
            (CGSize(width: 320, height: 382), CGSize(width: 3024, height: 4032)),
            (CGSize(width: 650, height: 450), CGSize(width: 3840, height: 2160)),
        ]
        for (viewport, media) in cases {
            var session = CropSession(assetID: "synthetic", sourceSize: media)
            let fit = ReviewZoomViewport.fittedContent(media: media, in: viewport)
            for _ in CropRatio.allCases {
                let atEntry = CropGuideGeometry(session: session, media: media, in: viewport)
                precondition(atEntry.imageSize == fit)
                precondition(atEntry.imageCenter == CGPoint(x: viewport.width / 2, y: viewport.height / 2))
                precondition(abs(atEntry.guide.width / atEntry.guide.height - session.aspect) < 0.00001)
                let origin = session.placement
                session.move(from: origin, magnification: 2, translation: CGSize(width: 20, height: 12),
                             frame: atEntry.guide.size)
                session.finishStep(from: origin)
                let adjusted = CropGuideGeometry(session: session, media: media, in: viewport)
                precondition(adjusted.guide == atEntry.guide, "The guide may not jump when pinching")
                precondition(adjusted.imageSize.width == fit.width * 2)
                let selected = session.selection
                precondition(abs((adjusted.imageCenter.x + (selected.midX - 0.5) * adjusted.imageSize.width) -
                                 adjusted.guide.midX) < 0.001)
                session.undo()
                let restored = CropGuideGeometry(session: session, media: media, in: viewport)
                precondition(restored.imageCenter == atEntry.imageCenter && restored.imageSize == fit)
                session.cycleTemplate()
            }
        }
        print("PASS \(cases.count * CropRatio.allCases.count) crop-guide combinations: fitted entry, guide stability and undo")
    }
}
