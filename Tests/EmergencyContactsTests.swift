import SwiftUI
import XCTest
@testable import App

@MainActor
final class EmergencyContactsTests: XCTestCase {
    private var defaults: UserDefaults!
    private var suite: String!

    override func setUp() async throws {
        suite = "EmergencyContactsTests-\(UUID().uuidString)"
        defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
    }

    private func store() -> EmergencyContacts { EmergencyContacts(defaults: defaults) }

    // MARK: - Tối đa 3 người

    func testKeepsAtMostThreePeople() {
        let s = store()
        XCTAssertEqual(s.add(name: "Mẹ", phone: "0901000001"), .added)
        XCTAssertEqual(s.add(name: "Bố", phone: "0901000002"), .added)
        XCTAssertEqual(s.add(name: "Cô", phone: "0901000003"), .added)
        XCTAssertEqual(s.remaining, 0)
        XCTAssertEqual(s.add(name: "Chú", phone: "0901000004"), .full)
        XCTAssertEqual(s.contacts.map(\.name), ["Mẹ", "Bố", "Cô"])
    }

    func testRemovingFreesASlot() throws {
        let s = store()
        s.add(name: "Mẹ", phone: "0901000001")
        s.add(name: "Bố", phone: "0901000002")
        s.add(name: "Cô", phone: "0901000003")
        s.remove(id: try XCTUnwrap(s.contacts.first).id)
        XCTAssertEqual(s.remaining, 1)
        XCTAssertEqual(s.add(name: "Chú", phone: "0901000004"), .added)
        XCTAssertEqual(s.contacts.map(\.name), ["Bố", "Cô", "Chú"])
    }

    func testSameNumberIsNotAddedTwiceEvenWhenWrittenDifferently() {
        let s = store()
        s.add(name: "Mẹ", phone: "0901 000 001")
        XCTAssertEqual(s.add(name: "Mẹ nhà", phone: "090-100-0001"), .duplicate)
        XCTAssertEqual(s.contacts.count, 1)
    }

    // MARK: - Lưu rồi đọc lại

    func testSavedContactsSurviveRestart() throws {
        let s = store()
        s.add(name: "Mẹ", phone: "0901 000 001")
        s.add(name: "Bố", phone: "+84 90 100 0002")
        let saved = s.contacts

        let reopened = store()
        XCTAssertEqual(reopened.contacts, saved)
        XCTAssertEqual(reopened.contacts.map(\.phone), ["0901 000 001", "+84 90 100 0002"])
    }

    func testRemovalIsSaved() throws {
        let s = store()
        s.add(name: "Mẹ", phone: "0901000001")
        s.remove(id: try XCTUnwrap(s.contacts.first).id)
        XCTAssertEqual(store().contacts, [])
    }

    func testEmptyStartIsNotAnError() {
        let s = store()
        XCTAssertEqual(s.contacts, [])
        XCTAssertFalse(s.loadFailed)
        XCTAssertEqual(s.remaining, 3)
    }

    func testCorruptSavedDataIsReportedAndCanBeReplaced() {
        defaults.set(Data("không phải JSON".utf8), forKey: EmergencyContacts.storageKey)
        let s = store()
        XCTAssertEqual(s.contacts, [])
        XCTAssertTrue(s.loadFailed)

        XCTAssertEqual(s.add(name: "Mẹ", phone: "0901000001"), .added)
        XCTAssertFalse(s.loadFailed)
        XCTAssertEqual(store().contacts.map(\.name), ["Mẹ"])
    }

    func testOversizedOrUncallableSavedListIsTrimmedOnLoad() throws {
        let saved = (1...5).map { EmergencyContact(name: "Người \($0)", phone: "090100000\($0)") }
            + [EmergencyContact(name: "Hỏng", phone: "chưa có số")]
        defaults.set(try JSONEncoder().encode(saved.reversed()), forKey: EmergencyContacts.storageKey)
        let s = store()
        XCTAssertEqual(s.contacts.count, 3)
        XCTAssertTrue(s.contacts.allSatisfy { $0.telURL != nil })
    }

    // MARK: - Tên và số

    func testNumberThatCannotBeCalledIsRejected() {
        let s = store()
        XCTAssertEqual(s.add(name: "Mẹ", phone: "   "), .invalidPhone)
        XCTAssertEqual(s.add(name: "Mẹ", phone: "không có số"), .invalidPhone)
        XCTAssertEqual(s.contacts, [])
    }

    func testBlankNameFallsBackToPhone() {
        let s = store()
        s.add(name: "   ", phone: "0901 000 001")
        XCTAssertEqual(s.contacts.first?.name, "0901 000 001")
    }

