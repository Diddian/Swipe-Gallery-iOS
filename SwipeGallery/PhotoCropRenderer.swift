import CoreImage
import ImageIO

enum PhotoCropRenderer {
    static func render(source: URL, orientation: Int32, crop: CropSession, output: URL) throws -> CGImage? {
        guard let original = CIImage(contentsOf: source, options: [.applyOrientationProperty: false]) else {
            throw RenderError.unreadablePhoto
        }
        let oriented = original.oriented(forExifOrientation: orientation)
        let bounds = oriented.extent.integral
        guard bounds.width > 0, bounds.height > 0, !bounds.isInfinite else { throw RenderError.unreadablePhoto }

        let region = crop.pixelRect(in: bounds)
        let cropped = oriented.cropped(to: region)
            .transformed(by: CGAffineTransform(translationX: -region.minX, y: -region.minY))
        let context = CIContext(options: [.cacheIntermediates: false])
        let color = CGColorSpace(name: CGColorSpace.displayP3) ?? CGColorSpaceCreateDeviceRGB()
        let quality = CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String)
        try context.writeJPEGRepresentation(of: cropped, to: output, colorSpace: color, options: [quality: 0.96])

        let factor = min(1, 150 / max(region.width, region.height))
        let thumbnail = cropped.transformed(by: CGAffineTransform(scaleX: factor, y: factor))
        return context.createCGImage(thumbnail, from: thumbnail.extent.integral)
    }

    private enum RenderError: Error { case unreadablePhoto }
}
