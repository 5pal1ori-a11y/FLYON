import SwiftUI

enum Theme {
    static let bgTop = Color(red: 0.04, green: 0.08, blue: 0.17)
    static let bgBottom = Color(red: 0.03, green: 0.20, blue: 0.20)
    static let card = Color.white.opacity(0.07)
    static let cardStroke = Color.white.opacity(0.10)
    static let gold = Color(red: 1.00, green: 0.78, blue: 0.29)
    static let grass = Color(red: 0.13, green: 0.55, blue: 0.33)
    static let dirt = Color(red: 0.77, green: 0.56, blue: 0.33)
    static let sub = Color.white.opacity(0.62)

    static var background: some View {
        LinearGradient(colors: [bgTop, bgBottom], startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
    }

    static func title(_ size: CGFloat) -> Font { .system(size: size, weight: .heavy, design: .rounded) }
    static func body(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font { .system(size: size, weight: weight, design: .rounded) }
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

struct Card<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Theme.cardStroke, lineWidth: 1))
    }
}

struct GradeBadge: View {
    let grade: Grade
    var size: CGFloat = 34

    var body: some View {
        Text(grade.label)
            .font(.system(size: size * 0.58, weight: .black, design: .rounded))
            .foregroundStyle(.black.opacity(0.85))
            .frame(width: size, height: size)
            .background(
                LinearGradient(colors: [grade.color, grade.color.opacity(0.65)], startPoint: .topLeading, endPoint: .bottomTrailing),
                in: RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
            )
            .shadow(color: grade.color.opacity(0.5), radius: grade >= .a ? 6 : 0)
    }
}

struct LeagueTag: View {
    let league: League

    var body: some View {
        Text(league.name)
            .font(Theme.body(11, .bold))
            .foregroundStyle(league.color)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(league.color.opacity(0.16), in: Capsule())
    }
}

struct StarChip: View {
    let stars: Int

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "star.fill").foregroundStyle(Theme.gold)
            Text("\(stars)").font(Theme.body(15, .bold)).monospacedDigit()
                .contentTransition(.numericText())
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Color.black.opacity(0.35), in: Capsule())
        .overlay(Capsule().stroke(Theme.gold.opacity(0.35), lineWidth: 1))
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
            Circle().fill(LinearGradient(colors: [c, c.opacity(0.6)], startPoint: .top, endPoint: .bottom))
            Circle().stroke(Color.white.opacity(0.85), lineWidth: size * 0.05).padding(size * 0.05)
            Text(s).font(.system(size: size * 0.5))
        }
        .frame(width: size, height: size)
        .shadow(color: c.opacity(0.5), radius: 8, y: 3)
    }
}

struct SkillBar: View {
    let value: Int
    let color: Color
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.10))
                Capsule()
                    .fill(LinearGradient(colors: [color.opacity(0.7), color], startPoint: .leading, endPoint: .trailing))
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
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
            ForEach(Skill.allCases) { s in
                VStack(alignment: .leading, spacing: 3) {
                    HStack {
                        Text(s.name(for: player.role)).font(Theme.body(10)).foregroundStyle(Theme.sub)
                        Spacer()
                        Text("\(player.skill(s))").font(Theme.body(11, .bold)).monospacedDigit()
                    }
                    SkillBar(value: player.skill(s), color: s.color, height: 5)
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
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Theme.title(28))
                Text(subtitle).font(Theme.body(13)).foregroundStyle(Theme.sub)
            }
            Spacer()
            StarChip(stars: store.state.stars)
        }
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    var color: Color = Theme.gold
    var enabled: Bool = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.body(16, .heavy))
            .foregroundStyle(.black.opacity(0.85))
            .padding(.vertical, 14)
            .frame(maxWidth: .infinity)
            .background(
                LinearGradient(colors: [color, color.opacity(0.75)], startPoint: .top, endPoint: .bottom),
                in: RoundedRectangle(cornerRadius: 16, style: .continuous)
            )
            .opacity(enabled ? 1 : 0.4)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.25), value: configuration.isPressed)
    }
}
