import Foundation

// 리그 세계: 구단·선수·일정·순위·포스트시즌. AI 선수와 유저 선수가 같은 세계에 산다.

enum Phase: String, Codable {
    case regular, postseason, offseason
}

struct ScheduledGame: Codable {
    var home: Int
    var away: Int
}

struct GameSlot {
    var league: Int
    var home: Int
    var away: Int
    var postseason: Bool
    var series: Int      // 0,1 = 준결승, 2 = 결승, -1 = 정규 시즌
}

struct NewsItem: Codable, Identifiable {
    var id: Int
    var year: Int
    var day: Int
    var tag: String
    var title: String
    var body: String
}

struct BoxRow: Codable, Identifiable {
    var id: Int
    var name: String
    var pos: String
    var text: String
    var user: Bool
}

struct GameLog: Codable, Identifiable {
    var id: Int
    var year: Int
    var day: Int
    var label: String
    var awayName: String
    var homeName: String
    var awayShort: String
    var homeShort: String
    var awayRuns: Int
    var homeRuns: Int
    var awayLine: [Int]
    var homeLine: [Int]
    var awayHits: Int
    var homeHits: Int
    var awayErrors: Int
    var homeErrors: Int
    var decisions: String
    var headline: String
    var awayBat: [BoxRow]
    var homeBat: [BoxRow]
    var awayPit: [BoxRow]
    var homePit: [BoxRow]
    var seed: UInt64
    var engineVersion: Int
    var userWon: Bool?
}

struct Series: Codable {
    var a: Int
    var b: Int
    var wa = 0
    var wb = 0
    var need: Int
    var winner: Int? = nil
    var played: Int { wa + wb }
}

struct Bracket: Codable {
    var league: Int
    var semis: [Series]
    var final: Series? = nil
    var champion: Int? = nil
}

struct ChampionRecord: Codable, Identifiable {
    var id: String { "\(year)-\(league)" }
    var year: Int
    var league: String
    var team: String
}

struct HallEntry: Codable, Identifiable {
    var id: Int
    var name: String
    var pos: String
    var years: String
    var summary: String
    var awards: [String]
    var generation: Int?
}

struct World: Codable {
    var seed: UInt64
    var rng: SeededRNG
    var year = 2026
    var day = 0
    var phase: Phase = .regular
    var leagues: [LeagueRules]
    var teams: [Team] = []
    var players: [Player] = []
    var freeAgents: [Int] = []
    var schedule: [[[ScheduledGame]]] = []
    var brackets: [Bracket] = []
    var news: [NewsItem] = []
    var champions: [ChampionRecord] = []
    var hall: [HallEntry] = []
    var logs: [GameLog] = []
    var newsSeq = 0
    var logSeq = 0
    var userPid: Int? = nil
    var userActive = false        // 유저 선수가 1군 등록 상태인가
    var awardNotes: [String] = [] // 직전 시즌 수상 요약

    var seasonDays: Int { schedule.map { $0.count }.max() ?? 0 }

    // MARK: 생성

