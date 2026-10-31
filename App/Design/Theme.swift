// Sinh tự động từ design/tokens.json bởi Xưởng App (ADR 0030). Đừng sửa tay: chọn hoặc chỉnh hướng thiết kế trong
// tab Thiết kế của app Xưởng, tệp này sẽ được sinh lại. Hướng: Cụm đồng hồ táp-lô.
import CoreText
import SwiftUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// Hệ thiết kế của app: dùng `Theme` thay cho mã màu, cỡ chữ, bo góc ghi cứng trong view.
enum Theme {
    enum Palette {
        static let background = Color(light: 0xE9E9E6, dark: 0x050606)
        static let surface = Color(light: 0xF8F8F6, dark: 0x121415)
        static let text = Color(light: 0x101112, dark: 0xF4F5F2)
        static let secondaryText = Color(light: 0x55585B, dark: 0x8F9598)
        static let accent = Color(light: 0x24282C, dark: 0xE8ECEA)
        static let onAccent = Color(light: 0xF8F8F6, dark: 0x101213)
    }

    static let fontDesign: Font.Design = .default
    static let textDesign: Font.Design = .default
    /// Phông nhúng trong App/Resources/Fonts (OFL), nil là phông hệ thống.
    static let displayFamily: String? = "Inter"
    static let textFamily: String? = "Inter"
    /// Phông cho con số và nhãn (đồng hồ, điểm, mã, nhãn mục), không dùng cho chữ đọc (ADR 0092).
    static let numericFamily: String? = "JetBrains Mono"
    static let numericDesign: Font.Design = .default
    /// Bố cục: instrument — dụng cụ đo (số đơn cách, vạch chia, lưới). Hình khối: bo mềm, không viền.
    static let layout = "instrument"
    static let pillButtons = false
    static let titleWeight: Font.Weight = .semibold
    /// Bo góc thẻ và nút.
    static let radius: CGFloat = 14
    /// Khoảng cách cơ bản giữa các phần tử; dùng bội số (spacing / 2, spacing * 2).
    static let spacing: CGFloat = 12
    static let animation: Animation = .bouncy(duration: 0.45)
    static let symbolVariant: SymbolVariants = .none
    /// Vùng chạm tối thiểu theo HIG.
    static let minTapSize: CGFloat = 44

    /// Chữ tiêu đề theo cỡ chữ động (không dùng cỡ cố định).
    static func title(_ style: Font.TextStyle = .largeTitle) -> Font {
        registerFonts
        if let f = displayFamily { return .custom(f, size: baseSize(style), relativeTo: style).weight(titleWeight) }
        return .system(style, design: fontDesign, weight: titleWeight)
    }

    static func body(_ style: Font.TextStyle = .body) -> Font {
        registerFonts
        if let f = textFamily { return .custom(f, size: baseSize(style), relativeTo: style) }
        return .system(style, design: textDesign)
    }

    /// Con số và nhãn: đồng hồ, điểm số, mã, nhãn mục. Chữ đọc (tên, câu, nút) luôn dùng `body`.
    static func numeric(_ style: Font.TextStyle = .body) -> Font {
        registerFonts
        if let f = numericFamily { return .custom(f, size: baseSize(style), relativeTo: style).monospacedDigit() }
        return .system(style, design: numericDesign).monospacedDigit()
    }

    /// Cỡ chuẩn của từng kiểu chữ ở cỡ chữ mặc định; Font.custom(relativeTo:) co giãn theo cỡ chữ động.
    static func baseSize(_ style: Font.TextStyle) -> CGFloat {
        switch style {
        case .largeTitle: 34
        case .title: 28
        case .title2: 22
        case .title3: 20
        case .headline, .body: 17
        case .callout: 16
        case .subheadline: 15
        case .footnote: 13
        case .caption: 12
        case .caption2: 11
        @unknown default: 17
        }
    }

    /// Nạp phông nhúng một lần (không cần khai báo trong Info.plist).
    private static let registerFonts: Void = {
        for ext in ["ttf", "otf"] {
            for url in Bundle.main.urls(forResourcesWithExtension: ext, subdirectory: nil) ?? [] {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
            }
        }
    }()
}

/// Nút chính: nền màu nhấn, chữ tương phản, cao tối thiểu 44 pt.
struct PrimaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.body(.headline))
            .foregroundStyle(Theme.Palette.onAccent)
            .frame(maxWidth: .infinity, minHeight: Theme.minTapSize)
            .padding(.horizontal, Theme.spacing)
            .background(Theme.Palette.accent, in: .rect(cornerRadius: Theme.pillButtons ? Theme.minTapSize / 2 : Theme.radius))
            .opacity(configuration.isPressed ? 0.8 : 1)
            .animation(Theme.animation, value: configuration.isPressed)
    }
}

extension View {
    /// Thẻ nội dung theo ngôn ngữ hình khối của hướng: không viền.
    func themeCard() -> some View {
        padding(Theme.spacing)
            .background(Theme.Palette.surface, in: .rect(cornerRadius: Theme.radius))
    }

    /// Đường kẻ mảnh phân tách hàng/mục để không lạm dụng bọc thẻ (.themeCard).
    func themeHairline(alignment: Alignment = .bottom) -> some View {
        overlay(alignment: alignment) {
            Rectangle().fill(Theme.Palette.secondaryText.opacity(0.22)).frame(height: 0.5)
        }
    }

    /// Nhãn phân mục (eyebrow / section header) chuẩn studio: chữ in hoa nhỏ, giãn chữ.
    func themeSectionHeader() -> some View {
        font(Theme.numeric(.caption).weight(.semibold))
            .foregroundStyle(Theme.Palette.secondaryText)
            .tracking(1.1)
            .textCase(.uppercase)
    }

    /// Chữ số đơn cách (tabular numerals) cho bộ đếm, đồng hồ, điểm số để không nhảy chữ.
    func themeNumeric() -> some View {
        monospacedDigit()
    }
}

// nonisolated: UIKit/AppKit gọi khối tính màu ở luồng bất kỳ. Dự án đặt SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor
// thì khối đó bị gắn MainActor và app dừng (SIGTRAP) khi màu được tính ngoài luồng chính (Bảng Giảng Số 19/10/2026)
nonisolated extension Color {
    /// Màu theo chế độ sáng/tối từ mã hex 0xRRGGBB.
    init(light: UInt32, dark: UInt32) {
        #if canImport(UIKit)
        self.init(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(themeHex: dark) : UIColor(themeHex: light) })
        #else
        self.init(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(themeHex: dark) : NSColor(themeHex: light) })
        #endif
    }
}

#if canImport(UIKit)
nonisolated private extension UIColor {
    convenience init(themeHex v: UInt32) {
        self.init(red: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
                  blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
}
#else
nonisolated private extension NSColor {
    convenience init(themeHex v: UInt32) {
        self.init(srgbRed: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
                  blue: CGFloat(v & 0xFF) / 255, alpha: 1)
    }
}
#endif
