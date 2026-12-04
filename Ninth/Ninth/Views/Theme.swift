import SwiftUI

enum Theme {
    static let bg = Color(red: 0.953, green: 0.957, blue: 0.965)
    static let panel = Color.white
    static let panel2 = Color(red: 0.925, green: 0.933, blue: 0.945)
    static let ink = Color(red: 0.07, green: 0.10, blue: 0.16)
    static let line = Color(red: 0.07, green: 0.10, blue: 0.16).opacity(0.08)
    static let navy = Color(red: 0.09, green: 0.18, blue: 0.36)
    static let silver = Color(red: 0.09, green: 0.18, blue: 0.36)
    static let sub = Color(red: 0.07, green: 0.10, blue: 0.16).opacity(0.62)
    static let dim = Color(red: 0.07, green: 0.10, blue: 0.16).opacity(0.40)
    static let accent = Color(red: 0.04, green: 0.42, blue: 0.30)
    static let good = Color(red: 0.08, green: 0.58, blue: 0.36)
    static let bad = Color(red: 0.84, green: 0.24, blue: 0.24)
    static let gold = Color(red: 0.78, green: 0.52, blue: 0.06)

    static func grade(_ g: Grade) -> Color {
        switch g {
        case .S: return gold
        case .A: return Color(red: 0.84, green: 0.28, blue: 0.26)
        case .B: return Color(red: 0.13, green: 0.42, blue: 0.82)
        case .C: return good
        case .D: return Color(white: 0.52)
        }
    }

    static func card(_ g: CardGrade) -> Color {
        switch g {
        case .SS: return Color(red: 0.56, green: 0.24, blue: 0.80)
        case .S: return gold
        case .A: return Color(red: 0.84, green: 0.28, blue: 0.26)
        case .B: return Color(red: 0.13, green: 0.42, blue: 0.82)
        case .C: return Color(white: 0.45)
        }
    }

    static func team(_ hue: Double) -> Color { Color(hue: hue, saturation: 0.68, brightness: 0.74) }

    /// 주요 버튼·선택 표시용(이름만 예전 그대로)
    static var silverGradient: LinearGradient {
        LinearGradient(colors: [accent, accent], startPoint: .top, endPoint: .bottom)
    }
}

extension View {
    func panel(_ radius: CGFloat = 16) -> some View {
        self
            .background(Theme.panel, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(Theme.line, lineWidth: 1))
            .shadow(color: Theme.ink.opacity(0.04), radius: 8, y: 2)
    }
}

struct Panel<Content: View>: View {
    var title: String? = nil
    var trailing: String? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let t = title {
                HStack {
                    Text(t).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.sub).kerning(0.6)
                    Spacer()
                    if let tr = trailing { Text(tr).font(.system(size: 11)).foregroundStyle(Theme.dim) }
                }
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel()
    }
}

struct GradeBadge: View {
    let grade: Grade
    var size: CGFloat = 30

    var body: some View {
        Text(grade.rawValue)
            .font(.system(size: size * 0.5, weight: .heavy, design: .rounded))
            .foregroundStyle(Theme.grade(grade))
            .frame(width: size, height: size)
            .background(Theme.grade(grade).opacity(0.13), in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).stroke(Theme.grade(grade).opacity(0.5), lineWidth: 1))
    }
}

/// 능력치 한 줄: 이름 · 막대 · 등급 (수치는 내부에만 두고 등급으로 보여 준다)
struct AttrRow: View {
    let name: String
    let value: Double

    var body: some View {
        let g = Grade.of(value)
        HStack(spacing: 10) {
            Text(name).font(.system(size: 13)).foregroundStyle(Theme.sub).frame(width: 86, alignment: .leading)
            Bar(value: value / 100, color: Theme.grade(g))
            Text("\(Int(value))").font(.system(size: 13, weight: .semibold, design: .rounded)).monospacedDigit().frame(width: 24, alignment: .trailing)
            Text(g.rawValue).font(.system(size: 13, weight: .bold, design: .rounded)).foregroundStyle(Theme.grade(g)).frame(width: 18)
        }
    }
}

struct Bar: View {
    let value: Double
    var color: Color = Theme.silver
    var height: CGFloat = 5

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.ink.opacity(0.08))
                Capsule().fill(color).frame(width: max(2, geo.size.width * CGFloat(min(max(value, 0), 1))))
            }
        }
        .frame(height: height)
    }
}

struct Meter: View {
    let name: String
    let value: Double
    var color: Color = Theme.silver
    var note: String = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(name).font(.system(size: 12)).foregroundStyle(Theme.sub)
                Spacer()
                Text(note.isEmpty ? "\(Int(value))" : note).font(.system(size: 12, weight: .semibold)).foregroundStyle(color)
            }
            Bar(value: value / 100, color: color)
        }
    }
}

