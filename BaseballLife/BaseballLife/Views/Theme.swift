import SwiftUI

enum Theme {
    static let bgTop = Color(red: 0.055, green: 0.070, blue: 0.105)
    static let bgBottom = Color(red: 0.030, green: 0.038, blue: 0.058)
    static let card = Color.white.opacity(0.05)
    static let cardStroke = Color.white.opacity(0.08)
    static let gold = Color(red: 0.91, green: 0.77, blue: 0.45)
    static let grass = Color(red: 0.16, green: 0.42, blue: 0.31)
    static let dirt = Color(red: 0.62, green: 0.49, blue: 0.36)
    static let sub = Color.white.opacity(0.55)
    static let good = Color(red: 0.42, green: 0.82, blue: 0.62)
    static let bad = Color(red: 0.95, green: 0.50, blue: 0.50)
    static let ink = Color(red: 0.07, green: 0.08, blue: 0.11)

    static var background: some View {
        ZStack {
            LinearGradient(colors: [bgTop, bgBottom], startPoint: .top, endPoint: .bottom)
            RadialGradient(colors: [gold.opacity(0.07), .clear], center: .topTrailing, startRadius: 10, endRadius: 420)
        }
        .ignoresSafeArea()
    }

    static func title(_ size: CGFloat) -> Font { .system(size: size, weight: .bold) }

    /// 화면 전체에서 한 단계씩 가볍게 쓴다(굵은 글씨가 많으면 답답해 보인다)
    static func body(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font {
        let w: Font.Weight
        switch weight {
        case .black: w = .heavy
        case .heavy: w = .bold
        case .bold: w = .semibold
        case .medium: w = .regular
        default: w = weight
        }
        return .system(size: size, weight: w)
    }
}

// MARK: - 공용 모양

/// 홈 플레이트(오각형)
struct HomePlate: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY + rect.height * 0.55))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.minY + rect.height * 0.55))
        p.closeSubpath()
        return p
    }
}

struct Diamond: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.midX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
        p.closeSubpath()
        return p
    }
}

// MARK: - 공용 컴포넌트

extension View {
    /// 모든 카드가 쓰는 바탕
    func panel(_ radius: CGFloat = 18, stroke: Color = Theme.cardStroke) -> some View {
        self
            .background(Theme.card, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(stroke, lineWidth: 1))
    }
}

struct Card<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .panel()
    }
}

struct GradeBadge: View {
    let grade: Grade
    var size: CGFloat = 34

    var body: some View {
        Text(grade.label)
            .font(.system(size: size * 0.52, weight: .bold))
            .foregroundStyle(grade.color)
            .frame(width: size, height: size)
            .background(grade.color.opacity(0.14), in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).stroke(grade.color.opacity(0.55), lineWidth: 1))
    }
}

struct LeagueTag: View {
    let league: League

    var body: some View {
        HStack(spacing: 5) {
            Circle().fill(league.color).frame(width: 5, height: 5)
            Text(league.name).font(.system(size: 11, weight: .semibold))
        }
        .foregroundStyle(Color.white.opacity(0.85))
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Color.white.opacity(0.07), in: Capsule())
    }
}

struct StarChip: View {
    let stars: Int

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "star.fill").font(.system(size: 11)).foregroundStyle(Theme.gold)
            Text("\(stars)").font(.system(size: 14, weight: .semibold)).monospacedDigit()
                .contentTransition(.numericText())
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
        .background(Color.white.opacity(0.06), in: Capsule())
        .overlay(Capsule().stroke(Color.white.opacity(0.10), lineWidth: 1))
    }
}

/// 스타 비용 표시
struct StarCost: View {
    let amount: Int
    var size: CGFloat = 12

    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "star.fill").font(.system(size: size - 2))
            Text("\(amount)").font(.system(size: size, weight: .semibold)).monospacedDigit()
        }
    }
}

struct TeamLogo: View {
    let symbol: Int
    let color: Int
    var size: CGFloat = 56

    var body: some View {
        let c = GameData.logoColors[min(max(color, 0), GameData.logoColors.count - 1)]
        let s = GameData.logoSymbols[min(max(symbol, 0), GameData.logoSymbols.count - 1)]
        ZStack {
            Circle().fill(LinearGradient(colors: [c, c.opacity(0.55)], startPoint: .top, endPoint: .bottom))
            Circle().stroke(Color.white.opacity(0.75), lineWidth: max(1, size * 0.03)).padding(size * 0.06)
            Text(s).font(.system(size: size * 0.46))
        }
        .frame(width: size, height: size)
    }
}

struct SkillBar: View {
    let value: Int
    let color: Color
    var height: CGFloat = 6

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.08))
                Capsule()
                    .fill(color.opacity(0.9))
                    .frame(width: max(height, geo.size.width * CGFloat(min(max(value, 0), 99)) / 99.0))
            }
        }
        .frame(height: height)
    }
}

/// 6개 능력치를 작게 한눈에
struct MiniSkills: View {
    let player: Player

    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 9) {
            ForEach(Skill.allCases) { s in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(s.name(for: player.role)).font(.system(size: 10)).foregroundStyle(Theme.sub)
                        Spacer()
                        Text("\(player.skill(s))").font(.system(size: 11, weight: .semibold)).monospacedDigit()
                    }
                    SkillBar(value: player.skill(s), color: s.color, height: 3)
                }
            }
        }
    }
}

struct ScreenHeader: View {
    let title: String
    let subtitle: String
    @Environment(GameStore.self) private var store

    var body: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 30, weight: .bold)).tracking(-0.5)
                Text(subtitle).font(.system(size: 13)).foregroundStyle(Theme.sub)
            }
            Spacer()
            StarChip(stars: store.state.stars)
        }
        .padding(.bottom, 2)
    }
}

/// 섹션 제목(작은 대문자 느낌)
struct SectionLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.system(size: 12, weight: .semibold))
            .tracking(0.6)
            .foregroundStyle(Theme.sub)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    var color: Color = Theme.gold
    var enabled: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(Theme.ink)
            .padding(.vertical, 15)
            .frame(maxWidth: .infinity)
            .background(color, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.35)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}

/// 테두리만 있는 보조 버튼
struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(.white)
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity)
            .background(Color.white.opacity(configuration.isPressed ? 0.12 : 0.06), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.white.opacity(0.14), lineWidth: 1))
    }
}
