import Foundation

// 타석별 경기 엔진. 같은 입력(팀 구성·시드·작전)이면 항상 같은 결과가 나온다.
// 중계 문장(Commentary)은 여기서 확정된 이벤트만 받아 쓰고, 경기 난수 흐름을 건드리지 않는다.

struct MatchBatter {
    var pid: Int
    var name: String
    var pos: Position
    var batsLeft: Bool
    var switchHit: Bool
    var con: Double, pow: Double, eye: Double, avk: Double, spd: Double, stl: Double
    var bnt: Double, clu: Double, vsL: Double, fld: Double, arm: Double
    var isUser = false
    var line = StatLine()
}

struct MatchPitcher {
    var pid: Int
    var name: String
    var throwsLeft: Bool
    var vel: Double, ctl: Double, stf: Double, sta: Double, brk: Double, cmp: Double, vsL: Double
    var isStarter: Bool
    var isCloser = false
    var isUser = false
    var limit: Double = 95
    var pitches = 0
    var enterLead = 0
    var leftWithLead = false
    var line = StatLine()
    var rating: Double { vel * 0.2 + ctl * 0.3 + stf * 0.3 + brk * 0.2 }
}

struct MatchTeam {
    var teamID: Int
    var name: String
    var short: String
    var style: ManagerStyle
    var lineup: [MatchBatter]
    var pitchers: [MatchPitcher]     // 등판한 투수(마지막이 현재 투수)
    var bullpen: [MatchPitcher]      // 대기 중
    var defense: Double
    var catcherArm: Double
    var batIdx = 0
    var runs = 0
    var hits = 0
    var errors = 0
    var inningRuns: [Int] = []
}

struct MatchRules {
    var maxInnings: Int
    var allowTies: Bool
    var parkHR: Double
    var postseason = false
    init(maxInnings: Int = 12, allowTies: Bool = true, parkHR: Double = 1.0) {
        self.maxInnings = maxInnings
        self.allowTies = allowTies
        self.parkHR = parkHR
    }
    init(_ l: LeagueRules, postseason: Bool = false) {
        maxInnings = postseason ? 18 : l.maxInnings
        allowTies = postseason ? false : l.allowTies
        parkHR = l.parkHR
        self.postseason = postseason
    }
}

enum Tactic: String, CaseIterable, Identifiable {
    // 타격
    case swing, aggressive, patient, powerSwing, contactSwing, sitFastball, sitBreaking, sacBunt, steal
    // 투구·수비
    case pitch, attack, nibble, toContact, fastball, breakingBall, intentionalWalk, infieldIn, noDoubles, changePitcher

    var id: String { rawValue }

    var label: String {
        switch self {
        case .swing: return "평소대로"
        case .aggressive: return "적극적인 타격"
        case .patient: return "신중한 타격"
        case .powerSwing: return "장타 노림"
        case .contactSwing: return "컨택 중심"
        case .sitFastball: return "직구 노림"
        case .sitBreaking: return "변화구 노림"
        case .fastball: return "직구 위주"
        case .breakingBall: return "변화구 위주"
        case .sacBunt: return "희생 번트"
        case .steal: return "도루"
        case .pitch: return "평소대로"
        case .attack: return "정면 승부"
        case .nibble: return "유인구 승부"
        case .toContact: return "맞혀 잡기"
        case .intentionalWalk: return "고의사구"
        case .infieldIn: return "전진 수비"
        case .noDoubles: return "장타 방지 수비"
        case .changePitcher: return "투수 교체"
        }
    }

    var hint: String {
        switch self {
        case .swing, .pitch: return "선수에게 맡긴다"
        case .aggressive: return "안타↑ 볼넷↓"
        case .patient: return "볼넷↑ 장타↓"
        case .powerSwing: return "홈런↑ 삼진↑"
        case .contactSwing: return "삼진↓ 홈런↓"
        case .sitFastball: return "맞으면 장타, 빗나가면 삼진"
        case .sitBreaking: return "변화구가 많은 투수에게"
        case .fastball: return "구속으로 누른다 · 장타 위험"
        case .breakingBall: return "삼진↑ 볼넷↑ · 변화구 숙련도"
        case .sacBunt: return "아웃 하나로 주자 진루"
        case .steal: return "1루 주자가 2루를 노린다"
        case .attack: return "볼넷↓ 장타 위험↑"
        case .nibble: return "삼진↑ 볼넷↑"
        case .toContact: return "투구 수↓ 삼진↓"
        case .intentionalWalk: return "타자를 거르고 다음 타자와 승부"
        case .infieldIn: return "3루 주자 득점 억제, 안타 확률↑"
        case .noDoubles: return "2루타 억제, 단타 확률↑"
        case .changePitcher: return "불펜에서 다음 투수를 올린다"
        }
    }
}

