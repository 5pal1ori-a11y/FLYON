import Foundation

// 시즌이 끝난 뒤 유저의 진로: 진급·드래프트·계약·FA·해외 진출·은퇴·지도자·세대 교체.

extension SaveGame {
    mutating func enterOffseason() {
        guard var c = career else {
            _ = world.runOffseason()
            world.startSeason()
            return
        }
        let pid = c.pid
        let before = world.players[pid]
        var report: [String] = []

        // 하부 리그 시즌 기록 보존
        if c.subLine.pa > 0 || c.subLine.bf > 0 {
            var teamName = c.school
            if c.stage == .pro, let tid = before.teamID { teamName = world.teams[tid].name + " 2군" }
            world.players[pid].history.append(SeasonRecord(year: world.year, age: before.age, team: teamName, level: subLevelName,
                                                           line: c.subLine, ovr: before.ovr))
            report.append("\(subLevelName): " + Player.summary(c.subLine, pitcher: before.isPitcher))
            if c.subW + c.subL > 0 { report.append("\(teamName) \(c.subW)승 \(c.subL)패") }
        }
        if before.season.pa > 0 || before.season.bf > 0 { report.append("1군: " + before.seasonSummary) }

        var champion = false
        if let tid = followTeam, let b = world.brackets.first(where: { $0.league == world.teams[tid].league }) {
            champion = b.champion == tid
        }
        let teamLine = followTeam.map { tid -> String in
            let t = world.teams[tid]
            return "\(t.name) \(world.rank(of: tid))위 (\(t.w)승 \(t.l)패)" + (champion ? " · 우승!" : "")
        }
        if let t = teamLine { report.append(t) }

        let finishedYear = world.year
        report.append(contentsOf: world.runOffseason())

        let u = world.players[pid]
        let myAwards = u.awards.filter { $0.hasPrefix("\(finishedYear) ") }
        for a in myAwards {
            report.insert("수상: \(a)", at: 0)
            c.fans = clamp(c.fans + 6, 0, 100)
        }
        career = c
        for a in myAwards { mark(a + " 수상") }
        if champion && c.stage == .pro && world.userActive { mark("\(finishedYear) 시즌 우승을 경험했습니다.") }
        c = career ?? c

        // 수입
        if c.stage == .pro {
            let fee = Int(Double(u.salary) * (c.agent?.fee ?? 0))
            let living = Int(Double(u.salary) * 0.15)
            c.money += u.salary - fee - living
            c.earnings += u.salary
        }
        points += 30 + myAwards.count * 40 + (champion ? 80 : 0)

        // 지도자·운영자 평가
        if c.stage == .staff {
            c.staffYears += 1
            world.players[pid].age += 1      // 은퇴 선수도 나이를 먹는다
            if let r = c.role {
                c.money += r.pay
                c.earnings += r.pay
                if r.hasTeam, let tid = c.teamID {
                    let t = world.teams[tid]
                    let swing = t.pct - 0.5
                    if r == .coach {
                        c.reputation += swing * 20 + 3
                        c.ratings.develop += 2.5
                        c.ratings.psych += 1.5
                    } else {
                        c.reputation += swing * 60 + (champion ? 15 : 0) + 1
                        c.staffW += t.w
                        c.staffL += t.l
                        if champion { c.staffTitles += 1 }
                        c.ratings.tactics += 2.5
                        c.ratings.leadership += 2
                        c.ratings.analysis += 1.5
                        if r.power >= 2 { c.ratings.negotiation += 2.5 }
                    }
                    if r == .owner { c.money += max(0, (t.lastRevenue - t.lastExpense) / 10) }
                    if (r == .manager || r == .gm) && t.pct < 0.40 && world.rng.chance(0.6) {
                        report.insert("성적 부진으로 \(r.label) 자리에서 물러나게 됐습니다.", at: 0)
                        c.role = nil
                        c.teamID = nil
                        world.teams[tid].managerName = t.league == 0 ? Names.korean(&world.rng) : Names.english(&world.rng)
                    }
                } else {
                    c.reputation += 2.5
                    if r == .scout { points += 60; c.ratings.scouting += 4; c.ratings.analysis += 1.5 }
                    if r == .analyst { c.fans = clamp(c.fans + 4, 0, 100); c.ratings.analysis += 3; c.ratings.tactics += 1 }
                }
                c.reputation = clamp(c.reputation, 0, 100)
            }
        }

        c.report = report
        career = c
        buildChoices()
    }

