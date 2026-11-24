import SwiftUI

/// Giải thích Báo người thân; chỉ sau khi bấm đồng ý mới bật được.
struct RelativeExplainView: View {
    let settings: RelativeAlertSettings
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.spacing * 1.5) {
                Text("Khi báo động mà bạn chưa bấm xác nhận sau 60 giây, app gửi tin tới người thân qua bot Telegram hoặc Zalo của bạn: tên bạn, giờ, loại báo động, khí CO ước lượng và vị trí xe nếu bạn cho phép.")
                    .font(Theme.body())
                Text("Tin chỉ đi tới bot bạn tự tạo. Token và mã người thân được giữ trong Keychain của iPhone này.")
                    .font(Theme.body(.subheadline))
                    .foregroundStyle(Theme.Palette.secondaryText)
                VStack(alignment: .leading, spacing: Theme.spacing / 3) {
                    Text("Tên hiện trong tin").themeSectionHeader()
                    TextField("Tên của bạn", text: $name)
                        .font(Theme.body())
                        .frame(minHeight: Theme.minTapSize)
                        .themeHairline()
                }
                RelativeLimitsView()
            }
            .foregroundStyle(Theme.Palette.text)
            .padding(Theme.spacing)
        }
        .background(Theme.Palette.background)
        .safeAreaInset(edge: .bottom) {
            Button {
                settings.setUserName(name)
                settings.consent()
                settings.setEnabled(true)
                dismiss()
            } label: {
                Label("Tôi hiểu và đồng ý bật", systemImage: "checkmark")
            }
            .buttonStyle(PrimaryButtonStyle())
            .padding(Theme.spacing)
            .background(Theme.Palette.background)
            .accessibilityIdentifier("relative-consent")
        }
        .onAppear { name = settings.userName }
        .navigationTitle("Báo người thân")
        .navigationBarTitleDisplayMode(.inline)
    }
}