enum EventKind: String, Codable {
    case strikeout, walk, hbp, ibb, single, double, triple, homer
    case groundout, flyout, lineout, popout, doublePlay, fieldersChoice, sacFly, sacBunt, buntFail, error
    case stolenBase, caughtStealing, pitchingChange, inningStart, gameEnd

    var isHit: Bool { self == .single || self == .double || self == .triple || self == .homer }
}

struct MatchEvent: Identifiable, Codable {
    var id: Int
    var inning: Int
    var top: Bool
    var kind: EventKind
    var batter: String
    var pitcher: String
    var runs: Int
    var outs: Int
    var bases: Int          // 비트: 1=1루 2=2루 4=3루
    var away: Int
    var home: Int
    var pitches: Int
    var user: Bool
    var text: String
}

struct MatchPrompt {
    var title: String
    var detail: String
    var options: [Tactic]
    var batting: Bool
}

/// 유저가 경기에 관여하는 방식
enum MatchControl {
    case none                    // 관전만
    case player(Int)             // 선수: 자기 타석·자기 등판 위기
    case manager(Int)            // 감독: 해당 팀의 주요 상황
}

struct Runner {
    var idx: Int            // 타순 번호
    var pitcherPid: Int
    var speed: Double
    var steal: Double
    var earned: Bool
}

struct MatchResult {
    var seed: UInt64
    var engineVersion: Int
    var away: MatchTeam
    var home: MatchTeam
    var innings: Int
    var winPid: Int?
    var lossPid: Int?
    var savePid: Int?
    var holdPids: [Int]
    var events: [MatchEvent]
    var awayWon: Bool? { away.runs == home.runs ? nil : away.runs > home.runs }

    /// 재현 검증용 지문
    var fingerprint: String {
        let a = away.lineup.map { "\($0.line.h).\($0.line.so).\($0.line.bb)" }.joined(separator: ",")
        let h = home.lineup.map { "\($0.line.h).\($0.line.so).\($0.line.bb)" }.joined(separator: ",")
        return "\(away.runs)-\(home.runs)/\(innings)/\(a)/\(h)"
    }
}

struct Match {
    static let engineVersion = 1

    let seed: UInt64
    let rules: MatchRules
    var rng: SeededRNG
    var away: MatchTeam
    var home: MatchTeam
    var control: MatchControl = .none
    var record: Bool            // 이벤트·중계 기록 여부(빠른 시뮬레이션에서는 끈다)

    var inning = 1
    var top = true
    var outs = 0
    var bases: [Runner?] = [nil, nil, nil]
    var finished = false
    var events: [MatchEvent] = []
    var seq = 0
    private var halfFresh = true
    private var winCand: Int? = nil
    private var lossCand: Int? = nil
    private var holds: [Int] = []

    init(away: MatchTeam, home: MatchTeam, rules: MatchRules, seed: UInt64, record: Bool = false) {
        self.away = away
        self.home = home
        self.rules = rules
        self.seed = seed
        self.rng = SeededRNG(seed: seed)
        self.record = record
        self.away.inningRuns = [0]
        self.home.inningRuns = []
        emit(.inningStart, batter: "", pitcher: "", runs: 0, pitches: 0, user: false)
    }

    // MARK: 공개 API

    static func simulate(away: MatchTeam, home: MatchTeam, rules: MatchRules, seed: UInt64) -> MatchResult {
        var m = Match(away: away, home: home, rules: rules, seed: seed)
        while !m.finished { m.step(nil) }
        return m.result()
    }

    var basesMask: Int { (bases[0] != nil ? 1 : 0) | (bases[1] != nil ? 2 : 0) | (bases[2] != nil ? 4 : 0) }
    var currentBatter: MatchBatter { top ? away.lineup[away.batIdx] : home.lineup[home.batIdx] }
    var currentPitcher: MatchPitcher { top ? home.pitchers[home.pitchers.count - 1] : away.pitchers[away.pitchers.count - 1] }
    var battingTeamID: Int { top ? away.teamID : home.teamID }
    var fieldingTeamID: Int { top ? home.teamID : away.teamID }

    /// 상세 진행: 모든 타석에서 선택
    var promptAll = false
    private var closeLate: Bool { inning >= 7 && abs(away.runs - home.runs) <= 2 }
    private var risp: Bool { bases[1] != nil || bases[2] != nil }

