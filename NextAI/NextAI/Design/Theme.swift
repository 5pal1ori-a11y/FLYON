import SwiftUI

// 디자인 시스템. 흰색과 검은색을 기본으로 하고, 색은 상태 표시에만 절제해서 쓴다.
// 시스템 색을 써서 라이트·다크 모드를 모두 따른다.

enum Theme {
    static let background = Color(.systemBackground)
    static let surface = Color(.secondarySystemBackground)
    static let surfaceStrong = Color(.tertiarySystemFill)
    static let line = Color(.separator).opacity(0.7)
    static let ink = Color.primary
    static let muted = Color.secondary
    static let faint = Color(.tertiaryLabel)

    static let success = Color(red: 0.09, green: 0.55, blue: 0.33)
    static let warning = Color(red: 0.80, green: 0.50, blue: 0.05)
    static let danger = Color(red: 0.78, green: 0.20, blue: 0.18)

    static let radius: CGFloat = 14
    static let radiusSmall: CGFloat = 10
    static let gutter: CGFloat = 20
}

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(Theme.background)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(Theme.ink.opacity(isEnabled ? (configuration.isPressed ? 0.75 : 1) : 0.25), in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.medium))
            .foregroundStyle(Theme.ink)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(configuration.isPressed ? Theme.surfaceStrong : Theme.surface, in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
    }
}

/// 작은 원형 아이콘 버튼 (상단 바, 입력창)
struct IconButton: View {
    let systemName: String
    let label: String
    var filled = false
    var size: CGFloat = 36
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: size * 0.45, weight: .semibold))
                .foregroundStyle(filled ? Theme.background : Theme.ink)
                .frame(width: size, height: size)
                .background(filled ? Theme.ink : Color.clear, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// 구역 제목 (작은 대문자 느낌의 보조 제목)
struct SectionLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(Theme.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension Date {
    /// 목록에 쓰는 짧은 날짜: 오늘이면 시각, 올해면 월·일, 아니면 연·월·일
    var shortLabel: String {
        let calendar = Calendar.current
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ko_KR")
        if calendar.isDateInToday(self) {
            formatter.dateFormat = "a h:mm"
        } else if calendar.isDateInYesterday(self) {
            return "어제"
        } else if calendar.isDate(self, equalTo: Date(), toGranularity: .year) {
            formatter.dateFormat = "M월 d일"
        } else {
            formatter.dateFormat = "yyyy. M. d."
        }
        return formatter.string(from: self)
    }
}