    private func proOffer(_ id: Int, _ tid: Int, mult: Double, years: Int, bonus: Int = 0, note: String) -> Choice {
        let t = world.teams[tid]
        let rules = world.leagues[t.league]
        var sal = rules.minSalary
        if let u = user {
            let boost = career?.agent?.boost ?? 1
            sal = max(rules.minSalary, Int(Double(World.marketSalary(u, rules)) * mult * boost / 100) * 100)
        }
        var detail = "연봉 \(SaveGame.won(sal))"
        if bonus > 0 { detail += " · 계약금 \(SaveGame.won(bonus))" }
        detail += " · \(rules.name) · \(note)"
        return Choice(id: id, kind: .signPro, title: "\(t.name) — \(years)년 계약", detail: detail, teamID: tid, salary: sal, years: years, bonus: bonus)
    }

    private mutating func draftOffer(_ id: Int, _ ovr: Double) -> Choice {
        let round = ovr >= 56 ? 1 : (ovr >= 52 ? 2 : (ovr >= 48 ? 4 : 8))
        let order = world.standings(0).reversed().map { $0.id }
        let tid = order[(round * 3 + world.rng.int(0, 4)) % order.count]
        let bonus = round == 1 ? 30000 : (round == 2 ? 15000 : (round <= 4 ? 8000 : 4000))
        return proOffer(id, tid, mult: 1.0, years: 3, bonus: bonus, note: "신인 드래프트 \(round)라운드 지명")
    }

