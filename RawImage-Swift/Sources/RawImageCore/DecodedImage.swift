import Accelerate
import CoreGraphics
import Foundation

public enum ImageError: LocalizedError, Equatable {
    case truncated
    case invalid(String)
    case unsupported(String)
    case exportFailed

    public var errorDescription: String? {
        switch self {
        case .truncated: "The file is truncated or damaged."
        case .invalid(let reason), .unsupported(let reason): reason
        case .exportFailed: "The image could not be written."
        }
    }
}

public struct RGBA: Equatable, Sendable {
    public var r, g, b, a: UInt8

    public init(_ r: UInt8, _ g: UInt8, _ b: UInt8, _ a: UInt8 = 255) {
        (self.r, self.g, self.b, self.a) = (r, g, b, a)
    }

    public var hex: String { String(format: "#%02X%02X%02X", r, g, b) }
}

/// A fully decoded image: straight-alpha sRGB RGBA8, plus a `CGImage` over the same bytes.
public struct DecodedImage: @unchecked Sendable { // CGImage and Data are immutable
    public let width: Int
    public let height: Int
    public let pixels: Data
    public let cgImage: CGImage
    /// Pixel-art-like formats stay crisp when magnified in the Auto filter mode.
    public let prefersNearestNeighbor: Bool

    static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    static let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue)
    /// Upper bound on decoded size, so corrupt headers cannot request absurd allocations.
    static let maxPixels = 1 << 29

    static func pixelCount(width: Int, height: Int) throws -> Int {
        guard width > 0, height > 0, width <= maxPixels, height <= maxPixels / width else {
            throw ImageError.invalid("Invalid image dimensions (\(width) × \(height)).")
        }
        return width * height
    }

    init(width: Int, height: Int, pixels: Data, prefersNearestNeighbor: Bool) throws {
        let count = try Self.pixelCount(width: width, height: height)
        guard pixels.count == count * 4,
              let provider = CGDataProvider(data: pixels as CFData),
              let image = CGImage(
                width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                bytesPerRow: width * 4, space: Self.colorSpace, bitmapInfo: Self.bitmapInfo,
                provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { throw ImageError.invalid("Could not create the image.") }

        self.width = width
        self.height = height
        self.pixels = pixels
        self.cgImage = image
        self.prefersNearestNeighbor = prefersNearestNeighbor
    }

    /// Converts any `CGImage` (palette, gray, CMYK, wide gamut, ...) to RGBA8.
    init(converting source: CGImage, prefersNearestNeighbor: Bool) throws {
        _ = try Self.pixelCount(width: source.width, height: source.height)
        guard let format = vImage_CGImageFormat(
            bitsPerComponent: 8, bitsPerPixel: 32,
            colorSpace: Self.colorSpace, bitmapInfo: Self.bitmapInfo)
        else { throw ImageError.invalid("Could not create the image.") }

        let buffer = try vImage_Buffer(cgImage: source, format: format)
        defer { buffer.free() }

        // vImage may pad its rows; store them tightly packed.
        let rowBytes = source.width * 4
        var pixels = Data(capacity: rowBytes * source.height)
        for row in 0..<source.height {
            let start = buffer.data.advanced(by: row * buffer.rowBytes)
            pixels.append(start.assumingMemoryBound(to: UInt8.self), count: rowBytes)
        }
        try self.init(width: source.width, height: source.height, pixels: pixels,
                      prefersNearestNeighbor: prefersNearestNeighbor)
    }

    public func pixel(x: Int, y: Int) -> RGBA? {
        guard x >= 0, y >= 0, x < width, y < height else { return nil }
        let i = pixels.startIndex + (y * width + x) * 4
        return RGBA(pixels[i], pixels[i + 1], pixels[i + 2], pixels[i + 3])
    }
}
