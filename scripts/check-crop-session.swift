import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

@main
struct CropSessionChecks {
    static func main() {
        let extent = CGRect(x: 0, y: 0, width: 4000, height: 3000)
        var crop = CropSession(assetID: "fixture", sourceSize: extent.size)
        let fresh = CropSession(assetID: "fixture", sourceSize: extent.size)
        precondition(crop.sessionID != fresh.sessionID)
        precondition(crop.ratioLabel == "3:2")
        crop.flipOrientation()
        precondition(crop.ratioLabel == "2:3")
        var pixels = crop.pixelRect(in: extent)
        precondition(extent.contains(pixels) && pixels.width * 3 == pixels.height * 2)
        crop.cycleRatio()
        precondition(crop.ratioLabel == "4:5")
        crop.flipOrientation()
        precondition(crop.ratioLabel == "5:4")
        pixels = crop.pixelRect(in: extent)
        precondition(extent.contains(pixels) && pixels.width * 4 == pixels.height * 5)
        crop.undo()
        precondition(crop.ratioLabel == "4:5")
        crop.undo()
        precondition(crop.ratioLabel == "2:3")
        crop.undo()
        precondition(crop.ratioLabel == "3:2")
        let origin = crop.placement
        crop.move(from: origin, magnification: 2, translation: CGSize(width: 10000, height: -10000),
                  frame: CGSize(width: 300, height: 200))
        crop.finishStep(from: origin)
        precondition(crop.placement.zoom == 2 && extent.contains(crop.pixelRect(in: extent)))
        crop.undo()
        precondition(crop.placement == origin)
        for _ in 0..<CropRatio.allCases.count {
            crop.cycleRatio()
            if crop.canFlipOrientation {
                crop.flipOrientation()
                if let sides = crop.ratioSides {
                    let r = crop.pixelRect(in: extent)
                    precondition(r.width * CGFloat(sides.height) == r.height * CGFloat(sides.width))
                }
            }
            precondition(extent.contains(crop.pixelRect(in: extent)))
        }
        print("Crop geometry, orientation, undo and session identity passed")
    }
}
