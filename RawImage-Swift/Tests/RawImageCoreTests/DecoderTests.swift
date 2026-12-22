import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import RawImageCore

private func be16(_ v: Int) -> [UInt8] { [UInt8(v >> 8 & 255), UInt8(v & 255)] }
private func be32(_ v: Int) -> [UInt8] { be16(v >> 16) + be16(v) }
private func le32(_ v: Int) -> [UInt8] { be32(v).reversed() }

private func psd(mode: Int, channels: Int, width: Int, height: Int, depth: Int = 8,
                 palette: [UInt8] = [], compression: Int = 0, body: [UInt8]) -> Data {
    Data(Array("8BPS".utf8) + be16(1) + [UInt8](repeating: 0, count: 6) + be16(channels)
        + be32(height) + be32(width) + be16(depth) + be16(mode)
        + be32(palette.count) + palette + be32(0) + be32(0) + be16(compression) + body)
}

private func xnb(format: Int, width: Int, height: Int, levels: Int = 1,
                 platform: Character = "w", flags: UInt8 = 0, body: [UInt8]) -> Data {
    // Over 127 characters, so the length prefix takes two bytes like in real files.
    let type = "Microsoft.Xna.Framework.Content.Texture2DReader, Microsoft.Xna.Framework.Graphics, "
        + "Version=4.0.0.0, Culture=neutral, PublicKeyToken=842cf8be1de50553"
    return Data(Array("XNB".utf8) + [platform.asciiValue!, 5, flags] + le32(0) + [1]
        + [UInt8(type.utf8.count & 127 | 128), UInt8(type.utf8.count >> 7)] + Array(type.utf8)
        + le32(0) + [0, 1] + le32(format) + le32(width) + le32(height) + le32(levels)
        + le32(body.count) + body)
}

private func temporaryURL(_ ext: String) -> URL {
    FileManager.default.temporaryDirectory.appending(path: UUID().uuidString + "." + ext)
}

@Suite struct PSDTests {
    @Test func rawRGBWithAlphaChannel() throws {
        let image = try PSDDecoder.decode(psd(mode: 3, channels: 4, width: 2, height: 1,
                                              body: [10, 20, 30, 40, 50, 60, 0, 0]))
        #expect(image.pixel(x: 0, y: 0) == RGBA(10, 30, 50))
        #expect(image.pixel(x: 1, y: 0) == RGBA(20, 40, 60))
    }

    @Test func rleSixteenBit() throws {
        // 2x1, 3 channels: a literal run, a repeat run, and a literal run with a no-op byte.
        let rows: [[UInt8]] = [[3, 10, 99, 20, 99], [253, 7], [128, 3, 1, 0, 2, 0]]
        let body = rows.flatMap { be16($0.count) } + rows.flatMap { $0 }
        let image = try PSDDecoder.decode(psd(mode: 3, channels: 3, width: 2, height: 1, depth: 16,
                                              compression: 1, body: body))
        #expect(image.pixel(x: 0, y: 0) == RGBA(10, 7, 1))
        #expect(image.pixel(x: 1, y: 0) == RGBA(20, 7, 2))
    }

    @Test func cmykLabGrayIndexed() throws {
        let cmyk = try PSDDecoder.decode(psd(mode: 4, channels: 5, width: 1, height: 1, body: [255, 0, 255, 255, 9]))
        #expect(cmyk.pixel(x: 0, y: 0) == RGBA(255, 0, 255))
        let lab = try PSDDecoder.decode(psd(mode: 9, channels: 3, width: 1, height: 1, body: [255, 128, 128]))
        #expect(lab.pixel(x: 0, y: 0)!.r >= 254)
        let gray = try PSDDecoder.decode(psd(mode: 1, channels: 1, width: 1, height: 1, body: [77]))
        #expect(gray.pixel(x: 0, y: 0) == RGBA(77, 77, 77))
        var palette = [UInt8](repeating: 0, count: 768)
        (palette[5], palette[261], palette[517]) = (1, 2, 3)
        let indexed = try PSDDecoder.decode(psd(mode: 2, channels: 1, width: 1, height: 1, palette: palette, body: [5]))
        #expect(indexed.pixel(x: 0, y: 0) == RGBA(1, 2, 3))
    }

