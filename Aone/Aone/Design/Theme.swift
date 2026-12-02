import SwiftUI
import UIKit

/// AONE 디자인 시스템. 흰 바탕, 검정 글자, 얇은 선. 그라데이션·그림자·유리 효과를 쓰지 않는다.
enum Theme {
    private static func dynamic(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(UIColor { trait in
            let hex = trait.userInterfaceStyle == .dark ? dark : light
            return UIColor(
                red: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255,
                alpha: 1)
        })
    }

    static let background = dynamic(0xFFFFFF, 0x0E0E0E)
    static let surface = dynamic(0xF6F6F6, 0x1A1A1A)
    static let ink = dynamic(0x171717, 0xF2F2F2)
    static let secondary = dynamic(0x8A8A8A, 0x8E8E8E)
    static let divider = dynamic(0xEEEEEE, 0x262626)
    static let onInk = dynamic(0xFFFFFF, 0x0E0E0E)
    static let positive = dynamic(0x1F8A4C, 0x4CC38A)
    static let negative = dynamic(0xC0392B, 0xE5695B)

    static let radius: CGFloat = 12
    static let gutter: CGFloat = 20
}

extension Font {
    static let aoneTitle = Font.system(size: 26, weight: .semibold)
    static let aoneHeadline = Font.system(size: 17, weight: .semibold)
    static let aoneBody = Font.system(size: 16)
    static let aoneCallout = Font.system(size: 15)
    static let aoneCaption = Font.system(size: 13)
}

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(Theme.onInk)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(Theme.ink.opacity(isEnabled ? (configuration.isPressed ? 0.8 : 1) : 0.3), in: RoundedRectangle(cornerRadius: Theme.radius))
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .medium))
            .foregroundStyle(Theme.ink)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(Theme.surface.opacity(configuration.isPressed ? 0.6 : 1), in: RoundedRectangle(cornerRadius: Theme.radius))
    }
}

/// 얇은 선으로 둘러싼 카드.
struct Card<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.background, in: RoundedRectangle(cornerRadius: Theme.radius))
            .overlay(RoundedRectangle(cornerRadius: Theme.radius).stroke(Theme.divider, lineWidth: 1))
    }
}

struct SectionTitle: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(Theme.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

struct StatusBadge: View {
    enum Tone { case positive, neutral, negative }
    let text: String
    var tone: Tone = .neutral

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text).font(.system(size: 12, weight: .medium)).foregroundStyle(tone == .neutral ? Theme.secondary : color)
        }
        .accessibilityElement(children: .combine)
    }

    private var color: Color {
        switch tone {
        case .positive: return Theme.positive
        case .neutral: return Theme.secondary
        case .negative: return Theme.negative
        }
    }
}

struct EmptyState: View {
    let symbol: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 28, weight: .light)).foregroundStyle(Theme.secondary)
            Text(title).font(.aoneHeadline).foregroundStyle(Theme.ink)
            Text(message).font(.aoneCallout).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
        }
        .padding(.horizontal, 36)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct LogoMark: View {
    var size: CGFloat = 28

    var body: some View {
        Image("LogoMark")
            .resizable()
            .scaledToFit()
            .frame(height: size)
            .foregroundStyle(Theme.ink)
            .accessibilityHidden(true)
    }
}

/// 한 줄짜리 목록 행: 아이콘 · 제목/설명 · 오른쪽 요소
struct ListRow<Trailing: View>: View {
    let symbol: String
    let title: String
    var subtitle: String?
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 17))
                .foregroundStyle(Theme.ink)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.aoneBody).foregroundStyle(Theme.ink)
                if let subtitle, !subtitle.isEmpty {
                    Text(subtitle).font(.aoneCaption).foregroundStyle(Theme.secondary).lineLimit(2)
                }
            }
            Spacer(minLength: 8)
            trailing
        }
        .padding(.vertical, 12)
        .contentShape(Rectangle())
    }
}

extension View {
    /// 화면 공통 배경
    func aoneScreen() -> some View {
        background(Theme.background.ignoresSafeArea())
    }
}

extension Date {
    var relativeText: String {
        let calendar = Calendar.current
        if calendar.isDateInToday(self) {
            return formatted(date: .omitted, time: .shortened)
        }
        if calendar.isDateInYesterday(self) { return "어제" }
        return formatted(.dateTime.month().day())
    }
}
