import SwiftUI

/// Phần "Báo người thân" trên màn Người thân: bật, nối bot, gửi tin thử, gỡ bot.
struct RelativeAlertSection: View {
    let settings: RelativeAlertSettings
    let contacts: [EmergencyContact]
    @State private var results: [String: String] = [:]
    @State private var removing: RelativeMessage.Platform?

    private static let platforms: [RelativeMessage.Platform] = [.telegram, .zalo]

    private func name(_ platform: RelativeMessage.Platform) -> String { platform == .telegram ? "Telegram" : "Zalo" }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.spacing) {
            Text("Báo người thân").themeSectionHeader()
            switchRow
            RelativeLimitsView()
            if settings.needsTestReminder(relatives: contacts.map(\.id)) {
                Label(RelativeAlertCopy.reminder, systemImage: "clock.badge.exclamationmark")
                    .font(Theme.body(.subheadline))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("relative-reminder")
            }
            ForEach(contacts) { contact in relativeBlock(contact) }
            ForEach(Self.platforms.filter(settings.hasBot), id: \.self) { platform in
                Button("Gỡ bot \(name(platform))", role: .destructive) { removing = platform }
                    .font(Theme.body(.subheadline))
                    .frame(minHeight: Theme.minTapSize)
            }
        }
        .foregroundStyle(Theme.Palette.text)
        .frame(maxWidth: .infinity, alignment: .leading)
        .confirmationDialog("Gỡ bot \(removing.map(name) ?? "")?", isPresented: removingBinding, titleVisibility: .visible) {
            Button("Gỡ bot", role: .destructive) {
                if let removing { settings.removeBot(removing) }
                removing = nil
            }
            Button("Không gỡ", role: .cancel) { removing = nil }
        } message: {
            Text("App sẽ xoá token và mọi người thân đã nối ở kênh này. Muốn dùng lại phải nối lại.")
        }
    }

    private var removingBinding: Binding<Bool> {
        Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })
    }

    @ViewBuilder private var switchRow: some View {
        if settings.hasConsented {
            Toggle("Bật Báo người thân", isOn: Binding(get: { settings.isEnabled },
                                                     set: { settings.setEnabled($0) }))
                .font(Theme.body(.headline))
                .frame(minHeight: Theme.minTapSize)
        } else {
            NavigationLink {
                RelativeExplainView(settings: settings)
            } label: {
                Label("Tìm hiểu và bật Báo người thân", systemImage: "bell.badge")
                    .font(Theme.body(.headline))
                    .frame(minHeight: Theme.minTapSize)
            }
            .accessibilityIdentifier("relative-learn")
        }
    }

    private func relativeBlock(_ contact: EmergencyContact) -> some View {
        VStack(alignment: .leading, spacing: Theme.spacing / 2) {
            Text(contact.name).font(Theme.title(.headline)).lineLimit(2)
            ForEach(Self.platforms, id: \.self) { platform in
                channelRow(contact, platform)
            }
        }
        .padding(.vertical, Theme.spacing / 2)
        .themeHairline()
    }

    @ViewBuilder
    private func channelRow(_ contact: EmergencyContact, _ platform: RelativeMessage.Platform) -> some View {
        let id = contact.id
        let key = "\(platform).\(id.uuidString)"
        if settings.isLinked(platform, relative: id) {
            VStack(alignment: .leading, spacing: Theme.spacing / 3) {
                HStack {
                    Text(name(platform)).font(Theme.body(.subheadline))
                    if settings.isUnconfirmed(platform, relative: id) {
                        Label(RelativeAlertCopy.unconfirmed, systemImage: "questionmark.circle")
                            .font(Theme.body(.caption))
                    } else {
                        Label("đã nhận tin thử", systemImage: "checkmark.circle").font(Theme.body(.caption))
                    }
                }
                Button("Gửi tin thử") {
                    results[key] = nil
                    Task {
                        let result = await settings.sendTest(platform: platform, relative: id,
                                                             userName: settings.userName,
                                                             notifier: { settings.notifier($0) })
                        switch result {
                        case .sent: results[key] = "Đã gửi tin thử qua \(name(platform))."
                        case let .failed(message): results[key] = message
                        }
                    }
                }
                .font(Theme.body(.subheadline))
                .frame(minHeight: Theme.minTapSize)
                .disabled(settings.isTesting)
                .accessibilityLabel("Gửi tin thử \(name(platform)) cho \(contact.name)")
                if let text = results[key] {
                    Text(text).font(Theme.body(.footnote)).foregroundStyle(Theme.Palette.secondaryText)
                }
            }
        } else {
            NavigationLink {
                RelativeLinkView(model: settings.linkModel(platform, relative: id), relativeName: contact.name)
            } label: {
                Label("Nối \(name(platform))", systemImage: "link")
                    .font(Theme.body(.subheadline))
                    .frame(minHeight: Theme.minTapSize)
            }
            .accessibilityLabel("Nối \(name(platform)) cho \(contact.name)")
        }
    }
}