    /// 다음 타석 전에 유저에게 물어볼 작전. 없으면 nil(자동 진행).
    func prompt() -> MatchPrompt? {
        if finished { return nil }
        let b = currentBatter
        let p = currentPitcher
        let canSteal = bases[0] != nil && bases[1] == nil && outs < 2
        let canBunt = (bases[0] != nil || bases[1] != nil) && outs < 2
        let situation = "\(inning)회\(top ? "초" : "말") \(outs)아웃 \(Match.basesText(basesMask))"

        switch control {
        case .none:
            return nil
        case .player(let pid):
            let big = risp || closeLate || rules.postseason
            if b.pid == pid && (promptAll || big) {
                var opts: [Tactic] = [.swing, .aggressive, .patient, .powerSwing, .contactSwing, .sitFastball, .sitBreaking]
                if canBunt { opts.append(.sacBunt) }
                let title = bases[0] != nil && bases[1] != nil && bases[2] != nil ? "만루 찬스" : (risp ? "득점권 찬스" : (closeLate ? "승부처 타석" : "내 타석"))
                let mix = p.brk > p.vel + 6 ? "변화구가 좋은 투수" : (p.vel > p.brk + 6 ? "직구가 좋은 투수" : "구종이 고른 투수")
                return MatchPrompt(title: title, detail: "\(situation) · 상대 \(p.name) (\(mix))", options: opts, batting: true)
            }
            if p.pid == pid && (promptAll || big) {
                var opts: [Tactic] = [.pitch, .attack, .nibble, .toContact, .fastball, .breakingBall]
                if bases[0] == nil && risp { opts.append(.intentionalWalk) }
                let note = Double(p.pitches) > p.limit ? " · \(p.pitches)구, 지쳤다" : " · \(p.pitches)구"
                let kind = b.pow > b.con + 8 ? "장타자" : (b.con > b.pow + 8 ? "교타자" : "균형 잡힌 타자")
                return MatchPrompt(title: risp ? "위기 상황" : "승부처", detail: "\(situation) · 타자 \(b.name) (\(kind))\(note)", options: opts, batting: false)
            }
            return nil
        case .manager(let tid):
            let key = (risp || (bases[0] != nil && inning >= 6)) && abs(away.runs - home.runs) <= 3
            if battingTeamID == tid {
                if !key { return nil }
                var opts: [Tactic] = [.swing, .aggressive, .patient, .powerSwing, .contactSwing]
                if canBunt { opts.append(.sacBunt) }
                if canSteal { opts.append(.steal) }
                return MatchPrompt(title: "공격 작전", detail: "\(situation) · 타자 \(b.name)", options: opts, batting: true)
            }
            let tired = Double(p.pitches) > p.limit
            if !key && !tired { return nil }
            var opts: [Tactic] = [.pitch, .attack, .nibble, .toContact]
            if bases[0] == nil && risp { opts.append(.intentionalWalk) }
            if bases[2] != nil && outs < 2 { opts.append(.infieldIn) }
            if inning >= 7 { opts.append(.noDoubles) }
            let pen = top ? home.bullpen : away.bullpen
            if !pen.isEmpty { opts.append(.changePitcher) }
            let note = tired ? " · \(p.name) \(p.pitches)구(지침)" : " · 타자 \(b.name)"
            return MatchPrompt(title: "수비 작전", detail: situation + note, options: opts, batting: false)
        }
    }

    /// 타석 하나를 진행한다. tactic이 nil이면 양쪽 모두 AI 감독이 판단한다.
    mutating func step(_ tactic: Tactic?) {
        if finished { return }
        var batTactic: Tactic = .swing
        var pitTactic: Tactic = .pitch
        var userBats = false
        var userFields = false

        if let t = tactic {
            switch t {
            case .swing, .aggressive, .patient, .powerSwing, .contactSwing, .sitFastball, .sitBreaking, .sacBunt, .steal:
                batTactic = t
                userBats = true
            default:
                pitTactic = t
                userFields = true
            }
        }

        // 수비 쪽: 투수 교체
        if userFields && pitTactic == .changePitcher {
            changePitcher(forced: true)
            pitTactic = .pitch
        } else if !userFields {
            aiPitchingChange()
            pitTactic = aiPitchTactic()
        }
        halfFresh = false

        // 공격 쪽
        if !userBats { batTactic = aiBatTactic() }

        if batTactic == .steal {
            let ended = trySteal()
            if ended { return }
            batTactic = .swing
        }
        playPA(batTactic, pitTactic)
    }

