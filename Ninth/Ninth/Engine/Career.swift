import Foundation

// 유저의 야구 인생: 고교 → 대학/독립리그 → 프로 → 은퇴 → 제2의 인생 → 다음 세대.
// 경기 결과는 전부 Match 엔진이 정하고, 여기서는 그 결과를 커리어에 반영한다.

enum Stage: String, Codable {
    case highSchool, college, independent, pro, staff

    var label: String {
        switch self {
        case .highSchool: return "고교 야구"
        case .college: return "대학 야구"
        case .independent: return "독립리그"
        case .pro: return "프로"
        case .staff: return "제2의 야구 인생"
        }
    }
}

enum StaffRole: String, Codable, CaseIterable {
    case coach, analyst, scout, manager, gm, owner

    var label: String {
        switch self {
        case .coach: return "코치"
        case .analyst: return "해설위원"
        case .scout: return "스카우트"
        case .manager: return "감독"
        case .gm: return "단장"
        case .owner: return "구단주"
        }
    }

    /// 권한 단계: 1 작전·라인업, 2 선수 영입·방출·트레이드, 3 구단 투자
    var power: Int {
        switch self {
        case .manager: return 1
        case .gm: return 2
        case .owner: return 3
        default: return 0
        }
    }

    var hasTeam: Bool { self != .analyst && self != .scout }
    var pay: Int {
        switch self {
        case .coach: return 9000
        case .analyst: return 12000
        case .scout: return 7000
        case .manager: return 40000
        case .gm: return 50000
        case .owner: return 0
        }
    }
}

enum TrainFocus: String, Codable, CaseIterable {
    case balance, hitting, power, running, defense, velocity, command, breaking, endurance, mental

    var label: String {
        switch self {
        case .balance: return "균형 훈련"
        case .hitting: return "타격 정확도"
        case .power: return "장타력"
        case .running: return "주루·번트"
        case .defense: return "수비·송구"
        case .velocity: return "구속·구위"
        case .command: return "제구·운영"
        case .breaking: return "변화구·위기관리"
        case .endurance: return "체력·회복"
        case .mental: return "멘탈"
        }
    }

    var attrs: [Attr] {
        switch self {
        case .balance: return []
        case .hitting: return [.contact, .avoidK, .eye, .vsLeftBat]
        case .power: return [.power, .clutch]
        case .running: return [.speed, .steal, .bunt]
        case .defense: return [.fielding, .arm, .catching]
        case .velocity: return [.velocity, .stuff]
        case .command: return [.control, .gameSense, .vsLeftPit]
        case .breaking: return [.breaking, .composure, .pickoff]
        case .endurance: return [.stamina, .recovery, .durability]
        case .mental: return [.mental, .focus, .leadership, .teamwork, .adaptability]
        }
    }

    static func options(pitcher: Bool) -> [TrainFocus] {
        pitcher ? [.balance, .velocity, .command, .breaking, .endurance, .mental] : [.balance, .hitting, .power, .running, .defense, .mental]
    }
}

enum Intensity: String, Codable, CaseIterable {
    case rest, light, normal, hard

    var label: String {
        switch self {
        case .rest: return "휴식"
        case .light: return "가볍게"
        case .normal: return "보통"
        case .hard: return "강하게"
        }
    }
    var gain: Double { self == .rest ? 0.15 : (self == .light ? 0.7 : (self == .normal ? 1.0 : 1.35)) }
    var load: Double { self == .rest ? -4 : (self == .light ? 0.5 : (self == .normal ? 2.2 : 5.0)) }
}

struct Agent: Codable, Identifiable {
    var id: Int
    var name: String
    var skill: Double
    var fee: Double
    var note: String

    static let all: [Agent] = [
        Agent(id: 1, name: "한서준 에이전트", skill: 40, fee: 0.03, note: "신입. 수수료 3% · 협상 보정 +10%"),
        Agent(id: 2, name: "오미란 에이전트", skill: 65, fee: 0.05, note: "베테랑. 수수료 5% · 협상 보정 +16%"),
        Agent(id: 3, name: "Daniel Kovac", skill: 88, fee: 0.08, note: "해외 네트워크. 수수료 8% · 협상 보정 +22%, 메이저 제안 확대")
    ]
    var boost: Double { 1 + skill / 400 }
}

enum ChoiceKind: String, Codable {
    case signPro, college, independent, stay, staffRole, retirePlayer, finish
}

struct Choice: Codable, Identifiable {
    var id: Int
    var kind: ChoiceKind
    var title: String
    var detail: String
    var teamID: Int? = nil
    var salary = 0
    var years = 0
    var bonus = 0
    var role: StaffRole? = nil
}

struct TimelineItem: Codable, Identifiable {
    var id: Int
    var year: Int
    var age: Int
    var text: String
}

struct LifeEvent: Codable {
    var key: String
    var title: String
    var body: String
    var a: String
    var b: String
}

struct PlayerCard: Codable, Identifiable {
    var id: Int
    var grade: CardGrade
    var pos: Position
    var talent: Talent
    var growth: GrowthType
    var personality: Personality
    var bats: Hand
    var throwsHand: Hand
    var origin: String
    var potential: Double
    var trait: String

