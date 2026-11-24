import Foundation
import Security

/// Nơi giữ bí mật (token, chat_id). Bản thật là Keychain; test dùng bản trong bộ nhớ.
nonisolated protocol SecretStore: Sendable {
    func get(_ key: String) -> String?
    func set(_ value: String, for key: String) -> Bool
    func remove(_ key: String)
    func allKeys() -> [String]
}

/// Keychain của iPhone: chỉ trên máy này, không vào bản sao lưu (`ThisDeviceOnly`), đọc được khi chạy nền sau lần mở khoá đầu.
nonisolated struct KeychainSecretStore: SecretStore {
    let service: String

    init(service: String = "vn.xeantoan.bot") { self.service = service }

    private func query(_ key: String? = nil) -> [String: Any] {
        var q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service]
        if let key { q[kSecAttrAccount as String] = key }
        return q
    }

    func get(_ key: String) -> String? {
        var q = query(key)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func set(_ value: String, for key: String) -> Bool {
        let data = Data(value.utf8)
        let update = SecItemUpdate(query(key) as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if update == errSecSuccess { return true }
        var add = query(key)
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    func remove(_ key: String) { SecItemDelete(query(key) as CFDictionary) }

    func allKeys() -> [String] {
        var q = query()
        q[kSecReturnAttributes as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitAll
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess,
              let items = out as? [[String: Any]] else { return [] }
        return items.compactMap { $0[kSecAttrAccount as String] as? String }
    }
}

/// Token bot và chat_id người thân. Mọi thứ nằm trong `SecretStore` (Keychain), không đụng UserDefaults.
nonisolated struct BotCredentialsStore: Sendable {
    let store: any SecretStore

    init(store: any SecretStore = KeychainSecretStore()) { self.store = store }

    private func tokenKey(_ p: RelativeMessage.Platform) -> String { "token.\(p)" }
    private func chatKey(_ p: RelativeMessage.Platform, _ relative: UUID) -> String {
        "chat.\(p).\(relative.uuidString)"
    }

    func token(_ platform: RelativeMessage.Platform) -> String? { store.get(tokenKey(platform)) }

    @discardableResult
    func saveToken(_ token: String, for platform: RelativeMessage.Platform) -> Bool {
        let clean = token.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return false }
        return store.set(clean, for: tokenKey(platform))
    }

    /// Mỗi người thân tối đa một chat cho mỗi nền tảng: lưu lại thì thay chat cũ.
    func chatID(_ platform: RelativeMessage.Platform, relative: UUID) -> String? {
        store.get(chatKey(platform, relative))
    }

    @discardableResult
    func saveChatID(_ chatID: String, for platform: RelativeMessage.Platform, relative: UUID) -> Bool {
        store.set(chatID, for: chatKey(platform, relative))
    }

    func removeChatID(_ platform: RelativeMessage.Platform, relative: UUID) {
        store.remove(chatKey(platform, relative))
    }

    /// "Gỡ bot": xoá token và mọi chat_id của nền tảng đó.
    func removeBot(_ platform: RelativeMessage.Platform) {
        store.remove(tokenKey(platform))
        let prefix = "chat.\(platform)."
        for key in store.allKeys() where key.hasPrefix(prefix) { store.remove(key) }
    }
}