    func result() -> MatchResult {
        var win: Int? = nil
        var loss: Int? = nil
        var save: Int? = nil
        var holdList = holds
        if away.runs != home.runs {
            let awayWon = away.runs > home.runs
            let wTeam = awayWon ? away : home
            win = winCand
            loss = lossCand
            // 선발이 5이닝을 못 채우면 승리는 가장 오래 던진 구원에게
            if let wp = wTeam.pitchers.first(where: { $0.pid == win }), wp.isStarter, wp.line.outs < 15 {
                let relievers = wTeam.pitchers.filter { !$0.isStarter }
                if let best = relievers.max(by: { $0.line.outs < $1.line.outs }) { win = best.pid }
            }
            if let last = wTeam.pitchers.last, last.pid != win, !last.isStarter {
                let lead3 = last.enterLead >= 1 && last.enterLead <= 3 && last.line.outs >= 3
                if lead3 || last.line.outs >= 9 { save = last.pid }
            }
            holdList.removeAll { $0 == win || $0 == save }
        } else {
            holdList = []
        }
        return MatchResult(seed: seed, engineVersion: Match.engineVersion, away: away, home: home, innings: inning,
                           winPid: win, lossPid: loss, savePid: save, holdPids: holdList, events: events)
    }

    static func basesText(_ mask: Int) -> String {
        switch mask {
        case 0: return "주자 없음"
        case 1: return "주자 1루"
        case 2: return "주자 2루"
        case 3: return "주자 1,2루"
        case 4: return "주자 3루"
        case 5: return "주자 1,3루"
        case 6: return "주자 2,3루"
        default: return "만루"
        }
    }

    // MARK: AI 감독

    private func aiBatTactic() -> Tactic {
        // 주의: 여기서는 난수를 쓰지 않는다(상황만으로 결정) — 관전 여부와 무관하게 같은 결과
        let t = top ? away : home
        let b = t.lineup[t.batIdx]
        let diff = (top ? away.runs - home.runs : home.runs - away.runs)
        if bases[0] != nil && bases[1] == nil && outs < 2, let r = bases[0] {
            let edge = r.steal - (top ? home.catcherArm : away.catcherArm)
            if edge * t.style.steal > 12 && abs(diff) <= 4 { return .steal }
        }
        if (bases[0] != nil || bases[1] != nil) && bases[2] == nil && outs == 0 && inning >= 7 && diff <= 0 && diff >= -1 {
            if b.bnt * t.style.bunt > 62 && b.pow < 62 { return .sacBunt }
        }
        if diff <= -3 && inning >= 7 && bases[0] == nil { return .patient }
        if b.pow >= 75 && risp && outs == 2 { return .powerSwing }
        if bases[2] != nil && outs < 2 && b.con >= b.pow { return .contactSwing }
        return .swing
    }

    private func aiPitchTactic() -> Tactic {
        let f = top ? home : away
        let bt = top ? away : home
        let b = bt.lineup[bt.batIdx]
        let next = bt.lineup[(bt.batIdx + 1) % 9]
        let lead = f.runs - bt.runs
        if bases[0] == nil && risp && inning >= 8 && lead >= 0 && lead <= 1 {
            let gap = (b.con + b.pow) - (next.con + next.pow)
            if gap * f.style.ibb > 34 { return .intentionalWalk }
        }
        if bases[2] != nil && outs < 2 && inning >= 8 && abs(lead) <= 1 { return .infieldIn }
        if inning >= 8 && lead >= 1 && lead <= 2 && bases[0] == nil && bases[1] == nil { return .noDoubles }
        if basesMask == 7 { return .attack }
        if b.pow >= 80 && bases[0] == nil { return .nibble }
        return .pitch
    }

    private mutating func aiPitchingChange() {
        let f = top ? home : away
        if f.bullpen.isEmpty { return }
        let bt = top ? away : home
        let p = f.pitchers[f.pitchers.count - 1]
        let lead = f.runs - bt.runs
        var change = false
        if p.isStarter {
            if Double(p.pitches) > p.limit + f.style.hook { change = true }
            else if p.line.ra >= 6 { change = true }
            else if p.line.ra >= 4 && inning <= 5 && p.pitches > 55 && basesMask != 0 { change = true }
            else if inning >= 9 && halfFresh && lead >= 1 && lead <= 3 && p.pitches > 85 { change = true }
        } else {
            if p.pitches > 32 { change = true }
            else if halfFresh && p.line.outs >= 3 && !(p.isCloser && p.pitches < 22) { change = true }
            else if halfFresh && p.pitches >= 18 { change = true }
            else if p.line.ra >= 3 { change = true }
        }
        if change { changePitcher(forced: false) }
    }