    static let traits = ["강심장", "철인", "천재성", "노력파", "스타성", "대담함"]
    static func traitNote(_ t: String) -> String {
        switch t {
        case "강심장": return "승부처 능력 상승"
        case "철인": return "부상 내성·회복 상승"
        case "천재성": return "훈련 효율 상승"
        case "노력파": return "성실성 상승"
        case "스타성": return "팬 인기가 빨리 오른다"
        default: return "압박 상황에 강하다"
        }
    }
}

struct GenerationRecord: Codable, Identifiable {
    var id: Int
    var name: String
    var pos: String
    var years: String
    var summary: String
    var awards: [String]
    var second: String
    var pid: Int
}

struct StaffRatings: Codable {
    var develop = 40.0, tactics = 40.0, psych = 40.0, leadership = 40.0, analysis = 40.0, negotiation = 40.0, scouting = 40.0
    var list: [(String, Double)] {
        [("선수 육성", develop), ("전술 이해도", tactics), ("심리 파악", psych), ("리더십", leadership),
         ("분석", analysis), ("협상", negotiation), ("선수 발굴", scouting)]
    }
}

struct Career: Codable {
    var pid: Int
    var generation: Int
    var stage: Stage = .highSchool
    var stageYear = 1
    var role: StaffRole? = nil
    var teamID: Int? = nil           // 지도자·운영자로 속한 구단
    var school: String
    var schoolEdge: Double = 0
    var subLine = StatLine()         // 고교·대학·독립·퓨처스 기록
    var subW = 0
    var subL = 0
    var subGames = 0
    var focus: TrainFocus = .balance
    var intensity: Intensity = .normal
    var money = 0                    // 만원
    var earnings = 0
    var agent: Agent? = nil
    var trust = 50.0
    var chem = 50.0
    var fans = 10.0
    var timeline: [TimelineItem] = []
    var pending: LifeEvent? = nil
    var choices: [Choice] = []
    var report: [String] = []
    var ratings = StaffRatings()
    var reputation = 20.0
    var staffW = 0
    var staffL = 0
    var staffTitles = 0
    var staffYears = 0
    var trainerWeeks = 0
    var milestones: [String] = []
    var weekNote = ""
    var seq = 0
}

struct SaveGame: Codable {
    var version = 1
    var world: World
    var career: Career? = nil
    var cards: [PlayerCard] = []
    var points = 0
    var generations: [GenerationRecord] = []
    var cardSeq = 0
    var lastNote = ""

    static let drawCost = 100

    // MARK: 시작

    static func fresh(seed: UInt64) -> SaveGame {
        var s = SaveGame(world: World.create(seed: seed))
        let g = s.rollGrade()
        for grade in [CardGrade.B, .C, g] {
            let card = s.makeCard(grade)
            s.cards.append(card)
        }
        return s
    }

    mutating func rollGrade() -> CardGrade {
        var r = world.rng.unit() * 100
        for g in CardGrade.allCases {
            if r < g.drawRate { return g }
            r -= g.drawRate
        }
        return .C
    }

    mutating func makeCard(_ grade: CardGrade) -> PlayerCard {
        cardSeq += 1
        let pos = world.rng.pick(Position.allCases.filter { $0 != .dh })
        let lefty = world.rng.chance(pos.isPitcher ? 0.3 : ([Position.b1, .lf, .cf, .rf].contains(pos) ? 0.25 : 0))
        let roll = world.rng.unit()
        let bats: Hand = roll < 0.06 ? .both : (lefty || roll < 0.3 ? .left : .right)
        return PlayerCard(id: cardSeq, grade: grade, pos: pos, talent: world.rng.pick(Talent.options(pitcher: pos.isPitcher)),
                          growth: world.rng.pick(GrowthType.allCases), personality: world.rng.pick(Personality.allCases),
                          bats: bats, throwsHand: lefty ? .left : .right, origin: world.rng.pick(Names.regions),
                          potential: world.rng.range(grade.potential.lowerBound, grade.potential.upperBound),
                          trait: world.rng.pick(PlayerCard.traits))
    }

    /// 스카우트 포인트로 카드 한 장(확률은 CardGrade.drawRate, 화면에 공개)
    mutating func drawCard() -> PlayerCard? {
        if points < SaveGame.drawCost { return nil }
        points -= SaveGame.drawCost
        let g = rollGrade()
        let c = makeCard(g)
        cards.insert(c, at: 0)
        return c
    }

    var user: Player? {
        guard let c = career else { return nil }
        return world.players[c.pid]
    }

