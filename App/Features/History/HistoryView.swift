import SwiftUI

struct HistoryView: View {
    var body: some View {
        ContentUnavailableView {
            Label("Chưa có mẫu nào.", systemImage: "clock.arrow.circlepath")
        } description: {
            Text("Nối thiết bị để bắt đầu ghi, 10 giây một mẫu.")
        }
        .background(Theme.Palette.background)
    }
}
