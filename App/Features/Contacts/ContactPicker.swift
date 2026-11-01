import Contacts
import ContactsUI
import SwiftUI

/// Mở bộ chọn danh bạ của iOS. Bộ chọn chạy ngoài app nên không cần xin quyền danh bạ.
/// Trình chiếu từ một controller nền vì nhúng thẳng vào sheet của SwiftUI thì bộ chọn có thể tự đóng ngay.
struct ContactPicker: UIViewControllerRepresentable {
    @Binding var isPresented: Bool
    let onPick: (_ name: String, _ phone: String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIViewController(context: Context) -> UIViewController { UIViewController() }

    func updateUIViewController(_ host: UIViewController, context: Context) {
        context.coordinator.parent = self
        guard isPresented, host.presentedViewController == nil else { return }
        let picker = CNContactPickerViewController()
        picker.delegate = context.coordinator
        picker.displayedPropertyKeys = [CNContactPhoneNumbersKey]
        picker.predicateForEnablingContact = NSPredicate(format: "phoneNumbers.@count > 0")
        // Một số thì chọn luôn, nhiều số thì mở thẻ để chọn số
        picker.predicateForSelectionOfContact = NSPredicate(format: "phoneNumbers.@count == 1")
        host.present(picker, animated: true)
    }

    final class Coordinator: NSObject, CNContactPickerDelegate {
        var parent: ContactPicker?

        func contactPickerDidCancel(_ picker: CNContactPickerViewController) {
            parent?.isPresented = false
        }

        func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) {
            finish(contact, phone: contact.phoneNumbers.first?.value.stringValue)
        }

        func contactPicker(_ picker: CNContactPickerViewController, didSelect property: CNContactProperty) {
            finish(property.contact, phone: (property.value as? CNPhoneNumber)?.stringValue)
        }

        private func finish(_ contact: CNContact, phone: String?) {
            parent?.isPresented = false
            guard let phone else { return }
            parent?.onPick(Self.name(of: contact), phone)
        }

        private static func name(of contact: CNContact) -> String {
            guard contact.areKeysAvailable([CNContactFormatter.descriptorForRequiredKeys(for: .fullName)]) else { return "" }
            return CNContactFormatter.string(from: contact, style: .fullName) ?? ""
        }
    }
}