    /// 카드로 새 선수 커리어를 시작한다. bonus: 직접 올린 능력치(항목당 점수)
    mutating func startCareer(card: PlayerCard, name: String, bonus: [Attr: Int]) {
        var rng = SeededRNG(seed: SeededRNG.mix(world.seed, UInt64(card.id), UInt64(world.year), 5150))
        var a = [Double](repeating: 20, count: Attr.allCases.count)
        let mine = card.pos.isPitcher ? Attr.pitching : Attr.batting
        for k in mine { a[k.rawValue] = clamp(rng.gauss(card.grade.startLevel, 4), 14, 60) }
        for k in Attr.common { a[k.rawValue] = clamp(rng.gauss(52, 9), 25, 85) }
        for k in card.talent.boosts { a[k.rawValue] += 6 }
        for (k, v) in bonus { a[k.rawValue] += Double(v) * 2 }
        var hidden = Hidden(potential: card.potential, pressure: clamp(rng.gauss(50, 12), 20, 90), injuryProne: clamp(rng.gauss(40, 12), 10, 80),
                            recovery: clamp(rng.gauss(50, 12), 20, 90), trainEff: clamp(rng.gauss(52, 10), 25, 90), bigGame: clamp(rng.gauss(50, 12), 20, 90))
        switch card.personality {
        case .diligent: a[Attr.diligence.rawValue] += 15; hidden.trainEff += 8
        case .calm: hidden.pressure += 15; a[Attr.mental.rawValue] += 8
        case .competitive: a[Attr.drive.rawValue] += 15; hidden.bigGame += 10
        case .leader: a[Attr.leadership.rawValue] += 15; a[Attr.teamwork.rawValue] += 8
        case .challenger: a[Attr.adaptability.rawValue] += 15
        case .selfish: a[Attr.teamwork.rawValue] -= 12; a[Attr.drive.rawValue] += 8
        }
        switch card.trait {
        case "강심장": a[Attr.clutch.rawValue] += 8; a[Attr.composure.rawValue] += 8
        case "철인": a[Attr.durability.rawValue] += 15; hidden.injuryProne -= 12; hidden.recovery += 10
        case "천재성": hidden.trainEff += 15
        case "노력파": a[Attr.diligence.rawValue] += 15
        case "대담함": hidden.pressure += 15
        default: break
        }
        for i in a.indices { a[i] = clamp(a[i], 5, 99) }
        let school = Names.school(&rng)
        var p = Player(id: world.players.count, name: name, age: 17, pos: card.pos, bats: card.bats, throwsHand: card.throwsHand,
                       height: rng.int(174, 190), weight: rng.int(70, 92), origin: card.origin, school: school,
                       personality: card.personality, talent: card.talent, growth: card.growth, traits: [card.trait], a: a, hidden: hidden)
        p.isUser = true
        p.hidden.potential = max(card.potential, p.ovr + 15)
        world.players.append(p)
        world.userPid = p.id
        world.userActive = false
        cards.removeAll { $0.id == card.id }
        var c = Career(pid: p.id, generation: generations.count + 1, school: school)
        c.schoolEdge = rng.range(-2, 3)
        c.fans = card.trait == "스타성" ? 25 : 8
        if let prev = generations.last {
            c.fans += 6
            c.timeline.append(TimelineItem(id: 0, year: world.year, age: 17, text: "\(prev.id)세대 \(prev.name)의 뒤를 잇는 새 세대가 시작됩니다."))
        }
        career = c
        mark("\(school) 입학. 고교 1학년으로 야구 인생을 시작합니다.")
        world.addNews("커리어", "\(card.origin) 출신 유망주 \(name), \(school) 입학", "\(card.pos.label) · \(card.talent.label) · \(card.growth.label)")
    }

    mutating func mark(_ text: String) {
        guard var c = career else { return }
        c.seq += 1
        c.timeline.insert(TimelineItem(id: c.seq, year: world.year, age: world.players[c.pid].age, text: text), at: 0)
        career = c
    }

    // MARK: 오늘 경기

    var userLeagueTeam: Int? {
        guard let c = career else { return nil }
        if c.stage == .pro { return world.userActive ? world.players[c.pid].teamID : nil }
        if c.stage == .staff, let r = c.role, r.hasTeam { return c.teamID }
        return nil
    }

    /// 팔로우하는 구단(순위·일정 화면용)
    var followTeam: Int? {
        guard let c = career else { return nil }
        if c.stage == .pro { return world.players[c.pid].teamID }
        if c.stage == .staff { return c.teamID }
        return nil
    }

    func userSlot() -> GameSlot? {
        guard let tid = userLeagueTeam else { return nil }
        return world.todaysGames().first { $0.home == tid || $0.away == tid }
    }

    var control: MatchControl {
        guard let c = career else { return .none }
        if c.stage == .pro { return .player(c.pid) }
        if c.stage == .staff, let r = c.role, r.power >= 1, let tid = c.teamID { return .manager(tid) }
        return .none
    }

    private var amateurInterval: Int {
        guard let c = career else { return 3 }
        return (c.stage == .highSchool || c.stage == .college) ? 3 : 2
    }

    /// 고교·대학·독립·퓨처스 경기가 있는 날인가
    var hasSubGame: Bool {
        guard let c = career, world.phase == .regular else { return false }
        if c.stage == .staff { return false }
        if c.stage == .pro && world.userActive { return false }
        return world.day % amateurInterval == 0
    }

    var subLevelName: String {
        guard let c = career else { return "" }
        switch c.stage {
        case .highSchool: return "고교 \(c.stageYear)학년"
        case .college: return "대학 \(c.stageYear)학년"
        case .independent: return "독립리그"
        case .pro: return "퓨처스"
        case .staff: return ""
        }
    }

    private func subLevel() -> Double {
        guard let c = career else { return 40 }
        switch c.stage {
        case .highSchool: return 30 + Double(c.stageYear) * 2.5
        case .college: return 43 + Double(c.stageYear) * 1.5
        case .independent: return 52
        default:
            let li = world.players[c.pid].teamID.map { world.teams[$0].league } ?? 0
            return world.leagues[li].level - 9
        }
    }