    mutating func buildChoices() {
        guard var c = career else { return }
        let u = world.players[c.pid]
        var list: [Choice] = []
        var n = 0
        func nid() -> Int { n += 1; return n }
        let retire = Choice(id: 900, kind: .retirePlayer, title: "선수 은퇴", detail: "현역 생활을 마치고 제2의 야구 인생을 시작합니다.")
        let indy = Choice(id: 901, kind: .independent, title: "독립리그 입단", detail: "독립리그에서 뛰며 프로의 문을 다시 두드립니다.")

        switch c.stage {
        case .highSchool:
            if c.stageYear < 3 {
                c.stageYear += 1
                career = c
                mark("고교 \(c.stageYear)학년이 됐습니다.")
                c = career ?? c
            } else {
                if u.ovr >= 44 { list.append(draftOffer(nid(), u.ovr)) }
                if u.ovr >= 57 && u.hidden.potential >= 88 {
                    let ids = world.teams.filter { $0.league == 1 }.map { $0.id }
                    list.append(proOffer(nid(), world.rng.pick(ids), mult: 1.0, years: 4, bonus: 100000, note: "국제 아마추어 계약(마이너에서 시작)"))
                }
                list.append(Choice(id: nid(), kind: .college, title: "대학 진학", detail: "대학 리그에서 4년. 2학년부터 드래프트에 참가할 수 있습니다."))
                list.append(indy)
            }
        case .college:
            if c.stageYear < 4 {
                list.append(Choice(id: nid(), kind: .stay, title: "대학 \(c.stageYear + 1)학년으로", detail: "한 해 더 기량을 다듬습니다."))
                if c.stageYear >= 2 && u.ovr >= 50 { list.append(draftOffer(nid(), u.ovr)) }
            } else {
                if u.ovr >= 46 { list.append(draftOffer(nid(), u.ovr)) }
                list.append(indy)
                list.append(retire)
            }
        case .independent:
            if u.ovr >= world.leagues[0].level - 12 {
                let ids = world.standings(0).reversed().map { $0.id }
                list.append(proOffer(nid(), ids[world.rng.int(0, 3)], mult: 1.0, years: 2, note: "육성 선수 계약"))
            }
            if u.age < 33 { list.append(Choice(id: nid(), kind: .stay, title: "독립리그에서 한 해 더", detail: "포기하지 않고 도전을 이어 갑니다.")) }
            list.append(retire)
        case .pro:
            if let tid = u.teamID, u.age < 44 {
                let li = world.teams[tid].league
                let rules = world.leagues[li]
                let other = 1 - li
                let left = u.contractYears - 1
                world.players[c.pid].contractYears = max(0, left)
                let super_ = (c.agent?.skill ?? 0) >= 80
                if left > 0 {
                    list.append(Choice(id: nid(), kind: .stay, title: "\(world.teams[tid].name) 잔류", detail: "남은 계약 \(left)년 · 연봉 \(SaveGame.won(u.salary))"))
                    if li == 0 && u.proYears >= 5 && u.ovr >= 75 {
                        let ids = world.teams.filter { $0.league == 1 }.map { $0.id }
                        for _ in 0..<(super_ ? 3 : 2) {
                            list.append(proOffer(nid(), world.rng.pick(ids), mult: world.rng.range(0.9, 1.2), years: world.rng.int(3, 4), note: "포스팅 — 메이저 도전"))
                        }
                    }
                } else {
                    let wanted = u.ovr >= rules.level - 13 || u.age <= 25
                    let fa = u.proYears >= rules.faYears
                    if wanted {
                        list.append(proOffer(nid(), tid, mult: 0.95 + c.trust / 500, years: fa ? 3 : 1, note: fa ? "FA 잔류 제안" : "재계약"))
                    }
                    if fa {
                        let ids = world.teams.filter { $0.league == li && $0.id != tid }.map { $0.id }
                        if u.ovr >= rules.level - 8 {
                            for _ in 0..<3 {
                                list.append(proOffer(nid(), world.rng.pick(ids), mult: world.rng.range(0.9, 1.3), years: world.rng.int(2, 4), note: "FA 영입 제안"))
                            }
                        }
                        let otherIDs = world.teams.filter { $0.league == other }.map { $0.id }
                        if li == 0 && u.ovr >= world.leagues[1].level - 6 {
                            for _ in 0..<(super_ ? 3 : 2) {
                                list.append(proOffer(nid(), world.rng.pick(otherIDs), mult: world.rng.range(0.9, 1.2), years: world.rng.int(2, 4), note: "메이저 진출"))
                            }
                        }
                        if li == 1 && u.ovr >= world.leagues[0].level - 5 {
                            for _ in 0..<2 {
                                list.append(proOffer(nid(), world.rng.pick(otherIDs), mult: world.rng.range(1.1, 1.4), years: world.rng.int(2, 4), note: "국내 복귀 제안"))
                            }
                        }
                    } else if !wanted {
                        report("구단이 재계약 불가를 통보했습니다.")
                        c = career ?? c
                        if u.ovr >= world.leagues[0].level - 12 {
                            let ids = world.teams.filter { $0.league == 0 && $0.id != tid }.map { $0.id }
                            list.append(proOffer(nid(), world.rng.pick(ids), mult: 0.9, years: 1, note: "방출 선수 영입 제안"))
                        }
                    }
                    if li == 1 && !fa && u.ovr >= world.leagues[0].level - 5 {
                        let ids = world.teams.filter { $0.league == 0 }.map { $0.id }
                        list.append(proOffer(nid(), world.rng.pick(ids), mult: 1.2, years: 2, note: "국내 복귀 제안"))
                    }
                    list.append(indy)
                }
            }
            list.append(retire)
        case .staff:
            career = c
            buildStaffChoices()
            return
        }
        // 같은 구단의 중복 제안 정리
        var seen = Set<Int>()
        list = list.filter { ch in
            guard ch.kind == .signPro, let t = ch.teamID else { return true }
            if seen.contains(t) { return false }
            seen.insert(t)
            return true
        }
        c.choices = list
        career = c
    }

    private mutating func report(_ line: String) {
        career?.report.insert(line, at: 0)
    }

