import SwiftUI

struct GamesView: View {
    @Environment(GameStore.self) private var store
    @State private var openLog: GameLog? = nil

    var body: some View {
        let w = store.save.world
        let league = store.save.followTeam.map { w.teams[$0].league } ?? 0
        Screen(title: "경기", subtitle: store.dateText) {
            Panel(title: "오늘의 내 경기") {
                Text(store.todayText).font(.system(size: 17, weight: .semibold))
                HStack(spacing: 10) {
                    if store.canWatch {
                        SolidButton(title: "경기 보기", icon: "play.fill") { store.watch() }
                        SolidButton(title: "결과만", icon: "forward.fill", filled: false) { store.nextDay() }
                    } else {
                        SolidButton(title: "다음 날", icon: "forward.fill") { store.nextDay() }
                    }
                }
                Text("경기 중 내 타석·위기 상황(감독은 주요 상황)에서 작전을 고를 수 있습니다. 고르지 않으면 자동 작전이 실행됩니다.")
                    .font(.system(size: 12)).foregroundStyle(Theme.dim)
            }

            if w.phase == .postseason {
                ForEach(w.brackets, id: \.league) { b in bracket(b, w) }
            }

            Panel(title: "\(w.leagues[league].name) 오늘 일정") {
                let games = w.todaysGames().filter { $0.league == league }
                if games.isEmpty { Text("일정이 없습니다.").font(.system(size: 13)).foregroundStyle(Theme.sub) }
                ForEach(games.indices, id: \.self) { i in
                    let g = games[i]
                    HStack(spacing: 8) {
                        teamCell(w.teams[g.away], trailing: false)
                        Text("vs").font(.system(size: 11)).foregroundStyle(Theme.dim)
                        teamCell(w.teams[g.home], trailing: true)
                    }
                }
            }

            Panel(title: "최근 경기", trailing: "눌러서 기록 보기") {
                if w.logs.isEmpty { Text("치른 경기가 없습니다.").font(.system(size: 13)).foregroundStyle(Theme.sub) }
                ForEach(w.logs.prefix(12)) { log in
                    Button {
                        openLog = log
                    } label: {
                        HStack(spacing: 10) {
                            Text(log.userWon == nil ? "무" : (log.userWon == true ? "승" : "패"))
                                .font(.system(size: 12, weight: .heavy))
                                .foregroundStyle(log.userWon == true ? Theme.good : (log.userWon == false ? Theme.bad : Theme.sub))
                                .frame(width: 22)
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(log.awayName) \(log.awayRuns) : \(log.homeRuns) \(log.homeName)")
                                    .font(.system(size: 13, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.75)
                                Text("\(log.label) · \(log.day + 1)일차").font(.system(size: 11)).foregroundStyle(Theme.dim)
                            }
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.right").font(.system(size: 11)).foregroundStyle(Theme.dim)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }

            leadersPanel(league, w)
        }
        .sheet(item: $openLog) { log in BoxScoreSheet(log: log) }
    }

    private func teamCell(_ t: Team, trailing: Bool) -> some View {
        HStack(spacing: 6) {
            if trailing { Spacer(minLength: 0) }
            TeamDot(hue: t.hue)
            VStack(alignment: trailing ? .trailing : .leading, spacing: 1) {
                Text(t.name).font(.system(size: 13, weight: t.id == store.save.followTeam ? .bold : .regular)).lineLimit(1).minimumScaleFactor(0.7)
                Text("\(t.w)승 \(t.l)패").font(.system(size: 10)).foregroundStyle(Theme.dim)
            }
            if !trailing { Spacer(minLength: 0) }
        }
        .frame(maxWidth: .infinity)
    }

    private func bracket(_ b: Bracket, _ w: World) -> some View {
        Panel(title: "\(w.leagues[b.league].name) 포스트시즌") {
            ForEach(b.semis.indices, id: \.self) { i in
                seriesRow("준결승 \(i + 1)", b.semis[i], w)
            }
            if let f = b.final { seriesRow("결승", f, w) }
            if let c = b.champion {
                HStack(spacing: 6) {
                    Image(systemName: "trophy.fill").foregroundStyle(Theme.gold)
                    Text("\(w.teams[c].name) 우승").font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.gold)
                }
            }
        }
    }

    private func seriesRow(_ title: String, _ s: Series, _ w: World) -> some View {
        HStack {
            Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.sub).frame(width: 54, alignment: .leading)
            Text(w.teams[s.a].name).font(.system(size: 13, weight: s.winner == s.a ? .bold : .regular)).lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 4)
            Text("\(s.wa) - \(s.wb)").font(.system(size: 14, weight: .heavy, design: .rounded))
            Spacer(minLength: 4)
            Text(w.teams[s.b].name).font(.system(size: 13, weight: s.winner == s.b ? .bold : .regular)).lineLimit(1).minimumScaleFactor(0.7)
        }
    }

    private func leadersPanel(_ league: Int, _ w: World) -> some View {
        let l = w.leaders(league)
        return Panel(title: "\(w.leagues[league].short) 타이틀 경쟁") {
            if let p = l.avg { KeyValue(key: "타율", value: "\(p.name) \(StatLine.fmt3(p.season.avg))") }
            if let p = l.hr { KeyValue(key: "홈런", value: "\(p.name) \(p.season.hr)") }
            if let p = l.rbi { KeyValue(key: "타점", value: "\(p.name) \(p.season.rbi)") }
            if let p = l.era { KeyValue(key: "평균자책점", value: "\(p.name) \(String(format: "%.2f", p.season.era))") }
            if let p = l.wins { KeyValue(key: "다승", value: "\(p.name) \(p.season.w)") }
            if let p = l.saves { KeyValue(key: "세이브", value: "\(p.name) \(p.season.sv)") }
            if let p = l.so { KeyValue(key: "탈삼진", value: "\(p.name) \(p.season.soa)") }
        }
    }
}

struct BoxScoreSheet: View {
    let log: GameLog

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(log.headline).font(.system(size: 18, weight: .bold))
                Text("\(log.label) · \(String(log.year))년 \(log.day + 1)일차" + (log.decisions.isEmpty ? "" : " · " + log.decisions))
                    .font(.system(size: 12)).foregroundStyle(Theme.sub)
                LineScore(awayShort: log.awayShort, homeShort: log.homeShort, awayLine: log.awayLine, homeLine: log.homeLine,
                          awayR: log.awayRuns, homeR: log.homeRuns, awayH: log.awayHits, homeH: log.homeHits,
                          awayE: log.awayErrors, homeE: log.homeErrors)
                rows(log.awayName + " 타선", log.awayBat)
                rows(log.awayName + " 투수", log.awayPit)
                rows(log.homeName + " 타선", log.homeBat)
                rows(log.homeName + " 투수", log.homePit)
                Text("공식 기록 · 경기 시드 \(String(log.seed, radix: 36)) · 엔진 v\(log.engineVersion)")
                    .font(.system(size: 10)).foregroundStyle(Theme.dim)
            }
            .padding(20)
        }
        .background(Theme.bg)
        .foregroundStyle(Theme.ink)
        .presentationDetents([.large])
        .preferredColorScheme(.light)
    }

    private func rows(_ title: String, _ list: [BoxRow]) -> some View {
        Panel(title: title) {
            ForEach(Array(list.enumerated()), id: \.offset) { _, r in
                HStack(spacing: 8) {
                    Text(r.pos).font(.system(size: 10, weight: .bold)).foregroundStyle(Theme.dim).frame(width: 28, alignment: .leading)
                    Text(r.name).font(.system(size: 13, weight: r.user ? .bold : .regular)).foregroundStyle(r.user ? Theme.gold : Theme.ink).lineLimit(1)
                    Spacer(minLength: 6)
                    Text(r.text).font(.system(size: 12)).foregroundStyle(Theme.sub).lineLimit(1).minimumScaleFactor(0.7)
                }
            }
        }
    }
}
