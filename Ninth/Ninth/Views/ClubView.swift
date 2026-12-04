import SwiftUI

struct ClubView: View {
    @Environment(GameStore.self) private var store
    @State private var tab = 0
    @State private var league = -1
    @State private var teamID = -1
    @State private var sheetPlayer: Player? = nil
    @State private var swapFirst: Int? = nil
    @State private var tradeGive: Int? = nil
    @State private var tradeTeam: Int? = nil
    @State private var tradeGet: Int? = nil

    private let tabs = ["순위", "선수단", "재정·구단", "운영"]

    private var currentLeague: Int {
        if league >= 0 { return league }
        return store.save.followTeam.map { store.save.world.teams[$0].league } ?? 0
    }

    private var currentTeam: Int {
        if teamID >= 0 { return teamID }
        return store.save.followTeam ?? store.save.world.standings(currentLeague).first?.id ?? 0
    }

    var body: some View {
        let w = store.save.world
        let t = w.teams[currentTeam]
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    TeamDot(hue: t.hue, size: 12)
                    Text(t.name).font(.system(size: 24, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
                }
                Text("\(w.leagues[t.league].name) \(w.rank(of: t.id))위 · \(t.w)승 \(t.l)패" + (t.t > 0 ? " \(t.t)무" : "") + " · \(t.managerName) 감독")
                    .font(.system(size: 12)).foregroundStyle(Theme.sub)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 12)

            ChipTabs(items: tabs, selection: $tab).padding(.bottom, 10)

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch tab {
                    case 0: standings(w)
                    case 1: roster(w, t)
                    case 2: finance(w, t)
                    default: operations(w)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 110)
            }
            .scrollIndicators(.hidden)
        }
        .sheet(item: $sheetPlayer) { p in
            PlayerSheet(player: p, teamName: p.teamID.map { w.teams[$0].name } ?? "자유계약")
        }
    }

    // MARK: 순위

    @ViewBuilder
    private func standings(_ w: World) -> some View {
        FlowButtons(items: w.leagues.map { $0.name }, selected: currentLeague) { i in league = i }
        let table = w.standings(currentLeague)
        let top = table.first
        Panel(title: "\(String(w.year)) 정규 시즌", trailing: "상위 4팀 포스트시즌") {
            HStack(spacing: 0) {
                Text("팀").frame(maxWidth: .infinity, alignment: .leading)
                Text("승").frame(width: 30)
                Text("패").frame(width: 30)
                Text("무").frame(width: 26)
                Text("승률").frame(width: 46)
                Text("게임차").frame(width: 44)
            }
            .font(.system(size: 10)).foregroundStyle(Theme.dim)
            ForEach(Array(table.enumerated()), id: \.element.id) { i, t in
                Button {
                    teamID = t.id
                    tab = 1
                } label: {
                    HStack(spacing: 0) {
                        HStack(spacing: 7) {
                            Text("\(i + 1)").font(.system(size: 12, weight: .bold)).foregroundStyle(i < 4 ? Theme.gold : Theme.dim).frame(width: 18)
                            TeamDot(hue: t.hue)
                            Text(t.name).font(.system(size: 13, weight: t.id == store.save.followTeam ? .bold : .regular)).lineLimit(1).minimumScaleFactor(0.7)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        Text("\(t.w)").frame(width: 30)
                        Text("\(t.l)").frame(width: 30)
                        Text("\(t.t)").frame(width: 26)
                        Text(StatLine.fmt3(t.pct)).frame(width: 46)
                        Text(gb(t, top)).frame(width: 44).foregroundStyle(Theme.sub)
                    }
                    .font(.system(size: 12, design: .rounded))
                    .padding(.vertical, 2)
                }
                .buttonStyle(.plain)
            }
        }
        if !w.champions.isEmpty {
            Panel(title: "역대 우승") {
                ForEach(Array(w.champions.reversed().prefix(10))) { c in
                    KeyValue(key: "\(String(c.year)) \(c.league)", value: c.team)
                }
            }
        }
    }

    private func gb(_ t: Team, _ top: Team?) -> String {
        guard let top = top, top.id != t.id else { return "-" }
        let v = Double((top.w - t.w) + (t.l - top.l)) / 2
        return v == 0 ? "0" : String(format: "%.1f", v)
    }

    // MARK: 선수단

    @ViewBuilder
    private func roster(_ w: World, _ t: Team) -> some View {
        let mine = store.save.managedTeam == t.id
        if mine {
            Text(swapFirst == nil ? "선수를 누르고, 바꿀 선수를 누르면 자리가 바뀝니다." : "바꿀 상대 선수를 누르세요.")
                .font(.system(size: 12)).foregroundStyle(swapFirst == nil ? Theme.sub : Theme.gold)
        }
        Panel(title: "타순", trailing: t.style.label) {
            ForEach(Array(t.lineup.enumerated()), id: \.element) { i, id in playerRow(w.players[id], tag: "\(i + 1)", mine: mine) }
        }
        Panel(title: "벤치") {
            if t.bench.isEmpty { Text("벤치 선수가 없습니다.").font(.system(size: 13)).foregroundStyle(Theme.sub) }
            ForEach(t.bench, id: \.self) { id in playerRow(w.players[id], tag: "-", mine: mine) }
        }
        Panel(title: "선발 로테이션") {
            ForEach(Array(t.rotation.enumerated()), id: \.element) { i, id in playerRow(w.players[id], tag: "\(i + 1)", mine: mine) }
        }
        Panel(title: "불펜") {
            ForEach(Array(t.bullpen.enumerated()), id: \.element) { i, id in playerRow(w.players[id], tag: i == 0 ? "CL" : "-", mine: mine) }
        }
        let listed = Set(t.lineup + t.bench + t.rotation + t.bullpen)
        let others = t.roster.filter { !listed.contains($0) }
        if !others.isEmpty {
            Panel(title: "부상·퓨처스") {
                ForEach(others, id: \.self) { id in playerRow(w.players[id], tag: w.players[id].injury != nil ? "부상" : "2군", mine: false) }
            }
        }
    }

    private func playerRow(_ p: Player, tag: String, mine: Bool) -> some View {
        let stat = p.isPitcher
            ? "\(p.season.w)승 \(p.season.sv)세 · ERA \(String(format: "%.2f", p.season.era))"
            : "\(StatLine.fmt3(p.season.avg)) · \(p.season.hr)홈런 \(p.season.rbi)타점"
        return Button {
            if mine {
                if let a = swapFirst {
                    store.save.swapPlayers(a, p.id)
                    swapFirst = nil
                    store.persist()
                } else {
                    swapFirst = p.id
                }
            } else {
                sheetPlayer = p
            }
        } label: {
            HStack(spacing: 8) {
                Text(tag).font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.dim).frame(width: 26, alignment: .leading)
                Text(p.pos.short).font(.system(size: 10, weight: .bold)).frame(width: 26).padding(.vertical, 3)
                    .background(Theme.ink.opacity(0.08), in: RoundedRectangle(cornerRadius: 5))
                VStack(alignment: .leading, spacing: 1) {
                    Text(p.name)
                        .font(.system(size: 13, weight: p.isUser || swapFirst == p.id ? .bold : .regular))
                        .foregroundStyle(swapFirst == p.id ? Theme.gold : (p.isUser ? Theme.accent : Theme.ink))
                        .lineLimit(1)
                    Text("\(p.age)세 · " + stat).font(.system(size: 10)).foregroundStyle(Theme.dim).lineLimit(1)
                }
                Spacer(minLength: 4)
                GradeBadge(grade: p.grade, size: 24)
                if mine {
                    Button {
                        sheetPlayer = p
                    } label: {
                        Image(systemName: "info.circle").font(.system(size: 15)).foregroundStyle(Theme.sub)
                    }
                    .buttonStyle(.plain)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    // MARK: 재정·구단

    @ViewBuilder
    private func finance(_ w: World, _ t: Team) -> some View {
        let payroll = t.roster.reduce(0) { $0 + w.players[$1].salary }
        Panel(title: "구단 재정") {
            KeyValue(key: "보유 자금", value: SaveGame.won(t.balance))
            KeyValue(key: "연봉 총액", value: SaveGame.won(payroll))
            KeyValue(key: "연봉 한도", value: SaveGame.won(t.budget))
            Bar(value: Double(payroll) / Double(max(1, t.budget)), color: payroll > t.budget ? Theme.bad : Theme.good)
            KeyValue(key: "지난 시즌 수입", value: t.lastRevenue == 0 ? "-" : SaveGame.won(t.lastRevenue))
            KeyValue(key: "지난 시즌 지출", value: t.lastExpense == 0 ? "-" : SaveGame.won(t.lastExpense))
            Text("수입은 티켓·스폰서·중계권을 합친 값으로, 팬 규모와 성적에 따라 달라집니다. 개인 자산과 구단 자산은 분리되어 있습니다.")
                .font(.system(size: 12)).foregroundStyle(Theme.dim)
        }
        Panel(title: "구단 현황") {
            Meter(name: "팬 규모", value: t.fanbase, color: Theme.gold)
            Meter(name: "시설", value: t.facility, color: Theme.accent)
            Meter(name: "코치진", value: t.coachRating, color: Theme.good)
            KeyValue(key: "감독", value: "\(t.managerName) · \(t.style.label)")
            KeyValue(key: "우승", value: "\(t.titles)회")
        }
        Panel(title: "구단 역사") {
            if t.seasons.isEmpty { Text("첫 시즌이 진행 중입니다.").font(.system(size: 13)).foregroundStyle(Theme.sub) }
            ForEach(Array(t.seasons.reversed().prefix(15).enumerated()), id: \.offset) { _, s in
                Text(s).font(.system(size: 13))
            }
        }
    }

    // MARK: 운영 (감독·단장·구단주)

    @ViewBuilder
    private func operations(_ w: World) -> some View {
        if let tid = store.save.managedTeam, let role = store.career?.role {
            let t = w.teams[tid]
            Panel(title: "\(role.label) · \(t.name)") {
                Text("전술 성향").font(.system(size: 12)).foregroundStyle(Theme.sub)
                FlowButtons(items: ManagerStyle.allCases.map { $0.label.replacingOccurrences(of: " 감독", with: "") },
                            selected: ManagerStyle.allCases.firstIndex(of: t.style) ?? 0) { i in
                    store.save.setStyle(ManagerStyle.allCases[i])
                    store.persist()
                }
                Text("자동 작전(도루·번트·투수 교체 시점)이 이 성향을 따릅니다. 경기 중 주요 상황에서는 직접 고를 수 있습니다.")
                    .font(.system(size: 12)).foregroundStyle(Theme.dim)
                SolidButton(title: "라인업 자동 구성", icon: "wand.and.stars", filled: false) {
                    store.save.resetLineup()
                    store.say("능력치 기준으로 라인업을 다시 짰습니다")
                    store.persist()
                }
                SolidButton(title: "선수단에서 직접 바꾸기", icon: "arrow.left.arrow.right", filled: false) {
                    teamID = tid
                    tab = 1
                }
            }
            if role.power >= 2 { gmTools(w, t) }
            if role == .owner { ownerTools(t) }
        } else {
            Panel(title: "운영") {
                Text("은퇴 후 감독이 되면 타순·투수 운용·작전을, 단장이 되면 선수 영입·방출·트레이드를, 구단주가 되면 시설·마케팅 투자를 직접 결정합니다.")
                    .font(.system(size: 13)).foregroundStyle(Theme.sub)
                if let c = store.career, c.stage == .staff {
                    KeyValue(key: "현재 직책", value: c.role?.label ?? "무소속")
                    KeyValue(key: "평판", value: "\(Int(c.reputation)) (감독 45 · 단장 62 · 구단주 78 이상)")
                }
            }
        }
    }

    @ViewBuilder
    private func gmTools(_ w: World, _ t: Team) -> some View {
        Panel(title: "FA 영입", trailing: "연봉 한도 110%까지") {
            let list = w.freeAgents.map { w.players[$0] }.sorted { $0.ovr > $1.ovr }.prefix(10)
            if list.isEmpty { Text("시장에 선수가 없습니다.").font(.system(size: 13)).foregroundStyle(Theme.sub) }
            ForEach(list) { p in
                HStack(spacing: 8) {
                    Text(p.pos.short).font(.system(size: 10, weight: .bold)).frame(width: 26)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(p.name).font(.system(size: 13))
                        Text("\(p.age)세 · \(SaveGame.won(World.marketSalary(p, w.leagues[t.league])))").font(.system(size: 10)).foregroundStyle(Theme.dim)
                    }
                    Spacer()
                    GradeBadge(grade: p.grade, size: 24)
                    smallButton("영입") { store.say(store.save.gmSign(p.id)); store.persist() }
                }
            }
        }
        Panel(title: "트레이드") {
            pickRow("내줄 선수", tradeGive.map { w.players[$0].name } ?? "선택") {
                ForEach(t.roster.map { w.players[$0] }.sorted { $0.ovr > $1.ovr }) { p in
                    Button("\(p.pos.short) \(p.name) (\(p.grade.rawValue))") { tradeGive = p.id }
                }
            }
            pickRow("상대 구단", tradeTeam.map { w.teams[$0].name } ?? "선택") {
                ForEach(w.teams.filter { $0.league == t.league && $0.id != t.id }) { o in
                    Button(o.name) { tradeTeam = o.id; tradeGet = nil }
                }
            }
            if let ot = tradeTeam {
                pickRow("받을 선수", tradeGet.map { w.players[$0].name } ?? "선택") {
                    ForEach(w.teams[ot].roster.map { w.players[$0] }.sorted { $0.ovr > $1.ovr }) { p in
                        Button("\(p.pos.short) \(p.name) (\(p.grade.rawValue))") { tradeGet = p.id }
                    }
                }
            }
            SolidButton(title: "트레이드 제안", icon: "arrow.left.arrow.right") {
                if let g = tradeGive, let r = tradeGet {
                    store.say(store.save.gmTrade(give: g, get: r))
                    tradeGive = nil
                    tradeGet = nil
                    store.persist()
                } else {
                    store.say("내줄 선수와 받을 선수를 고르세요")
                }
            }
        }
        Panel(title: "방출") {
            pickRow("방출할 선수", "선택") {
                ForEach(t.roster.map { w.players[$0] }.sorted { $0.ovr < $1.ovr }) { p in
                    Button("\(p.pos.short) \(p.name) (\(p.grade.rawValue))", role: .destructive) {
                        store.say(store.save.gmRelease(p.id))
                        store.persist()
                    }
                }
            }
        }
    }

    private func ownerTools(_ t: Team) -> some View {
        Panel(title: "구단 투자", trailing: "1회 \(SaveGame.won(store.save.investCost()))") {
            KeyValue(key: "구단 자금", value: SaveGame.won(t.balance))
            HStack(spacing: 8) {
                SolidButton(title: "시설", filled: false) { store.say(store.save.invest("facility")); store.persist() }
                SolidButton(title: "마케팅", filled: false) { store.say(store.save.invest("fans")); store.persist() }
                SolidButton(title: "코치진", filled: false) { store.say(store.save.invest("coach")); store.persist() }
            }
        }
    }

    private func smallButton(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 12, weight: .semibold)).padding(.horizontal, 12).frame(height: 30)
                .background(Theme.panel2, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func pickRow<Items: View>(_ title: String, _ value: String, @ViewBuilder items: () -> Items) -> some View {
        Menu {
            items()
        } label: {
            HStack {
                Text(title).font(.system(size: 13)).foregroundStyle(Theme.sub)
                Spacer()
                Text(value).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 11)).foregroundStyle(Theme.dim)
            }
            .padding(.horizontal, 14)
            .frame(height: 44)
            .background(Theme.panel2, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }
}
