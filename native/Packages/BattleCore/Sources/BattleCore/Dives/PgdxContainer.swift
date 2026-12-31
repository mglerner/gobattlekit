import Foundation
import zlib

/// Why a .pgdx file was refused.
public enum PgdxError: Error, Hashable, Sendable {
    /// Too short, or it does not start with "PGDX".
    case notPgdx
    /// The trailer is missing or gives another length.
    case truncated
    case unsupportedContainer(UInt32)
    case badHeader(String)
    case badSection(String, String)
    case nonZeroPadding
    /// A SCORES file, or a version this code does not know.
    case unsupportedFormat(String, version: Int)
    case missingSections([String])
    /// Intact, but its parts disagree with each other.
    case inconsistent(String)
    /// Intact, but not the file the manifest lists.
    case notAsPublished
    /// Intact, but made from another dive than the one asked for.
    case otherDive
}

/// The outer layer of a .pgdx file: a JSON header and named sections, each compressed and checksummed.
/// gopvpsim's docs/meta_export_format.md, "Container", is the spec; its `unpack` in scripts/meta_export.py is
/// the reference.
struct PgdxContainer {
    struct Section: Decodable {
        let name, dtype: String
        let shape: [Int]
        let offset, stored_bytes, raw_bytes: Int
        let crc32: UInt32
    }

    let headerJSON: Data
    let headerCRC: UInt32
    let format: String
    let version: Int
    private var sections: [String: (entry: Section, bytes: [UInt8])] = [:]

    private struct Header: Decodable {
        let format: String?
        let version: Int?
        let data_bytes: Int
        let sections: [Section]
    }

    /// - Parameter headerOnly: Leaves the sections unread and unchecked, which are nearly all of the work.
    init(_ data: Data, headerOnly: Bool = false) throws(PgdxError) {
        let preamble = 20, trailer = 8
        let bytes = [UInt8](data)
        func u32(at offset: Int) -> UInt32 {
            (0..<4).reduce(0) { $0 | UInt32(bytes[offset + $1]) << (8 * $1) }
        }

        guard bytes.count >= preamble + trailer, bytes.starts(with: Array("PGDX".utf8)) else { throw .notPgdx }
        let end = bytes.count - trailer
        guard bytes.suffix(4).elementsEqual("PEND".utf8), Int(u32(at: end)) == bytes.count else { throw .truncated }
        guard u32(at: 4) == 1 else { throw .unsupportedContainer(u32(at: 4)) }

        let storedHeader = Int(u32(at: 8))
        guard storedHeader <= end - preamble else { throw .badHeader("too long") }
        let headerEnd = preamble + storedHeader
        guard let json = Self.inflate(bytes[preamble..<headerEnd], size: Int(u32(at: 12))),
              Self.crc32(json) == u32(at: 16)
        else { throw .badHeader("damaged") }
        headerCRC = u32(at: 16)
        headerJSON = Data(json)

        let header: Header
        do { header = try JSONDecoder().decode(Header.self, from: headerJSON) } catch {
            throw .badHeader("\(error)")
        }
        format = header.format ?? ""
        version = header.version ?? 0

        let start = (headerEnd + 7) / 8 * 8
        guard start <= end, header.data_bytes == end - start else { throw .badHeader("wrong data length") }
        if headerOnly { return }
        for section in header.sections {
            guard section.offset >= 0, section.stored_bytes >= 0, section.offset <= end - start,
                  section.stored_bytes <= end - start - section.offset
            else { throw .badSection(section.name, "out of bounds") }
            let first = start + section.offset
            guard let raw = Self.inflate(bytes[first..<first + section.stored_bytes], size: section.raw_bytes),
                  Self.crc32(raw) == section.crc32
            else { throw .badSection(section.name, "damaged") }
            sections[section.name] = (section, raw)
        }

        var position = headerEnd
        for section in header.sections.sorted(by: { $0.offset < $1.offset }) {
            let first = start + section.offset
            if first > position, bytes[position..<first].contains(where: { $0 != 0 }) { throw .nonZeroPadding }
            position = max(position, first + section.stored_bytes)
        }
        if position < end, bytes[position..<end].contains(where: { $0 != 0 }) { throw .nonZeroPadding }
    }

