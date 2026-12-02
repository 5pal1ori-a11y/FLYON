import SwiftUI

// SAY! 디자인 시스템: 색, 글자, 모서리, 간격을 한곳에서 정의한다.

extension Color {
    init(hex: UInt32) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: 1
        )
    }
}

enum SayColor {
    static let primary = Color(hex: 0x2457F5)
    static let deep = Color(hex: 0x173BCB)
    static let light = Color(hex: 0xEDF2FF)
    static let background = Color.white
    static let surface = Color(hex: 0xF6F7FA)
    static let line = Color(hex: 0xE6E8EE)
    static let text = Color(hex: 0x191B23)
    static let sub = Color(hex: 0x858B98)
    static let success = Color(hex: 0x27B77A)
    static let successLight = Color(hex: 0xE6F7EF)
    static let warning = Color(hex: 0xFFB547)
    static let danger = Color(hex: 0xE5484D)
    static let dangerLight = Color(hex: 0xFDECEC)
    static let locked = Color(hex: 0xD5D8E0)

    // 브랜드 강조 영역에만 쓰는 그라데이션
    static let brandGradient = LinearGradient(
        colors: [Color(hex: 0x2E6BFF), Color(hex: 0x173BCB)],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )
}

// 모서리 반경: 작은 요소 10, 버튼·입력 14, 큰 영역 20
enum Radius {
    static let small: CGFloat = 10
    static let medium: CGFloat = 14
    static let large: CGFloat = 20
}

enum Space {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
    static let page: CGFloat = 20
}

enum SayFont {
    static let display = Font.system(size: 30, weight: .bold)
    static let title = Font.system(size: 24, weight: .bold)
    static let heading = Font.system(size: 19, weight: .bold)
    static let bodyBold = Font.system(size: 16, weight: .semibold)
    static let body = Font.system(size: 16, weight: .regular)
    static let caption = Font.system(size: 13, weight: .medium)
    static let small = Font.system(size: 12, weight: .medium)
    static let english = Font.system(size: 22, weight: .semibold)
}

// MARK: - 버튼

struct PrimaryButtonStyle: ButtonStyle {
    var color: Color = SayColor.primary
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .bold))
            .foregroundStyle(isEnabled ? Color.white : SayColor.sub)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background(isEnabled ? color : SayColor.line)
            .clipShape(RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(SayColor.primary)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(SayColor.light)
            .clipShape(RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// 누르면 살짝 줄어드는 기본 눌림 효과
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

// MARK: - 공통 요소

struct SayProgressBar: View {
    var value: Double
    var height: CGFloat = 10
    var color: Color = SayColor.primary

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(SayColor.light)
                Capsule()
                    .fill(color)
                    .frame(width: max(height, geo.size.width * CGFloat(min(1, max(0, value)))))
                    .opacity(value > 0 ? 1 : 0)
            }
        }
        .frame(height: height)
        .animation(.easeOut(duration: 0.35), value: value)
    }
}

struct StatPill: View {
    let icon: String
    let text: String
    var tint: Color = SayColor.primary

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(tint)
            Text(text)
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(SayColor.text)
        }
        .padding(.horizontal, 10)
        .frame(height: 32)
        .background(SayColor.surface)
        .clipShape(Capsule())
    }
}

struct SectionTitle: View {
    let title: String
    var trailing: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title)
                .font(SayFont.heading)
                .foregroundStyle(SayColor.text)
            Spacer()
            if let trailing {
                Text(trailing)
                    .font(SayFont.caption)
                    .foregroundStyle(SayColor.sub)
            }
        }
    }
}

/// 원형 아이콘 버튼 (다시 듣기, 닫기 등)
struct CircleIconButton: View {
    let icon: String
    var size: CGFloat = 44
    var tint: Color = SayColor.text
    var background: Color = SayColor.surface
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: size * 0.38, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: size, height: size)
                .background(background)
                .clipShape(Circle())
        }
        .buttonStyle(PressStyle())
    }
}

/// 선택지 한 줄 (온보딩, 문제 보기)
struct ChoiceRow: View {
    let title: String
    var subtitle: String? = nil
    var icon: String? = nil
    var state: ChoiceState = .normal

    enum ChoiceState { case normal, selected, correct, wrong, dimmed }

    private var border: Color {
        switch state {
        case .normal, .dimmed: return SayColor.line
        case .selected: return SayColor.primary
        case .correct: return SayColor.success
        case .wrong: return SayColor.danger
        }
    }

    private var fill: Color {
        switch state {
        case .normal, .dimmed: return SayColor.background
        case .selected: return SayColor.light
        case .correct: return SayColor.successLight
        case .wrong: return SayColor.dangerLight
        }
    }

    var body: some View {
        HStack(spacing: Space.m) {
            if let icon {
                Image(systemName: icon)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(state == .selected ? SayColor.primary : SayColor.sub)
                    .frame(width: 28)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(SayFont.bodyBold)
                    .foregroundStyle(SayColor.text)
                    .multilineTextAlignment(.leading)
                if let subtitle {
                    Text(subtitle)
                        .font(SayFont.caption)
                        .foregroundStyle(SayColor.sub)
                        .multilineTextAlignment(.leading)
                }
            }
            Spacer(minLength: 0)
            if state == .correct {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(SayColor.success)
            } else if state == .wrong {
                Image(systemName: "xmark.circle.fill").foregroundStyle(SayColor.danger)
            }
        }
        .padding(.horizontal, Space.l)
        .frame(minHeight: 58)
        .padding(.vertical, 6)
        .background(fill)
        .overlay(
            RoundedRectangle(cornerRadius: Radius.medium, style: .continuous)
                .stroke(border, lineWidth: state == .normal || state == .dimmed ? 1 : 2)
        )
        .clipShape(RoundedRectangle(cornerRadius: Radius.medium, style: .continuous))
        .opacity(state == .dimmed ? 0.5 : 1)
        .contentShape(Rectangle())
    }
}

/// 단어 타일처럼 줄을 바꿔 가며 놓는 레이아웃
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8
    var centered: Bool = false

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        let rows = computeRows(width: width, subviews: subviews)
        let height = rows.reduce(CGFloat(0)) { $0 + $1.height } + lineSpacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = computeRows(width: bounds.width, subviews: subviews)
        var y = bounds.minY
        for row in rows {
            var x = bounds.minX + (centered ? (bounds.width - row.width) / 2 : 0)
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(
                    at: CGPoint(x: x, y: y + (row.height - size.height) / 2),
                    proposal: ProposedViewSize(size)
                )
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func computeRows(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var current = Row()
        for index in subviews.indices {
            let size = subviews[index].sizeThatFits(.unspecified)
            let needed = current.indices.isEmpty ? size.width : current.width + spacing + size.width
            if needed > width, !current.indices.isEmpty {
                rows.append(current)
                current = Row()
                current.indices = [index]
                current.width = size.width
                current.height = size.height
            } else {
                current.indices.append(index)
                current.width = needed
                current.height = max(current.height, size.height)
            }
        }
        if !current.indices.isEmpty { rows.append(current) }
        return rows
    }
}

extension View {
    /// 화면 좌우 기본 여백
    func pagePadding() -> some View {
        padding(.horizontal, Space.page)
    }

    /// 스크롤한 내용이 상태 표시줄 아래로 비치지 않게 위쪽을 배경색으로 덮는다.
    func statusBarCover() -> some View {
        safeAreaInset(edge: .top, spacing: 0) {
            Color.clear.frame(height: 0).background(SayColor.background)
        }
    }
}
