import SwiftUI

struct HomeView: View {
    @Environment(GameStore.self) private var store

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header
                if let c = store.career, let u = store.user {
                    hero(c, u)
                    if let e = c.pending { eventCard(e) }
                    todayCard
                    if c.stage != .staff { conditionCard(c, u) }
                    seasonCard(c, u)
                }
                standingsCard
                newsCard
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 110)
        }
        .scrollIndicators(.hidden)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image("Logo").resizable().scaledToFit().frame(width: 34, height: 34)
            Text("NINTH").font(.system(size: 17, weight: .heavy)).kerning(4).foregroundStyle(Theme.silverGradient)
            Spacer()
            Text(store.dateText).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.sub)
        }
        .padding(.top, 6)
    }

    private func hero(_ c: Career, _ u: Player) -> some View {
        let teamName = store.save.followTeam.map { store.save.world.teams[$0].name }
        var line2 = "\(u.age)세 · \(u.pos.label)"
        if c.stage == .staff {
            line2 = "\(u.age)세 · " + (c.role?.label ?? "무소속") + (teamName.map { " · " + $0 } ?? "")
        } else if c.stage == .pro {
            line2 += " · " + (teamName ?? "") + (store.save.world.userActive ? "" : " (퓨처스)")
        } else {
            line2 += " · \(c.school) \(store.save.subLevelName)"
        }
        return HStack(spacing: 14) {
            VStack(spacing: 6) {
                GradeBadge(grade: u.grade, size: 58)
                Text("종합").font(.system(size: 10)).foregroundStyle(Theme.dim)
            }
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(u.name).font(.system(size: 22, weight: .bold))
                    Chip(text: "\(c.generation)세대")
                }
                Text(line2).font(.system(size: 13)).foregroundStyle(Theme.sub)
                HStack(spacing: 6) {
                    Chip(text: c.stage.label, color: Theme.accent)
                    if let inj = u.injury, c.stage != .staff { Chip(text: "부상 \(inj.daysLeft)일", color: Theme.bad) }
                    if c.stage == .staff { Chip(text: "평판 \(Int(c.reputation))", color: Theme.gold) }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(colors: [Color(white: 0.16), Color(white: 0.06)], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 20, style: .continuous)
        )
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.white.opacity(0.14), lineWidth: 1))
    }

    private func eventCard(_ e: LifeEvent) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: "bell.badge.fill").font(.system(size: 12)).foregroundStyle(Theme.gold)
                Text(e.title).font(.system(size: 15, weight: .bold))
            }
            Text(e.body).font(.system(size: 13)).foregroundStyle(Theme.sub)
            SolidButton(title: e.a, filled: false) { store.resolveEvent(true) }
            SolidButton(title: e.b, filled: false) { store.resolveEvent(false) }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.gold.opacity(0.08), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.gold.opacity(0.4), lineWidth: 1))
    }

    private var todayCard: some View {
        Panel(title: "오늘", trailing: store.save.lastNote.isEmpty ? nil : "직전: " + store.save.lastNote) {
            Text(store.todayText).font(.system(size: 17, weight: .semibold))
            HStack(spacing: 10) {
                if store.canWatch {
                    SolidButton(title: "경기 보기", icon: "play.fill") { store.watch() }
                    SolidButton(title: "결과만", icon: "forward.fill", filled: false) { store.nextDay() }
                } else {
                    SolidButton(title: "다음 날", icon: "forward.fill") { store.nextDay() }
                }
            }
            HStack(spacing: 10) {
                SolidButton(title: "1주 진행", filled: false) { store.advance(days: 6) }
                SolidButton(title: "시즌 끝까지", filled: false) { store.advance(days: 400) }
            }
        }
    }

    private func conditionCard(_ c: Career, _ u: Player) -> some View {
        Panel(title: "컨디션", trailing: "훈련: \(c.focus.label) · \(c.intensity.label)") {
            Meter(name: "피로", value: u.fatigue, color: u.fatigue > 60 ? Theme.bad : (u.fatigue > 30 ? Theme.gold : Theme.good))
            Meter(name: "자신감", value: u.confidence, color: Theme.accent)
            if !c.weekNote.isEmpty {
                Text(c.weekNote).font(.system(size: 12)).foregroundStyle(Theme.sub)
            }
            if u.fatigue > 60 {
                Text("피로가 높습니다. 커리어 > 성장에서 훈련 강도를 낮추면 부상 위험이 줄어듭니다.")
                    .font(.system(size: 12)).foregroundStyle(Theme.bad)
            }
        }
    }

    private func seasonCard(_ c: Career, _ u: Player) -> some View {
        Panel(title: "주요 기록") {
            if c.stage == .staff {
                KeyValue(key: "지도자 경력", value: "\(c.staffYears)년")
                if c.staffW + c.staffL > 0 { KeyValue(key: "지휘 전적", value: "\(c.staffW)승 \(c.staffL)패 · 우승 \(c.staffTitles)회") }
                KeyValue(key: "선수 통산", value: Player.summary(u.career, pitcher: u.isPitcher))
            } else {
                if u.season.pa > 0 || u.season.bf > 0 {
                    KeyValue(key: "1군", value: u.seasonSummary)
                }
                if c.subLine.pa > 0 || c.subLine.bf > 0 {
                    KeyValue(key: store.save.subLevelName, value: Player.summary(c.subLine, pitcher: u.isPitcher))
                    KeyValue(key: "팀 성적", value: "\(c.subW)승 \(c.subL)패")
                }
                if u.season.pa == 0 && u.season.bf == 0 && c.subLine.pa == 0 && c.subLine.bf == 0 {
                    Text("아직 기록이 없습니다. 경기를 진행해 보세요.").font(.system(size: 13)).foregroundStyle(Theme.sub)
                }
            }
            KeyValue(key: "보유 자금", value: SaveGame.won(c.money))
            KeyValue(key: "스카우트 포인트", value: "\(store.save.points)")
        }
    }

    @ViewBuilder
    private var standingsCard: some View {
        let w = store.save.world
        let league = store.save.followTeam.map { w.teams[$0].league } ?? 0
        let table = w.standings(league)
        let mine = store.save.followTeam
        Panel(title: "\(w.leagues[league].name) 순위") {
            ForEach(Array(table.prefix(5).enumerated()), id: \.element.id) { i, t in
                HStack(spacing: 8) {
                    Text("\(i + 1)").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.dim).frame(width: 16)
                    TeamDot(hue: t.hue)
                    Text(t.name).font(.system(size: 13, weight: t.id == mine ? .bold : .regular))
                    Spacer()
                    Text("\(t.w)승 \(t.l)패").font(.system(size: 12)).foregroundStyle(Theme.sub)
                    Text(StatLine.fmt3(t.pct)).font(.system(size: 12, weight: .semibold)).frame(width: 40, alignment: .trailing)
                }
            }
            if let m = mine, let idx = table.firstIndex(where: { $0.id == m }), idx >= 5 {
                let t = table[idx]
                HStack(spacing: 8) {
                    Text("\(idx + 1)").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.dim).frame(width: 16)
                    TeamDot(hue: t.hue)
                    Text(t.name).font(.system(size: 13, weight: .bold))
                    Spacer()
                    Text("\(t.w)승 \(t.l)패").font(.system(size: 12)).foregroundStyle(Theme.sub)
                    Text(StatLine.fmt3(t.pct)).font(.system(size: 12, weight: .semibold)).frame(width: 40, alignment: .trailing)
                }
            }
        }
    }

    private var newsCard: some View {
        Panel(title: "최근 뉴스") {
            let items = Array(store.save.world.news.prefix(5))
            if items.isEmpty {
                Text("소식이 없습니다.").font(.system(size: 13)).foregroundStyle(Theme.sub)
            }
            ForEach(items) { n in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Chip(text: n.tag)
                        Text(n.title).font(.system(size: 13, weight: .semibold)).lineLimit(2)
                    }
                    if !n.body.isEmpty { Text(n.body).font(.system(size: 12)).foregroundStyle(Theme.sub).lineLimit(2) }
                }
            }
        }
    }
}
