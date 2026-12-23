import Foundation

@main
struct CropSessionChecks {
    static func main() {
        let extent = CGRect(x: 0, y: 0, width: 4000, height: 3000)
        var crop = CropSession(assetID: "fixture", sourceSize: extent.size)
        let fresh = CropSession(assetID: "fixture", sourceSize: extent.size)
        var receipts = PhotoCropReceipts()
        precondition(!receipts.reserve(""))
        precondition(receipts.reserve("same-photo:v1"))
        precondition(!receipts.reserve("same-photo:v1"))
        precondition(receipts.reserve("other-photo:v5"))
        let persisted = try! JSONEncoder().encode(receipts)
        var relaunched = try! JSONDecoder().decode(PhotoCropReceipts.self, from: persisted)
        precondition(relaunched.blocks("same-photo:v1"))
        precondition(!relaunched.blocks("same-photo:v2"))
        precondition(relaunched.blocks("other-photo:v5"))
        precondition(!relaunched.clear("same-photo:v2"))
        precondition(relaunched.clear("same-photo:v1"))
        precondition(!relaunched.blocks("same-photo:v1"))
        precondition(relaunched.blocks("other-photo:v5"))
        let clearedReceipt = try! JSONDecoder().decode(PhotoCropReceipts.self, from: JSONEncoder().encode(relaunched))
        precondition(!clearedReceipt.blocks("same-photo:v1") && clearedReceipt.blocks("other-photo:v5"))
        var owned = CropSession(assetID: "same-photo", sourceSize: extent.size, sourceFingerprint: "photos-edit-v1")
        owned.rotateClockwise()
        precondition(owned.acceptsSource(assetID: "same-photo", fingerprint: "photos-edit-v1"))
        precondition(!owned.acceptsSource(assetID: "same-photo", fingerprint: "photos-edit-v2"))
        precondition(!owned.acceptsSource(assetID: "different-photo", fingerprint: "photos-edit-v1"))
        precondition(!owned.acceptsSource(assetID: "same-photo", fingerprint: ""))
        let reload = CropSession(assetID: "same-photo", sourceSize: extent.size, sourceFingerprint: "photos-edit-v2")
        precondition(reload.sessionID != owned.sessionID)
        precondition(reload.placement.quarterTurns == 0 && owned.placement.quarterTurns == 1)
        precondition(reload.acceptsSource(assetID: "same-photo", fingerprint: "photos-edit-v2"))
        precondition(!reload.acceptsSource(assetID: "same-photo", fingerprint: "photos-edit-v1"))
        precondition(crop.sessionID != fresh.sessionID)
        precondition(crop.ratioLabel == "3:2")
        crop.flipOrientation()
        precondition(crop.ratioLabel == "2:3")
        var pixels = crop.pixelRect(in: extent)
        precondition(extent.contains(pixels) && pixels.width * 3 == pixels.height * 2)
        crop.cycleTemplate()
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
            crop.cycleTemplate()
            if crop.canFlipOrientation {
                crop.flipOrientation()
                if let sides = crop.ratioSides {
                    let r = crop.pixelRect(in: extent)
                    precondition(r.width * CGFloat(sides.height) == r.height * CGFloat(sides.width))
                }
            }
            precondition(extent.contains(crop.pixelRect(in: extent)))
        }
        var direct = CropSession(assetID: "rotated", sourceSize: extent.size)
        precondition(direct.placement.mode == .locked && direct.ratioLabel == "3:2")
        direct.cycleFrameMode()
        precondition(direct.placement.mode == .freeform && direct.aspect == 1.5 && direct.presetLabel == "3:2")
        let beforeReshape = direct.placement
        let canvas = CGSize(width: 350, height: 525)
        let fullGuide = CropGuideGeometry(session: direct, media: extent.size, in: canvas)
        direct.reshapeFreeform(from: beforeReshape, translation: CGSize(width: -30, height: -20),
                               frame: CGSize(width: 300, height: 200))
        let smallerGuide = CropGuideGeometry(session: direct, media: extent.size, in: canvas)
        precondition(abs(smallerGuide.guide.width / fullGuide.guide.width - 0.8) < 0.001)
        precondition(abs(smallerGuide.guide.height / fullGuide.guide.height - 0.8) < 0.001)
        precondition(smallerGuide.imageSize == fullGuide.imageSize, "resizing guide does not zoom photo")
        direct.reshapeFreeform(from: beforeReshape, translation: CGSize(width: 40, height: 0),
                               frame: CGSize(width: 300, height: 200))
        direct.finishStep(from: beforeReshape)
        precondition(direct.aspect > 1.5 && direct.ratioSides == nil)
        let custom = direct.aspect
        direct.cycleFrameMode()
        precondition(direct.placement.mode == .original && direct.aspect == 4.0 / 3.0 && direct.presetLabel == "3:2")
        direct.cycleFrameMode()
        precondition(direct.placement.mode == .locked && direct.ratioLabel == "3:2")
        direct.cycleFrameMode()
        precondition(direct.aspect == custom, "cycling does not throw away the user's freeform shape")
        direct.cycleTemplate()
        precondition(direct.placement.mode == .locked && direct.presetLabel == "5:4", "Top template always advances; selecting it locks the frame")

