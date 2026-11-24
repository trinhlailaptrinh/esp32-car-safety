import SwiftUI

/// Đoạn giới hạn: hiện cả ở màn giải thích và màn Người thân.
struct RelativeLimitsView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.spacing / 2) {
            Text(RelativeAlertCopy.limitsTitle).themeSectionHeader()
            ForEach(RelativeAlertCopy.limits, id: \.self) { line in
                Label(line, systemImage: "info.circle")
                    .font(Theme.body(.subheadline))
                    .foregroundStyle(Theme.Palette.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("relative-limits")
    }
}