    func testVeryLongNameIsShortened() throws {
        let s = store()
        s.add(name: String(repeating: "Nguyễn ", count: 100), phone: "0901000001")
        let name = try XCTUnwrap(s.contacts.first).name
        XCTAssertLessThanOrEqual(name.count, EmergencyContacts.maxNameLength)
        XCTAssertEqual(name, name.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    // MARK: - tel:

    func testPhoneWithSpacesMakesValidTelURL() {
        XCTAssertEqual(PhoneDialer.telURL("0901 234 567")?.absoluteString, "tel:0901234567")
    }

    func testPhoneFormattingVariantsMakeValidTelURL() {
        XCTAssertEqual(PhoneDialer.telURL("(090) 123-4567")?.absoluteString, "tel:0901234567")
        XCTAssertEqual(PhoneDialer.telURL("090.123.4567")?.absoluteString, "tel:0901234567")
        XCTAssertEqual(PhoneDialer.telURL("0901\u{00A0}234\u{00A0}567")?.absoluteString, "tel:0901234567")
    }

    func testInternationalPlusIsKeptOnlyAtTheStart() {
        XCTAssertEqual(PhoneDialer.telURL(" +84 90 123 4567")?.absoluteString, "tel:+84901234567")
        XCTAssertEqual(PhoneDialer.telURL("090+1234567")?.absoluteString, "tel:0901234567")
    }

    func testEmergencyNumbersDial() {
        XCTAssertEqual(PhoneDialer.ambulance?.absoluteString, "tel:115")
        XCTAssertEqual(PhoneDialer.fire?.absoluteString, "tel:114")
    }

    func testUnusableNumbersMakeNoURL() {
        XCTAssertNil(PhoneDialer.telURL(""))
        XCTAssertNil(PhoneDialer.telURL("+"))
        XCTAssertNil(PhoneDialer.telURL("12"))
        XCTAssertNil(PhoneDialer.telURL(String(repeating: "9", count: 16)))
    }

    func testAddResultExplainsRefusalInPlainWords() {
        XCTAssertNil(EmergencyContacts.AddResult.added.message)
        for result in [EmergencyContacts.AddResult.full, .duplicate, .invalidPhone] {
            XCTAssertNotNil(result.message)
        }
    }

    // MARK: - Màn Người thân, đọc như VoiceOver và UI test

    func testEmptyScreenExposesEachLineSeparately() async throws {
        let labels = try await accessibilityLabels(of: store())
        for line in ["0/3", "3 chỗ còn trống", "Chưa thêm ai.", "Còn trống", "Thêm người thân"] {
            XCTAssertTrue(labels.contains(line), "thiếu \"\(line)\" trong \(labels)")
        }
    }

    func testSavedPersonStillShowsAfterRestart() async throws {
        store().add(name: "Mẹ", phone: "0901 000 001")
        let labels = try await accessibilityLabels(of: store())
        for line in ["1/3", "Mẹ", "0901 000 001"] {
            XCTAssertTrue(labels.contains(line), "thiếu \"\(line)\" trong \(labels)")
        }
    }

    private func accessibilityLabels(of contacts: EmergencyContacts) async throws -> [String] {
        // SwiftUI chỉ dựng cây trợ năng khi có công nghệ trợ năng bật; chỉ test mới gọi hàm này
        let library = try XCTUnwrap(dlopen("/usr/lib/libAccessibility.dylib", RTLD_NOW))
        let symbol = try XCTUnwrap(dlsym(library, "_AXSSetAutomationEnabled"))
        typealias SetEnabled = @convention(c) (Int32) -> Void
        unsafeBitCast(symbol, to: SetEnabled.self)(1)
        defer { unsafeBitCast(symbol, to: SetEnabled.self)(0) }

        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(
            rootView: NavigationStack { ContactsView() }.environment(contacts))
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        try await Task.sleep(for: .milliseconds(300))
        return Self.labels(in: window)
    }

    private static func labels(in object: NSObject) -> [String] {
        if object.isAccessibilityElement { return [object.accessibilityLabel ?? ""] }
        if let elements = object.accessibilityElements as? [NSObject] {
            return elements.flatMap(labels(in:))
        }
        let count = object.accessibilityElementCount()
        if count != NSNotFound, count > 0 {
            return (0..<count).compactMap { object.accessibilityElement(at: $0) as? NSObject }.flatMap(labels(in:))
        }
        return (object as? UIView)?.subviews.flatMap(labels(in:)) ?? []
    }
}
