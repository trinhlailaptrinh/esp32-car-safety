import Foundation

/// Gieo một người thân giả đã nối bot giả cho `-mockRelative` (UI test, demo): hộp chọn danh bạ của
/// hệ thống không tự động hoá được. Chỉ chạy ở bản Mô phỏng, tin không đi ra mạng.
@MainActor
enum MockRelativeSeed {
    static let name = "Mẹ (thử)"
    static let phone = "0900000000"

    /// Trả về id người thân giả, hoặc `nil` nếu không thêm được. Gọi nhiều lần không thêm trùng.
    @discardableResult
    static func apply(contacts: EmergencyContacts, credentials: BotCredentialsStore) -> UUID? {
        contacts.add(name: name, phone: phone)
        guard let contact = contacts.contacts.first(where: { $0.phone == phone }) else { return nil }
        credentials.saveToken("mo-phong:token", for: .telegram)
        credentials.saveChatID("mo-phong", for: .telegram, relative: contact.id)
        return contact.id
    }

    /// `-uiTestReset`: đưa phần Báo người thân về như lần đầu mở app để mỗi UI test chạy độc lập
    /// (xoá đồng ý, bật/tắt, tên người dùng, xác nhận gửi thử và người thân giả cũ cùng bot giả).
    static func resetForUITests(defaults: UserDefaults, contacts: EmergencyContacts,
                                credentials: BotCredentialsStore) {
        for key in [RelativeAlertSettings.consentKey, RelativeAlertSettings.confirmationsKey,
                    ParkingLocator.enabledKey, RelativeAlertCoordinator.userNameKey,
                    RelativeAlertCoordinator.userPhoneKey] {
            defaults.removeObject(forKey: key)
        }
        for contact in contacts.contacts where contact.phone == phone {
            credentials.removeChatID(.telegram, relative: contact.id)
            contacts.remove(id: contact.id)
        }
        if credentials.token(.telegram) == "mo-phong:token" { credentials.removeBot(.telegram) }
    }
}