    private func genericTeam(name: String, short: String, level: Double, english: Bool, base: Int, rng: inout SeededRNG) -> MatchTeam {
        let order: [Position] = [.cf, .ss, .rf, .b1, .dh, .b3, .lf, .c, .b2]
        var lineup: [MatchBatter] = []
        for (i, pos) in order.enumerated() {
            func v() -> Double { clamp(rng.gauss(level, 6), 8, 97) }
            var b = MatchBatter(pid: base - i, name: english ? Names.english(&rng) : Names.korean(&rng), pos: pos,
                                batsLeft: rng.chance(0.3), switchHit: false, con: v(), pow: v(), eye: v(), avk: v(), spd: v(), stl: v(),
                                bnt: v(), clu: v(), vsL: 50, fld: v(), arm: v())
            b.line.g = 1
            lineup.append(b)
        }
        func arm(_ k: Int, starter: Bool, closer: Bool) -> MatchPitcher {
            func v() -> Double { clamp(rng.gauss(level + (k == 0 ? 3 : 0), 6), 8, 97) }
            var p = MatchPitcher(pid: base - 20 - k, name: english ? Names.english(&rng) : Names.korean(&rng), throwsLeft: rng.chance(0.28),
                                 vel: v(), ctl: v(), stf: v(), sta: v(), brk: v(), cmp: v(), vsL: 50, isStarter: starter)
            p.isCloser = closer
            p.limit = starter ? 68 + p.sta * 0.45 : 18 + p.sta * 0.22
            if starter { p.line.gs = 1; p.line.pg = 1 }
            return p
        }
        let starter = arm(0, starter: true, closer: false)
        var pen: [MatchPitcher] = []
        for k in 1...4 { pen.append(arm(k, starter: false, closer: k == 1)) }
        let def = lineup.reduce(0.0) { $0 + $1.fld } / 9
        return MatchTeam(teamID: base, name: name, short: short, style: rng.pick(ManagerStyle.allCases), lineup: lineup,
                         pitchers: [starter], bullpen: pen, defense: def, catcherArm: lineup[7].arm)
    }

    /// 유저가 뛰는 하부 리그 경기. 유저가 출전하지 않는 날(선발 로테이션 등)은 nil.
    mutating func prepareSubMatch(record: Bool) -> Match? {
        guard let c = career, hasSubGame else { return nil }
        let u = world.players[c.pid]
        if !u.available { return nil }
        let turn = c.stage == .highSchool || c.stage == .college ? 3 : 5
        if u.pos == .sp && c.subGames % turn != 0 { return nil }
        var rng = SeededRNG(seed: SeededRNG.mix(world.seed, UInt64(world.year), UInt64(world.day), UInt64(c.pid), 4242))
        let level = subLevel()
        let li = u.teamID.map { world.teams[$0].league } ?? 0
        let english = c.stage == .pro && li == 1
        var myName = c.school
        var oppName = Names.school(&rng)
        switch c.stage {
        case .college:
            oppName = rng.pick(Names.colleges.filter { $0 != c.school })
        case .independent:
            oppName = rng.pick(Names.indyTeams.filter { $0 != c.school })
        case .pro:
            if let tid = u.teamID { myName = world.teams[tid].name + " 2군" }
            let others = world.teams.filter { $0.league == li && $0.id != u.teamID }
            oppName = rng.pick(others).name + " 2군"
        default:
            if oppName == c.school { oppName = "한울고" }
        }
        var mine = genericTeam(name: myName, short: "MY", level: level + c.schoolEdge, english: english, base: -100, rng: &rng)
        let opp = genericTeam(name: oppName, short: "OPP", level: level, english: english, base: -200, rng: &rng)
        mine.teamID = -1
        if u.isPitcher {
            if u.pos == .sp {
                mine.pitchers = [world.matchPitcher(u, starter: true, closer: false)]
            } else {
                let good = u.ovr >= level + 2
                var me = world.matchPitcher(u, starter: false, closer: good)
                me.isCloser = good
                if good { for i in mine.bullpen.indices { mine.bullpen[i].isCloser = false } }
                mine.bullpen.insert(me, at: 0)
            }
        } else {
            let me = world.matchBatter(u)
            let idx = mine.lineup.firstIndex { $0.pos == u.pos } ?? 4
            mine.lineup.remove(at: idx)
            let slot = World.batValue(u) >= level ? 2 : 6
            mine.lineup.insert(me, at: min(slot, mine.lineup.count))
            mine.defense = mine.lineup.reduce(0.0) { $0 + $1.fld } / 9
        }
        let home = world.day % 2 == 0
        var m = Match(away: home ? opp : mine, home: home ? mine : opp, rules: MatchRules(maxInnings: 12, allowTies: true, parkHR: 1.0),
                      seed: SeededRNG.mix(world.seed, UInt64(world.year), UInt64(world.day), UInt64(c.pid), 99), record: record)
        m.control = .player(c.pid)
        return m
    }

    // MARK: 하루 진행

    /// 유저 경기(있다면)를 자동으로 치르고 하루를 넘긴다.
    mutating func advanceDay() {
        if world.phase == .offseason { return }
        if let slot = userSlot() {
            var m = world.prepare(slot, control: .none, record: false)
            while !m.finished { m.step(nil) }
            finishLeagueGame(m.result(), slot: slot)
        } else if var m = prepareSubMatch(record: false) {
            m.control = .none
            while !m.finished { m.step(nil) }
            finishSubGame(m.result())
        } else {
            if hasSubGame, var c = career, world.players[c.pid].available {
                // 유저가 등판하지 않는 날: 팀 경기만 치른 것으로 처리
                c.subGames += 1
                var r = SeededRNG(seed: SeededRNG.mix(world.seed, UInt64(world.year), UInt64(world.day), 808))
                if r.chance(0.5 + c.schoolEdge / 40) { c.subW += 1 } else { c.subL += 1 }
                career = c
            }
            finishDay(userSlot: nil)
        }
    }