    private mutating func changePitcher(forced: Bool) {
        var f = top ? home : away
        let bt = top ? away : home
        if f.bullpen.isEmpty { return }
        let lead = f.runs - bt.runs
        // 나가는 투수의 홀드 조건 기록
        let outIdx = f.pitchers.count - 1
        f.pitchers[outIdx].leftWithLead = lead > 0
        let old = f.pitchers[outIdx]
        if !old.isStarter && old.enterLead >= 1 && old.enterLead <= 3 && old.line.outs >= 1 && lead > 0 {
            holds.append(old.pid)
        }
        // 누구를 올릴까: 9회 이후 3점 이내 리드 → 마무리, 접전 → 가장 좋은 투수, 그 외 → 뒤쪽 투수
        var pick = f.bullpen.count - 1
        let nonClosers = f.bullpen.indices.filter { !f.bullpen[$0].isCloser }
        if inning >= 9 && lead >= 1 && lead <= 3, let c = f.bullpen.firstIndex(where: { $0.isCloser }) {
            pick = c
        } else if inning >= 7 && abs(lead) <= 2 {
            pick = nonClosers.first ?? 0
        } else if inning >= 10 {
            pick = 0
        } else if !nonClosers.isEmpty {
            // 여유 있는 상황: 필승조를 아끼고 나머지를 경기마다 돌려 쓴다(난수 대신 시드로 결정)
            let pool = nonClosers.count > 1 ? Array(nonClosers.dropFirst()) : nonClosers
            let k = Int((seed >> 8) % UInt64(pool.count))
            pick = pool[(k + f.pitchers.count) % pool.count]
        }
        var np = f.bullpen.remove(at: pick)
        np.enterLead = lead
        np.line.pg = 1
        f.pitchers.append(np)
        if top { home = f } else { away = f }
        emit(.pitchingChange, batter: "", pitcher: np.name, runs: 0, pitches: old.pitches, user: np.isUser || old.isUser, extra: old.name)
    }

    // MARK: 도루

    /// 반환값: 이닝(또는 경기)이 끝났으면 true
    private mutating func trySteal() -> Bool {
        guard let r = bases[0], bases[1] == nil else { return false }
        var bt = top ? away : home
        let f = top ? home : away
        let p = clamp(0.70 + (r.steal - f.catcherArm) / 120 + (r.speed - 50) / 300, 0.30, 0.95)
        let ok = rng.chance(p)
        let runner = bt.lineup[r.idx]
        if ok {
            bt.lineup[r.idx].line.sb += 1
            bases[1] = r
            bases[0] = nil
        } else {
            bt.lineup[r.idx].line.cs += 1
            bases[0] = nil
            outs += 1
        }
        if top { away = bt } else { home = bt }
        if !ok { creditOut(1) }
        emit(ok ? .stolenBase : .caughtStealing, batter: runner.name, pitcher: currentPitcher.name, runs: 0, pitches: 0, user: runner.isUser)
        if outs >= 3 {
            endHalf()
            return true
        }
        return false
    }

    private mutating func creditOut(_ n: Int) {
        if top { home.pitchers[home.pitchers.count - 1].line.outs += n }
        else { away.pitchers[away.pitchers.count - 1].line.outs += n }
    }

    // MARK: 타석

