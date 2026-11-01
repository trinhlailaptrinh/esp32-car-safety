import SwiftUI

/// Chọn giữa Bắt đầu lần đầu và khung bốn tab. Mỗi nhánh tự đặt neo màn báo động.
struct AppRootView: View {
    let onboarding: OnboardingFlow

    var body: some View {
        Group {
            if onboarding.isFinished { RootTabView() } else { OnboardingView(flow: onboarding) }
        }
        .task { await onboarding.appeared() }
    }
}
