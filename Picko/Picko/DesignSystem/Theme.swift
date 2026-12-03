import SwiftUI

/// 디자인 토큰. 화면에서는 색·간격·모서리·글꼴을 직접 쓰지 않고 항상 이 값을 쓴다. (docs/DESIGN_SYSTEM.md)
enum Theme {
    // MARK: 색
    enum Palette {
        static let background = dynamic(light: 0xFFFFFF, dark: 0x0B0B0C)
        static let surface = dynamic(light: 0xF6F6F7, dark: 0x17171A)        // 카드·입력창 바탕
        static let surfaceStrong = dynamic(light: 0xEDEDEF, dark: 0x222226)  // 눌린 상태·칩
        static let line = dynamic(light: 0xE6E6E9, dark: 0x2A2A2F)
        static let ink = dynamic(light: 0x111113, dark: 0xF5F5F6)            // 본문·주 버튼
        static let inkSecondary = dynamic(light: 0x5C5C66, dark: 0xA5A5AE)
        static let inkTertiary = dynamic(light: 0x9A9AA3, dark: 0x6C6C75)
        static let onInk = dynamic(light: 0xFFFFFF, dark: 0x111113)          // 주 버튼 위 글자
        static let accent = Color(UIColor { $0.userInterfaceStyle == .dark ? Brand.accentDark : Brand.accentLight })
        static let positive = dynamic(light: 0x0E8A5F, dark: 0x3CCB96)       // 가격 하락
        static let warning = dynamic(light: 0xB25E00, dark: 0xF2A93B)
        static let warningSurface = dynamic(light: 0xFFF6E5, dark: 0x2B2212)
        static let danger = dynamic(light: 0xD92D20, dark: 0xFF6B5E)

        private static func dynamic(light: UInt32, dark: UInt32) -> Color {
            Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
        }
    }

    // MARK: 간격 (4pt 기준)
    enum Space {
        static let xxs: CGFloat = 4
        static let xs: CGFloat = 8
        static let sm: CGFloat = 12
        static let md: CGFloat = 16
        static let lg: CGFloat = 20
        static let xl: CGFloat = 28
        static let xxl: CGFloat = 40
        static let screen: CGFloat = 20   // 화면 좌우 여백
    }

    // MARK: 모서리
    enum Radius {
        static let sm: CGFloat = 10   // 칩·작은 이미지
        static let md: CGFloat = 14   // 버튼·입력창
        static let lg: CGFloat = 20   // 카드
    }

    static let minTouch: CGFloat = 44
}

// MARK: 타이포그래피 (Pretendard, Dynamic Type 대응)
enum TextStyle {
    case display, title, headline, body, bodyStrong, callout, caption, captionStrong, price, priceLarge

    var font: Font {
        switch self {
        case .display: return .custom("Pretendard-Bold", size: 28, relativeTo: .largeTitle)
        case .title: return .custom("Pretendard-Bold", size: 22, relativeTo: .title2)
        case .headline: return .custom("Pretendard-SemiBold", size: 17, relativeTo: .headline)
        case .body: return .custom("Pretendard-Regular", size: 16, relativeTo: .body)
        case .bodyStrong: return .custom("Pretendard-SemiBold", size: 16, relativeTo: .body)
        case .callout: return .custom("Pretendard-Medium", size: 14, relativeTo: .callout)
        case .caption: return .custom("Pretendard-Regular", size: 13, relativeTo: .caption)
        case .captionStrong: return .custom("Pretendard-SemiBold", size: 13, relativeTo: .caption)
        case .price: return .custom("Pretendard-Bold", size: 17, relativeTo: .headline)
        case .priceLarge: return .custom("Pretendard-Bold", size: 26, relativeTo: .title)
        }
    }
}

extension View {
    func textStyle(_ style: TextStyle, color: Color = Theme.Palette.ink) -> some View {
        font(style.font).foregroundStyle(color)
    }

    /// 화면 공통 배경
    func screenBackground() -> some View {
        background(Theme.Palette.background.ignoresSafeArea())
    }

    func cardStyle(padding: CGFloat = Theme.Space.md) -> some View {
        self.padding(padding)
            .background(Theme.Palette.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.lg, style: .continuous))
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

enum Haptics {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
}
