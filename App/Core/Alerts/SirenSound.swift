import Foundation

/// Tạo tiếng còi 2700 Hz (giống còi trên mạch) dạng WAV PCM 16 bit.
nonisolated enum SirenSound {
    /// Đổi tiếng thì đổi tên tệp: `installIfNeeded` không ghi đè tệp đã có.
    static let fileName = "coi-xe-an-toan-v1.wav"
    /// iOS bỏ tiếng thông báo dài từ 30 giây trở lên và thay bằng tiếng mặc định.
    static let notificationSeconds = 25.0

    private static let sampleRate = 22050
    private static let frequency = 2700.0

    /// Một chu kỳ bật/tắt để phát lặp. `nil` khi không có tiếng (mức NONE).
    static func loopWav(_ pattern: (on: Double, off: Double)) -> Data? {
        cycle(pattern).map { wav(pcm: $0) }
    }

    /// Lặp chu kỳ cho đủ `seconds`, không vượt quá: thông báo không tự lặp được.
    static func wav(_ pattern: (on: Double, off: Double), seconds: Double) -> Data? {
        guard let one = cycle(pattern), seconds > 0 else { return nil }
        let bytes = Int(seconds * Double(sampleRate)) * 2
        var pcm = Data(capacity: bytes)
        while pcm.count + one.count <= bytes { pcm.append(one) }
        return pcm.isEmpty ? nil : wav(pcm: pcm)
    }

    /// Ghi tiếng thông báo vào `library`/Sounds, nơi `UNNotificationSound(named:)` tìm tệp.
    /// Trả về đường dẫn tệp. Lỗi ghi thì thông báo dùng tiếng mặc định, không mất thông báo.
    @discardableResult
    static func installIfNeeded(library: URL) throws -> URL {
        let folder = library.appending(path: "Sounds", directoryHint: .isDirectory)
        let file = folder.appending(path: fileName)
        guard !FileManager.default.fileExists(atPath: file.path) else { return file }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        guard let data = wav(AlarmType.person.beepPattern, seconds: notificationSeconds) else { return file }
        try data.write(to: file, options: .atomic)
        return file
    }

    private static func cycle(_ p: (on: Double, off: Double)) -> Data? {
        let rate = Double(sampleRate)
        let onN = Int(p.on * rate), offN = Int(p.off * rate)
        guard onN > 0 else { return nil }
        let fade = min(200, onN / 4)
        var pcm = Data(capacity: (onN + offN) * 2)
        for i in 0..<onN {
            var amp = 0.8
            if i < fade { amp *= Double(i) / Double(fade) }
            if i > onN - fade { amp *= Double(onN - i) / Double(fade) }
            let sample = Int16(amp * sin(2 * .pi * frequency * Double(i) / rate) * Double(Int16.max))
            append(sample, to: &pcm)
        }
        pcm.append(Data(count: offN * 2))
        return pcm
    }

    private static func wav(pcm: Data) -> Data {
        var d = Data(capacity: 44 + pcm.count)
        let size = UInt32(pcm.count)
        d.append(contentsOf: Array("RIFF".utf8)); append(UInt32(36) + size, to: &d)
        d.append(contentsOf: Array("WAVEfmt ".utf8)); append(UInt32(16), to: &d)
        append(UInt16(1), to: &d); append(UInt16(1), to: &d)
        append(UInt32(sampleRate), to: &d); append(UInt32(sampleRate) * 2, to: &d)
        append(UInt16(2), to: &d); append(UInt16(16), to: &d)
        d.append(contentsOf: Array("data".utf8)); append(size, to: &d)
        d.append(pcm)
        return d
    }

    private static func append<T: FixedWidthInteger>(_ value: T, to data: inout Data) {
        withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
    }
}