    /// 리그 경기 결과 확정 → 기록 반영 → 나머지 경기 → 하루 마감
    mutating func finishLeagueGame(_ res: MatchResult, slot: GameSlot) {
        world.apply(res, slot: slot)
        let tid = userLeagueTeam
        let label = slot.postseason ? (slot.series == 2 ? "결승 시리즈" : "준결승 시리즈") : "\(world.leagues[slot.league].short) 정규 시즌"
        world.addLog(res, label: label, userTeam: tid)
        if let log = world.logs.first { world.addNews("경기", log.headline, log.decisions) }
        if let c = career, c.stage == .pro {
            reflectUserLine(res, pid: c.pid, pro: true)
        }
        if let t = tid, let aw = res.awayWon {
            let won = (aw && res.away.teamID == t) || (!aw && res.home.teamID == t)
            lastNote = (won ? "승리" : "패배") + " · \(res.away.short) \(res.away.runs) : \(res.home.runs) \(res.home.short)"
        } else {
            lastNote = "무승부 · \(res.away.runs) : \(res.home.runs)"
        }
        finishDay(userSlot: slot)
    }

    mutating func finishSubGame(_ res: MatchResult) {
        guard var c = career else { return }
        c.subGames += 1
        let mineAway = res.away.teamID == -1
        if let aw = res.awayWon {
            if aw == mineAway { c.subW += 1 } else { c.subL += 1 }
        }
        let side = mineAway ? res.away : res.home
        var line = StatLine()
        if let b = side.lineup.first(where: { $0.pid == c.pid }) { line = b.line }
        if let p = side.pitchers.first(where: { $0.pid == c.pid }) {
            line = p.line
            if p.pid == res.winPid { line.w = 1 }
            if p.pid == res.lossPid { line.l = 1 }
            if p.pid == res.savePid { line.sv = 1 }
            if res.holdPids.contains(p.pid) { line.hld = 1 }
            world.players[c.pid].fatigue = min(100, world.players[c.pid].fatigue + (p.isStarter ? 46 : 16 + Double(p.pitches) * 0.5))
        } else if line.pa > 0 {
            world.players[c.pid].fatigue = min(100, world.players[c.pid].fatigue + 8)
        }
        c.subLine.add(line)
        career = c
        world.addLog(res, label: subLevelName, userTeam: -1)
        reflectUserLine(res, pid: c.pid, pro: false)
        if let aw = res.awayWon {
            lastNote = (aw == mineAway ? "승리" : "패배") + " · \(res.away.name) \(res.away.runs) : \(res.home.runs) \(res.home.name)"
        } else {
            lastNote = "무승부 · \(res.away.runs) : \(res.home.runs)"
        }
        finishDay(userSlot: nil)
    }

    /// 유저 개인 성적에 따른 자신감·팬·경험치·마일스톤
    private mutating func reflectUserLine(_ res: MatchResult, pid: Int, pro: Bool) {
        guard var c = career else { return }
        var p = world.players[pid]
        var delta = 0.0
        var played = false
        for side in [res.away, res.home] {
            if let b = side.lineup.first(where: { $0.pid == pid }) {
                played = true
                if b.line.h >= 2 || b.line.hr >= 1 { delta += 3 } else if b.line.h == 0 && b.line.ab >= 3 { delta -= 2 }
                if b.line.hr >= 1 { c.fans += pro ? 0.5 : 0.15 }
                // 경기 경험 → 소폭 성장
                if p.ovr < p.hidden.potential {
                    p[.contact] += 0.005 * Double(b.line.pa)
                    p[.eye] += 0.004 * Double(b.line.pa)
                }
            }
            if let m = side.pitchers.first(where: { $0.pid == pid }) {
                played = true
                if m.isStarter {
                    if m.line.er <= 2 && m.line.outs >= 15 { delta += 4 } else if m.line.er >= 5 { delta -= 4 }
                } else {
                    if m.line.er == 0 { delta += 1.5 } else if m.line.er >= 2 { delta -= 3 }
                }
                if res.winPid == pid || res.savePid == pid { c.fans += pro ? 0.5 : 0.15 }
                if p.ovr < p.hidden.potential {
                    p[.control] += 0.004 * Double(m.line.bf)
                    p[.gameSense] += 0.006 * Double(m.line.bf)
                }
            }
        }
        if delta < 0 && p.personality == .calm { delta *= 0.5 }
        if delta > 0 && p.personality == .competitive { delta *= 1.2 }
        p.confidence = clamp(p.confidence + delta, 10, 92)
        if played { c.trust = clamp(c.trust + delta * 0.3, 0, 100) }
        world.players[pid] = p
        career = c
        if pro && played {
            var tot = p.career
            tot.add(p.season)
            func once(_ key: String, _ cond: Bool, _ text: String) {
                if cond && !(career?.milestones.contains(key) ?? true) {
                    career?.milestones.append(key)
                    mark(text)
                    points += 20
                }
            }
            once("debut", true, "1군 데뷔전을 치렀습니다.")
            once("hit1", tot.h >= 1, "프로 첫 안타!")
            once("hr1", tot.hr >= 1, "프로 첫 홈런!")
            once("win1", tot.w >= 1, "프로 첫 승!")
            once("sv1", tot.sv >= 1, "프로 첫 세이브!")
            once("hr100", tot.hr >= 100, "통산 100홈런 달성")
            once("h1000", tot.h >= 1000, "통산 1000안타 달성")
            once("w100", tot.w >= 100, "통산 100승 달성")
            once("k1000", tot.soa >= 1000, "통산 1000탈삼진 달성")
        }
    }

