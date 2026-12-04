import Foundation

// 시즌 종료 처리: 수상 → 기록 보존 → 성장·노쇠화 → 은퇴 → 계약·FA → 드래프트 → 트레이드 → 구단 재정 → 새 일정.
// 유저 선수의 계약·진로는 Career 쪽에서 따로 결정한다.

extension World {
    /// 오프시즌 전반부. 반환값은 화면에 보여 줄 요약.
    mutating func runOffseason() -> [String] {
        var report: [String] = []
        var seasonAwards: [Int: [String]] = [:]

        // 1. 수상
        awardNotes = []
        for (li, rules) in leagues.enumerated() {
            let ld = leaders(li)
            func give(_ p: Player?, _ title: String, _ detail: (Player) -> String) {
                guard let p = p else { return }
                let name = "\(year) \(rules.short) \(title)"
                seasonAwards[p.id, default: []].append(name)
                awardNotes.append("\(rules.short) \(title): \(p.name) (\(detail(p)))")
            }
            give(ld.avg, "타격왕") { StatLine.fmt3($0.season.avg) }
            give(ld.hr, "홈런왕") { "\($0.season.hr)홈런" }
            give(ld.rbi, "타점왕") { "\($0.season.rbi)타점" }
            give(ld.era, "평균자책점 1위") { String(format: "%.2f", $0.season.era) }
            give(ld.wins, "다승왕") { "\($0.season.w)승" }
            give(ld.saves, "세이브왕") { "\($0.season.sv)세이브" }
            give(ld.so, "탈삼진왕") { "\($0.season.soa)K" }

            let ids = Set(teams.filter { $0.league == li }.map { $0.id })
            let pool = players.filter { !$0.retired && ids.contains($0.teamID ?? -1) }
            let mvp = pool.max { $0.season.war(pitcher: $0.isPitcher) < $1.season.war(pitcher: $1.isPitcher) }
            give(mvp, "MVP") { String(format: "WAR %.1f", $0.season.war(pitcher: $0.isPitcher)) }
            let ace = pool.filter { $0.isPitcher }.max { $0.season.war(pitcher: true) < $1.season.war(pitcher: true) }
            give(ace, "최우수 투수상") { String(format: "ERA %.2f", $0.season.era) }
            let rookie = pool.filter { $0.proYears <= 1 }.max { $0.season.war(pitcher: $0.isPitcher) < $1.season.war(pitcher: $1.isPitcher) }
            give(rookie, "신인왕") { $0.seasonSummary }
            if let m = mvp {
                addNews("수상", "\(rules.name) MVP \(m.name)", m.seasonSummary)
            }
        }
        report.append(contentsOf: awardNotes.prefix(6))

        // 2. 구단 시즌 기록
        for i in teams.indices {
            let t = teams[i]
            let champ = brackets.first { $0.league == t.league }?.champion == t.id
            let r = rank(of: t.id)
            let line = "\(year) \(r)위 \(t.w)승 \(t.l)패" + (t.t > 0 ? " \(t.t)무" : "") + (champ ? " · 우승" : "")
            teams[i].seasons.append(line)
        }

        // 3. 선수 기록 보존(확정된 기록은 이후 바뀌지 않는다) + 4. 나이·성장
        for i in players.indices where !players[i].retired {
            var p = players[i]
            let aw = seasonAwards[p.id] ?? []
            if p.season.pa > 0 || p.season.bf > 0, let tid = p.teamID {
                p.history.append(SeasonRecord(year: year, age: p.age, team: teams[tid].name, level: leagues[teams[tid].league].short,
                                              line: p.season, ovr: p.ovr, awards: aw))
                p.career.add(p.season)
            }
            p.awards.append(contentsOf: aw)
            p.season = StatLine()
            p.ovrLog.append(p.ovr)
            if p.ovrLog.count > 40 { p.ovrLog.removeFirst() }
            p.age += 1
            if p.teamID != nil { p.proYears += 1 }
            p.fatigue = 0
            if let inj = p.injury, inj.daysLeft <= 60 { p.injury = nil }
            players[i] = p
            develop(i)
        }

        // 5. AI 선수 은퇴
        var retiredNames: [String] = []
        for i in players.indices where !players[i].retired && !players[i].isUser {
            let p = players[i]
            let level = p.teamID.map { leagues[teams[$0].league].level } ?? leagues[0].level
            var quit = false
            if p.age >= 41 { quit = true }
            else if p.age >= 35 && (p.ovr < level - 5 || rng.chance(0.18)) { quit = true }
            else if p.teamID == nil && p.age >= 33 { quit = true }
            if quit {
                retire(i)
                if p.career.g + p.career.pg > 300 { retiredNames.append(p.name) }
            }
        }
        if !retiredNames.isEmpty {
            report.append("은퇴: " + retiredNames.prefix(4).joined(separator: ", ") + (retiredNames.count > 4 ? " 외 \(retiredNames.count - 4)명" : ""))
        }

        // 6. 계약 만료 → 재계약 또는 FA
        for i in players.indices where !players[i].retired && !players[i].isUser {
            guard let tid = players[i].teamID else { continue }
            players[i].contractYears -= 1
            if players[i].contractYears > 0 { continue }
            let rules = leagues[teams[tid].league]
            let keep = players[i].ovr >= rules.level - 7 && rng.chance(0.72)
            if keep {
                players[i].salary = World.marketSalary(players[i], rules)
                players[i].contractYears = rng.int(1, 4)
            } else {
                release(i)
            }
        }

        // 7. 신인 드래프트
        for (li, rules) in leagues.enumerated() {
            let order = standings(li).reversed().map { $0.id }
            // 리그 수준이 기준에서 벗어나면 신인 수준으로 천천히 되돌린다(수십 년 시뮬레이션 안정화)
            let leagueIDs = Set(order)
            let actives = players.filter { !$0.retired && leagueIDs.contains($0.teamID ?? -1) }
            let drift = actives.isEmpty ? 0 : actives.reduce(0.0) { $0 + $1.ovr } / Double(actives.count) - (rules.level - 1)
            var pool: [Player] = []
            for _ in 0..<(order.count * 3) {
                let college = rng.chance(0.4)
                let pos = rng.pick(Position.allCases.filter { $0 != .dh })
                var p = World.makePlayer(id: -1, pos: pos, age: li == 0 ? (college ? 23 : 19) : rng.int(21, 23),
                                         level: rules.level - (college ? 11 : 15) - drift * 1.5, foreign: li == 1 && !rng.chance(0.06), rng: &rng)
                p.hidden.potential = clamp(p.ovr + rng.range(6, 30) - drift * 2, p.ovr, 97)
                pool.append(p)
            }
            pool.sort { ($0.ovr + $0.hidden.potential * 0.6) > ($1.ovr + $1.hidden.potential * 0.6) }
            for (k, raw) in pool.enumerated() {
                var p = raw
                let tid = order[k % order.count]
                p.id = players.count
                p.teamID = tid
                p.salary = rules.minSalary
                p.contractYears = 3
                players.append(p)
                teams[tid].roster.append(p.id)
                if k == 0 {
                    addNews("드래프트", "\(rules.name) 전체 1순위 \(p.name)", "\(teams[tid].name)이(가) \(p.pos.label) \(p.name)을(를) 지명했습니다.")
                    report.append("\(rules.short) 드래프트 1순위: \(p.name) → \(teams[tid].name)")
                }
            }
        }

        // 8. FA 시장: 필요한 자리를 채운다
        var teamOrder = Array(teams.indices)
        for i in stride(from: teamOrder.count - 1, to: 0, by: -1) { teamOrder.swapAt(i, rng.int(0, i)) }
        for tid in teamOrder { fillNeeds(tid) }

        // 9. 정원 정리
        for tid in teams.indices {
            var guardCount = 0
            while teams[tid].roster.count > 27 && guardCount < 20 {
                guardCount += 1
                let cands = teams[tid].roster.filter { !players[$0].isUser }
                // 포지션별 최소 인원은 지킨다
                let cut = cands.filter { id in
                    let pos = players[id].pos
                    return teams[tid].roster.filter { players[$0].pos == pos }.count > (pos == .sp || pos == .rp ? 5 : (pos == .c ? 2 : 1))
                }.min { players[$0].ovr < players[$1].ovr }
                guard let c = cut else { break }
                release(c)
            }
        }
        freeAgents.sort { players[$0].ovr > players[$1].ovr }
        while freeAgents.count > 50, let last = freeAgents.last { retire(last) }

        // 10. 트레이드
        for _ in 0..<4 {
            let li = rng.int(0, leagues.count - 1)
            let ids = teams.filter { $0.league == li }.map { $0.id }
            let a = rng.pick(ids)
            let b = rng.pick(ids)
            if a == b { continue }
            let pa = rng.pick(teams[a].roster)
            guard !players[pa].isUser else { continue }
            let match = teams[b].roster.filter {
                !players[$0].isUser && players[$0].pos == players[pa].pos && abs(players[$0].ovr - players[pa].ovr) < 4
                    && abs(players[$0].age - players[pa].age) >= 3
            }
            guard let pb = match.first else { continue }
            move(pa, to: b)
            move(pb, to: a)
            addNews("트레이드", "\(teams[a].name) ↔ \(teams[b].name) 트레이드", "\(players[pa].name)와(과) \(players[pb].name)이(가) 유니폼을 바꿔 입습니다.")
        }

        // 11. 구단 재정·감독
        for i in teams.indices {
            let t = teams[i]
            let payroll = t.roster.reduce(0) { $0 + players[$1].salary }
            let champ = brackets.first { $0.league == t.league }?.champion == t.id
            let revenue = Int(Double(max(t.budget, payroll)) * (0.72 + t.fanbase / 220 + t.pct * 0.35 + (champ ? 0.08 : 0)))
            let expense = payroll + Int(Double(t.budget) * (0.05 + t.facility / 1500))
            teams[i].lastRevenue = revenue
            teams[i].lastExpense = expense
            teams[i].balance += revenue - expense
            teams[i].fanbase = clamp(t.fanbase + (t.pct - 0.5) * 18 + (champ ? 5 : 0), 10, 99)
            teams[i].budget = max(payroll, Int(Double(revenue) * 0.9))
            let r = rank(of: t.id)
            let size = teams.filter { $0.league == t.league }.count
            if r >= size - 1 && rng.chance(0.5) {
                teams[i].style = rng.pick(ManagerStyle.allCases)
                teams[i].managerName = t.league == 0 ? Names.korean(&rng) : Names.english(&rng)
                addNews("구단", "\(t.name), 감독 교체", "새 사령탑 \(teams[i].managerName) 감독은 \(teams[i].style.label)으로 알려져 있습니다.")
            }
        }
        return report
    }

