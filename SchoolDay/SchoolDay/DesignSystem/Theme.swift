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
    static let sdPrimary = Color(light: 0x3985F7, dark: 0x6EA8FB)
    /// 면을 채우는 블루. 위에 흰 글자가 올라가므로 다크에서도 충분히 진하게 둔다.
    static let sdHero = Color(light: 0x3985F7, dark: 0x3478E6)
    static let sdPrimarySoft = Color(light: 0xEAF2FF, dark: 0x1D2B42)

    // 바탕: 화면은 흰색, 카드는 아주 옅은 회색 면. (다크에서는 검정 바탕에 한 단계 밝은 면)
    static let sdBackground = Color(light: 0xFFFFFF, dark: 0x17191D)
    /// 섹션과 섹션 사이를 나누는 굵은 회색 띠
    static let sdBand = Color(light: 0xF2F4F6, dark: 0x0F1114)
    /// 카드 면. 밝은 화면에서는 흰 면에 가는 테두리(sdCardBorder)로 구분한다.
    static let sdSurface = Color(light: 0xFFFFFF, dark: 0x22252B)
    static let sdCardBorder = Color(light: 0xE9EDF2, dark: 0x2D3138)
    /// 칩·둥근 버튼·입력칸처럼 살짝 눌린 면
    static let sdFill = Color(light: 0xF2F4F6, dark: 0x2A2D34)
    static let sdSeparator = Color(light: 0xE9EDF2, dark: 0x2D3138)
    /// 설정처럼 목록으로 된 화면의 바탕 (목록 줄은 시스템 기본 면)
    static let sdGrouped = Color(light: 0xF2F4F6, dark: 0x0F1114)

    // 글자
    static let sdText = Color(light: 0x191F28, dark: 0xF2F4F6)
    static let sdSubText = Color(light: 0x929BA7, dark: 0x99A2AD)
    /// 본문보다 한 단계 약한 글자 (보조 설명이 아닌 2차 정보)
    static let sdSecondaryText = Color(light: 0x4E5968, dark: 0xC5CBD3)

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

/// 과목 색. 밝기와 채도를 맞춘 파스텔 6색만 쓴다. 과목명이 같으면 항상 같은 색이 나온다.
/// 면(fill) 위의 과목명은 항상 본문 글자색(sdText)으로 써서 대비를 확보하고, ink는 교시 번호 같은 강조에만 쓴다.
enum SubjectColor {
    static let palette: [SDTone] = [
        SDTone(fillLight: 0xE4EEFF, fillDark: 0x243553, inkLight: 0x2B62C4, inkDark: 0x9CC2FC), // 블루
        SDTone(fillLight: 0xDFF4E8, fillDark: 0x203D35, inkLight: 0x1B7A4B, inkDark: 0x7FDCAD), // 민트
        SDTone(fillLight: 0xFFECD9, fillDark: 0x453424, inkLight: 0xA9570F, inkDark: 0xF5BC88), // 피치
        SDTone(fillLight: 0xECE7FF, fillDark: 0x332F52, inkLight: 0x5B3FCB, inkDark: 0xBDAFFA), // 라벤더
        SDTone(fillLight: 0xFFE6EF, fillDark: 0x472A37, inkLight: 0xB3306B, inkDark: 0xF5A6C8), // 핑크
        SDTone(fillLight: 0xDCF3F6, fillDark: 0x1F3C41, inkLight: 0x0F7281, inkDark: 0x7DD6E2), // 스카이
    ]

    /// 일정 구분 등 과목이 아닌 곳에 쓰는 중립 톤
    static let neutral = SDTone(fillLight: 0xECEFF3, fillDark: 0x2C313A, inkLight: 0x566170, inkDark: 0xB4BCC8)

    /// 사용자가 색을 골랐으면 그 색, 아니면 과목명으로 정한 색
    static func tone(index: Int?, subject: String) -> SDTone {
        if let index, palette.indices.contains(index) { return palette[index] }
        // 과목명을 고르게 흩어 주는 해시(FNV-1a). 실행할 때마다 같은 값이 나온다.
        var hash: UInt32 = 2_166_136_261
        for scalar in subject.unicodeScalars {
            hash = (hash ^ scalar.value) &* 16_777_619
        }
        // 아래쪽 비트는 "…2"처럼 끝 글자가 같은 과목끼리 몰리므로 위쪽 비트를 쓴다.
        return palette[Int((hash >> 8) % UInt32(palette.count))]
    }
}

extension EventKind {
    var tone: SDTone {
        switch self {
        case .holiday: return SDTone(fillLight: 0xFFE8E8, fillDark: 0x422325, inkLight: 0xC9363B, inkDark: 0xF79698)
        case .dayOff: return SubjectColor.palette[2]
        case .vacation: return SubjectColor.palette[1]
        case .exam: return SubjectColor.palette[3]
        case .event: return SubjectColor.palette[0]
        case .personal: return SubjectColor.palette[5]
        case .assessment: return SubjectColor.palette[4]
        case .other: return SubjectColor.neutral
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