struct Chip: View {
    let text: String
    var color: Color = Theme.silver

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(color.opacity(0.12), in: Capsule())
    }
}

struct SolidButton: View {
    let title: String
    var icon: String? = nil
    var filled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let i = icon { Image(systemName: i).font(.system(size: 13, weight: .semibold)) }
                Text(title).font(.system(size: 14, weight: .semibold))
            }
            .foregroundStyle(filled ? Color.white : Theme.ink)
            .frame(maxWidth: .infinity)
            .frame(height: 46)
            .background {
                if filled {
                    RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Theme.silverGradient)
                } else {
                    RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Theme.panel2)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

struct KeyValue: View {
    let key: String
    let value: String

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(key).font(.system(size: 13)).foregroundStyle(Theme.sub)
            Spacer(minLength: 12)
            Text(value).font(.system(size: 13, weight: .medium)).multilineTextAlignment(.trailing)
        }
    }
}

struct TeamDot: View {
    let hue: Double
    var size: CGFloat = 9
    var body: some View { Circle().fill(Theme.team(hue)).frame(width: size, height: size) }
}

/// 가로로 넘기는 탭 칩
struct ChipTabs: View {
    let items: [String]
    @Binding var selection: Int

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(items.indices, id: \.self) { i in
                    Button {
                        selection = i
                    } label: {
                        Text(items[i])
                            .font(.system(size: 13, weight: selection == i ? .semibold : .regular))
                            .foregroundStyle(selection == i ? Color.white : Theme.sub)
                            .padding(.horizontal, 14)
                            .frame(height: 34)
                            .background(selection == i ? AnyShapeStyle(Theme.silverGradient) : AnyShapeStyle(Theme.panel2), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
    }
}

/// 화면 공통 틀: 제목 + 스크롤
struct Screen<Content: View>: View {
    let title: String
    var subtitle: String = ""
    @ViewBuilder var content: Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(size: 26, weight: .bold))
                    if !subtitle.isEmpty { Text(subtitle).font(.system(size: 13)).foregroundStyle(Theme.sub) }
                }
                .padding(.top, 8)
                content
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 110)
        }
        .scrollIndicators(.hidden)
    }
}

/// 선수 카드(등급별 프레임)
struct PlayerCardView: View {
    let card: PlayerCard
    var selected = false

    var body: some View {
        let color = Theme.card(card.grade)
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(card.grade.rawValue)
                    .font(.system(size: 26, weight: .heavy, design: .rounded))
                    .foregroundStyle(color)
                Spacer()
                Text(card.pos.short)
                    .font(.system(size: 13, weight: .bold))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Theme.ink.opacity(0.07), in: Capsule())
            }
            Image(systemName: card.pos.isPitcher ? "figure.baseball" : "baseball.diamond.bases")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(color.opacity(0.9))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            Text(card.pos.label).font(.system(size: 16, weight: .bold))
            Text("\(card.talent.label) · \(card.growth.label)").font(.system(size: 12)).foregroundStyle(Theme.sub)
            Text("\(card.throwsHand.arm)\(card.bats.bat) · \(card.origin) · \(card.personality.label)").font(.system(size: 11)).foregroundStyle(Theme.dim)
            Chip(text: card.trait, color: color)
        }
        .padding(14)
        .frame(width: 168, alignment: .leading)
        .background(
            LinearGradient(colors: [color.opacity(0.16), Color.white], startPoint: .top, endPoint: .bottom),
            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(color.opacity(selected ? 1 : 0.4), lineWidth: selected ? 2 : 1))
        .shadow(color: color.opacity(selected ? 0.30 : 0.06), radius: 10, y: 3)
    }
}

/// 다른 선수 정보 시트
struct PlayerSheet: View {
    let player: Player
    let teamName: String

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 12) {
                    GradeBadge(grade: player.grade, size: 44)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(player.name).font(.system(size: 20, weight: .bold))
                        Text("\(teamName) · \(player.pos.label) · \(player.age)세 · \(player.throwsHand.arm)\(player.bats.bat)")
                            .font(.system(size: 12)).foregroundStyle(Theme.sub)
                    }
                }
                Panel(title: "이번 시즌") { Text(player.seasonSummary).font(.system(size: 13)) }
                Panel(title: "능력치") {
                    ForEach(player.relevantAttrs, id: \.rawValue) { k in AttrRow(name: k.label, value: player[k]) }
                }
                Panel(title: "계약") {
                    KeyValue(key: "연봉", value: SaveGame.won(player.salary))
                    KeyValue(key: "남은 계약", value: "\(player.contractYears)년")
                    KeyValue(key: "통산", value: Player.summary(player.career, pitcher: player.isPitcher))
                }
            }
            .padding(20)
        }
        .background(Theme.bg)
        .foregroundStyle(Theme.ink)
        .presentationDetents([.medium, .large])
        .preferredColorScheme(.light)
    }
}