    func require(_ names: [String]) throws(PgdxError) {
        let missing = names.filter { sections[$0] == nil }
        guard missing.isEmpty else { throw .missingSections(missing) }
    }

    func integers<T: FixedWidthInteger & BitwiseCopyable>(_ name: String, _ dtype: String, shape: [Int],
                                                         as _: T.Type) throws(PgdxError) -> [Int] {
        let raw = try bytes(name, dtype, shape: shape, itemSize: MemoryLayout<T>.size)
        return raw.withUnsafeBytes { buffer in
            stride(from: 0, to: buffer.count, by: MemoryLayout<T>.size).map {
                Int(T(littleEndian: buffer.loadUnaligned(fromByteOffset: $0, as: T.self)))
            }
        }
    }

    func doubles(_ name: String, shape: [Int]) throws(PgdxError) -> [Double] {
        let raw = try bytes(name, "f64", shape: shape, itemSize: 8)
        return raw.withUnsafeBytes { buffer in
            stride(from: 0, to: buffer.count, by: 8).map {
                Double(bitPattern: UInt64(littleEndian: buffer.loadUnaligned(fromByteOffset: $0, as: UInt64.self)))
            }
        }
    }

    /// Packed bits: the last dimension is a bit count, and each row of it fills whole bytes, high bit first.
    func bitRows(_ name: String, shape: [Int]) throws(PgdxError) -> [UInt8] {
        let bits = shape.last ?? 0
        let rowBytes = (bits + 7) / 8
        let raw = try bytes(name, "bits", shape: shape, itemShape: Array(shape.dropLast()) + [rowBytes], itemSize: 1)
        if bits % 8 != 0 {
            let padding = UInt8(0xFF >> (bits % 8))
            for last in stride(from: rowBytes - 1, to: raw.count, by: rowBytes) where raw[last] & padding != 0 {
                throw .badSection(name, "non-zero padding bits")
            }
        }
        return raw
    }

    private func bytes(_ name: String, _ dtype: String, shape: [Int], itemShape: [Int]? = nil,
                       itemSize: Int) throws(PgdxError) -> [UInt8] {
        guard let (entry, raw) = sections[name] else { throw .missingSections([name]) }
        guard entry.dtype == dtype else { throw .badSection(name, "dtype \(entry.dtype)") }
        guard entry.shape == shape else { throw .badSection(name, "shape \(entry.shape), not \(shape)") }
        guard raw.count == Self.product((itemShape ?? shape) + [itemSize]) else {
            throw .badSection(name, "wrong length")
        }
        return raw
    }

    /// Nil on overflow.
    private static func product(_ factors: [Int]) -> Int? {
        var product = 1
        for factor in factors {
            let (next, overflow) = product.multipliedReportingOverflow(by: factor)
            guard !overflow else { return nil }
            product = next
        }
        return product
    }

    private static func crc32(_ bytes: [UInt8]) -> UInt32 {
        bytes.withUnsafeBufferPointer { UInt32(zlib.crc32(0, $0.baseAddress, uInt($0.count))) }
    }

    /// Nil unless `stored` is exactly one zlib stream of exactly `size` bytes.
    private static func inflate(_ stored: ArraySlice<UInt8>, size: Int) -> [UInt8]? {
        // Deflate cannot expand more than 1032 times, so a false size cannot make this allocate much.
        guard size >= 0, size / 1032 <= stored.count else { return nil }
        var isValid = false
        let raw = [UInt8](unsafeUninitializedCapacity: size) { buffer, count in
            var written = uLongf(size), read = uLong(stored.count)
            let status = stored.withUnsafeBufferPointer {
                uncompress2(buffer.baseAddress, &written, $0.baseAddress, &read)
            }
            isValid = status == Z_OK && written == size && read == stored.count
            count = isValid ? size : 0
        }
        return isValid ? raw : nil
    }
}