    private mutating func finishDay(userSlot: GameSlot?) {
        for slot in world.todaysGames() {
            if let u = userSlot, u.home == slot.home && u.away == slot.away { continue }
            _ = world.simulate(slot)
        }
        let wasRegular = world.phase == .regular
        world.endDay()
        if let c = career, c.stage != .staff {
            // 훈련 부하·자신감 회귀
            var p = world.players[c.pid]
            p.fatigue = clamp(p.fatigue + c.intensity.load, 0, 100)
            p.confidence += (50 - p.confidence) * 0.03
            world.players[c.pid] = p
            if wasRegular && world.day % 6 == 0 {
                weeklyTraining()
                reviewRoster()
            }
        }
        if world.phase == .offseason { enterOffseason() }
    }

    // MARK: 훈련·성장

    private mutating func weeklyTraining() {
        guard var c = career else { return }
        var p = world.players[c.pid]
        if p.injury != nil {
            c.weekNote = "부상 재활 중 — 훈련을 쉬었습니다."
            career = c
            return
        }
        let peak = p.growth.peakAge
        var ageF = 1.0
        if p.age > peak + 4 { ageF = 0.2 } else if p.age > peak { ageF = 0.45 }
        switch p.growth {
        case .early: ageF *= p.age <= 21 ? 1.25 : 0.85
        case .late: ageF *= p.age <= 23 ? 0.8 : 1.2
        case .balanced: break
        }
        let coach = p.teamID.map { world.teams[$0].coachRating + world.teams[$0].facility * 0.2 } ?? (50 + c.schoolEdge * 4)
        let gapF = clamp((p.hidden.potential - p.ovr) / 12, 0.12, 1.2)
        let fatigueF = p.fatigue > 70 ? 0.55 : (p.fatigue > 50 ? 0.8 : 1.0)
        let trainer = c.trainerWeeks > 0 ? 1.2 : 1.0
        let g = 0.62 * c.intensity.gain * ageF * (0.6 + p.hidden.trainEff / 125) * (0.8 + p[.diligence] / 250)
            * (0.8 + coach / 300) * gapF * fatigueF * trainer
        let before = p.ovr
        let focus = c.focus.attrs
        var names: [String] = []
        if c.focus == .mental {
            for k in focus { p[k] += g * 1.6 }
            for k in p.relevantAttrs { p[k] += g * 0.2 }
            names = ["멘탈"]
        } else if focus.isEmpty {
            for k in p.relevantAttrs { p[k] += g * 0.62 }
            names = ["전 능력치"]
        } else {
            for k in focus { p[k] += g * (k == .durability ? 0.8 : 1.5) }
            for k in p.relevantAttrs where !focus.contains(k) { p[k] += g * 0.28 }
            names = focus.prefix(3).map { $0.label }
        }
        if let alt = p.altPos {
            p.altProf = min(100, p.altProf + 5 * c.intensity.gain)
            if p.altProf >= 100 {
                let old = p.pos
                p.pos = alt
                p.altPos = nil
                p.altProf = 0
                world.players[c.pid] = p
                career = c
                mark("\(old.label)에서 \(alt.label)(으)로 포지션을 바꿨습니다.")
                c = career ?? c
                if let tid = p.teamID { world.autoLineup(tid) }
            }
        }
        // 과부하 → 부상 위험
        if p.fatigue > 78 {
            var r = SeededRNG(seed: SeededRNG.mix(world.seed, UInt64(world.year), UInt64(world.day), 6060))
            if r.chance(0.10 + p.hidden.injuryProne / 500) {
                let days = r.int(6, 20)
                p.injury = Injury(name: "과훈련 근육 손상", daysLeft: days, severity: 1, total: days)
                p.injuryLog.append("\(world.year)년 과훈련 근육 손상 (\(days)일)")
            }
        }
        if c.trainerWeeks > 0 { c.trainerWeeks -= 1 }
        c.chem += (50 + p[.teamwork] * 0.3 - c.chem) * 0.04
        c.weekNote = "\(c.intensity.label) · \(names.joined(separator: "·")) 훈련 → 종합 \(String(format: "%+.2f", p.ovr - before))"
        world.players[c.pid] = p
        // 인생 이벤트
        if c.pending == nil {
            var r = SeededRNG(seed: SeededRNG.mix(world.seed, UInt64(world.year), UInt64(world.day), 7070))
            if r.chance(0.3) { c.pending = SaveGame.rollEvent(p, c, rng: &r) }
        }
        career = c
    }