    static func create(seed: UInt64) -> World {
        var w = World(seed: seed, rng: SeededRNG(seed: seed), leagues: [.korea, .major])
        var tid = 0
        for (li, seeds) in [Names.koreaTeams, Names.majorTeams].enumerated() {
            let rules = w.leagues[li]
            for s in seeds {
                let style = w.rng.pick(ManagerStyle.allCases)
                var t = Team(id: tid, league: li, city: s.city, nick: s.nick, short: s.short, hue: s.hue, style: style,
                             managerName: li == 0 ? Names.korean(&w.rng) : Names.english(&w.rng),
                             coachRating: w.rng.range(45, 80), budget: 0, balance: 0)
                t.fanbase = w.rng.range(35, 85)
                t.facility = w.rng.range(35, 75)
                let strength = w.rng.gauss(0, 2.2)
                let slots: [Position] = [.c, .c, .b1, .b2, .b3, .ss, .lf, .cf, .rf, .dh, .b2, .cf,
                                         .sp, .sp, .sp, .sp, .sp, .rp, .rp, .rp, .rp, .rp]
                for (k, pos) in slots.enumerated() {
                    let foreign = li == 0 ? (k == 9 || k == 12 || k == 13) : !w.rng.chance(0.06)
                    let age = Int(clamp(w.rng.gauss(27, 4), 19, 38))
                    var lv = rules.level + strength - Double(max(0, 24 - age)) * 1.5
                    if li == 0 && foreign { lv += 7 }
                    if k == 1 || k == 10 || k == 11 { lv -= 6 }
                    var p = World.makePlayer(id: w.players.count, pos: pos, age: age, level: lv, foreign: foreign, rng: &w.rng)
                    p.teamID = tid
                    p.proYears = max(1, age - 20)
                    p.salary = World.marketSalary(p, rules)
                    p.contractYears = w.rng.int(1, 4)
                    t.roster.append(p.id)
                    w.players.append(p)
                }
                w.teams.append(t)
                tid += 1
            }
        }
        for i in w.teams.indices {
            let payroll = w.teams[i].roster.reduce(0) { $0 + w.players[$1].salary }
            w.teams[i].budget = Int(Double(payroll) * 1.3)
            w.teams[i].balance = payroll / 2
            w.autoLineup(i)
        }
        // 자유계약 시장
        for _ in 0..<24 {
            let li = w.rng.chance(0.5) ? 0 : 1
            let pos = w.rng.pick(Position.allCases)
            var p = World.makePlayer(id: w.players.count, pos: pos, age: w.rng.int(24, 34), level: w.leagues[li].level - 7, foreign: li == 1, rng: &w.rng)
            p.proYears = 4
            w.freeAgents.append(p.id)
            w.players.append(p)
        }
        w.buildSchedule()
        w.addNews("리그", "\(w.year) 시즌 개막", "\(w.leagues[0].name)와 \(w.leagues[1].name)가 새 시즌을 시작합니다.")
        return w
    }

    static func makePlayer(id: Int, pos: Position, age: Int, level: Double, foreign: Bool, rng: inout SeededRNG) -> Player {
        let target = rng.gauss(level, 5.0)
        var a = [Double](repeating: 30, count: Attr.allCases.count)
        let mine = pos.isPitcher ? Attr.pitching : Attr.batting
        let other = pos.isPitcher ? Attr.batting : Attr.pitching
        for k in mine { a[k.rawValue] = clamp(rng.gauss(target, 7), 12, 97) }
        for k in other { a[k.rawValue] = clamp(rng.gauss(22, 5), 8, 45) }
        for k in Attr.common { a[k.rawValue] = clamp(rng.gauss(55, 14), 15, 97) }
        let talent = rng.pick(Talent.options(pitcher: pos.isPitcher))
        for k in talent.boosts { a[k.rawValue] = clamp(a[k.rawValue] + 6, 8, 98) }

        func bump(_ k: Attr, _ d: Double) { a[k.rawValue] = clamp(a[k.rawValue] + d, 8, 98) }
        switch pos {
        case .c: bump(.fielding, 4); bump(.arm, 5); bump(.speed, -9); bump(.steal, -9)
        case .ss, .cf: bump(.fielding, 5); bump(.speed, 4); bump(.power, -3)
        case .b2: bump(.fielding, 3); bump(.power, -3)
        case .b1, .dh: bump(.power, 6); bump(.fielding, -7); bump(.speed, -5)
        case .b3, .rf: bump(.arm, 4); bump(.power, 2)
        case .rp: bump(.stamina, -16); bump(.stuff, 2)
        default: break
        }

        let leftArm = pos.isPitcher ? rng.chance(0.28) : ([Position.b1, .lf, .cf, .rf, .dh].contains(pos) && rng.chance(0.22))
        let batRoll = rng.unit()
        let bats: Hand = batRoll < 0.06 ? .both : (leftArm || batRoll < 0.30 ? .left : .right)
        let hidden = Hidden(potential: 50, pressure: clamp(rng.gauss(50, 15), 10, 95), injuryProne: clamp(rng.gauss(40, 16), 5, 95),
                            recovery: clamp(rng.gauss(50, 14), 10, 95), trainEff: clamp(rng.gauss(50, 14), 15, 95),
                            bigGame: clamp(rng.gauss(50, 15), 10, 95))
        var p = Player(id: id, name: foreign ? Names.english(&rng) : Names.korean(&rng), age: age, pos: pos, bats: bats,
                       throwsHand: leftArm ? .left : .right, height: rng.int(172, 194), weight: rng.int(72, 102),
                       origin: foreign ? "해외" : rng.pick(Names.regions), school: foreign ? "-" : Names.school(&rng),
                       personality: rng.pick(Personality.allCases), talent: talent, growth: rng.pick(GrowthType.allCases),
                       a: a, hidden: hidden)
        p.foreign = foreign
        let room = age < 27 ? rng.range(0, Double(27 - age) * 2.6) : 0
        p.hidden.potential = min(97, p.ovr + room)
        return p
    }

