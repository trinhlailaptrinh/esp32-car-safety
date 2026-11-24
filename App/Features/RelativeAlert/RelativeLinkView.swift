import SwiftUI

/// Nối một người thân với bot Telegram hoặc Zalo: link, mã QR, mã nối thật to.
struct RelativeLinkView: View {
    let relativeName: String
    @State private var model: RelativeLinkModel
    @State private var token = ""

    init(model: RelativeLinkModel, relativeName: String) {
        _model = State(initialValue: model)
        self.relativeName = relativeName
    }

    private var platform: RelativeMessage.Platform { model.platform }
    private var channel: String { platform == .telegram ? "Telegram" : "Zalo" }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.spacing * 1.5) {
                Text("Nối \(relativeName) qua \(channel)").font(Theme.title(.title3))
                content
            }
            .foregroundStyle(Theme.Palette.text)
            .padding(Theme.spacing)
        }
        .background(Theme.Palette.background)
        .task { if model.hasToken { await model.begin() } }
        .task(id: model.phase) {
            // Hỏi bot mỗi 3 giây khi đang chờ người thân; rời màn thì tác vụ tự dừng
            while case .waiting = model.phase, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(3))
                await model.poll()
            }
        }
        .navigationTitle("Nối \(channel)")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private var content: some View {
        switch model.phase {
        case .needsToken: tokenForm(error: nil)
        case .checking:
            ProgressView("Đang kiểm tra bot…").accessibilityIdentifier("relative-link-loading")
        case let .failed(message): tokenForm(error: message)
        case let .linked(name):
            Label("Đã nối với \(name). Hãy gửi tin thử để chắc chắn nhận được.", systemImage: "checkmark.circle")
                .font(Theme.body(.headline))
                .accessibilityIdentifier("relative-linked")
        case let .waiting(code, link, botName): waiting(code: code, link: link, botName: botName)
        }
    }

    private func tokenForm(error: String?) -> some View {
        VStack(alignment: .leading, spacing: Theme.spacing) {
            if let error {
                Label(error, systemImage: "exclamationmark.triangle").font(Theme.body())
                    .accessibilityIdentifier("relative-link-error")
            }
            Text("Dán token của bot \(channel) bạn đã tạo (xem hướng dẫn trong tài liệu Báo người thân).")
                .font(Theme.body(.subheadline))
            SecureField("Token của bot", text: $token)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .frame(minHeight: Theme.minTapSize)
                .themeHairline()
            Button {
                Task {
                    if token.isEmpty && model.hasToken { await model.begin() } else { await model.submit(token: token) }
                }
            } label: {
                Text(model.hasToken && token.isEmpty ? "Thử lại" : "Kiểm tra và lưu")
            }
            .buttonStyle(PrimaryButtonStyle())
            .accessibilityIdentifier("relative-link-submit")
        }
    }

    private func waiting(code: String, link: URL?, botName: String) -> some View {
        VStack(alignment: .leading, spacing: Theme.spacing) {
            if platform == .telegram {
                Text("Cho \(relativeName) quét mã QR hoặc mở link này rồi bấm Bắt đầu (Start).").font(Theme.body())
            } else {
                Text("Cho \(relativeName) quét mã QR hoặc mở link để vào bot \(botName), rồi tự gõ mã nối bên dưới vào khung chat của bot.")
                    .font(Theme.body())
            }
            if let link {
                if let image = QRCode.image(for: link.absoluteString) {
                    Image(uiImage: image)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: Theme.minTapSize * 5)
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel("Mã QR mở bot \(channel)")
                }
                Text(link.absoluteString)
                    .font(Theme.numeric(.footnote))
                    .textSelection(.enabled)
                ShareLink(item: link) { Label("Gửi link cho \(relativeName)", systemImage: "square.and.arrow.up") }
                    .frame(minHeight: Theme.minTapSize)
            }
            if platform == .zalo {
                Text("Mã nối").themeSectionHeader()
                Text(code)
                    .font(Theme.numeric(.largeTitle))
                    .tracking(Theme.spacing / 2)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("Mã nối \(code)")
                Text("Gõ đúng 6 ký tự này vào bot (không phân biệt chữ hoa, chữ thường). Mã dùng một lần và hết hạn sau 10 phút.")
                    .font(Theme.body(.subheadline))
            } else {
                Text("Mã nối có hiệu lực 10 phút.").font(Theme.body(.subheadline))
                    .foregroundStyle(Theme.Palette.secondaryText)
            }
            Label("Đang chờ người thân…", systemImage: "hourglass").font(Theme.body(.subheadline))
        }
    }
}
