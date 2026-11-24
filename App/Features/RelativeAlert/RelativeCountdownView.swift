import SwiftUI

/// Trên màn báo động: đếm ngược trước khi báo người thân, nút Huỷ và kết quả gửi.
struct RelativeCountdownView: View {
    let coordinator: RelativeAlertCoordinator
    let ink: Color

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.spacing / 2) {
            if coordinator.countdownStart != nil {
                TimelineView(.periodic(from: .now, by: coordinator.countdownDelay < RelativeAlertCoordinator.delay ? 0.25 : 1)) { context in
                    if let text = coordinator.countdownText(at: context.date) {
                        Label(text, systemImage: "bell.badge")
                            .font(Theme.numeric(.headline))
                            .accessibilityIdentifier("relative-countdown")
                    }
                }
                Button { coordinator.cancel() } label: {
                    Text("Huỷ báo người thân")
                        .font(Theme.title(.headline))
                        .frame(maxWidth: .infinity, minHeight: Theme.minTapSize)
                        .overlay(RoundedRectangle(cornerRadius: Theme.radius).stroke(ink, lineWidth: 2))
                }
                .accessibilityIdentifier("relative-cancel")
            } else if let result = coordinator.lastResult {
                Label(result, systemImage: "checkmark.circle")
                    .font(Theme.body(.headline))
                    .accessibilityIdentifier("relative-result")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