    static func marketSalary(_ p: Player, _ rules: LeagueRules) -> Int {
        let v = max(0, p.ovr - (rules.level - 12))
        var s = Double(rules.minSalary) + pow(v, 2.2) * 40 * rules.salaryScale
        if p.age >= 34 { s *= 0.8 }
        if p.age <= 23 { s *= 0.7 }
        return max(rules.minSalary, Int(s / 100) * 100)
    }

    // MARK: 일정

    mutating func buildSchedule() {
        schedule = []
        for (li, rules) in leagues.enumerated() {
            var ids = teams.filter { $0.league == li }.map { $0.id }
            var days: [[ScheduledGame]] = []
            let n = ids.count
            for rep in 0..<rules.gamesPerOpponent {
                var rounds: [[ScheduledGame]] = []
                for _ in 0..<(n - 1) {
                    var games: [ScheduledGame] = []
                    for i in 0..<(n / 2) {
                        let x = ids[i]
                        let y = ids[n - 1 - i]
                        games.append(rep % 2 == 0 ? ScheduledGame(home: x, away: y) : ScheduledGame(home: y, away: x))
                    }
                    rounds.append(games)
                    let last = ids.removeLast()
                    ids.insert(last, at: 1)
                }
                // 라운드 순서 섞기
                for i in stride(from: rounds.count - 1, to: 0, by: -1) {
                    let j = rng.int(0, i)
                    rounds.swapAt(i, j)
                }
                days.append(contentsOf: rounds)
            }
            schedule.append(days)
        }
        day = 0
        phase = .regular
        brackets = []
        for i in teams.indices {
            teams[i].w = 0; teams[i].l = 0; teams[i].t = 0; teams[i].rs = 0; teams[i].ra = 0; teams[i].rotIdx = 0
        }
    }

    func standings(_ league: Int) -> [Team] {
        teams.filter { $0.league == league }.sorted {
            if $0.pct != $1.pct { return $0.pct > $1.pct }
            return ($0.rs - $0.ra) > ($1.rs - $1.ra)
        }
    }

    func rank(of tid: Int) -> Int {
        (standings(teams[tid].league).firstIndex { $0.id == tid } ?? 0) + 1
    }

    // MARK: 선수단 구성

    static func batValue(_ p: Player) -> Double {
        p[.contact] * 0.30 + p[.power] * 0.28 + p[.eye] * 0.20 + p[.avoidK] * 0.10 + p[.speed] * 0.12
    }

