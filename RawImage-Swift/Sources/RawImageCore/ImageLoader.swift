import CoreGraphics
import Foundation
import ImageIO

public enum ImageLoader {
    public static let supportedExtensions: Set<String> =
        ["jpg", "jpeg", "png", "bmp", "gif", "webp", "psd", "xnb"]

    public static func isSupported(_ url: URL) -> Bool {
        supportedExtensions.contains(url.pathExtension.lowercased())
    }

    /// Image files directly inside `folder`, in Finder order.
    public static func images(in folder: URL) throws -> [URL] {
        try FileManager.default
            .contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            .filter(isSupported)
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    /// Synchronous and CPU-heavy: call off the main thread.
    public static func load(_ url: URL) throws -> DecodedImage {
        switch url.pathExtension.lowercased() {
        case "xnb":
            return try XNBDecoder.decode(Data(contentsOf: url))
        case "psd":
            do {
                return try PSDDecoder.decode(Data(contentsOf: url))
            } catch ImageError.unsupported(let reason) {
                // ImageIO covers some variants our decoder doesn't (ZIP, 1-bit, 32-bit).
                guard let image = try? loadWithImageIO(url, nearest: false) else {
                    throw ImageError.unsupported(reason)
                }
                return image
            }
        case let ext:
            return try loadWithImageIO(url, nearest: ext == "png" || ext == "gif")
        }
    }

    public static func thumbnail(_ url: URL, maxPixelSize: Int) -> CGImage? {
        if url.pathExtension.lowercased() == "xnb" {
            return try? load(url).cgImage
        }
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return orientedImage(source, maxPixelSize: maxPixelSize)
    }

    private static func loadWithImageIO(_ url: URL, nearest: Bool) throws -> DecodedImage {
        _ = try url.checkResourceIsReachable() // surfaces "no such file" / permission errors
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(source) > 0 else {
            throw ImageError.invalid("This is not a readable image file.")
        }
        // Animated images show their first frame.
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let orientation = properties?[kCGImagePropertyOrientation] as? Int ?? 1
        let image: CGImage?
        if orientation == 1 {
            image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        } else {
            // A full-size "thumbnail" is ImageIO's way to apply the EXIF rotation.
            let width = properties?[kCGImagePropertyPixelWidth] as? Int ?? 0
            let height = properties?[kCGImagePropertyPixelHeight] as? Int ?? 0
            image = orientedImage(source, maxPixelSize: max(width, height))
        }
        guard let image else { throw ImageError.invalid("The image could not be decoded.") }
        return try DecodedImage(converting: image, prefersNearestNeighbor: nearest)
    }

    private static func orientedImage(_ source: CGImageSource, maxPixelSize: Int) -> CGImage? {
        CGImageSourceCreateThumbnailAtIndex(source, 0, [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
        ] as CFDictionary)
    }
}
