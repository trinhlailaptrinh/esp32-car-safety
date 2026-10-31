import Foundation

nonisolated enum ProtocolV1 {
    static let version: UInt8 = 1
    static let statusFrameSize = 24
    static let logHeaderSize = 4
    static let logEntrySize = 8
}

/// Khung đọc được. Khác phiên bản thì không suy đoán dữ liệu, app báo cần cập nhật firmware.
nonisolated enum DecodedFrame<Payload: Equatable & Sendable>: Equatable, Sendable {
    case frame(Payload)
    case needsFirmwareUpdate(version: UInt8)
}

/// Đọc số little-endian. Bên gọi kiểm độ dài khung trước khi đọc.
nonisolated struct ByteReader {
    private let bytes: [UInt8]
    private var offset = 0

    init(_ bytes: [UInt8]) { self.bytes = bytes }

    mutating func u8() -> UInt8 {
        defer { offset += 1 }
        return bytes[offset]
    }

    mutating func u16() -> UInt16 {
        let low = UInt16(u8())
        return low | UInt16(u8()) << 8
    }

    mutating func i16() -> Int16 { Int16(bitPattern: u16()) }

    mutating func u32() -> UInt32 {
        let low = UInt32(u16())
        return low | UInt32(u16()) << 16
    }
}