    /// AI 감독의 기본 라인업·로테이션·불펜
    mutating func autoLineup(_ tid: Int) {
        let roster = teams[tid].roster.map { players[$0] }.filter { $0.available && !($0.isUser && !userActive) }
        let bats = roster.filter { !$0.isPitcher }
        var used = Set<Int>()
        var nine: [Player] = []
        let user = bats.first { $0.isUser }
        for pos in Position.fielders {
            if let u = user, u.pos == pos { nine.append(u); used.insert(u.id); continue }
            if let best = bats.filter({ $0.pos == pos && !used.contains($0.id) }).max(by: { $0.ovr < $1.ovr }) {
                nine.append(best)
                used.insert(best.id)
            }
        }
        if let u = user, !used.contains(u.id) { nine.append(u); used.insert(u.id) }
        let rest = bats.filter { !used.contains($0.id) }.sorted { World.batValue($0) > World.batValue($1) }
        for p in rest where nine.count < 9 { nine.append(p); used.insert(p.id) }
        // 야수가 모자라면 투수라도 세운다(부상 속출 대비)
        if nine.count < 9 {
            for p in roster where nine.count < 9 && !used.contains(p.id) && p.pos == .rp { nine.append(p); used.insert(p.id) }
        }
        let s = nine.sorted { World.batValue($0) > World.batValue($1) }
        let order = [2, 3, 0, 1, 4, 5, 6, 7, 8]
        var lineup: [Int] = []
        for i in order where i < s.count { lineup.append(s[i].id) }
        teams[tid].lineup = lineup
        teams[tid].bench = bats.filter { !used.contains($0.id) }.map { $0.id }

        let arms = roster.filter { $0.isPitcher && !used.contains($0.id) }
        var sps = arms.filter { $0.pos == .sp }.sorted { $0.ovr > $1.ovr }
        var rps = arms.filter { $0.pos == .rp }.sorted { $0.ovr > $1.ovr }
        while sps.count < 5 && rps.count > 3 { sps.append(rps.removeLast()) }
        if sps.count > 5 { rps.append(contentsOf: sps[5...]); sps = Array(sps[..<5]); rps.sort { $0.ovr > $1.ovr } }
        teams[tid].rotation = sps.map { $0.id }
        teams[tid].bullpen = rps.map { $0.id }
        teams[tid].manualLineup = false
    }

    /// 부상·이적으로 라인업이 깨졌으면 다시 짠다
    mutating func ensureLineup(_ tid: Int) {
        let t = teams[tid]
        let set = Set(t.roster)
        var ok = t.lineup.count == 9 && !t.rotation.isEmpty
        if ok {
            for id in t.lineup + t.rotation + t.bullpen where !set.contains(id) || !players[id].available { ok = false; break }
        }
        if ok, let u = userPid, players[u].teamID == tid, players[u].available {
            let playing = t.lineup.contains(u) || t.rotation.contains(u) || t.bullpen.contains(u)
            if userActive != playing { ok = false }
        }
        if ok {
            // 부상에서 돌아온 선수를 다시 넣는다
            let listed = Set(t.lineup + t.bench + t.rotation + t.bullpen)
            for id in t.roster where !listed.contains(id) && players[id].available && !(id == userPid && !userActive) {
                if t.manualLineup {
                    if players[id].isPitcher { teams[tid].bullpen.append(id) } else { teams[tid].bench.append(id) }
                } else {
                    ok = false
                    break
                }
            }
        }
        if !ok { autoLineup(tid) }
    }

    private func condition(_ p: Player) -> Double {
        (p.confidence - 50) * 0.06 - max(0, p.fatigue - 30) * 0.12
    }

    func matchBatter(_ p: Player) -> MatchBatter {
        let c = condition(p)
        var b = MatchBatter(pid: p.id, name: p.name, pos: p.pos, batsLeft: p.bats == .left, switchHit: p.bats == .both,
                            con: p[.contact] + c, pow: p[.power] + c, eye: p[.eye] + c * 0.5, avk: p[.avoidK] + c * 0.5,
                            spd: p[.speed], stl: p[.steal], bnt: p[.bunt], clu: p[.clutch], vsL: p[.vsLeftBat],
                            fld: (p[.fielding] + p[.catching]) / 2, arm: p[.arm])
        b.isUser = p.isUser
        b.line.g = 1
        return b
    }