    /// 오프시즌 후반부: 새 시즌 시작
    mutating func startSeason() {
        year += 1
        for tid in teams.indices {
            fillNeeds(tid)
            autoLineup(tid)
        }
        buildSchedule()
        addNews("리그", "\(year) 시즌 개막", "새 시즌이 시작됩니다.")
    }

    // MARK: 성장·노쇠화

    mutating func develop(_ i: Int) {
        var p = players[i]
        let peak = p.growth.peakAge
        let attrs = p.relevantAttrs
        if p.age <= peak {
            if !p.isUser {
                let gap = max(0, p.hidden.potential - p.ovr)
                let gain = gap * rng.range(0.15, 0.38)
                for k in attrs { p[k] += gain * rng.range(0.4, 1.6) }
            }
        } else if p.age <= peak + 4 {
            if !p.isUser { for k in attrs { p[k] += rng.range(-0.9, 0.7) } }
        } else {
            let d = Double(p.age - peak - 4) * 0.55 + rng.range(0.2, 1.6)
            for k in attrs {
                var f = 1.0
                if k == .eye || k == .control || k == .gameSense || k == .composure || k == .bunt { f = 0.4 }
                if k == .speed || k == .steal || k == .velocity { f = 1.5 }
                p[k] -= d * f * rng.range(0.6, 1.4)
            }
        }
        players[i] = p
    }