    mutating func buildStaffChoices() {
        guard var c = career else { return }
        var list: [Choice] = []
        var n = 100
        func nid() -> Int { n += 1; return n }
        if world.players[c.pid].age >= 75 {
            c.choices = [Choice(id: nid(), kind: .finish, title: "야구계를 떠난다", detail: "긴 야구 인생을 마무리합니다. 다음 세대 선수 카드를 고릅니다.")]
            career = c
            return
        }
        if let r = c.role {
            let where_ = c.teamID.map { world.teams[$0].name + " " } ?? ""
            list.append(Choice(id: nid(), kind: .stay, title: "\(where_)\(r.label) 유임", detail: "지금 자리에서 한 시즌 더."))
        }
        let weak = world.standings(0).reversed().map { $0.id }
        for k in 0..<2 {
            let tid = weak[(k * 3 + world.rng.int(0, 2)) % weak.count]
            if c.role == .coach && c.teamID == tid { continue }
            list.append(Choice(id: nid(), kind: .staffRole, title: "\(world.teams[tid].name) 코치", detail: "선수 육성을 돕습니다. 경기는 지켜보기만 합니다.", teamID: tid, role: .coach))
        }
        if c.role != .analyst { list.append(Choice(id: nid(), kind: .staffRole, title: "해설위원", detail: "방송에서 경기를 해설합니다. 평판과 인기가 오릅니다.", role: .analyst)) }
        if c.role != .scout { list.append(Choice(id: nid(), kind: .staffRole, title: "스카우트", detail: "유망주를 찾아다닙니다. 시즌마다 스카우트 포인트를 얻습니다.", role: .scout)) }
        if c.reputation >= 45 && (c.staffYears >= 1 || c.reputation >= 60) {
            for k in 0..<2 {
                let tid = weak[k]
                if c.role == .manager && c.teamID == tid { continue }
                list.append(Choice(id: nid(), kind: .staffRole, title: "\(world.teams[tid].name) 감독", detail: "타순·투수 운용·경기 중 작전을 직접 지휘합니다.", teamID: tid, role: .manager))
            }
            if c.reputation >= 75 {
                let m = world.standings(1).reversed().map { $0.id }
                list.append(Choice(id: nid(), kind: .staffRole, title: "\(world.teams[m[0]].name) 감독", detail: "메이저 리그 구단을 지휘합니다.", teamID: m[0], role: .manager))
            }
        }
        if c.reputation >= 62 && c.staffYears >= 2 {
            let tid = weak[2]
            list.append(Choice(id: nid(), kind: .staffRole, title: "\(world.teams[tid].name) 단장", detail: "감독 권한에 더해 선수 영입·방출·트레이드를 결정합니다.", teamID: tid, role: .gm))
        }
        if c.reputation >= 78 && c.money >= SaveGame.ownerCost {
            let tid = world.teams.filter { $0.league == 0 }.min { $0.budget < $1.budget }?.id ?? 0
            list.append(Choice(id: nid(), kind: .staffRole, title: "\(world.teams[tid].name) 인수 (구단주)",
                               detail: "인수 비용 \(SaveGame.won(SaveGame.ownerCost)). 구단의 모든 결정과 투자를 맡습니다.", teamID: tid, role: .owner))
        }
        list.append(Choice(id: nid(), kind: .finish, title: "야구계를 떠난다", detail: "이번 세대의 인생을 마무리하고, 다음 세대 선수 카드를 고릅니다. 기록과 역사는 남습니다."))
        c.choices = list
        career = c
    }

    static let ownerCost = 500000

    mutating func choose(_ ch: Choice) {
        guard var c = career else { return }
        let pid = c.pid
        let u = world.players[pid]
        switch ch.kind {
        case .signPro:
            guard let tid = ch.teamID else { return }
            let old = u.teamID
            world.sign(pid, to: tid, salary: ch.salary, years: ch.years)
            let net = ch.bonus - Int(Double(ch.bonus) * (c.agent?.fee ?? 0))
            c.money += net
            c.earnings += ch.bonus
            let t = world.teams[tid]
            let wasPro = c.stage == .pro
            c.stage = .pro
            career = c
            if !wasPro {
                c.stageYear = 1
                career = c
                mark("\(t.name) 입단! 프로 선수가 됐습니다. (\(ch.years)년, 연봉 \(SaveGame.won(ch.salary)))")
                world.addNews("커리어", "\(u.name), \(t.name) 입단", ch.detail)
                world.userActive = false
            } else if old != tid {
                c.trust = 50
                c.chem = 45
                career = c
                mark("\(t.name)(으)로 이적했습니다. (\(ch.years)년, 연봉 \(SaveGame.won(ch.salary)))")
                world.addNews("이적", "\(u.name), \(t.name) 유니폼 입는다", ch.detail)
                world.userActive = false
            } else {
                mark("\(t.name)와(과) 재계약했습니다. (\(ch.years)년, 연봉 \(SaveGame.won(ch.salary)))")
            }
        case .college:
            var r = SeededRNG(seed: SeededRNG.mix(world.seed, UInt64(world.year), 31))
            c.stage = .college
            c.stageYear = 1
            c.school = r.pick(Names.colleges)
            c.schoolEdge = r.range(-2, 3)
            career = c
            mark("\(c.school)에 진학했습니다.")
        case .independent:
            var r = SeededRNG(seed: SeededRNG.mix(world.seed, UInt64(world.year), 32))
            if u.teamID != nil { world.detach(pid); world.players[pid].salary = 0 }
            world.userActive = false
            c.stage = .independent
            c.stageYear = 1
            c.school = r.pick(Names.indyTeams)
            c.schoolEdge = r.range(-2, 3)
            career = c
            mark("독립리그 \(c.school)에 입단했습니다.")
        case .stay:
            if c.stage == .college {
                c.stageYear += 1
                career = c
                mark("대학 \(c.stageYear)학년이 됐습니다.")
            } else if c.stage == .independent {
                c.stageYear += 1
                career = c
            }
        case .retirePlayer:
            retirePlayer()
            return
        case .staffRole:
            guard let role = ch.role else { return }
            if role == .owner {
                if c.money < SaveGame.ownerCost { return }
                c.money -= SaveGame.ownerCost
            }
            // 이전 구단 자리 비우기
            if let oldT = c.teamID, (c.role?.power ?? 0) >= 1, oldT != ch.teamID {
                world.teams[oldT].managerName = world.teams[oldT].league == 0 ? Names.korean(&world.rng) : Names.english(&world.rng)
            }
            c.role = role
            c.teamID = role.hasTeam ? ch.teamID : nil
            if let tid = c.teamID {
                if role.power >= 1 { world.teams[tid].managerName = u.name }
                if role == .coach { world.teams[tid].coachRating = min(95, world.teams[tid].coachRating + c.ratings.develop / 12) }
            }
            career = c
            mark(ch.title + " 취임")
            world.addNews("커리어", "\(u.name), \(ch.title) 취임", ch.detail)
        case .finish:
            finishGeneration()
            return
        }
        beginSeason()
    }

