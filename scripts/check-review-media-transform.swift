import AVFoundation
import CoreGraphics
import Foundation

@main
struct ReviewMediaTransformRegression {
    static func main() async throws {
        func check(_ actual: @autoclosure () -> Bool, _ subject: String) {
            guard actual() else {
                FileHandle.standardError.write(Data("FAIL: \(subject)\n".utf8))
                exit(1)
            }
        }

        let natural = CGSize(width: 320, height: 240)
        let portrait = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 240, ty: 0)
        var edit = ReviewMediaTransform()
        check(!edit.hasChanges, "empty edit cannot create copy")
        check(edit.videoGeometry(natural: natural, preferred: portrait)?.renderedSize == CGSize(width: 240, height: 320),
              "existing metadata-oriented portrait stays upright")
        edit.rotateClockwise()
        check(edit.hasChanges, "explicit rotation enables save")
        check(edit.videoGeometry(natural: natural, preferred: portrait)?.renderedSize == natural,
              "rotation is relative to display orientation")
        let corner = CGPoint(x: 0, y: 0).applying(edit.videoGeometry(natural: natural, preferred: portrait)!.transform)
        check(corner == CGPoint(x: 320, y: 240), "upright source and requested turn compose in order")
        for _ in 0..<3 { edit.rotateClockwise() }
        check(!edit.hasChanges, "four turns restore the original state")
        edit.framing = .square
        let box = edit.videoGeometry(natural: natural, preferred: portrait)!
        check(box.renderedSize == CGSize(width: 240, height: 240), "crop is in displayed coordinates")
        check(CGPoint.zero.applying(box.transform) == CGPoint(x: 240, y: -40), "crop stays centered")
        edit.framing = .portrait
        let evenBox = edit.videoGeometry(natural: CGSize(width: 323, height: 239), preferred: .identity)!
        check(evenBox.renderedSize.width.truncatingRemainder(dividingBy: 2) == 0 &&
              evenBox.renderedSize.height.truncatingRemainder(dividingBy: 2) == 0, "odd source produces an encodable even crop")
        check(edit.videoGeometry(natural: .zero, preferred: .identity) == nil, "invalid dimensions cannot save")
        check(edit.videoGeometry(natural: natural, preferred: CGAffineTransform(a: 0, b: 0, c: 0, d: 0, tx: 0, ty: 0)) == nil, "singular metadata cannot save")
        print("PASS: 10 transform geometry and no-op fixtures")

        if CommandLine.arguments.count == 6 {
            let videoIn = URL(fileURLWithPath: CommandLine.arguments[1])
            let videoOut = URL(fileURLWithPath: CommandLine.arguments[2])
            let stillIn = URL(fileURLWithPath: CommandLine.arguments[3])
            let stillOut = URL(fileURLWithPath: CommandLine.arguments[4])
            let audioExpected = Int(CommandLine.arguments[5])!
            let initial = try Data(contentsOf: videoIn)
            let initialStill = try Data(contentsOf: stillIn)
            let source = try await ReviewVideoPreview.prepare(AVURLAsset(url: videoIn))
            check(source.audioTracks.count == audioExpected, "correct synthetic audio fixture")
            check(source.preferred.b != 0, "round-trip fixture has real orientation metadata")
            edit.rotateClockwise()
            edit.framing = .square
            try await source.exportCopy(selection: edit, to: videoOut)
            try ReviewImageCopy.export(stillIn, selection: edit, to: stillOut)
            let originalAfter = try Data(contentsOf: videoIn)
            let stillAfter = try Data(contentsOf: stillIn)
            check(initial == originalAfter && initialStill == stillAfter, "both original files are byte-identical")
            print("PASS: synthetic portrait video + audio and still copy round trip")
        }
    }
}
