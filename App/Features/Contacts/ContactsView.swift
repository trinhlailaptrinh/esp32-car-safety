import SwiftUI

/// Thêm, xoá tối đa ba người thân để gọi một chạm trên màn báo động.
struct ContactsView: View {
    @Environment(EmergencyContacts.self) private var contacts
    @Environment(RelativeAlertSettings.self) private var relativeAlerts: RelativeAlertSettings?
    @State private var showsPicker = false
    @State private var message: String?

    var body: some View {
        ScrollView {
            VStack(spacing: Theme.spacing * 1.5) {
                dial
                if contacts.loadFailed {
                    Label("Không đọc được danh sách đã lưu. Hãy thêm lại người thân.", systemImage: "exclamationmark.triangle")
                        .font(Theme.body())
                        .foregroundStyle(Theme.Palette.text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("contacts-load-error")
                } else if contacts.contacts.isEmpty {
                    emptyNote
                }
                list
                if let message {
                    Label(message, systemImage: "exclamationmark.circle")
                        .font(Theme.body())
                        .foregroundStyle(Theme.Palette.text)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityIdentifier("contacts-message")
                }
                if let relativeAlerts {
                    RelativeAlertSection(settings: relativeAlerts, contacts: contacts.contacts)
                }
                Text("Chỉ lưu trên iPhone này. Không gửi đi đâu.")
                    .font(Theme.body(.footnote))
                    .foregroundStyle(Theme.Palette.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(Theme.spacing)
        }
        .background(Theme.Palette.background)
        .safeAreaInset(edge: .bottom) { addButton.background(Theme.Palette.background) }
        .background(ContactPicker(isPresented: $showsPicker) { name, phone in
            message = contacts.add(name: name, phone: phone).message
        })
        .navigationTitle("Người thân")
        .navigationBarTitleDisplayMode(.inline)
    }

    private var dial: some View {
        let start = 150.0, sweep = 240.0
        let angle = start + sweep * Double(contacts.contacts.count) / Double(EmergencyContacts.maxCount)
        return ZStack {
            DialTicks(count: EmergencyContacts.maxCount + 1, from: .degrees(start), to: .degrees(start + sweep),
                      length: Theme.spacing)
                .stroke(Theme.Palette.text, lineWidth: 3)
            Capsule()
                .fill(Theme.Palette.accent)
                .frame(width: Theme.minTapSize * 1.5, height: 3)
                .offset(x: Theme.minTapSize * 1.75)
                .rotationEffect(.degrees(angle))
                .animation(Theme.animation, value: contacts.contacts.count)
            VStack(spacing: Theme.spacing / 4) {
                Text("Người thân").font(Theme.title(.headline))
                Text("\(contacts.contacts.count)/\(EmergencyContacts.maxCount)").font(Theme.numeric(.largeTitle))
                Text(contacts.contacts.isEmpty ? "\(contacts.remaining) chỗ còn trống" : "hiện trên màn báo động")
                    .font(Theme.body(.caption))
                    .foregroundStyle(Theme.Palette.secondaryText)
                    .multilineTextAlignment(.center)
            }
            .foregroundStyle(Theme.Palette.text)
            .padding(Theme.spacing * 2)
        }
        .frame(width: Theme.minTapSize * 5, height: Theme.minTapSize * 5)
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .accessibilityElement(children: .contain)
    }

    private var emptyNote: some View {
        VStack(spacing: Theme.spacing / 2) {
            Text("Chưa thêm ai.").font(Theme.title(.title3))
            Text("Khi báo động, người thân hiện ngay trên màn. Một chạm là gọi.").font(Theme.body())
        }
        .foregroundStyle(Theme.Palette.text)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Tối đa \(EmergencyContacts.maxCount) người").themeSectionHeader()
                .padding(.bottom, Theme.spacing / 2)
            ForEach(Array(contacts.contacts.enumerated()), id: \.element.id) { index, contact in
                row(index: index + 1, contact)
            }
            ForEach(contacts.contacts.count..<EmergencyContacts.maxCount, id: \.self) { index in
                emptySlot(index: index + 1)
            }
        }
    }

    private func row(index: Int, _ contact: EmergencyContact) -> some View {
        HStack(spacing: Theme.spacing) {
            Text("\(index)").font(Theme.numeric(.headline)).foregroundStyle(Theme.Palette.secondaryText)
            VStack(alignment: .leading, spacing: 2) {
                Text(contact.name).font(Theme.title(.headline)).lineLimit(2)
                Text(contact.phone).font(Theme.numeric(.subheadline)).foregroundStyle(Theme.Palette.secondaryText)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(Theme.Palette.text)
            Spacer(minLength: 0)
            Button("Xoá") {
                message = nil
                contacts.remove(id: contact.id)
            }
            .font(Theme.body(.subheadline))
            .foregroundStyle(Theme.Palette.text)
            .padding(.horizontal, Theme.spacing)
            .frame(minHeight: Theme.minTapSize)
            .overlay(RoundedRectangle(cornerRadius: Theme.radius).stroke(Theme.Palette.secondaryText))
            .accessibilityLabel("Xoá \(contact.name)")
        }
        .padding(.vertical, Theme.spacing / 2)
        .themeHairline()
    }

    private func emptySlot(index: Int) -> some View {
        HStack(spacing: Theme.spacing) {
            Text("\(index)").font(Theme.numeric(.headline))
            Text("Còn trống").font(Theme.body())
            Spacer(minLength: 0)
        }
        .foregroundStyle(Theme.Palette.secondaryText)
        .frame(minHeight: Theme.minTapSize)
        .padding(.vertical, Theme.spacing / 2)
        .padding(.horizontal, contacts.contacts.isEmpty ? Theme.spacing : 0)
        .overlay {
            if contacts.contacts.isEmpty {
                RoundedRectangle(cornerRadius: Theme.radius)
                    .stroke(Theme.Palette.secondaryText, style: StrokeStyle(lineWidth: 1, dash: [4]))
            }
        }
        .padding(.bottom, contacts.contacts.isEmpty ? Theme.spacing / 2 : 0)
        .accessibilityElement(children: .contain)
    }

    private var addButton: some View {
        let isFull = contacts.remaining == 0
        let title = isFull ? "Đã đủ \(EmergencyContacts.maxCount) người" : "Thêm người thân"
        let detail = isFull ? "xoá một người để thêm người khác"
            : contacts.contacts.isEmpty ? "mở danh bạ" : "còn \(contacts.remaining) chỗ"
        return Button {
            message = nil
            showsPicker = true
        } label: {
            VStack(spacing: 0) {
                Label(title, systemImage: isFull ? "checkmark" : "plus")
                Text(detail).font(Theme.body(.caption))
            }
            .padding(.vertical, Theme.spacing / 3)
        }
        .buttonStyle(PrimaryButtonStyle())
        .disabled(isFull)
        .opacity(isFull ? 0.5 : 1)
        .padding(.horizontal, Theme.spacing)
        .padding(.bottom, Theme.spacing / 2)
        .accessibilityLabel(title)
        .accessibilityValue(detail)
        .accessibilityIdentifier("contacts-add")
    }
}