    func matchPitcher(_ p: Player, starter: Bool, closer: Bool) -> MatchPitcher {
        let c = condition(p)
        var m = MatchPitcher(pid: p.id, name: p.name, throwsLeft: p.throwsHand == .left,
                             vel: p[.velocity] + c * 0.5, ctl: p[.control] + c, stf: p[.stuff] + c, sta: p[.stamina],
                             brk: p[.breaking] + c * 0.5, cmp: p[.composure], vsL: p[.vsLeftPit], isStarter: starter)
        m.isCloser = closer
        m.isUser = p.isUser
        m.limit = starter ? 68 + p[.stamina] * 0.45 : 18 + p[.stamina] * 0.22
        if starter { m.line.gs = 1; m.line.pg = 1 }
        return m
    }

    /// 오늘 경기에 나설 명단. 선발 투수는 로테이션 순서(쉬지 못한 투수는 건너뜀).
    mutating func sheet(_ tid: Int) -> MatchTeam {
        ensureLineup(tid)
        let t = teams[tid]
        let low = leagues[t.league].level - 15
        var lineup = t.lineup.map { matchBatter(players[$0]) }
        // 부상이 겹쳐 9명을 못 채우면 대체 선수로 메운다(기록에는 남지 않는다)
        while lineup.count < 9 {
            var b = MatchBatter(pid: -900 - lineup.count, name: "대체 선수", pos: .dh, batsLeft: false, switchHit: false,
                                con: low, pow: low, eye: low, avk: low, spd: low, stl: low, bnt: low, clu: low, vsL: 50, fld: low, arm: low)
            b.line.g = 1
            lineup.append(b)
        }
        var starter = MatchPitcher(pid: -950, name: "대체 투수", throwsLeft: false, vel: low, ctl: low, stf: low, sta: 60,
                                   brk: low, cmp: low, vsL: 50, isStarter: true)
        starter.line.gs = 1
        starter.line.pg = 1
        if !t.rotation.isEmpty {
            var starterID = t.rotation[t.rotIdx % t.rotation.count]
            for k in 0..<t.rotation.count {
                let cand = t.rotation[(t.rotIdx + k) % t.rotation.count]
                if players[cand].fatigue < 25 { starterID = cand; break }
            }
            starter = matchPitcher(players[starterID], starter: true, closer: false)
        }
        var pen: [MatchPitcher] = []
        for (i, id) in t.bullpen.enumerated() where players[id].fatigue < 45 {
            pen.append(matchPitcher(players[id], starter: false, closer: i == 0))
        }
        let def = lineup.reduce(0.0) { $0 + $1.fld } / Double(max(1, lineup.count))
        let cArm = lineup.first { $0.pos == .c }?.arm ?? 45
        return MatchTeam(teamID: tid, name: t.name, short: t.short, style: t.style, lineup: lineup,
                         pitchers: [starter], bullpen: pen,
                         defense: def, catcherArm: cArm)
    }

    // MARK: 하루 진행

    func gameSeed(_ slot: GameSlot) -> UInt64 {
        var played = 0
        for b in brackets {
            for s in b.semis { played += s.played }
            played += b.final?.played ?? 0
        }
        return SeededRNG.mix(seed, UInt64(year), UInt64(day), UInt64(slot.home), UInt64(slot.away),
                             slot.postseason ? 2 : 1, UInt64(slot.series + 1), UInt64(played))
    }

    func todaysGames() -> [GameSlot] {
        var out: [GameSlot] = []
        switch phase {
        case .regular:
            for li in schedule.indices where day < schedule[li].count {
                for g in schedule[li][day] { out.append(GameSlot(league: li, home: g.home, away: g.away, postseason: false, series: -1)) }
            }
        case .postseason:
            for b in brackets where b.champion == nil {
                if let f = b.final {
                    let homeA = [0, 1, 4, 5, 6].contains(f.played % 7)
                    out.append(GameSlot(league: b.league, home: homeA ? f.a : f.b, away: homeA ? f.b : f.a, postseason: true, series: 2))
                } else {
                    for (i, s) in b.semis.enumerated() where s.winner == nil {
                        let homeA = [0, 1, 4].contains(s.played % 5)
                        out.append(GameSlot(league: b.league, home: homeA ? s.a : s.b, away: homeA ? s.b : s.a, postseason: true, series: i))
                    }
                }
            }
        case .offseason:
            break
        }
        return out
    }