    // MARK: 이동

    mutating func detach(_ pid: Int) {
        if let tid = players[pid].teamID {
            teams[tid].roster.removeAll { $0 == pid }
            teams[tid].lineup.removeAll { $0 == pid }
            teams[tid].bench.removeAll { $0 == pid }
            teams[tid].rotation.removeAll { $0 == pid }
            teams[tid].bullpen.removeAll { $0 == pid }
        }
        freeAgents.removeAll { $0 == pid }
        players[pid].teamID = nil
    }

    mutating func release(_ pid: Int) {
        detach(pid)
        players[pid].salary = 0
        players[pid].contractYears = 0
        freeAgents.append(pid)
    }

    mutating func move(_ pid: Int, to tid: Int) {
        detach(pid)
        players[pid].teamID = tid
        teams[tid].roster.append(pid)
    }

    mutating func sign(_ pid: Int, to tid: Int, salary: Int, years: Int) {
        move(pid, to: tid)
        players[pid].salary = salary
        players[pid].contractYears = years
    }

    mutating func retire(_ pid: Int) {
        detach(pid)
        players[pid].retired = true
        let p = players[pid]
        let c = p.career
        let great = p.isPitcher ? (c.w >= 90 || c.sv >= 150 || c.soa >= 1300) : (c.h >= 1100 || c.hr >= 180)
        if great || p.awards.count >= 6 || (p.isUser && c.g + c.pg > 0) {
            let first = p.history.first?.year ?? year
            hall.insert(HallEntry(id: p.id, name: p.name, pos: p.pos.label, years: "\(first)–\(year)",
                                  summary: Player.summary(c, pitcher: p.isPitcher), awards: p.awards, generation: nil), at: 0)
            if !p.isUser { addNews("명예의 전당", "\(p.name), 명예의 전당 헌액", Player.summary(c, pitcher: p.isPitcher)) }
        } else if !p.isUser {
            // 저장 용량 관리: 전당에 오르지 못한 AI 은퇴 선수는 통산 기록만 남긴다
            players[pid].history = []
            players[pid].injuryLog = []
            players[pid].ovrLog = []
        }
    }

