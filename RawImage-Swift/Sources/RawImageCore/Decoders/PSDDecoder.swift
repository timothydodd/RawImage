import Foundation

/// Decodes the flattened composite stored at the end of a Photoshop document.
/// Layers are not read, and alpha channels are ignored.
enum PSDDecoder {
    private enum ColorMode: Int {
        case grayscale = 1, indexed = 2, rgb = 3, cmyk = 4, multichannel = 7, duotone = 8, lab = 9
    }

    static func decode(_ data: Data) throws -> DecodedImage {
        var reader = ByteReader(data)

        // Header
        guard try reader.read(4).elementsEqual("8BPS".utf8) else {
            throw ImageError.invalid("This is not a Photoshop file.")
        }
        guard try reader.u16BE() == 1 else {
            throw ImageError.unsupported("Large Photoshop documents (PSB) are not supported.")
        }
        try reader.skip(6)
        let channels = try reader.u16BE()
        let height = try reader.u32BE()
        let width = try reader.u32BE()
        let depth = try reader.u16BE()
        let modeValue = try reader.u16BE()

        guard let mode = ColorMode(rawValue: modeValue) else {
            throw ImageError.unsupported("Unsupported Photoshop color mode (\(modeValue)).")
        }
        guard depth == 8 || depth == 16 else {
            throw ImageError.unsupported("Unsupported Photoshop bit depth (\(depth)).")
        }
        let pixelCount = try DecodedImage.pixelCount(width: width, height: height)

        // Palette, then image resources and layers, neither of which the composite needs.
        let palette = Array(try reader.read(reader.u32BE()))
        try reader.skip(reader.u32BE())
        try reader.skip(reader.u32BE())

        let needed = switch mode {
        case .grayscale, .duotone, .indexed: 1
        case .rgb, .lab: 3
        case .cmyk: 4
        case .multichannel: min(channels, 4)
        }
        guard channels >= needed, channels <= 56, mode != .multichannel || channels >= 3 else {
            throw ImageError.invalid("The Photoshop file has too few channels.")
        }

        let planes = try readPlanes(
            &reader, count: needed, channels: channels,
            width: width, height: height, bytesPerSample: depth / 8)

        var pixels = Data(count: pixelCount * 4)
        func fill(_ color: (Int) -> (UInt8, UInt8, UInt8)) {
            pixels.withUnsafeMutableBytes { out in
                for i in 0..<pixelCount {
                    let (r, g, b) = color(i)
                    out[i * 4] = r
                    out[i * 4 + 1] = g
                    out[i * 4 + 2] = b
                    out[i * 4 + 3] = 255
                }
            }
        }

        switch mode {
        case .grayscale, .duotone:
            let gray = planes[0]
            fill { (gray[$0], gray[$0], gray[$0]) }
        case .indexed:
            guard palette.count >= 768 else { throw ImageError.invalid("The Photoshop palette is missing.") }
            let index = planes[0]
            fill { i in
                let entry = Int(index[i])
                return (palette[entry], palette[entry + 256], palette[entry + 512])
            }
        case .rgb:
            let (r, g, b) = (planes[0], planes[1], planes[2])
            fill { (r[$0], g[$0], b[$0]) }
        case .cmyk, .multichannel:
            // Ink is stored inverted (255 = none), so RGB is simply ink × black.
            let (c, m, y) = (planes[0], planes[1], planes[2])
            let k = planes.count > 3 ? planes[3] : nil
            fill { i in
                let black = k.map { Int($0[i]) } ?? 255
                func mix(_ ink: UInt8) -> UInt8 { UInt8((Int(ink) * black + 127) / 255) }
                return (mix(c[i]), mix(m[i]), mix(y[i]))
            }
        case .lab:
            let (l, a, b) = (planes[0], planes[1], planes[2])
            fill { labToRGB(l: Double(l[$0]) * 100 / 255, a: Double(a[$0]) - 128, b: Double(b[$0]) - 128) }
        }

        return try DecodedImage(width: width, height: height, pixels: pixels, prefersNearestNeighbor: false)
    }

    /// Reads the first `count` channels, reduced to 8 bits per sample.
    private static func readPlanes(
        _ reader: inout ByteReader, count: Int, channels: Int,
        width: Int, height: Int, bytesPerSample: Int
    ) throws -> [[UInt8]] {
        let rowBytes = width * bytesPerSample
        let compression = try reader.u16BE()

        switch compression {
        case 0:
            // Validate before allocating anything proportional to the header's dimensions.
            guard reader.remaining >= rowBytes * height * count else { throw ImageError.truncated }
            return try (0..<count).map { _ in
                highBytes(Array(try reader.read(rowBytes * height)), bytesPerSample)
            }
        case 1:
            // PackBits, preceded by a table with the compressed size of every row.
            let sizes = Array(try reader.read(height * channels * 2))
            return try (0..<count).map { channel in
                var plane: [UInt8] = []
                plane.reserveCapacity(rowBytes * height)
                for row in 0..<height {
                    let entry = (channel * height + row) * 2
                    let packed = try reader.read(Int(sizes[entry]) << 8 | Int(sizes[entry + 1]))
                    try unpackBits(packed, into: &plane, count: rowBytes)
                }
                return highBytes(plane, bytesPerSample)
            }
        case 2, 3:
            throw ImageError.unsupported("ZIP-compressed Photoshop images are not supported.")
        default:
            throw ImageError.invalid("Unknown Photoshop compression (\(compression)).")
        }
    }

    /// Samples are big-endian, so the first byte is the most significant.
    private static func highBytes(_ bytes: [UInt8], _ bytesPerSample: Int) -> [UInt8] {
        bytesPerSample == 1 ? bytes : stride(from: 0, to: bytes.count, by: bytesPerSample).map { bytes[$0] }
    }

    private static func unpackBits(_ packed: ArraySlice<UInt8>, into output: inout [UInt8], count: Int) throws {
        let end = output.count + count
        var i = packed.startIndex
        while output.count < end {
            guard i < packed.endIndex else { throw ImageError.truncated }
            let control = Int(packed[i])
            i += 1
            if control == 128 { continue }

            let length = control < 128 ? control + 1 : 257 - control
            let consumed = control < 128 ? length : 1
            guard i + consumed <= packed.endIndex, output.count + length <= end else { throw ImageError.truncated }
            if control < 128 {
                output.append(contentsOf: packed[i..<(i + length)])
            } else {
                output.append(contentsOf: repeatElement(packed[i], count: length))
            }
            i += consumed
        }
    }

    private static func labToRGB(l: Double, a: Double, b: Double) -> (UInt8, UInt8, UInt8) {
        func linear(_ t: Double) -> Double {
            let cube = t * t * t
            return cube > 0.008856 ? cube : (t - 16.0 / 116.0) / 7.787
        }
        func gamma(_ v: Double) -> UInt8 {
            let encoded = v > 0.0031308 ? 1.055 * pow(v, 1 / 2.4) - 0.055 : 12.92 * v
            return UInt8(min(max(encoded * 255, 0), 255).rounded())
        }
        let fy = (l + 16) / 116
        let x = 0.95047 * linear(fy + a / 500)
        let y = linear(fy)
        let z = 1.08883 * linear(fy - b / 200)
        return (
            gamma(x * 3.2406 - y * 1.5372 - z * 0.4986),
            gamma(x * -0.9689 + y * 1.8758 + z * 0.0415),
            gamma(x * 0.0557 - y * 0.2040 + z * 1.0570)
        )
    }
}