    /// 포지션 전환 훈련 시작(투수↔야수 전환은 지원하지 않는다)
    mutating func startPositionChange(_ pos: Position) {
        guard let c = career else { return }
        var p = world.players[c.pid]
        if p.isPitcher != pos.isPitcher || p.pos == pos { return }
        if p.isPitcher {
            p.pos = pos
            world.players[c.pid] = p
            if let tid = p.teamID { world.autoLineup(tid) }
            mark("보직을 \(pos.label)(으)로 바꿨습니다.")
            return
        }
        p.altPos = pos
        p.altProf = 0
        world.players[c.pid] = p
    }

    // MARK: 1군 등록 심사

    mutating func reviewRoster() {
        guard let c = career, c.stage == .pro, let tid = world.players[c.pid].teamID else { return }
        let u = world.players[c.pid]
        let mates = world.teams[tid].roster.map { world.players[$0] }.filter { !$0.isUser && $0.available }
        var bar = 0.0
        if u.pos == .sp {
            let s = mates.filter { $0.pos == .sp }.map { $0.ovr }.sorted(by: >)
            bar = s.count >= 5 ? s[4] : (s.last ?? 0)
        } else if u.pos == .rp {
            let s = mates.filter { $0.pos == .rp }.map { $0.ovr }.sorted(by: >)
            bar = s.count >= 5 ? s[4] : (s.last ?? 0)
        } else {
            let samePos = mates.filter { $0.pos == u.pos }.map { $0.ovr }.max() ?? 0
            let bats = mates.filter { !$0.isPitcher }.map { $0.ovr }.sorted(by: >)
            let ninth = bats.count >= 9 ? bats[8] : (bats.last ?? 0)
            bar = min(samePos, ninth + 2)
        }
        let score = u.ovr + (c.trust - 50) / 12
        let was = world.userActive
        var now = was
        if !was && score >= bar - 0.5 { now = true }
        if was && score < bar - 5 { now = false }
        if !u.available { now = was }
        if now != was {
            world.userActive = now
            world.autoLineup(tid)
            if now {
                mark("\(world.teams[tid].name) 1군에 등록됐습니다.")
                world.addNews("커리어", "\(u.name), 1군 콜업", "\(world.teams[tid].name)이(가) \(u.pos.label) \(u.name)을(를) 1군에 올렸습니다.")
            } else {
                mark("퓨처스(2군)로 내려갔습니다. 다시 올라갈 기회를 노립니다.")
            }
        }
    }

    // MARK: 인생 이벤트

    static func rollEvent(_ p: Player, _ c: Career, rng: inout SeededRNG) -> LifeEvent {
        var pool: [LifeEvent] = [
            LifeEvent(key: "night", title: "야간 훈련 제안", body: "동료가 경기 후 야간 훈련을 같이 하자고 합니다.", a: "함께 한다 (동료 관계↑ 피로↑)", b: "오늘은 쉰다 (피로↓)"),
            LifeEvent(key: "interview", title: "인터뷰 요청", body: "지역 매체가 인터뷰를 요청했습니다.", a: "겸손하게 답한다 (팬↑ 동료↑)", b: "자신 있게 말한다 (팬↑↑ 자신감↑ 동료↓)"),
            LifeEvent(key: "slump", title: "타이밍이 안 맞는다", body: "최근 감이 좋지 않습니다. 어떻게 풀어 볼까요?", a: "영상 분석 (판단력 계열↑)", b: "특훈 (기술 계열↑ 피로↑)"),
            LifeEvent(key: "fans", title: "팬 사인회", body: "휴식일에 팬 사인회 초대가 왔습니다.", a: "참석한다 (팬↑ 피로↑)", b: "훈련에 집중한다 (훈련 효과↑)"),
            LifeEvent(key: "rival", title: "라이벌의 등장", body: "같은 포지션의 또래 선수가 주목받고 있습니다.", a: "의식하고 불태운다 (승부욕↑ 자신감↓)", b: "내 페이스를 지킨다 (정신력↑)"),
            LifeEvent(key: "pain", title: "가벼운 통증", body: "몸 한쪽이 묵직합니다. 참고 뛸 수는 있습니다.", a: "참고 뛴다 (신뢰↑ 부상 위험)", b: "보고하고 쉰다 (피로↓↓ 신뢰↓)"),
            LifeEvent(key: "coach", title: "감독 면담", body: "감독이 최근 역할에 대해 이야기를 꺼냅니다.", a: "팀이 원하는 역할을 받아들인다 (신뢰↑)", b: "더 많은 기회를 요구한다 (자신감↑ 신뢰 변동)")
        ]
        if p.age >= 26 {
            pool.append(LifeEvent(key: "mentor", title: "후배의 부탁", body: "후배가 조언을 구합니다.", a: "시간을 내 돕는다 (리더십↑ 동료↑)", b: "내 훈련이 먼저다"))
        }
        if c.stage == .pro && c.fans >= 35 {
            pool.append(LifeEvent(key: "ad", title: "광고 모델 제안", body: "기업에서 광고 촬영을 제안했습니다.", a: "수락한다 (수입↑ 피로↑)", b: "시즌에 집중한다 (신뢰↑)"))
        }
        if c.stage == .highSchool || c.stage == .college {
            pool.append(LifeEvent(key: "family", title: "가족의 방문", body: "가족이 경기를 보러 왔습니다.", a: "함께 식사한다 (자신감↑)", b: "루틴대로 훈련한다 (성실성↑)"))
        }
        return rng.pick(pool)
    }