    @Test func damagedFilesThrow() {
        let good = psd(mode: 3, channels: 3, width: 2, height: 2, body: [UInt8](repeating: 1, count: 12))
        for length in 0..<good.count {
            #expect(throws: ImageError.self) { try PSDDecoder.decode(good.prefix(length)) }
        }
        #expect(throws: ImageError.self) {
            try PSDDecoder.decode(psd(mode: 3, channels: 3, width: 0xFFFFFFFF, height: 0xFFFFFFFF, body: []))
        }
        #expect(throws: ImageError.self) {
            try PSDDecoder.decode(psd(mode: 3, channels: 3, width: 20000, height: 20000, body: []))
        }
    }
}

@Suite struct XNBTests {
    private func firstPixel(_ format: Int, _ body: [UInt8], platform: Character = "w") throws -> RGBA? {
        try XNBDecoder.decode(xnb(format: format, width: 1, height: 1, platform: platform, body: body))
            .pixel(x: 0, y: 0)
    }

    @Test func packedFormats() throws {
        #expect(try firstPixel(0, [1, 2, 3, 4]) == RGBA(1, 2, 3, 4))
        #expect(try firstPixel(1, [0x00, 0xF8]) == RGBA(255, 0, 0))
        #expect(try firstPixel(1, [0xF8, 0x00], platform: "x") == RGBA(255, 0, 0))
        #expect(try firstPixel(2, [0x1F, 0x80]) == RGBA(0, 0, 255))
        #expect(try firstPixel(3, [0xF0, 0x80]) == RGBA(0, 255, 0, 136))
        #expect(try firstPixel(12, [42]) == RGBA(0, 0, 0, 42))
    }

    @Test func dxt() throws {
        // Both endpoints red (c0 > c1 not required for DXT3/5), all indices 0.
        let red: [UInt8] = [0x00, 0xF8, 0x00, 0x00, 0, 0, 0, 0]
        #expect(try firstPixel(4, red) == RGBA(255, 0, 0))
        #expect(try firstPixel(5, [0x08, 0, 0, 0, 0, 0, 0, 0] + red) == RGBA(255, 0, 0, 136))
        #expect(try firstPixel(6, [200, 100, 1, 0, 0, 0, 0, 0] + red) == RGBA(255, 0, 0, 100))
        // c0 <= c1 selects DXT1's transparent mode.
        #expect(try firstPixel(4, [0, 0, 0, 0xF8, 3, 0, 0, 0]) == RGBA(0, 0, 0, 0))
    }

    @Test func mipmappedTextureUsesTopLevel() throws {
        let image = try XNBDecoder.decode(xnb(format: 12, width: 2, height: 2, levels: 2, body: [1, 2, 3, 4]))
        #expect(image.width == 2 && image.height == 2)
        #expect(image.pixel(x: 1, y: 1)?.a == 4)
    }

    @Test func rejectsBadFiles() {
        #expect(throws: ImageError.self) {
            try XNBDecoder.decode(xnb(format: 0, width: 1, height: 1, flags: 0x81, body: [1, 2, 3, 4]))
        }
        #expect(throws: ImageError.self) {
            try XNBDecoder.decode(xnb(format: 0, width: -1, height: 1, body: [1, 2, 3, 4]))
        }
        let good = xnb(format: 0, width: 1, height: 1, body: [1, 2, 3, 4])
        for length in 0..<good.count {
            #expect(throws: ImageError.self) { try XNBDecoder.decode(good.prefix(length)) }
        }
    }
}

@Suite struct ImageIOTests {
    private let sample = try! DecodedImage(
        width: 2, height: 2,
        pixels: Data([255, 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255, 255, 255, 255, 255]),
        prefersNearestNeighbor: true)

    @Test(arguments: [UTType.png, .bmp, .gif])
    func losslessRoundTrip(type: UTType) throws {
        let url = temporaryURL(type.preferredFilenameExtension!)
        defer { try? FileManager.default.removeItem(at: url) }
        try ImageExporter.export(sample, to: url, as: type)
        #expect(try ImageLoader.load(url).pixels == sample.pixels)
    }