    /// 포지션별 최소 인원을 FA(없으면 새 선수)로 채운다
    mutating func fillNeeds(_ tid: Int) {
        let rules = leagues[teams[tid].league]
        let needs: [(Position, Int)] = [(.c, 2), (.b1, 1), (.b2, 1), (.b3, 1), (.ss, 1), (.lf, 1), (.cf, 1), (.rf, 1), (.sp, 5), (.rp, 5)]
        for (pos, n) in needs {
            var have = teams[tid].roster.filter { players[$0].pos == pos && !players[$0].isUser }.count
            var guardCount = 0
            while have < n && guardCount < 8 {
                guardCount += 1
                let cand = freeAgents.filter { players[$0].pos == pos && !players[$0].isUser && players[$0].ovr >= rules.level - 14 }
                    .max { players[$0].ovr < players[$1].ovr }
                if let c = cand {
                    sign(c, to: tid, salary: World.marketSalary(players[c], rules), years: rng.int(1, 3))
                } else {
                    var p = World.makePlayer(id: players.count, pos: pos, age: rng.int(22, 29), level: rules.level - 8,
                                             foreign: teams[tid].league == 1, rng: &rng)
                    p.teamID = tid
                    p.salary = rules.minSalary
                    p.contractYears = 2
                    players.append(p)
                    teams[tid].roster.append(p.id)
                }
                have += 1
            }
        }
        // 야수 12명 이상
        var bats = teams[tid].roster.filter { !players[$0].isPitcher }.count
        var guardCount = 0
        while bats < 12 && guardCount < 6 {
            guardCount += 1
            if let c = freeAgents.filter({ !players[$0].isPitcher && !players[$0].isUser }).max(by: { players[$0].ovr < players[$1].ovr }) {
                sign(c, to: tid, salary: World.marketSalary(players[c], rules), years: 1)
            } else {
                var p = World.makePlayer(id: players.count, pos: rng.pick(Position.fielders), age: rng.int(22, 29), level: rules.level - 8,
                                         foreign: teams[tid].league == 1, rng: &rng)
                p.teamID = tid
                p.salary = rules.minSalary
                p.contractYears = 1
                players.append(p)
                teams[tid].roster.append(p.id)
            }
            bats += 1
        }
        // 여유가 있으면 전력 보강 한 명
        let payroll = teams[tid].roster.reduce(0) { $0 + players[$1].salary }
        if payroll < Int(Double(teams[tid].budget) * 0.9) {
            let avg = teams[tid].roster.reduce(0.0) { $0 + players[$1].ovr } / Double(max(1, teams[tid].roster.count))
            if let c = freeAgents.filter({ !players[$0].isUser && players[$0].ovr > avg + 2 }).max(by: { players[$0].ovr < players[$1].ovr }) {
                let sal = World.marketSalary(players[c], rules)
                if payroll + sal <= teams[tid].budget {
                    sign(c, to: tid, salary: sal, years: rng.int(2, 4))
                    addNews("FA", "\(teams[tid].name), \(players[c].name) 영입", "\(players[c].pos.label) \(players[c].name)이(가) 새 유니폼을 입습니다.")
                }
            }
        }
    }
}
