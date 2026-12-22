import Foundation

/// Bounds-checked sequential reader. Every read throws instead of trapping, so
/// truncated or malicious files surface as an error.
struct ByteReader {
    private let bytes: [UInt8]
    private(set) var offset = 0

    init(_ data: Data) {
        bytes = [UInt8](data)
    }

    var remaining: Int { bytes.count - offset }

    mutating func skip(_ count: Int) throws {
        guard count >= 0, count <= remaining else { throw ImageError.truncated }
        offset += count
    }

    mutating func read(_ count: Int) throws -> ArraySlice<UInt8> {
        let start = offset
        try skip(count)
        return bytes[start..<offset]
    }

    mutating func u8() throws -> UInt8 {
        try read(1).first!
    }

    mutating func u16BE() throws -> Int {
        try read(2).reduce(0) { $0 << 8 | Int($1) }
    }

    mutating func u32BE() throws -> Int {
        try read(4).reduce(0) { $0 << 8 | Int($1) }
    }

    mutating func i32LE() throws -> Int {
        let value = try read(4).reversed().reduce(UInt32(0)) { $0 << 8 | UInt32($1) }
        return Int(Int32(bitPattern: value))
    }

    /// .NET `BinaryReader.Read7BitEncodedInt`.
    mutating func varint() throws -> Int {
        var value = 0
        for shift in stride(from: 0, to: 35, by: 7) {
            let byte = try u8()
            value |= Int(byte & 0x7f) << shift
            if byte & 0x80 == 0 { return value }
        }
        throw ImageError.invalid("Malformed integer")
    }
}