        let initialHeading = direct.placement
        direct.move(from: initialHeading, magnification: 2, translation: CGSize(width: 30, height: -30),
                    frame: CGSize(width: 300, height: 240))
        direct.finishStep(from: initialHeading)
        let angled = direct.placement
        direct.rotateClockwise()
        precondition(direct.placement.quarterTurns == 1 && direct.ratioLabel == "4:5")
        precondition(abs(direct.placement.center.x - (1 - angled.center.y)) < 0.0001)
        precondition(abs(direct.placement.center.y - angled.center.x) < 0.0001)
        let rotated = CGRect(origin: .zero, size: direct.orientedSize(extent.size))
        let cropped = direct.pixelRect(in: rotated)
        precondition(rotated.size == CGSize(width: 3000, height: 4000))
        precondition(rotated.contains(cropped) && cropped.width * 5 == cropped.height * 4)
        let geometry = CropGuideGeometry(session: direct, media: extent.size, in: canvas)
        precondition(abs(geometry.guide.width / geometry.guide.height - cropped.width / cropped.height) < 0.001)
        direct.undo()
        precondition(direct.placement == angled)

        var orientation = CropSession(assetID: "orientation", sourceSize: extent.size)
        precondition(orientation.templateControlLabel == "3:2")
        precondition(orientation.nextOrientationLabel == "Portrait" && orientation.orientationLabel == "Landscape")
        orientation.flipOrientation()
        precondition(orientation.templateControlLabel == "2:3" && orientation.placement.quarterTurns == 0)
        precondition(orientation.nextOrientationLabel == "Landscape")
        orientation.cycleFrameMode()
        precondition(!orientation.canFlipOrientation && orientation.templateControlLabel == "4:5")
        precondition(orientation.templateControlAccessibilityValue == "Freeform; next preset 4:5")
        let workingFreeform = orientation.placement
        orientation.flipOrientation()
        precondition(orientation.placement == workingFreeform)
        orientation.cycleFrameMode()
        precondition(orientation.templateControlAccessibilityValue == "Original; next preset 4:5")
        let displayedNext = orientation.templateControlLabel
        orientation.cycleTemplate()
        precondition(orientation.placement.mode == .locked && orientation.presetLabel == displayedNext)
        for _ in 0..<4 { orientation.cycleTemplate() }
        precondition(orientation.presetLabel == "1:1" && !orientation.canFlipOrientation)
        let square = orientation.placement
        orientation.flipOrientation()
        precondition(orientation.placement == square)
        orientation.undo()
        precondition(orientation.presetLabel == "9:16" && orientation.placement.quarterTurns == 0)

        print("Crop geometry, mode cycle, freeform, template, rotate, preview/export and undo passed")
    }
}
