import Foundation
import Observation

/// Dựng địa chỉ `tel:` từ số trong danh bạ, vốn hay có dấu cách, dấu ngoặc và ký tự ẩn.
nonisolated enum PhoneDialer {
    static let ambulance = telURL("115")
    static let fire = telURL("114")

    static func telURL(_ phone: String) -> URL? {
        let kept = phone.filter { $0 == "+" || ("0"..."9").contains($0) }
        let digits = kept.filter { $0 != "+" }
        guard (3...15).contains(digits.count) else { return nil }
        return URL(string: "tel:" + (kept.hasPrefix("+") ? "+" : "") + digits)
    }
}

nonisolated struct EmergencyContact: Codable, Equatable, Identifiable, Sendable {
    var id = UUID()
    var name: String
    /// Giữ nguyên cách viết trong danh bạ để hiện cho người dùng.
    var phone: String

    var telURL: URL? { PhoneDialer.telURL(phone) }
}

/// Tối đa ba người thân, chỉ lưu trên iPhone này.
@MainActor
@Observable
final class EmergencyContacts {
    enum AddResult: Equatable {
        case added, full, duplicate, invalidPhone

        /// Lời giải thích khi không thêm được.
        var message: String? {
            switch self {
            case .added: nil
            case .full: "Đã đủ 3 người. Hãy xoá một người trước khi thêm."
            case .duplicate: "Số này đã có trong danh sách."
            case .invalidPhone: "Người này không có số gọi được. Hãy chọn số khác."
            }
        }
    }

    static let storageKey = "emergencyContacts"
    static let maxCount = 3
    static let maxNameLength = 40

    private(set) var contacts: [EmergencyContact] = []
    /// Dữ liệu đã lưu không đọc được, nên danh sách trống không có nghĩa là chưa từng thêm ai.
    private(set) var loadFailed = false

    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
        load()
    }

    var remaining: Int { max(0, Self.maxCount - contacts.count) }

    @discardableResult
    func add(name: String, phone: String) -> AddResult {
        guard let url = PhoneDialer.telURL(phone) else { return .invalidPhone }
        if contacts.contains(where: { $0.telURL == url }) { return .duplicate }
        guard remaining > 0 else { return .full }
        contacts.append(EmergencyContact(name: Self.displayName(name, phone: phone), phone: phone))
        save()
        return .added
    }

    func remove(id: EmergencyContact.ID) {
        contacts.removeAll { $0.id == id }
        save()
    }

    private func load() {
        guard let data = defaults.data(forKey: Self.storageKey) else { return }
        guard let saved = try? JSONDecoder().decode([EmergencyContact].self, from: data) else {
            loadFailed = true
            return
        }
        contacts = Array(saved.filter { $0.telURL != nil }.prefix(Self.maxCount))
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(contacts) else { return }
        defaults.set(data, forKey: Self.storageKey)
        loadFailed = false
    }

    private static func displayName(_ name: String, phone: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return phone.trimmingCharacters(in: .whitespacesAndNewlines) }
        return String(trimmed.prefix(maxNameLength)).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
