import SwiftUI

/// 앱 전체 아이콘 규칙.
///
/// - 모양: SF Symbols의 채워진(fill) 모양을 같은 굵기로 쓴다.
/// - 색: 기능마다 파스텔 톤 하나를 정해, 옅은 면 위에 같은 계열의 진한 색으로 그린다.
/// - 같은 기능은 어느 화면에서나 같은 아이콘·같은 색이다. (예: 급식은 항상 피치색 포크·나이프)
enum SDIconStyle {
    private static let table: [String: (symbol: String, tone: SDTone)] = [
        // 주요 기능
        "calendar.day.timeline.left": ("calendar.day.timeline.left", SubjectColor.palette[0]),
        "fork.knife": ("fork.knife", SubjectColor.palette[2]),
        "calendar": ("calendar", SubjectColor.palette[3]),
        "building.columns": ("building.columns.fill", SubjectColor.palette[5]),
        "bubble.left.and.bubble.right": ("bubble.left.and.bubble.right.fill", SubjectColor.palette[0]),
        // 설정
        "bell": ("bell.fill", SubjectColor.palette[4]),
        "clock": ("clock.fill", SubjectColor.palette[1]),
        "circle.lefthalf.filled": ("circle.lefthalf.filled", SubjectColor.palette[3]),
        "arrow.clockwise": ("arrow.clockwise", SubjectColor.palette[5]),
        "hand.raised": ("hand.raised.fill", SubjectColor.palette[3]),
        "doc.text": ("doc.text.fill", SubjectColor.palette[2]),
        "info.circle": ("info.circle.fill", SubjectColor.neutral),
        // 안내 · 상태
        "exclamationmark.triangle": ("exclamationmark.triangle.fill", EventKind.holiday.tone),
        "calendar.badge.exclamationmark": ("calendar.badge.exclamationmark", SubjectColor.palette[3]),
        "moon.zzz": ("moon.zzz.fill", SubjectColor.palette[3]),
        "moon.zzz.fill": ("moon.zzz.fill", SubjectColor.palette[3]),
        "checkmark.circle.fill": ("checkmark.circle.fill", SubjectColor.palette[1]),
        "magnifyingglass": ("magnifyingglass", SubjectColor.neutral),
        "square.and.pencil": ("square.and.pencil", SubjectColor.palette[0]),
        "hourglass": ("hourglass", SubjectColor.palette[2]),
        // 식사 종류
        "sunrise": ("sunrise.fill", SubjectColor.palette[2]),
        "sun.max": ("sun.max.fill", SDTone(fillLight: 0xFFF3CC, fillDark: 0x3A3118, inkLight: 0xE0A100, inkDark: 0xF2CC55)),
        "moon.stars": ("moon.stars.fill", SubjectColor.palette[3]),
        // 커뮤니티 게시판
        "square.grid.2x2": ("square.grid.2x2.fill", SubjectColor.neutral),
        "bubble.left": ("bubble.left.fill", SubjectColor.palette[0]),
        "backpack": ("backpack.fill", SubjectColor.palette[1]),
        "pencil.and.ruler": ("pencil.and.ruler.fill", SubjectColor.palette[3]),
        "questionmark.bubble": ("questionmark.bubble.fill", SubjectColor.palette[2]),
        "person.3": ("person.3.fill", SubjectColor.palette[4]),
        "shippingbox": ("shippingbox.fill", SubjectColor.palette[5]),
        // 커뮤니티 규칙
        "person.crop.circle.badge.checkmark": ("person.crop.circle.badge.checkmark", SubjectColor.palette[1]),
        "eye.slash": ("eye.slash.fill", SubjectColor.palette[3]),
        "exclamationmark.bubble": ("exclamationmark.bubble.fill", SubjectColor.palette[4]),
    ]

    static func symbol(for name: String) -> String { table[name]?.symbol ?? name }
    /// 아이콘 색은 한 가지로 통일한다: 회색 면 위의 진한 회색. (오류만 붉은색)
    static func tone(for name: String) -> SDTone {
        if name == "exclamationmark.triangle" { return EventKind.holiday.tone }
        // 끼니 아이콘(해돋이 · 해 · 달)은 구분을 위해 고유 색을 유지한다.
        if ["sunrise", "sun.max", "moon.stars"].contains(name), let tone = table[name]?.tone { return tone }
        return SDTone(fillLight: 0xF2F4F6, fillDark: 0x2A2D34, inkLight: 0x4E5968, inkDark: 0xC5CBD3)
    }

    /// 브랜드 강조 아이콘 (홈 바로가기 등)
    static let brand = SDTone(fillLight: 0xEAF2FF, fillDark: 0x1D2B42, inkLight: 0x3985F7, inkDark: 0x6EA8FB)
}

/// 파스텔 타일 위의 아이콘. 크기만 정하면 모서리와 아이콘 크기는 비율로 맞춘다.
struct SDIconTile: View {
    enum Shape { case rounded, circle }

    let systemImage: String
    var size: CGFloat = 32
    var shape: Shape = .rounded
    /// 블루 강조 아이콘으로 그릴지
    var isBrand = false

    var body: some View {
        let tone = isBrand ? SDIconStyle.brand : SDIconStyle.tone(for: systemImage)
        Image(systemName: SDIconStyle.symbol(for: systemImage))
            .font(.system(size: size * 0.46, weight: .semibold))
            .symbolRenderingMode(.hierarchical)
            .foregroundStyle(tone.ink)
            .frame(width: size, height: size)
            .background(tone.fill, in: RoundedRectangle(cornerRadius: shape == .circle ? size / 2 : size * 0.3, style: .continuous))
            .accessibilityHidden(true)
    }
}
