import Contacts
import XCTest
@testable import App

/// Bộ chọn danh bạ: không làm mờ ai (người không có số được báo lý do thay vì bị mờ),
/// người có 0 hoặc 1 số chọn luôn, người có nhiều số mở thẻ để chọn số.
@MainActor
final class ContactPickerConfigTests: XCTestCase {
    private func contact(phones: [String]) -> CNContact {
        let c = CNMutableContact()
        c.givenName = "Mẹ"
        c.phoneNumbers = phones.map { CNLabeledValue(label: CNLabelPhoneNumberMobile, value: CNPhoneNumber(stringValue: $0)) }
        return c
    }

    func testDoesNotDisableAnyContact() {
        XCTAssertNil(ContactPickerConfig.enablingPredicate)
        let picker = ContactPickerConfig.makePicker()
        XCTAssertNil(picker.predicateForEnablingContact)
    }

    func testSelectsDirectlyWithZeroOrOneNumber() throws {
        let selection = try XCTUnwrap(ContactPickerConfig.selectionPredicate)
        XCTAssertTrue(selection.evaluate(with: contact(phones: [])))
        XCTAssertTrue(selection.evaluate(with: contact(phones: ["0901 000 001"])))
        XCTAssertFalse(selection.evaluate(with: contact(phones: ["0901000001", "0901000002"])))
        XCTAssertEqual(ContactPickerConfig.makePicker().predicateForSelectionOfContact, selection)
    }

    func testContactWithoutNumberGivesMessage() {
        let suite = "ContactPickerConfigTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = EmergencyContacts(defaults: defaults)

        let phone = ContactPickerConfig.pickedPhone(contact(phones: []), chosen: nil)
        let result = store.add(name: "Mẹ", phone: phone)
        XCTAssertEqual(result, .invalidPhone)
        XCTAssertNotNil(result.message)
        XCTAssertTrue(store.contacts.isEmpty)

        XCTAssertEqual(ContactPickerConfig.pickedPhone(contact(phones: ["0901000001"]), chosen: nil), "0901000001")
        XCTAssertEqual(ContactPickerConfig.pickedPhone(contact(phones: ["0901000001", "0902"]), chosen: "0902"), "0902")
    }
}