    private mutating func beginSeason() {
        guard var c = career else { return }
        c.subLine = StatLine()
        c.subW = 0
        c.subL = 0
        c.subGames = 0
        c.choices = []
        c.report = []
        c.pending = nil
        career = c
        lastNote = ""
        world.startSeason()
        if c.stage == .pro, let tid = world.players[c.pid].teamID {
            world.userActive = false
            reviewRoster()
            world.autoLineup(tid)
        }
    }

    mutating func retirePlayer() {
        guard var c = career else { return }
        let pid = c.pid
        let u = world.players[pid]
        world.retire(pid)
        if let i = world.hall.firstIndex(where: { $0.id == pid }) { world.hall[i].generation = c.generation }
        world.userActive = false
        let war = u.career.war(pitcher: u.isPitcher)
        c.stage = .staff
        c.role = nil
        c.teamID = nil
        c.reputation = clamp(15 + war * 1.3 + Double(u.awards.count) * 4 + c.fans * 0.2, 5, 95)
        let brain = u.isPitcher ? (u[.control] + u[.gameSense]) / 2 : (u[.eye] + u[.contact]) / 2
        c.ratings = StaffRatings(develop: 25 + u[.diligence] * 0.4, tactics: 22 + brain * 0.45, psych: 25 + u[.teamwork] * 0.4,
                                 leadership: 18 + u[.leadership] * 0.6, analysis: 22 + u[.focus] * 0.4,
                                 negotiation: 25 + u[.mental] * 0.35, scouting: 25 + u[.adaptability] * 0.35)
        c.report = ["현역 은퇴", Player.summary(u.career, pitcher: u.isPitcher)]
        career = c
        mark("현역에서 은퇴했습니다. 통산 " + Player.summary(u.career, pitcher: u.isPitcher))
        world.addNews("커리어", "\(u.name) 현역 은퇴", Player.summary(u.career, pitcher: u.isPitcher))
        points += 100
        buildStaffChoices()
    }

    mutating func finishGeneration() {
        guard let c = career else { return }
        let u = world.players[c.pid]
        if !u.retired { world.retire(c.pid) }
        let first = c.timeline.last?.year ?? world.year
        var second = ""
        if c.staffYears > 0 {
            second = "제2의 인생 \(c.staffYears)년"
            if c.staffW + c.staffL > 0 { second += " · 지휘 \(c.staffW)승 \(c.staffL)패 · 우승 \(c.staffTitles)회" }
        }
        generations.append(GenerationRecord(id: c.generation, name: u.name, pos: u.pos.label, years: "\(first)–\(world.year)",
                                            summary: Player.summary(u.career, pitcher: u.isPitcher), awards: u.awards, second: second, pid: c.pid))
        if let tid = c.teamID, (c.role?.power ?? 0) >= 1 {
            world.teams[tid].managerName = world.teams[tid].league == 0 ? Names.korean(&world.rng) : Names.english(&world.rng)
        }
        points += 150 + Int(c.reputation)
        // 유산 카드
        let legacy = makeCard(c.reputation >= 70 ? .A : .B)
        cards.insert(legacy, at: 0)
        world.userPid = nil
        world.userActive = false
        career = nil
        world.startSeason()
    }

