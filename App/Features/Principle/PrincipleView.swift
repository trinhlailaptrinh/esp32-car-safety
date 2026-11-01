import SwiftUI

struct PrincipleView: View {
    private let items: [(String, String)] = [
        ("Hai cảm biến khí", "Cảm biến khí đo CO và khí cháy theo ppm. Số trên màn hình chỉ là ước lượng."),
        ("Radar", "Radar nhận ra người trong xe hoặc trong phòng, cả khi người đó ngồi yên."),
        ("Giới hạn", "Đây là dự án học tập, không thay thế thiết bị báo CO đạt chuẩn.")
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.spacing) {
                Text("Nguyên lý").font(Theme.title())
                ForEach(items, id: \.0) { item in
                    Text(item.0).themeSectionHeader()
                    Text(item.1).font(Theme.body())
                }
            }
            .foregroundStyle(Theme.Palette.text)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Theme.spacing)
        }
        .background(Theme.Palette.background)
    }
}
