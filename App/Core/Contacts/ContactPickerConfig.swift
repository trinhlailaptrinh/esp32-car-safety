import Contacts
import ContactsUI

/// Cấu hình bộ chọn danh bạ của iOS cho màn Người thân.
enum ContactPickerConfig {
    /// Không làm mờ ai: người dùng thấy tên mình bị mờ (thẻ chưa có số) mà không biết vì sao.
    /// Cho chọn mọi người; người không có số nhận lời giải thích sau khi chọn.
    static let enablingPredicate: NSPredicate? = nil

    /// Không có số hoặc một số thì chọn luôn; nhiều số thì mở thẻ để chọn số.
    static let selectionPredicate: NSPredicate? = NSPredicate(format: "phoneNumbers.@count <= 1")

    static func makePicker() -> CNContactPickerViewController {
        let picker = CNContactPickerViewController()
        picker.displayedPropertyKeys = [CNContactPhoneNumbersKey]
        picker.predicateForEnablingContact = enablingPredicate
        picker.predicateForSelectionOfContact = selectionPredicate
        return picker
    }

    /// Số dùng để thêm: số đã chọn trên thẻ, hoặc số đầu tiên; không có số thì chuỗi rỗng
    /// để EmergencyContacts.add trả về .invalidPhone kèm lời giải thích.
    static func pickedPhone(_ contact: CNContact, chosen: String?) -> String {
        chosen ?? contact.phoneNumbers.first?.value.stringValue ?? ""
    }
}