    @Test func jpegFlattensOntoWhite() throws {
        let clear = try DecodedImage(width: 8, height: 8, pixels: Data(count: 256), prefersNearestNeighbor: true)
        let url = temporaryURL("jpg")
        defer { try? FileManager.default.removeItem(at: url) }
        try ImageExporter.export(clear, to: url, as: .jpeg)
        #expect(try ImageLoader.load(url).pixel(x: 4, y: 4) == RGBA(255, 255, 255))
    }

    @Test func straightAlphaSurvives() throws {
        let image = try DecodedImage(width: 1, height: 1, pixels: Data([200, 100, 50, 128]), prefersNearestNeighbor: true)
        let url = temporaryURL("png")
        defer { try? FileManager.default.removeItem(at: url) }
        try ImageExporter.export(image, to: url, as: .png)
        #expect(try ImageLoader.load(url).pixel(x: 0, y: 0) == RGBA(200, 100, 50, 128))
    }

    @Test func appliesExifOrientation() throws {
        let image = try DecodedImage(width: 3, height: 1, pixels: Data([255, 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255]),
                                     prefersNearestNeighbor: true)
        let url = temporaryURL("png")
        defer { try? FileManager.default.removeItem(at: url) }
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image.cgImage, [kCGImagePropertyOrientation: 6] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        let loaded = try ImageLoader.load(url)
        #expect(loaded.width == 1 && loaded.height == 3)
        #expect(loaded.pixel(x: 0, y: 0) == RGBA(255, 0, 0))
    }

    /// Cross-checks our PSD decoder against files written by Apple's encoder.
    @Test func decodesApplePSD() throws {
        let url = temporaryURL("psd")
        defer { try? FileManager.default.removeItem(at: url) }
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, "com.adobe.photoshop-image" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, sample.cgImage, nil)
        #expect(CGImageDestinationFinalize(destination))
        #expect(try PSDDecoder.decode(Data(contentsOf: url)).pixels == sample.pixels)
    }

    @Test func missingFileThrows() {
        #expect(throws: (any Error).self) { try ImageLoader.load(URL(filePath: "/nonexistent.png")) }
    }
}

@MainActor @Suite struct ViewportTests {
    private func viewport(image: CGSize) -> Viewport {
        let viewport = Viewport()
        viewport.resize(to: CGSize(width: 100, height: 100))
        viewport.showImage(size: image)
        return viewport
    }

    @Test func fitsLargeImagesOnly() {
        #expect(viewport(image: CGSize(width: 200, height: 50)).zoom == 0.5)
        let small = viewport(image: CGSize(width: 20, height: 20))
        #expect(small.zoom == 1)
        #expect(small.pixel(at: CGPoint(x: 10, y: 50)) == nil)
    }

    @Test func zoomKeepsAnchoredPixel() throws {
        let viewport = viewport(image: CGSize(width: 200, height: 200))
        let anchor = CGPoint(x: 20.5, y: 70.5)
        let before = try #require(viewport.pixel(at: anchor))
        viewport.zoom(to: 8, anchor: anchor)
        let after = try #require(viewport.pixel(at: anchor))
        #expect(before == after)
    }

    @Test func resizeRefitsUntilUserZooms() {
        let viewport = viewport(image: CGSize(width: 200, height: 200))
        viewport.resize(to: CGSize(width: 50, height: 50))
        #expect(viewport.zoom == 0.25)
        viewport.setZoom(2)
        viewport.resize(to: CGSize(width: 100, height: 100))
        #expect(viewport.zoom == 2)
        viewport.fitToWindow = false
        viewport.fitToWindow = true
        #expect(viewport.zoom == 0.5)
    }

    @Test func zoomOutNeverJumpsIn() {
        let viewport = viewport(image: CGSize(width: 10000, height: 10000))
        #expect(viewport.zoom == 0.01)
        viewport.zoom(to: 0.005, anchor: .zero)
        #expect(viewport.zoom == 0.01)
    }
}