    // MARK: 감독·단장·구단주 도구

    var managedTeam: Int? {
        guard let c = career, c.stage == .staff, let r = c.role, r.power >= 1 else { return nil }
        return c.teamID
    }

    /// 타순·벤치·로테이션·불펜 안에서 두 선수의 자리를 바꾼다(같은 종류끼리)
    mutating func swapPlayers(_ a: Int, _ b: Int) {
        guard let tid = managedTeam, a != b else { return }
        var t = world.teams[tid]
        let pa = world.players[a]
        let pb = world.players[b]
        if pa.isPitcher != pb.isPitcher || !pa.available || !pb.available { return }
        func swapIn(_ arr: inout [Int]) {
            for i in arr.indices {
                if arr[i] == a { arr[i] = b } else if arr[i] == b { arr[i] = a }
            }
        }
        swapIn(&t.lineup)
        swapIn(&t.bench)
        swapIn(&t.rotation)
        swapIn(&t.bullpen)
        t.manualLineup = true
        world.teams[tid] = t
    }

    mutating func setStyle(_ s: ManagerStyle) {
        guard let tid = managedTeam else { return }
        world.teams[tid].style = s
    }

    mutating func resetLineup() {
        guard let tid = managedTeam else { return }
        world.autoLineup(tid)
    }

    static func tradeValue(_ p: Player) -> Double {
        p.ovr + Double(max(0, 27 - p.age)) * 0.8 + max(0, p.hidden.potential - p.ovr) * 0.3
    }

    private var canDeal: Int? {
        guard let c = career, let r = c.role, r.power >= 2 else { return nil }
        return c.teamID
    }

    mutating func gmSign(_ pid: Int) -> String {
        guard let tid = canDeal, world.freeAgents.contains(pid) else { return "영입할 수 없습니다." }
        let rules = world.leagues[world.teams[tid].league]
        let sal = World.marketSalary(world.players[pid], rules)
        let payroll = world.teams[tid].roster.reduce(0) { $0 + world.players[$1].salary }
        if world.teams[tid].roster.count >= 28 { return "선수단 정원(28명)이 찼습니다." }
        if payroll + sal > Int(Double(world.teams[tid].budget) * 1.1) { return "연봉 총액 한도를 넘습니다." }
        world.sign(pid, to: tid, salary: sal, years: 2)
        world.autoLineup(tid)
        world.addNews("FA", "\(world.teams[tid].name), \(world.players[pid].name) 영입", "연봉 \(SaveGame.won(sal)) · 2년")
        return "\(world.players[pid].name) 영입 완료 (연봉 \(SaveGame.won(sal)))"
    }

    mutating func gmRelease(_ pid: Int) -> String {
        guard let tid = canDeal, world.players[pid].teamID == tid else { return "방출할 수 없습니다." }
        let pos = world.players[pid].pos
        let same = world.teams[tid].roster.filter { world.players[$0].pos == pos }.count
        let need = pos.isPitcher ? 5 : (pos == .c ? 2 : 1)
        if same <= need { return "\(pos.label)가 모자라 방출할 수 없습니다." }
        world.release(pid)
        world.autoLineup(tid)
        return "\(world.players[pid].name) 방출"
    }

    mutating func gmTrade(give: Int, get: Int) -> String {
        guard let tid = canDeal, world.players[give].teamID == tid, let other = world.players[get].teamID, other != tid else { return "트레이드할 수 없습니다." }
        if world.teams[other].league != world.teams[tid].league { return "같은 리그 구단과만 트레이드할 수 있습니다." }
        if world.players[give].pos.isPitcher != world.players[get].pos.isPitcher { return "투수는 투수와, 야수는 야수와 바꿀 수 있습니다." }
        let vGive = SaveGame.tradeValue(world.players[give])
        let vGet = SaveGame.tradeValue(world.players[get])
        let edge = (career?.ratings.negotiation ?? 40) / 40
        if vGive + edge < vGet + 1 { return "\(world.teams[other].name)이(가) 제안을 거절했습니다." }
        world.move(give, to: other)
        world.move(get, to: tid)
        world.fillNeeds(other)
        world.fillNeeds(tid)
        world.autoLineup(other)
        world.autoLineup(tid)
        world.addNews("트레이드", "\(world.teams[tid].name) ↔ \(world.teams[other].name)", "\(world.players[give].name) ↔ \(world.players[get].name)")
        return "트레이드 성사: \(world.players[get].name) 영입"
    }