    mutating func prepare(_ slot: GameSlot, control: MatchControl, record: Bool) -> Match {
        let away = sheet(slot.away)
        let home = sheet(slot.home)
        var m = Match(away: away, home: home, rules: MatchRules(leagues[slot.league], postseason: slot.postseason),
                      seed: gameSeed(slot), record: record)
        m.control = control
        return m
    }

    mutating func simulate(_ slot: GameSlot) -> MatchResult {
        var m = prepare(slot, control: .none, record: false)
        while !m.finished { m.step(nil) }
        let res = m.result()
        apply(res, slot: slot)
        return res
    }

    /// 확정된 경기 결과를 시즌 기록·순위에 반영한다(공식 기록은 여기서만 바뀐다).
    mutating func apply(_ res: MatchResult, slot: GameSlot) {
        var inj = SeededRNG(seed: SeededRNG.mix(res.seed, 31337))
        for side in [res.away, res.home] {
            for b in side.lineup where b.pid >= 0 {
                if !slot.postseason { players[b.pid].season.add(b.line) }
                players[b.pid].fatigue = min(100, players[b.pid].fatigue + (b.pos == .c ? 9.5 : 8))
                rollInjury(b.pid, base: 0.0007, rng: &inj)
            }
            for p in side.pitchers where p.pid >= 0 {
                var line = p.line
                if p.pid == res.winPid { line.w = 1 }
                if p.pid == res.lossPid { line.l = 1 }
                if p.pid == res.savePid { line.sv = 1 }
                if res.holdPids.contains(p.pid) { line.hld = 1 }
                if !slot.postseason { players[p.pid].season.add(line) }
                players[p.pid].fatigue = min(100, players[p.pid].fatigue + (p.isStarter ? 46 : 16 + Double(p.pitches) * 0.5))
                rollInjury(p.pid, base: p.isStarter ? 0.004 : 0.0015, rng: &inj)
            }
        }
        if slot.postseason {
            applySeries(res, slot: slot)
        } else {
            let a = res.away.teamID
            let h = res.home.teamID
            teams[a].rs += res.away.runs; teams[a].ra += res.home.runs
            teams[h].rs += res.home.runs; teams[h].ra += res.away.runs
            if res.away.runs == res.home.runs { teams[a].t += 1; teams[h].t += 1 }
            else if res.away.runs > res.home.runs { teams[a].w += 1; teams[h].l += 1 }
            else { teams[h].w += 1; teams[a].l += 1 }
            teams[a].rotIdx += 1
            teams[h].rotIdx += 1
        }
    }

    private mutating func rollInjury(_ pid: Int, base: Double, rng: inout SeededRNG) {
        let p = players[pid]
        if p.injury != nil { return }
        var prob = base * (1 + p.fatigue / 70) * (0.5 + p.hidden.injuryProne / 60) * (1.3 - p[.durability] / 160)
        if p.age >= 33 { prob *= 1.4 }
        if !rng.chance(prob) { return }
        let roll = rng.unit()
        let severity = roll < 0.6 ? 1 : (roll < 0.9 ? 2 : 3)
        let pool: [String]
        if p.isPitcher {
            pool = severity == 3 ? ["팔꿈치 인대 손상", "어깨 회전근 손상"] : (severity == 2 ? ["팔꿈치 염증", "어깨 충돌 증후군", "옆구리 근육 파열"] : ["손가락 물집", "등 근육 뭉침", "가벼운 어깨 통증"])
        } else {
            pool = severity == 3 ? ["무릎 인대 파열", "손목 골절", "발목 골절"] : (severity == 2 ? ["햄스트링 부분 파열", "손가락 골절", "허리 디스크"] : ["햄스트링 긴장", "발목 염좌", "손목 타박"])
        }
        var days = severity == 1 ? rng.int(4, 12) : (severity == 2 ? rng.int(18, 45) : rng.int(70, 150))
        days = Int(Double(days) * (1.3 - p.hidden.recovery / 170))
        let name = rng.pick(pool)
        players[pid].injury = Injury(name: name, daysLeft: days, severity: severity, total: days)
        players[pid].injuryLog.append("\(year)년 \(name) (\(days)일)")
        if p.isUser || severity >= 2, let tid = p.teamID {
            addNews("부상", "\(teams[tid].name) \(p.name), \(name)", "복귀까지 약 \(days)일이 걸릴 전망입니다.")
        }
    }