    private mutating func playPA(_ batTactic: Tactic, _ pitTactic: Tactic) {
        var bt = top ? away : home
        var fd = top ? home : away
        let bi = bt.batIdx
        let b = bt.lineup[bi]
        let pi = fd.pitchers.count - 1
        let p = fd.pitchers[pi]
        let preDiff = away.runs - home.runs
        let outsBefore = outs

        var kind: EventKind = .groundout
        var pitchN = 0
        var scored: [Runner] = []
        var batterReaches: Int? = nil      // 0=1루 1=2루 2=3루 3=홈
        var rbiCount = 0
        var isAB = true
        var batterEarned = true

        if pitTactic == .intentionalWalk {
            kind = .ibb
            pitchN = 0
            isAB = false
            forceAdvance(&scored)
            batterReaches = 0
            rbiCount = scored.count
        } else if batTactic == .sacBunt && (bases[0] != nil || bases[1] != nil) && outs < 2 {
            pitchN = rng.int(1, 3)
            let okP = clamp(0.52 + b.bnt / 230, 0.45, 0.92)
            if rng.chance(okP) {
                kind = .sacBunt
                isAB = false
                outs += 1
                if bases[1] != nil && bases[2] == nil { bases[2] = bases[1]; bases[1] = nil }
                if bases[0] != nil && bases[1] == nil { bases[1] = bases[0]; bases[0] = nil }
            } else {
                kind = .buntFail
                outs += 1
            }
        } else {
            // 유효 능력치
            let tired = max(0, Double(p.pitches) - p.limit)
            let batLeft = b.switchHit ? !p.throwsLeft : b.batsLeft
            var platoon = batLeft == p.throwsLeft ? -3.0 : 2.0
            if p.throwsLeft { platoon += (b.vsL - 50) * 0.12 }
            if batLeft { platoon -= (p.vsL - 50) * 0.12 }
            let pressure = closeLate && risp
            let cb = pressure ? (b.clu - 50) * 0.16 : 0
            let cp = pressure ? (p.cmp - 50) * 0.16 : 0
            let con = b.con + platoon + cb
            let pow = b.pow + platoon * 0.7 + cb
            let avk = b.avk + platoon * 0.5
            let stf = p.stf - tired * 0.5 + cp
            let ctl = p.ctl - tired * 0.6 + cp
            let vel = p.vel - tired * 0.3
            let brk = p.brk - tired * 0.25

            var pK = 0.190 * exp(0.9 * ((stf * 0.5 + vel * 0.2 + brk * 0.3) - (avk * 0.6 + con * 0.4)) / 50)
            var pBB = 0.082 * exp(0.9 * (b.eye - ctl) / 50)
            var pHR = 0.026 * exp(1.25 * (pow - (stf * 0.5 + vel * 0.25 + ctl * 0.25)) / 50) * rules.parkHR
            var babip = 0.298 + 0.09 * ((con * 0.75 + b.spd * 0.25) - (stf * 0.5 + ctl * 0.1 + fd.defense * 0.4)) / 50
            var p2 = 0.20 + 0.10 * (pow - 50) / 50
            var gb = 0.46 - 0.10 * (pow - 50) / 50
            var pitchAdj = 0.0

            switch batTactic {
            case .aggressive: pK *= 1.10; pBB *= 0.72; babip += 0.012; pHR *= 1.06; pitchAdj -= 0.5
            case .patient: pBB *= 1.30; pK *= 1.05; pHR *= 0.90; pitchAdj += 0.7
            case .powerSwing: pHR *= 1.36; pK *= 1.26; babip -= 0.018
            case .contactSwing: pK *= 0.74; pHR *= 0.58; babip += 0.014
            default: break
            }
            // 구종 선택과 노림수 (유저가 고를 때만 쓰인다)
            var fbShare = clamp(0.55 + (p.vel - p.brk) / 120, 0.30, 0.78)
            if pitTactic == .fastball {
                fbShare = 0.88
                let edge = (vel - brk) / 50
                pK *= clamp(1.0 + edge * 0.10, 0.85, 1.15); pBB *= 0.85; pHR *= clamp(1.12 - edge * 0.12, 0.95, 1.30); pitchAdj -= 0.3
            } else if pitTactic == .breakingBall {
                fbShare = 0.14
                let edge = (brk - vel) / 50
                pK *= clamp(1.10 + edge * 0.14, 0.92, 1.30); pBB *= 1.18; pHR *= clamp(0.90 - edge * 0.10, 0.70, 1.10); pitchAdj += 0.5
            }
            if batTactic == .sitFastball || batTactic == .sitBreaking {
                let isFB = rng.chance(fbShare)
                let right = isFB == (batTactic == .sitFastball)
                if right { babip += 0.040; pHR *= 1.30; pK *= 0.82 } else { pK *= 1.32; babip -= 0.022; pHR *= 0.80 }
            }
            switch pitTactic {
            case .attack: pBB *= 0.70; pHR *= 1.15; pK *= 1.04
            case .nibble: pBB *= 1.36; pK *= 1.14; pHR *= 0.84; pitchAdj += 0.6
            case .toContact: pK *= 0.74; pBB *= 0.85; babip -= 0.008; gb += 0.05; pitchAdj -= 0.8
            case .infieldIn: babip += 0.040
            case .noDoubles: p2 *= 0.70; babip += 0.012
            default: break
            }
            pK = clamp(pK, 0.04, 0.50)
            pBB = clamp(pBB, 0.02, 0.30)
            pHR = clamp(pHR, 0.002, 0.12)
            babip = clamp(babip, 0.18, 0.42)
            let pHBP = 0.009

            let roll = rng.unit()
            if roll < pHBP {
                kind = .hbp
                isAB = false
                pitchN = rng.int(1, 5)
                forceAdvance(&scored)
                batterReaches = 0
                rbiCount = scored.count
            } else if roll < pHBP + pBB {
                kind = .walk
                isAB = false
                pitchN = rng.int(4, 8)
                forceAdvance(&scored)
                batterReaches = 0
                rbiCount = scored.count
            } else if roll < pHBP + pBB + pK {
                kind = .strikeout
                pitchN = rng.int(3, 7)
                outs += 1
            } else if roll < pHBP + pBB + pK + pHR {
                kind = .homer
                pitchN = rng.int(1, 6)
                for i in [2, 1, 0] { if let r = bases[i] { scored.append(r); bases[i] = nil } }
                batterReaches = 3
                rbiCount = scored.count + 1
            } else {
                pitchN = rng.int(1, 6)
                if rng.chance(babip) {
                    let p3 = clamp(0.02 + 0.05 * (b.spd - 50) / 50, 0.003, 0.08)
                    let h = rng.unit()
                    if h < p3 {
                        kind = .triple
                        for i in [2, 1, 0] { if let r = bases[i] { scored.append(r); bases[i] = nil } }
                        batterReaches = 2
                    } else if h < p3 + clamp(p2, 0.08, 0.34) {
                        kind = .double
                        if let r = bases[2] { scored.append(r); bases[2] = nil }
                        if let r = bases[1] { scored.append(r); bases[1] = nil }
                        if let r = bases[0] {
                            bases[0] = nil
                            if rng.chance(clamp(0.42 + (r.speed - 50) / 160 + (outs == 2 ? 0.2 : 0), 0.1, 0.95)) { scored.append(r) }
                            else { bases[2] = r }
                        }
                        batterReaches = 1
                    } else {
                        kind = .single
                        if let r = bases[2] { scored.append(r); bases[2] = nil }
                        if let r = bases[1] {
                            bases[1] = nil
                            if rng.chance(clamp(0.60 + (r.speed - 50) / 150 + (outs == 2 ? 0.15 : 0), 0.2, 0.97)) { scored.append(r) }
                            else { bases[2] = r }
                        }
                        if let r = bases[0] {
                            bases[0] = nil
                            if bases[2] == nil && rng.chance(clamp(0.27 + (r.speed - 50) / 200, 0.05, 0.6)) { bases[2] = r }
                            else { bases[1] = r }
                        }
                        batterReaches = 0
                    }
                    rbiCount = scored.count
                } else {
                    let pErr = clamp(0.018 - 0.012 * (fd.defense - 50) / 50, 0.004, 0.04)
                    if rng.chance(pErr) {
                        kind = .error
                        batterEarned = false
                        fd.errors += 1
                        if let r = bases[2] { var u = r; u.earned = false; scored.append(u); bases[2] = nil }
                        if let r = bases[1] { bases[2] = r; bases[1] = nil }
                        if let r = bases[0] { bases[1] = r; bases[0] = nil }
                        batterReaches = 0
                    } else if rng.chance(clamp(gb, 0.25, 0.65)) {
                        // 땅볼
                        let dpP = clamp(0.44 - (b.spd - 50) / 220, 0.2, 0.62)
                        if bases[0] != nil && outs < 2 && rng.chance(dpP) {
                            kind = .doublePlay
                            outs += 2
                            bases[0] = nil
                            if outs < 3 {
                                if let r = bases[2] { scored.append(r); bases[2] = nil }
                                if let r = bases[1] { bases[2] = r; bases[1] = nil }
                            }
                            rbiCount = 0
                        } else if bases[0] != nil && rng.chance(0.35) {
                            kind = .fieldersChoice
                            outs += 1
                            if outs < 3 {
                                if let r = bases[2] { scored.append(r); bases[2] = nil; rbiCount += 1 }
                                if let r = bases[1] { bases[2] = r; bases[1] = nil }
                            }
                            bases[0] = nil
                            batterReaches = 0
                        } else {
                            kind = .groundout
                            outs += 1
                            if outs < 3 {
                                let scoreP = pitTactic == .infieldIn ? 0.15 : 0.5
                                if let r = bases[2], rng.chance(scoreP) { scored.append(r); bases[2] = nil; rbiCount += 1 }
                                if let r = bases[1], bases[2] == nil, rng.chance(0.55) { bases[2] = r; bases[1] = nil }
                                if let r = bases[0], bases[1] == nil { bases[1] = r; bases[0] = nil }
                            }
                        }
                    } else {
                        let o = rng.unit()
                        if o < 0.62 {
                            kind = .flyout
                            outs += 1
                            if outs < 3 {
                                if let r = bases[2], rng.chance(clamp(0.58 + (r.speed - 50) / 150, 0.2, 0.9)) {
                                    scored.append(r)
                                    bases[2] = nil
                                    kind = .sacFly
                                    isAB = false
                                    rbiCount += 1
                                }
                                if let r = bases[1], bases[2] == nil, rng.chance(0.2) { bases[2] = r; bases[1] = nil }
                            }
                        } else if o < 0.84 {
                            kind = .lineout
                            outs += 1
                        } else {
                            kind = .popout
                            outs += 1
                        }
                    }
                }
            }
            pitchN = max(1, pitchN + Int((pitchAdj + rng.unit()).rounded(.down)))
        }

        // 타자 주자 배치
        var batterScored = false
        if let base = batterReaches {
            let me = Runner(idx: bi, pitcherPid: p.pid, speed: b.spd, steal: b.stl, earned: batterEarned)
            if base == 3 { batterScored = true; scored.append(me) }
            else { bases[base] = me }
        }

        // 기록
        var bl = bt.lineup[bi].line
        bl.pa += 1
        if isAB { bl.ab += 1 }
        switch kind {
        case .single: bl.h += 1
        case .double: bl.h += 1; bl.d2 += 1
        case .triple: bl.h += 1; bl.d3 += 1
        case .homer: bl.h += 1; bl.hr += 1
        case .walk, .ibb: bl.bb += 1
        case .hbp: bl.hbp += 1
        case .strikeout: bl.so += 1
        case .sacFly: bl.sf += 1
        case .sacBunt: bl.sh += 1
        case .doublePlay: bl.gidp += 1
        default: break
        }
        bl.rbi += rbiCount
        bt.lineup[bi].line = bl
        if kind.isHit { bt.hits += 1 }

        var pl = fd.pitchers[pi].line
        pl.bf += 1
        pl.pitches += pitchN
        pl.outs += outs - outsBefore
        if kind.isHit { pl.ha += 1 }
        if kind == .homer { pl.hra += 1 }
        if kind == .walk || kind == .ibb || kind == .hbp { pl.bba += 1 }
        if kind == .strikeout { pl.soa += 1 }
        fd.pitchers[pi].line = pl
        fd.pitchers[pi].pitches += pitchN

        // 득점 처리
        let runsNow = scored.count
        for r in scored {
            bt.lineup[r.idx].line.r += 1
            if let k = fd.pitchers.firstIndex(where: { $0.pid == r.pitcherPid }) {
                fd.pitchers[k].line.ra += 1
                if r.earned { fd.pitchers[k].line.er += 1 }
            }
        }
        _ = batterScored
        bt.runs += runsNow
        if !bt.inningRuns.isEmpty { bt.inningRuns[bt.inningRuns.count - 1] += runsNow }
        bt.batIdx = (bi + 1) % 9

        if top { away = bt; home = fd } else { home = bt; away = fd }

        // 승·패 후보 갱신
        if runsNow > 0 {
            let postDiff = away.runs - home.runs
            let battingAway = top
            let wasAhead = battingAway ? preDiff > 0 : preDiff < 0
            let nowAhead = battingAway ? postDiff > 0 : postDiff < 0
            if postDiff == 0 {
                winCand = nil
                lossCand = nil
            } else if !wasAhead && nowAhead {
                let mine = battingAway ? away : home
                winCand = mine.pitchers[mine.pitchers.count - 1].pid
                lossCand = p.pid
            }
        }

        emit(kind, batter: b.name, pitcher: p.name, runs: runsNow, pitches: pitchN, user: b.isUser || p.isUser)

        // 끝내기
        if !top && inning >= 9 && home.runs > away.runs {
            finish()
            return
        }
        if outs >= 3 { endHalf() }
    }

