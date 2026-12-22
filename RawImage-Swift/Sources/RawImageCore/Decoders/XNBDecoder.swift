import Foundation

/// Decodes uncompressed XNA 4.0 `Texture2D` assets. Only the top mip level is read.
enum XNBDecoder {
    private enum Format: Int {
        case color = 0, bgr565, bgra5551, bgra4444, dxt1, dxt3, dxt5
        case alpha8 = 12
    }

    static func decode(_ data: Data) throws -> DecodedImage {
        var reader = ByteReader(data)

        guard try reader.read(3).elementsEqual("XNB".utf8) else {
            throw ImageError.invalid("This is not an XNB file.")
        }
        let platform = try reader.u8()
        guard "wmx".utf8.contains(platform) else {
            throw ImageError.unsupported("Unsupported XNB target platform.")
        }
        guard try reader.u8() == 5 else {
            throw ImageError.unsupported("Unsupported XNB version.")
        }
        guard try reader.u8() & 0xC0 == 0 else { // 0x80 = LZX, 0x40 = LZ4
            throw ImageError.unsupported("Compressed XNB files are not supported.")
        }
        try reader.skip(4) // total length

        // Type readers; the texture reader must be the primary asset's.
        var typeNames: [String] = []
        for _ in 0..<(try reader.varint()) {
            typeNames.append(String(decoding: try reader.read(reader.varint()), as: UTF8.self))
            try reader.skip(4) // reader version
        }
        _ = try reader.varint() // shared resource count
        let typeID = try reader.varint() // 1-based, 0 = null
        guard typeNames.indices.contains(typeID - 1), typeNames[typeID - 1].contains("Texture2DReader") else {
            throw ImageError.unsupported("This XNB file does not contain a texture.")
        }

        let formatValue = try reader.i32LE()
        guard let format = Format(rawValue: formatValue) else {
            throw ImageError.unsupported("Unsupported XNB pixel format (\(formatValue)).")
        }
        let width = try reader.i32LE()
        let height = try reader.i32LE()
        guard try reader.i32LE() > 0 else { throw ImageError.invalid("The XNB texture is empty.") }
        let source = Array(try reader.read(reader.i32LE()))

        let pixels = try decodePixels(source, format: format, width: width, height: height,
                                      bigEndian: platform == UInt8(ascii: "x"))
        return try DecodedImage(width: width, height: height, pixels: pixels, prefersNearestNeighbor: true)
    }

    private static func decodePixels(
        _ source: [UInt8], format: Format, width: Int, height: Int, bigEndian: Bool
    ) throws -> Data {
        let count = try DecodedImage.pixelCount(width: width, height: height)
        let blocksWide = (width + 3) / 4
        let blocks = blocksWide * ((height + 3) / 4)
        let expected = switch format {
        case .color: count * 4
        case .bgr565, .bgra5551, .bgra4444: count * 2
        case .alpha8: count
        case .dxt1: blocks * 8
        case .dxt3, .dxt5: blocks * 16
        }
        guard source.count >= expected else { throw ImageError.truncated }

        var output = [UInt8](repeating: 0, count: count * 4)
        func put(_ index: Int, _ color: RGBA) {
            output[index * 4] = color.r
            output[index * 4 + 1] = color.g
            output[index * 4 + 2] = color.b
            output[index * 4 + 3] = color.a
        }
        func word(_ offset: Int) -> Int {
            bigEndian
                ? Int(source[offset]) << 8 | Int(source[offset + 1])
                : Int(source[offset + 1]) << 8 | Int(source[offset])
        }

        switch format {
        case .color:
            for i in 0..<count {
                let p = i * 4
                put(i, bigEndian
                    ? RGBA(source[p + 1], source[p + 2], source[p + 3], source[p]) // Xbox stores ARGB
                    : RGBA(source[p], source[p + 1], source[p + 2], source[p + 3]))
            }
        case .alpha8:
            for i in 0..<count { put(i, RGBA(0, 0, 0, source[i])) }
        case .bgr565:
            for i in 0..<count { put(i, rgb565(word(i * 2))) }
        case .bgra5551:
            for i in 0..<count {
                let v = word(i * 2)
                put(i, RGBA(expand(v >> 10, 5), expand(v >> 5, 5), expand(v, 5), v & 0x8000 != 0 ? 255 : 0))
            }
        case .bgra4444:
            for i in 0..<count {
                let v = word(i * 2)
                put(i, RGBA(expand(v >> 8, 4), expand(v >> 4, 4), expand(v, 4), expand(v >> 12, 4)))
            }
        case .dxt1, .dxt3, .dxt5:
            let blockSize = format == .dxt1 ? 8 : 16
            for block in 0..<blocks {
                let start = block * blockSize
                let words = (0..<(blockSize / 2)).map { word(start + $0 * 2) }
                let texels = decodeBlock(words, format: format)
                let (originX, originY) = (block % blocksWide * 4, block / blocksWide * 4)
                for t in 0..<16 {
                    let (x, y) = (originX + t % 4, originY + t / 4)
                    if x < width, y < height { put(y * width + x, texels[t]) }
                }
            }
        }
        return Data(output)
    }

    /// Scales the low `bits` of `value` to the full 0...255 range.
    private static func expand(_ value: Int, _ bits: Int) -> UInt8 {
        let limit = (1 << bits) - 1
        return UInt8(((value & limit) * 255 + limit / 2) / limit)
    }

    private static func rgb565(_ v: Int) -> RGBA {
        RGBA(expand(v >> 11, 5), expand(v >> 5, 6), expand(v, 5))
    }

    /// Decodes one 4×4 S3TC block given as little-endian 16-bit words.
    private static func decodeBlock(_ words: [Int], format: Format) -> [RGBA] {
        let color = words.suffix(4).map { $0 }
        let (c0, c1) = (rgb565(color[0]), rgb565(color[1]))
        func blend(_ wa: Int, _ wb: Int) -> RGBA {
            func mix(_ a: UInt8, _ b: UInt8) -> UInt8 { UInt8((Int(a) * wa + Int(b) * wb) / (wa + wb)) }
            return RGBA(mix(c0.r, c1.r), mix(c0.g, c1.g), mix(c0.b, c1.b))
        }
        let opaque = format != .dxt1 || color[0] > color[1]
        let palette = opaque
            ? [c0, c1, blend(2, 1), blend(1, 2)]
            : [c0, c1, blend(1, 1), RGBA(0, 0, 0, 0)]
        let indices = color[2] | color[3] << 16

        var texels = (0..<16).map { palette[indices >> ($0 * 2) & 3] }

        if format == .dxt3 {
            for t in 0..<16 { texels[t].a = expand(words[t / 4] >> (t % 4 * 4), 4) }
        } else if format == .dxt5 {
            let (a0, a1) = (words[0] & 0xff, words[0] >> 8)
            let alphas = a0 > a1
                ? [a0, a1] + (1...6).map { ((7 - $0) * a0 + $0 * a1) / 7 }
                : [a0, a1] + (1...4).map { ((5 - $0) * a0 + $0 * a1) / 5 } + [0, 255]
            let bits = words[1] | words[2] << 16 | words[3] << 32
            for t in 0..<16 { texels[t].a = UInt8(alphas[bits >> (t * 3) & 7]) }
        }
        return texels
    }
}
