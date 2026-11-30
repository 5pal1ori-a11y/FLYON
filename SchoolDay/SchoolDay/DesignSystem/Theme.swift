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

    init(hex: UInt32) {
        self.init(uiColor: UIColor(hex: hex))
    }

    // 브랜드
    /// 글자·아이콘에 쓰는 블루 (다크에서는 밝게)
    static let sdPrimary = Color(light: 0x3985F7, dark: 0x6BA6FA)
    /// 면을 채우는 블루. 위에 흰 글자가 올라가므로 다크에서도 충분히 진하게 둔다.
    static let sdHero = Color(light: 0x3985F7, dark: 0x2F6FDB)
    static let sdPrimarySoft = Color(light: 0xEAF3FF, dark: 0x18263D)

    // 바탕
    static let sdBackground = Color(light: 0xF7F8FA, dark: 0x0E1014)
    static let sdSurface = Color(light: 0xFFFFFF, dark: 0x181B21)
    static let sdFill = Color(light: 0xF0F2F5, dark: 0x23272E)
    static let sdSeparator = Color(light: 0xEDEFF2, dark: 0x272B33)

    // 글자
    static let sdText = Color(light: 0x20242C, dark: 0xF2F4F7)
    static let sdSubText = Color(light: 0x8B929E, dark: 0x8D94A0)
    /// 본문보다 한 단계 약한 글자 (보조 설명이 아닌 2차 정보)
    static let sdSecondaryText = Color(light: 0x4E5562, dark: 0xC3C8D1)

    // 의미
    static let sdDanger = Color(light: 0xE5484D, dark: 0xF2686C)
}

/// 파스텔 톤 한 벌: 옅은 면(fill)과 같은 계열의 진한 색(ink)
struct SDTone: Hashable {
    let fillLight: UInt32
    let fillDark: UInt32
    let inkLight: UInt32
    let inkDark: UInt32

    var fill: Color { Color(light: fillLight, dark: fillDark) }
    var ink: Color { Color(light: inkLight, dark: inkDark) }
    /// 공유 이미지처럼 항상 밝은 배경에 그릴 때
    var fixedFill: Color { Color(hex: fillLight) }
    var fixedInk: Color { Color(hex: inkLight) }
}

/// 과목 색. 채도를 맞춘 파스텔 8색으로 통일한다. 과목명이 같으면 항상 같은 색이 나온다.
enum SubjectColor {
    static let palette: [SDTone] = [
        SDTone(fillLight: 0xE6F0FF, fillDark: 0x1A2942, inkLight: 0x2F6FDB, inkDark: 0x8DB8FB), // 블루
        SDTone(fillLight: 0xE2F6EA, fillDark: 0x16302A, inkLight: 0x1F8A55, inkDark: 0x6FD3A0), // 민트
        SDTone(fillLight: 0xFFEEDC, fillDark: 0x38281A, inkLight: 0xC0661A, inkDark: 0xF2B27A), // 피치
        SDTone(fillLight: 0xEEE9FF, fillDark: 0x272342, inkLight: 0x6548D8, inkDark: 0xB3A2F8), // 라벤더
        SDTone(fillLight: 0xFFE8F0, fillDark: 0x391F2B, inkLight: 0xC43C78, inkDark: 0xF29ABF), // 핑크
        SDTone(fillLight: 0xDFF5F7, fillDark: 0x152F33, inkLight: 0x14808F, inkDark: 0x6ECFDC), // 스카이
        SDTone(fillLight: 0xFFF4D2, fillDark: 0x352E17, inkLight: 0x8F6D00, inkDark: 0xE6C766), // 레몬
        SDTone(fillLight: 0xECEFF3, fillDark: 0x252A32, inkLight: 0x566170, inkDark: 0xAEB7C4), // 그레이
    ]

    /// 사용자가 색을 골랐으면 그 색, 아니면 과목명으로 정한 색
    static func tone(index: Int?, subject: String) -> SDTone {
        if let index, palette.indices.contains(index) { return palette[index] }
        let sum = subject.unicodeScalars.reduce(0) { ($0 + Int($1.value)) % 9973 }
        return palette[sum % palette.count]
    }
}

extension EventKind {
    var tone: SDTone {
        switch self {
        case .holiday: return SDTone(fillLight: 0xFFE9E9, fillDark: 0x3A1F21, inkLight: 0xD93C41, inkDark: 0xF58A8D)
        case .dayOff: return SubjectColor.palette[2]
        case .vacation: return SubjectColor.palette[1]
        case .exam: return SubjectColor.palette[3]
        case .event: return SubjectColor.palette[0]
        case .personal: return SubjectColor.palette[5]
        }
    }

    var color: Color { tone.ink }
}

// MARK: - 간격 · 모서리

enum SDSpace {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    /// 화면 좌우 여백
    static let xl: CGFloat = 20
    /// 섹션 사이
    static let xxl: CGFloat = 32
}

enum SDRadius {
    /// 화면에서 가장 강조하는 블록 하나
    static let hero: CGFloat = 20
    static let card: CGFloat = 16
    static let control: CGFloat = 12
    static let chip: CGFloat = 8
}

// MARK: - 글자
// Dynamic Type을 따르도록 시스템 텍스트 스타일만 사용한다. 숫자 강조에만 둥근 서체를 쓴다.

extension Font {
    static let sdScreenTitle = Font.title.weight(.bold)
    static let sdSection = Font.title3.weight(.bold)
    static let sdCardTitle = Font.headline
    static let sdBody = Font.body
    static let sdBodyStrong = Font.body.weight(.semibold)
    static let sdSub = Font.subheadline
    static let sdSubStrong = Font.subheadline.weight(.semibold)
    static let sdCaption = Font.footnote
    static let sdCaptionStrong = Font.footnote.weight(.semibold)
    static let sdMicro = Font.caption2.weight(.semibold)

    /// 남은 시간처럼 크게 보여주는 숫자
    static let sdDisplayNumber = Font.system(.largeTitle, design: .rounded, weight: .bold)
    static let sdNumber = Font.system(.subheadline, design: .rounded, weight: .bold)
}
