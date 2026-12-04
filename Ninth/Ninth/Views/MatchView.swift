import SwiftUI

/// 경기 관전 화면. 엔진이 확정한 상태·이벤트만 그린다.
struct MatchView: View {
    @Environment(GameStore.self) private var store
    let live: LiveMatch

    var body: some View {
        let m = live.match
        ZStack(alignment: .bottom) {
            Theme.bg.ignoresSafeArea()
            VStack(spacing: 12) {
                topBar(m)
                LineScore(awayShort: m.away.short, homeShort: m.home.short, awayLine: m.away.inningRuns, homeLine: m.home.inningRuns,
                          awayR: m.away.runs, homeR: m.home.runs, awayH: m.away.hits, homeH: m.home.hits,
                          awayE: m.away.errors, homeE: m.home.errors)
                HStack(spacing: 12) {
                    field(m)
                    matchup(m)
                }
                .frame(height: 150)
                commentary(m)
                if m.finished { finishedBar(m) } else { controls }
            }
            .padding(.horizontal, 14)
            .padding(.top, 6)
            .padding(.bottom, 8)

            if let p = live.prompt, !m.finished { promptCard(p) }
        }
        .foregroundStyle(Theme.ink)
    }

    private func topBar(_ m: Match) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(live.label).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.sub)
                Text("\(m.away.name)  vs  \(m.home.name)").font(.system(size: 14, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
            }
            Spacer()
            Text(m.finished ? "경기 종료" : "\(m.inning)회\(m.top ? "초" : "말")")
                .font(.system(size: 13, weight: .bold))
                .padding(.horizontal, 12)
                .frame(height: 30)
                .foregroundStyle(m.finished ? Theme.ink : Color.white)
                .background(m.finished ? Theme.panel2 : Theme.bad.opacity(0.9), in: Capsule())
        }
    }

    private func field(_ m: Match) -> some View {
        let mask = m.finished ? 0 : m.basesMask
        return VStack(spacing: 10) {
            ZStack {
                DiamondShape().stroke(Theme.ink.opacity(0.18), lineWidth: 1.5).frame(width: 84, height: 84)
                base(on: mask & 2 != 0).offset(y: -42)
                base(on: mask & 4 != 0).offset(x: -42)
                base(on: mask & 1 != 0).offset(x: 42)
                HomePlateShape().fill(Theme.ink.opacity(0.5)).frame(width: 13, height: 13).offset(y: 42)
            }
            .frame(width: 110, height: 100)
            HStack(spacing: 6) {
                Text("OUT").font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.dim)
                ForEach(0..<3, id: \.self) { i in
                    Circle().fill(i < (m.finished ? 0 : m.outs) ? Theme.bad : Theme.ink.opacity(0.14)).frame(width: 10, height: 10)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .panel()
    }

    private func base(on: Bool) -> some View {
        Rectangle()
            .fill(on ? Theme.gold : Color(white: 0.84))
            .frame(width: 17, height: 17)
            .rotationEffect(.degrees(45))
            .shadow(color: on ? Theme.gold.opacity(0.8) : .clear, radius: 6)
    }

    private func matchup(_ m: Match) -> some View {
        let b = m.currentBatter
        let p = m.currentPitcher
        return VStack(alignment: .leading, spacing: 8) {
            person(tag: "타자", name: b.name, sub: "\(b.pos.short) · 오늘 \(b.line.ab)타수 \(b.line.h)안타", user: b.isUser)
            Divider().overlay(Theme.line)
            person(tag: "투수", name: p.name, sub: "\(p.pitches)구 · \(p.line.ipText)이닝 \(p.line.ra)실점 \(p.line.soa)K", user: p.isUser)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .panel()
    }

    private func person(tag: String, name: String, sub: String, user: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 6) {
                Text(tag).font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.dim)
                if user { Chip(text: "나", color: Theme.gold) }
            }
            Text(name).font(.system(size: 16, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
            Text(sub).font(.system(size: 11)).foregroundStyle(Theme.sub).lineLimit(1).minimumScaleFactor(0.8)
        }
    }

    private func commentary(_ m: Match) -> some View {
        let recent = Array(m.events.suffix(60).reversed())
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 9) {
                ForEach(recent) { e in
                    HStack(alignment: .top, spacing: 8) {
                        Rectangle()
                            .fill(e.runs > 0 ? Theme.gold : (e.kind == .inningStart ? Theme.accent : (e.user ? Theme.silver : Theme.ink.opacity(0.15))))
                            .frame(width: 3)
                        Text(e.text)
                            .font(.system(size: 13, weight: e.runs > 0 || e.kind == .inningStart || e.kind == .gameEnd ? .semibold : .regular))
                            .foregroundStyle(e.kind == .inningStart ? Theme.accent : (e.runs > 0 ? Theme.gold : Theme.ink.opacity(0.9)))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(14)
        }
        .scrollIndicators(.hidden)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .panel()
    }

    private var controls: some View {
        VStack(spacing: 8) {
            HStack(spacing: 8) {
                ForEach(MatchSpeed.allCases, id: \.rawValue) { s in
                    Button {
                        live.speed = s
                        live.paused = false
                    } label: {
                        Text(s.label)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(live.speed == s && !live.paused ? Color.white : Theme.sub)
                            .frame(maxWidth: .infinity)
                            .frame(height: 38)
                            .background(live.speed == s && !live.paused ? AnyShapeStyle(Theme.silverGradient) : AnyShapeStyle(Theme.panel2),
                                        in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
                Button {
                    live.paused.toggle()
                } label: {
                    Image(systemName: live.paused ? "play.fill" : "pause.fill")
                        .font(.system(size: 13, weight: .bold))
                        .frame(width: 44, height: 38)
                        .background(Theme.panel2, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            HStack(spacing: 8) {
                Button {
                    live.autoTactics.toggle()
                    if live.autoTactics { live.prompt = nil }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: live.autoTactics ? "checkmark.square.fill" : "square")
                        Text("작전 자동").font(.system(size: 12, weight: .semibold))
                    }
                    .foregroundStyle(live.autoTactics ? Theme.good : Theme.ink.opacity(0.8))
                    .frame(maxWidth: .infinity)
                    .frame(height: 38)
                    .background(Theme.panel2, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
                Button {
                    live.finishNow()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "forward.end.fill")
                        Text("끝까지 진행").font(.system(size: 12, weight: .semibold))
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 38)
                    .background(Theme.panel2, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func finishedBar(_ m: Match) -> some View {
        VStack(spacing: 8) {
            if let mine = myLine(m) {
                HStack(spacing: 8) {
                    Chip(text: "오늘 내 기록", color: Theme.accent)
                    Text(mine).font(.system(size: 14, weight: .bold))
                    Spacer(minLength: 0)
                }
                .padding(12)
                .panel(12)
            }
            Text("기록은 경기 종료 시점에 공식 확정됩니다 · 엔진 v\(Match.engineVersion)")
                .font(.system(size: 11)).foregroundStyle(Theme.dim)
            SolidButton(title: "확인", icon: "checkmark") { store.closeLive() }
        }
    }

    private func myLine(_ m: Match) -> String? {
        for t in [m.away, m.home] {
            if let p = t.pitchers.first(where: { $0.isUser }) {
                return "\(p.line.outs / 3).\(p.line.outs % 3)이닝 \(p.line.er)자책 \(p.line.soa)탈삼진"
            }
            if let b = t.lineup.first(where: { $0.isUser }) {
                var s = "\(b.line.ab)타수 \(b.line.h)안타"
                if b.line.hr > 0 { s += " \(b.line.hr)홈런" }
                if b.line.rbi > 0 { s += " \(b.line.rbi)타점" }
                if b.line.bb > 0 { s += " \(b.line.bb)볼넷" }
                return s
            }
        }
        return nil
    }

    private func promptCard(_ p: MatchPrompt) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: p.batting ? "figure.baseball" : "shield.lefthalf.filled").foregroundStyle(Theme.gold)
                Text(p.title).font(.system(size: 16, weight: .bold))
                Spacer()
                Button {
                    live.autoTactics = true
                    live.prompt = nil
                } label: {
                    Text("자동으로").font(.system(size: 12)).foregroundStyle(Theme.sub)
                }
                .buttonStyle(.plain)
            }
            Text(p.detail).font(.system(size: 12)).foregroundStyle(Theme.sub)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                ForEach(p.options) { t in
                    Button {
                        live.choose(t)
                    } label: {
                        VStack(spacing: 2) {
                            Text(t.label).font(.system(size: 13, weight: .semibold))
                            Text(t.hint).font(.system(size: 10)).foregroundStyle(Theme.sub).lineLimit(1).minimumScaleFactor(0.7)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .background(Theme.panel2, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(16)
        .background(Color.white, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: Theme.ink.opacity(0.18), radius: 18, y: -2)
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Theme.gold.opacity(0.5), lineWidth: 1))
        .padding(.horizontal, 10)
        .padding(.bottom, 6)
    }
}

struct DiamondShape: Shape {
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

struct HomePlateShape: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: rect.minX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.minY))
        p.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        p.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        p.addLine(to: CGPoint(x: rect.minX, y: rect.midY))
        p.closeSubpath()
        return p
    }
}

/// 이닝별 스코어보드
struct LineScore: View {
    let awayShort: String
    let homeShort: String
    let awayLine: [Int]
    let homeLine: [Int]
    let awayR: Int
    let homeR: Int
    let awayH: Int
    let homeH: Int
    let awayE: Int
    let homeE: Int

    var body: some View {
        let total = max(9, awayLine.count)
        let from = max(0, total - 9)       // 연장전은 마지막 9이닝만 보여 준다
        VStack(spacing: 6) {
            row(name: "", cells: (from..<total).map { "\($0 + 1)" }, r: "R", h: "H", e: "E", head: true, lead: false)
            row(name: awayShort, cells: (from..<total).map { $0 < awayLine.count ? "\(awayLine[$0])" : "" },
                r: "\(awayR)", h: "\(awayH)", e: "\(awayE)", head: false, lead: awayR > homeR)
            row(name: homeShort, cells: (from..<total).map { $0 < homeLine.count ? "\(homeLine[$0])" : "" },
                r: "\(homeR)", h: "\(homeH)", e: "\(homeE)", head: false, lead: homeR > awayR)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .panel()
    }

    private func row(name: String, cells: [String], r: String, h: String, e: String, head: Bool, lead: Bool) -> some View {
        HStack(spacing: 0) {
            Text(name)
                .font(.system(size: 12, weight: .bold))
                .frame(width: 44, alignment: .leading)
            ForEach(cells.indices, id: \.self) { i in
                Text(cells[i])
                    .font(.system(size: head ? 10 : 13, weight: head ? .regular : .medium, design: .rounded))
                    .foregroundStyle(head ? Theme.dim : Theme.ink.opacity(0.85))
                    .frame(maxWidth: .infinity)
            }
            Text(r)
                .font(.system(size: head ? 10 : 15, weight: .heavy, design: .rounded))
                .foregroundStyle(head ? Theme.dim : (lead ? Theme.gold : Theme.ink))
                .frame(width: 28)
            Text(h).font(.system(size: head ? 10 : 12, design: .rounded)).foregroundStyle(head ? Theme.dim : Theme.sub).frame(width: 22)
            Text(e).font(.system(size: head ? 10 : 12, design: .rounded)).foregroundStyle(head ? Theme.dim : Theme.sub).frame(width: 22)
        }
    }
}