    mutating func endDay() {
        for i in players.indices where !players[i].retired {
            let p = players[i]
            if p.fatigue > 0 { players[i].fatigue = max(0, p.fatigue - 7.5 - p[.recovery] / 22) }
            if var inj = p.injury {
                inj.daysLeft -= 1
                players[i].injury = inj.daysLeft <= 0 ? nil : inj
            }
        }
        day += 1
        if phase == .regular && day >= seasonDays { startPostseason() }
        if phase == .postseason && brackets.allSatisfy({ $0.champion != nil }) { phase = .offseason }
    }

    // MARK: 포스트시즌

    mutating func startPostseason() {
        phase = .postseason
        brackets = []
        for (li, rules) in leagues.enumerated() {
            let top = standings(li).prefix(4).map { $0.id }
            if top.count < 4 { continue }
            brackets.append(Bracket(league: li, semis: [Series(a: top[0], b: top[3], need: rules.semiWins),
                                                        Series(a: top[1], b: top[2], need: rules.semiWins)]))
            addNews("포스트시즌", "\(rules.name) 포스트시즌 대진 확정",
                    "\(teams[top[0]].name) vs \(teams[top[3]].name), \(teams[top[1]].name) vs \(teams[top[2]].name)")
        }
    }

    private mutating func applySeries(_ res: MatchResult, slot: GameSlot) {
        guard let bi = brackets.firstIndex(where: { $0.league == slot.league }), let awayWon = res.awayWon else { return }
        let winner = awayWon ? res.away.teamID : res.home.teamID
        func bump(_ s: inout Series) {
            if winner == s.a { s.wa += 1 } else { s.wb += 1 }
            if s.wa >= s.need { s.winner = s.a }
            if s.wb >= s.need { s.winner = s.b }
        }
        if slot.series == 2, var f = brackets[bi].final {
            bump(&f)
            brackets[bi].final = f
            if let c = f.winner {
                brackets[bi].champion = c
                teams[c].titles += 1
                champions.append(ChampionRecord(year: year, league: leagues[slot.league].name, team: teams[c].name))
                addNews("우승", "\(teams[c].name), \(year) \(leagues[slot.league].name) 우승!", "시리즈 전적 \(max(f.wa, f.wb))승 \(min(f.wa, f.wb))패로 정상에 올랐습니다.")
            }
        } else if slot.series >= 0 && slot.series < brackets[bi].semis.count {
            var s = brackets[bi].semis[slot.series]
            bump(&s)
            brackets[bi].semis[slot.series] = s
            let done = brackets[bi].semis.compactMap { $0.winner }
            if done.count == 2 {
                brackets[bi].final = Series(a: done[0], b: done[1], need: leagues[slot.league].finalWins)
            }
        }
    }

    // MARK: 뉴스·기록

    mutating func addNews(_ tag: String, _ title: String, _ body: String) {
        newsSeq += 1
        news.insert(NewsItem(id: newsSeq, year: year, day: day, tag: tag, title: title, body: body), at: 0)
        if news.count > 80 { news.removeLast(news.count - 80) }
    }