    private mutating func forceAdvance(_ scored: inout [Runner]) {
        if bases[0] != nil {
            if bases[1] != nil {
                if let r = bases[2] { scored.append(r) }
                bases[2] = bases[1]
            }
            bases[1] = bases[0]
            bases[0] = nil
        }
    }

    private mutating func endHalf() {
        outs = 0
        bases = [nil, nil, nil]
        halfFresh = true
        if top {
            if inning >= 9 && home.runs > away.runs {
                finish()
                return
            }
            top = false
            home.inningRuns.append(0)
        } else {
            if inning >= 9 {
                if home.runs != away.runs { finish(); return }
                if (rules.allowTies && inning >= rules.maxInnings) || inning >= 25 { finish(); return }
            }
            top = true
            inning += 1
            away.inningRuns.append(0)
        }
        emit(.inningStart, batter: "", pitcher: "", runs: 0, pitches: 0, user: false)
    }

    private mutating func finish() {
        finished = true
        // 마지막 투수의 리드 상태
        let aLead = away.runs - home.runs
        if !away.pitchers.isEmpty { away.pitchers[away.pitchers.count - 1].leftWithLead = aLead > 0 }
        if !home.pitchers.isEmpty { home.pitchers[home.pitchers.count - 1].leftWithLead = aLead < 0 }
        emit(.gameEnd, batter: "", pitcher: "", runs: 0, pitches: 0, user: false)
    }

    private mutating func emit(_ kind: EventKind, batter: String, pitcher: String, runs: Int, pitches: Int, user: Bool, extra: String = "") {
        seq += 1
        if !record { return }
        var e = MatchEvent(id: seq, inning: inning, top: top, kind: kind, batter: batter, pitcher: pitcher, runs: runs,
                           outs: outs, bases: basesMask, away: away.runs, home: home.runs, pitches: pitches, user: user, text: "")
        e.text = Commentary.line(e, seed: seed, awayName: away.name, homeName: home.name, extra: extra)
        events.append(e)
    }
}
