import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum ImageExporter {
    /// macOS has no WebP encoder, so WebP can be opened but not exported.
    public static let contentTypes: [UTType] = [.png, .jpeg, .bmp, .gif]

    public static func export(_ image: DecodedImage, to url: URL, as type: UTType) throws {
        let source = type == .jpeg ? try flattened(image) : image.cgImage
        guard let destination = CGImageDestinationCreateWithURL(
            url as CFURL, type.identifier as CFString, 1, nil)
        else { throw ImageError.exportFailed }

        let options = [kCGImageDestinationLossyCompressionQuality: 0.95] as CFDictionary
        CGImageDestinationAddImage(destination, source, options)
        guard CGImageDestinationFinalize(destination) else { throw ImageError.exportFailed }
    }

    /// JPEG has no alpha channel; put transparent images on white.
    private static func flattened(_ image: DecodedImage) throws -> CGImage {
        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        guard let context = CGContext(
            data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: 0,
            space: DecodedImage.colorSpace, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { throw ImageError.exportFailed }
        context.setFillColor(.white)
        context.fill(rect)
        context.draw(image.cgImage, in: rect)
        guard let result = context.makeImage() else { throw ImageError.exportFailed }
        return result
    }
}