    func investCost() -> Int {
        guard let tid = career?.teamID else { return 0 }
        return max(10000, world.teams[tid].budget / 20)
    }

    mutating func invest(_ kind: String) -> String {
        guard let c = career, c.role == .owner, let tid = c.teamID else { return "구단주만 투자할 수 있습니다." }
        let cost = investCost()
        if world.teams[tid].balance < cost { return "구단 자금이 부족합니다." }
        world.teams[tid].balance -= cost
        switch kind {
        case "facility": world.teams[tid].facility = min(99, world.teams[tid].facility + 5)
        case "fans": world.teams[tid].fanbase = min(99, world.teams[tid].fanbase + 4)
        default: world.teams[tid].coachRating = min(95, world.teams[tid].coachRating + 4)
        }
        return "투자 완료 (\(SaveGame.won(cost)))"
    }
}

// MARK: - 엔진 검증 (밸런스·재현성·장기 시뮬레이션)

enum EngineCheck {
    struct Report {
        var lines: [String]
        var ok: Bool
    }

    static func run(games: Int = 400, seasons: Int = 2, careerYears: Int = 0, seed: UInt64 = 20261204) -> Report {
        var out: [String] = []
        var ok = true
        var w = World.create(seed: seed)
        let ids = w.teams.filter { $0.league == 0 }.map { $0.id }
        var r = SeededRNG(seed: seed ^ 0xABCDEF)
        var bat = StatLine()
        var pit = StatLine()
        var runs = 0
        var homeWins = 0
        var decided = 0
        for g in 0..<games {
            let a = ids[g % ids.count]
            var h = r.pick(ids)
            if h == a { h = ids[(g + 1) % ids.count] }
            let res = Match.simulate(away: w.sheet(a), home: w.sheet(h), rules: MatchRules(w.leagues[0]), seed: SeededRNG.mix(seed, UInt64(g)))
            for b in res.away.lineup + res.home.lineup { bat.add(b.line) }
            for p in res.away.pitchers + res.home.pitchers { pit.add(p.line) }
            runs += res.away.runs + res.home.runs
            if let aw = res.awayWon { decided += 1; if !aw { homeWins += 1 } }
        }
        let pa = Double(max(1, bat.pa))
        out.append("경기 \(games) · 타율 \(StatLine.fmt3(bat.avg)) · 출루율 \(StatLine.fmt3(bat.obp)) · 장타율 \(StatLine.fmt3(bat.slg))")
        out.append(String(format: "경기당 득점(팀) %.2f · 홈런 %.2f · 삼진율 %.1f%% · 볼넷율 %.1f%% · ERA %.2f",
                          Double(runs) / Double(games * 2), Double(bat.hr) / Double(games * 2), Double(bat.so) / pa * 100,
                          Double(bat.bb) / pa * 100, pit.era))
        out.append(String(format: "홈 승률 %.3f (결판 %d경기)", Double(homeWins) / Double(max(1, decided)), decided))
        out.append(String(format: "경기당(팀) 도루 %.2f · 도루 실패 %.2f · 병살 %.2f · 희생번트 %.2f · 투구 수 %.0f",
                          Double(bat.sb) / Double(games * 2), Double(bat.cs) / Double(games * 2), Double(bat.gidp) / Double(games * 2),
                          Double(bat.sh) / Double(games * 2), Double(pit.pitches) / Double(games * 2)))
        if bat.avg < 0.225 || bat.avg > 0.300 { ok = false; out.append("⚠︎ 타율 분포가 목표 범위를 벗어남") }

        // 재현성: 같은 입력 → 같은 결과, 관전(기록) 모드와 빠른 모드도 동일
        let away = w.sheet(ids[0])
        let home = w.sheet(ids[1])
        let rules = MatchRules(w.leagues[0])
        let r1 = Match.simulate(away: away, home: home, rules: rules, seed: 777)
        let r2 = Match.simulate(away: away, home: home, rules: rules, seed: 777)
        var m = Match(away: away, home: home, rules: rules, seed: 777, record: true)
        while !m.finished { m.step(nil) }
        let r3 = m.result()
        let same = r1.fingerprint == r2.fingerprint && r1.fingerprint == r3.fingerprint
        out.append("재현 테스트: " + (same ? "통과 (\(r1.away.runs)-\(r1.home.runs), 이벤트 \(r3.events.count)개)" : "실패"))
        if !same { ok = false }

        // 강팀 vs 약팀
        func avgOvr(_ t: Team) -> Double { t.roster.reduce(0.0) { $0 + w.players[$1].ovr } / Double(max(1, t.roster.count)) }
        let sorted = w.teams.filter { $0.league == 0 }.sorted { avgOvr($0) > avgOvr($1) }
        if let best = sorted.first, let worst = sorted.last {
            var bw = 0
            var n = 0
            for g in 0..<200 {
                let res = Match.simulate(away: w.sheet(worst.id), home: w.sheet(best.id), rules: rules, seed: SeededRNG.mix(seed, 5000, UInt64(g)))
                if let aw = res.awayWon { n += 1; if !aw { bw += 1 } }
            }
            out.append(String(format: "전력 차: %@(%.1f) vs %@(%.1f) → 강팀 승률 %.3f", best.short, avgOvr(best), worst.short, avgOvr(worst), Double(bw) / Double(max(1, n))))
        }

        // 장기 리그 시뮬레이션
        for _ in 0..<seasons {
            var guardCount = 0
            while w.phase != .offseason && guardCount < 400 {
                guardCount += 1
                for slot in w.todaysGames() { _ = w.simulate(slot) }
                w.endDay()
            }
            let champ = w.champions.last.map { "\($0.league) \($0.team)" } ?? "-"
            let lead = w.leaders(0)
            out.append("\(w.year) 시즌 완료 · 우승 \(champ) · 홈런왕 \(lead.hr?.season.hr ?? 0)개 · 타격왕 \(StatLine.fmt3(lead.avg?.season.avg ?? 0)) · ERA 1위 \(String(format: "%.2f", lead.era?.season.era ?? 0))")
            _ = w.runOffseason()
            w.startSeason()
            let avg = w.teams.filter { $0.league == 0 }.reduce(0.0) { $0 + avgOvr($1) } / Double(max(1, ids.count))
            out.append(String(format: "  → 다음 시즌 KL 평균 능력치 %.1f · 선수 %d명 · FA %d명", avg, w.players.filter { !$0.retired }.count, w.freeAgents.count))
        }

        // 커리어 스모크 테스트: 자동 선택으로 여러 해를 돌려 본다
        if careerYears > 0 {
            var s = SaveGame.fresh(seed: seed &+ 9)
            if let card = s.cards.first {
                s.startCareer(card: card, name: "테스트", bonus: [:])
                var years = 0
                var guardCount = 0
                while years < careerYears && guardCount < 90000 {
                    guardCount += 1
                    if s.career?.pending != nil { s.resolveEvent(optionA: guardCount % 2 == 0) }
                    if s.career == nil { break }
                    if s.world.phase == .offseason {
                        let list = s.career?.choices ?? []
                        var pick = list.first
                        // 지도자 4년 차부터는 감독 제안이 있으면 받고, 7년 차에 세대를 마친다
                        if let c = s.career, c.stage == .staff {
                            if c.staffYears >= 7 { pick = list.first { $0.kind == .finish } }
                            else if c.staffYears >= 3, let m = list.first(where: { $0.role == .manager }) { pick = m }
                        }
                        s.choose(pick ?? Choice(id: 0, kind: .stay, title: "", detail: ""))
                        years += 1
                        if s.career == nil {
                            out.append("세대 종료 → 다음 세대 시작 (포인트 \(s.points), 카드 \(s.cards.count)장)")
                            if let next = s.cards.first(where: { !$0.pos.isPitcher }) ?? s.cards.first {
                                s.startCareer(card: next, name: "테스트\(s.generations.count + 1)", bonus: [.contact: 3])
                            }
                        }
                        if years % 3 == 0, let c = s.career, let u = s.user {
                            var sum = 0.0
                            var cnt = 0
                            for t in s.world.teams where t.league == 0 {
                                for id in t.roster { sum += s.world.players[id].ovr; cnt += 1 }
                            }
                            let avg = sum / Double(max(1, cnt))
                            out.append("커리어 \(s.world.year): \(u.age)세 \(u.pos.short) \(c.stage.label)\(c.role.map { " " + $0.label } ?? "") · 종합 \(String(format: "%.1f", u.ovr)) · 평판 \(Int(c.reputation)) · \(Player.summary(u.career, pitcher: u.isPitcher)) · KL평균 \(String(format: "%.1f", avg))")
                        }
                    } else {
                        s.advanceDay()
                    }
                }
                out.append("커리어 스모크 테스트 \(years)년 완료 · 세대 기록 \(s.generations.count)개")
            }
        }
        return Report(lines: out, ok: ok)
    }
}
