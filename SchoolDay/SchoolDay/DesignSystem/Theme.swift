import SwiftUI
import UIKit

// MARK: - 색

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

extension Color {
    /// 라이트/다크 모드에 따라 바뀌는 색
    init(light: UInt32, dark: UInt32) {
        self.init(uiColor: UIColor { traits in
            UIColor(hex: traits.userInterfaceStyle == .dark ? dark : light)
        })
    }

    // 브랜드
    static let sdPrimary = Color(light: 0x3985F7, dark: 0x5B9BF9)
    static let sdPrimarySoft = Color(light: 0xEAF3FF, dark: 0x1A2A44)

    // 바탕
    static let sdBackground = Color(light: 0xF7F8FA, dark: 0x0F1115)
    static let sdSurface = Color(light: 0xFFFFFF, dark: 0x1A1D23)
    static let sdFill = Color(light: 0xF1F3F6, dark: 0x252930)
    static let sdSeparator = Color(light: 0xEEF0F3, dark: 0x2A2E36)

    // 글자
    static let sdText = Color(light: 0x20242C, dark: 0xF2F4F7)
    static let sdSubText = Color(light: 0x8B929E, dark: 0x8E95A1)

    // 의미
    static let sdDanger = Color(light: 0xE5484D, dark: 0xF2686C)
}

extension EventKind {
    var color: Color {
        switch self {
        case .holiday: return .sdDanger
        case .dayOff: return Color(light: 0xE8873A, dark: 0xF0A060)
        case .vacation: return Color(light: 0x2FA86B, dark: 0x4CC389)
        case .exam: return Color(light: 0x7A5AF8, dark: 0x9B85FA)
        case .event: return .sdPrimary
        case .personal: return Color(light: 0x1FA5B8, dark: 0x45C2D4)
        }
    }
}

/// 과목별로 은은하게 구분하는 색. 과목명이 같으면 항상 같은 색이 나온다.
enum SubjectColor {
    static let palette: [Color] = [
        Color(light: 0x3985F7, dark: 0x5B9BF9), Color(light: 0x2FA86B, dark: 0x4CC389),
        Color(light: 0xE8873A, dark: 0xF0A060), Color(light: 0x7A5AF8, dark: 0x9B85FA),
        Color(light: 0xE0559A, dark: 0xEC7CB4), Color(light: 0x1FA5B8, dark: 0x45C2D4),
        Color(light: 0xC79A12, dark: 0xDDB640), Color(light: 0x6B7686, dark: 0x97A1B0),
    ]

    /// 사용자가 색을 골랐으면 그 색, 아니면 과목명으로 정한 색
    static func color(index: Int?, subject: String) -> Color {
        if let index, palette.indices.contains(index) { return palette[index] }
        return color(for: subject)
    }

    static func color(for subject: String) -> Color {
        let sum = subject.unicodeScalars.reduce(0) { ($0 + Int($1.value)) % 9973 }
        return palette[sum % palette.count]
    }
}

// MARK: - 간격 · 모서리

enum SDSpace {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    /// 화면 좌우 여백, 카드 안쪽 여백
    static let xl: CGFloat = 20
    static let xxl: CGFloat = 28
}

enum SDRadius {
    static let card: CGFloat = 20
    static let control: CGFloat = 14
    static let chip: CGFloat = 8
}

// MARK: - 글자
// Dynamic Type을 따르도록 시스템 텍스트 스타일만 사용한다.

extension Font {
    static let sdScreenTitle = Font.title.weight(.bold)
    static let sdCardTitle = Font.headline.weight(.bold)
    static let sdBody = Font.body
    static let sdBodyStrong = Font.body.weight(.semibold)
    static let sdCaption = Font.footnote
    static let sdCaptionStrong = Font.footnote.weight(.semibold)
}