    mutating func addLog(_ res: MatchResult, label: String, userTeam: Int?) {
        func bat(_ t: MatchTeam) -> [BoxRow] {
            t.lineup.map {
                var extra = ""
                if $0.line.hr > 0 { extra += " \($0.line.hr)홈런" }
                if $0.line.rbi > 0 { extra += " \($0.line.rbi)타점" }
                if $0.line.bb > 0 { extra += " \($0.line.bb)볼넷" }
                if $0.line.sb > 0 { extra += " \($0.line.sb)도루" }
                return BoxRow(id: $0.pid, name: $0.name, pos: $0.pos.short, text: "\($0.line.ab)타수 \($0.line.h)안타" + extra, user: $0.isUser)
            }
        }
        func pit(_ t: MatchTeam) -> [BoxRow] {
            t.pitchers.map {
                var tag = ""
                if $0.pid == res.winPid { tag = " (승)" }
                if $0.pid == res.lossPid { tag = " (패)" }
                if $0.pid == res.savePid { tag = " (세)" }
                if res.holdPids.contains($0.pid) { tag = " (홀)" }
                return BoxRow(id: $0.pid, name: $0.name + tag, pos: $0.isStarter ? "선발" : "구원",
                              text: "\($0.line.ipText)이닝 \($0.line.ha)피안타 \($0.line.ra)실점 \($0.line.soa)K \($0.pitches)구", user: $0.isUser)
            }
        }
        func nameOf(_ pid: Int?) -> String? {
            guard let pid = pid else { return nil }
            return (res.away.pitchers + res.home.pitchers).first { $0.pid == pid }?.name
        }
        var dec: [String] = []
        if let n = nameOf(res.winPid) { dec.append("승 \(n)") }
        if let n = nameOf(res.lossPid) { dec.append("패 \(n)") }
        if let n = nameOf(res.savePid) { dec.append("세 \(n)") }
        var won: Bool? = nil
        if let u = userTeam, let aw = res.awayWon { won = (aw && res.away.teamID == u) || (!aw && res.home.teamID == u) }
        logSeq += 1
        let log = GameLog(id: logSeq, year: year, day: day, label: label, awayName: res.away.name, homeName: res.home.name,
                          awayShort: res.away.short, homeShort: res.home.short, awayRuns: res.away.runs, homeRuns: res.home.runs,
                          awayLine: res.away.inningRuns, homeLine: res.home.inningRuns, awayHits: res.away.hits, homeHits: res.home.hits,
                          awayErrors: res.away.errors, homeErrors: res.home.errors, decisions: dec.joined(separator: " · "),
                          headline: Commentary.headline(res, seed: res.seed), awayBat: bat(res.away), homeBat: bat(res.home),
                          awayPit: pit(res.away), homePit: pit(res.home), seed: res.seed, engineVersion: res.engineVersion, userWon: won)
        logs.insert(log, at: 0)
        if logs.count > 30 { logs.removeLast(logs.count - 30) }
    }

    /// 리그 타이틀 후보(규정 타석·이닝 충족)
    func leaders(_ league: Int) -> (avg: Player?, hr: Player?, rbi: Player?, era: Player?, wins: Player?, saves: Player?, so: Player?) {
        let ids = Set(teams.filter { $0.league == league }.map { $0.id })
        let pool = players.filter { !$0.retired && $0.teamID != nil && ids.contains($0.teamID ?? -1) }
        let games = max(1, teams.first { $0.league == league }?.games ?? 1)
        let bats = pool.filter { !$0.isPitcher && Double($0.season.pa) >= Double(games) * 2.6 }
        let arms = pool.filter { $0.isPitcher && Double($0.season.outs) >= Double(games) * 2.4 }
        let allBats = pool.filter { !$0.isPitcher }
        let allArms = pool.filter { $0.isPitcher }
        return (bats.max { $0.season.avg < $1.season.avg },
                allBats.max { $0.season.hr < $1.season.hr },
                allBats.max { $0.season.rbi < $1.season.rbi },
                arms.min { $0.season.era < $1.season.era },
                allArms.max { $0.season.w < $1.season.w },
                allArms.max { $0.season.sv < $1.season.sv },
                allArms.max { $0.season.soa < $1.season.soa })
    }
}