    mutating func resolveEvent(optionA: Bool) {
        guard var c = career, let e = c.pending else { return }
        var p = world.players[c.pid]
        var r = SeededRNG(seed: SeededRNG.mix(world.seed, UInt64(world.year), UInt64(world.day), 9191))
        let tech: [Attr] = p.isPitcher ? [.stuff, .breaking] : [.contact, .power]
        let brain: [Attr] = p.isPitcher ? [.control, .gameSense] : [.eye, .avoidK]
        var note = ""
        switch (e.key, optionA) {
        case ("night", true): c.chem += 6; p.fatigue += 10; for k in tech { p[k] += 0.4 }; note = "동료와 땀을 흘렸습니다."
        case ("night", false): p.fatigue -= 10; note = "푹 쉬었습니다."
        case ("interview", true): c.fans += 3; c.chem += 3; note = "차분한 인터뷰가 좋은 반응을 얻었습니다."
        case ("interview", false): c.fans += 6; c.chem -= 3; p.confidence += 4; note = "당찬 발언이 화제가 됐습니다."
        case ("slump", true): for k in brain { p[k] += 0.6 }; note = "영상에서 실마리를 찾았습니다."
        case ("slump", false): for k in tech { p[k] += 0.6 }; p.fatigue += 8; note = "특훈으로 감을 되찾았습니다."
        case ("fans", true): c.fans += 5; p.fatigue += 4; note = "팬들과 즐거운 시간을 보냈습니다."
        case ("fans", false): for k in p.relevantAttrs { p[k] += 0.12 }; note = "묵묵히 훈련했습니다."
        case ("rival", true): p[.drive] += 1.5; p.confidence -= 2; note = "승부욕이 불타오릅니다."
        case ("rival", false): p[.mental] += 1.2; note = "흔들리지 않고 내 길을 갑니다."
        case ("pain", true):
            c.trust += 4
            if r.chance(0.25) {
                let d = r.int(5, 14)
                p.injury = Injury(name: "근육 염좌", daysLeft: d, severity: 1, total: d)
                p.injuryLog.append("\(world.year)년 근육 염좌 (\(d)일)")
                note = "무리한 탓에 부상이 악화됐습니다."
            } else { note = "다행히 큰 문제 없이 넘어갔습니다." }
        case ("pain", false): p.fatigue -= 25; c.trust -= 2; note = "쉬면서 몸을 추슬렀습니다."
        case ("coach", true): c.trust += 8; note = "감독의 신뢰가 깊어졌습니다."
        case ("coach", false):
            p.confidence += 3
            if r.chance(0.35 + p[.drive] / 300) { c.trust += 5; note = "감독이 패기를 높이 샀습니다." }
            else { c.trust -= 6; note = "감독이 불편한 기색을 보였습니다." }
        case ("mentor", true): p[.leadership] += 1.5; c.chem += 6; note = "후배가 고마워합니다."
        case ("mentor", false): for k in tech { p[k] += 0.2 }; note = "내 훈련에 집중했습니다."
        case ("ad", true):
            let fee = max(2000, p.salary / 10)
            c.money += fee; c.earnings += fee; p.fatigue += 6; c.fans += 3
            note = "광고 수입 \(SaveGame.won(fee))"
        case ("ad", false): c.trust += 3; note = "야구에 집중하는 모습이 좋은 평가를 받았습니다."
        case ("family", true): p.confidence += 6; note = "힘이 납니다."
        case ("family", false): p[.diligence] += 1; note = "루틴을 지켰습니다."
        default: break
        }
        p.fatigue = clamp(p.fatigue, 0, 100)
        p.confidence = clamp(p.confidence, 10, 92)
        c.trust = clamp(c.trust, 0, 100)
        c.chem = clamp(c.chem, 0, 100)
        c.fans = clamp(c.fans, 0, 100)
        c.pending = nil
        c.weekNote = note
        world.players[c.pid] = p
        career = c
    }

    static func won(_ man: Int) -> String {
        if man >= 10000 {
            let eok = Double(man) / 10000
            return eok >= 100 ? "\(Int(eok))억 원" : String(format: "%.1f억 원", eok)
        }
        return "\(man)만 원"
    }

    // MARK: 생활(지출)

    mutating func buy(_ item: String) -> Bool {
        guard var c = career else { return false }
        var p = world.players[c.pid]
        let base = max(300, p.salary / 25)
        switch item {
        case "trainer":
            if c.money < base * 2 { return false }
            c.money -= base * 2
            c.trainerWeeks = 15
        case "rehab":
            if c.money < base { return false }
            c.money -= base
            p.fatigue = max(0, p.fatigue - 40)
            if var inj = p.injury { inj.daysLeft = max(1, Int(Double(inj.daysLeft) * 0.7)); p.injury = inj }
        case "gear":
            if c.money < base / 2 { return false }
            c.money -= base / 2
            p.confidence = clamp(p.confidence + 10, 10, 92)
        default:
            return false
        }
        world.players[c.pid] = p
        career = c
        return true
    }

    func price(_ item: String) -> Int {
        guard let p = user else { return 0 }
        let base = max(300, p.salary / 25)
        return item == "trainer" ? base * 2 : (item == "rehab" ? base : base / 2)
    }

    mutating func hire(_ agent: Agent?) {
        career?.agent = agent
    }
}
