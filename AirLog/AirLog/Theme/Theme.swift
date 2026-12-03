import SwiftUI

// 공항 전광판 분위기: 검정 바탕, 호박색 글자. 앱 전체가 어두운 화면 하나로 고정이다.

extension Color {
    init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        var v: UInt64 = 0
        Scanner(string: s).scanHexInt64(&v)
        self.init(
            .sRGB,
            red: Double((v >> 16) & 0xFF) / 255,
            green: Double((v >> 8) & 0xFF) / 255,
            blue: Double(v & 0xFF) / 255,
            opacity: 1
        )
    }
}

enum Palette {
    static let background = Color(hex: "#0B0D12")
    static let surface = Color(hex: "#141821")
    static let raised = Color(hex: "#1C212C")
    static let hairline = Color(hex: "#2A303D")
    static let ink = Color(hex: "#F3F5F8")
    static let sub = Color(hex: "#9AA1AE")
    static let faint = Color(hex: "#5C6472")

    /// 전광판 글자색
    static let amber = Color(hex: "#FFC42E")
    static let board = Color(hex: "#07080B")
    static let tile = Color(hex: "#15181F")
    static let tileEdge = Color(hex: "#262B36")

    static let good = Color(hex: "#3DDC84")
    static let warn = Color(hex: "#FF9F45")
    static let bad = Color(hex: "#FF5A5F")
    static let info = Color(hex: "#5AB0FF")

    /// 탑승권 종이색
    static let paper = Color(hex: "#F6F3EC")
    static let paperInk = Color(hex: "#14161A")
    static let paperSub = Color(hex: "#7A7668")
}

extension Font {
    /// 전광판용 고정폭 글꼴
    static func board(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }

    static func app(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}

struct Card: ViewModifier {
    var padding: CGFloat = 16
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(Palette.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Palette.hairline, lineWidth: 1)
            )
    }
}

extension View {
    func card(padding: CGFloat = 16) -> some View { modifier(Card(padding: padding)) }
}

/// 탭 화면 맨 위 제목
struct ScreenTitle: View {
    let title: String
    let subtitle: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.app(30, weight: .heavy))
                .foregroundStyle(Palette.ink)
            Text(subtitle)
                .font(.app(13))
                .foregroundStyle(Palette.sub)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.top, 4)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// 미리보기(가짜) 자료임을 알리는 표시
struct PreviewBadge: View {
    var body: some View {
        Text("미리보기")
            .font(.app(11, weight: .bold))
            .foregroundStyle(Palette.board)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Palette.warn, in: Capsule())
            .accessibilityLabel("실제 운항 정보가 아닌 미리보기 자료")
    }
}
